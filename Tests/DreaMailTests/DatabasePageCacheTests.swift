import XCTest
import GRDB

/// The page cache is per connection: the writer keeps the large one, each
/// pool reader the smaller `readerPageCacheKiB`, so up to five readers do
/// not each grow to the writer's size.
final class DatabasePageCacheTests: XCTestCase {
    func testReadersKeepSmallerPageCacheThanWriter() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("dreamail-pagecache-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let pool = try DatabasePool(
            path: dir.appendingPathComponent("mail.sqlite").path,
            configuration: AppDatabase.connectionConfiguration(keyString: nil, readonly: false))
        defer { try? pool.close() }
        let sql = "PRAGMA cache_size"
        XCTAssertEqual(try pool.write { try Int.fetchOne($0, sql: sql) },
                       -AppDatabase.pageCacheKiB)
        XCTAssertEqual(try pool.read { try Int.fetchOne($0, sql: sql) },
                       -AppDatabase.readerPageCacheKiB)
        XCTAssertLessThan(AppDatabase.readerPageCacheKiB, AppDatabase.pageCacheKiB)
    }

    /// All connections share one page budget: big writes must not
    /// leave the writer holding all of it, or a reader keeps no page at all.
    func testReaderKeepsItsPagesAfterBigWrites() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("dreamail-pagecache-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let database = try AppDatabase(path: dir.appendingPathComponent("mail.sqlite").path,
                                       key: String(repeating: "ab", count: 32), allowConversion: false)
        defer { database.close() }
        let pool = database.dbPool
        try pool.write { db in
            try db.execute(sql: """
                CREATE TABLE filler (id TEXT PRIMARY KEY, account TEXT, unread INTEGER, body TEXT);
                CREATE INDEX filler_account ON filler(account);
                CREATE INDEX filler_unread ON filler(unread, account);
                CREATE INDEX filler_body ON filler(body)
                """)
        }
        func sync() throws {
            for commit in 0..<120 {
                try pool.write { db in
                    for n in 0..<500 {
                        try db.execute(sql: "INSERT OR REPLACE INTO filler VALUES (?, ?, ?, ?)", arguments: [
                            "you:\(commit * 500 + n)", "account\(n % 3)", n % 8 == 0 ? 1 : 0,
                            String(repeating: "x\(n)", count: 60)])
                    }
                }
            }
        }
        try sync()
        // The app was deactivated (caches released), the reader's cache fills
        // first, then the writer: at its own cap it takes the oldest pages of
        // the budget, the reader's.
        pool.releaseMemory()
        _ = try pool.read { try Int.fetchOne($0, sql: "SELECT SUM(LENGTH(body)) FROM filler NOT INDEXED") }
        try sync()
        XCTAssertLessThanOrEqual(try pool.writeWithoutTransaction { WriterCacheTrim.usedKiB($0) },
                                 AppDatabase.pageCacheKiB)
        // A few hundred pages, well inside a reader's cache: read twice, kept the second time.
        let misses = try pool.read { db -> Int32 in
            let sql = "SELECT SUM(LENGTH(body)) FROM (SELECT body FROM filler NOT INDEXED LIMIT 5000)"
            _ = try Int.fetchOne(db, sql: sql)
            var before: Int32 = 0, after: Int32 = 0, peak: Int32 = 0
            sqlite3_db_status(db.sqliteConnection, SQLITE_DBSTATUS_CACHE_MISS, &before, &peak, 0)
            _ = try Int.fetchOne(db, sql: sql)
            sqlite3_db_status(db.sqliteConnection, SQLITE_DBSTATUS_CACHE_MISS, &after, &peak, 0)
            return after - before
        }
        XCTAssertLessThan(misses, 50)
    }
}
