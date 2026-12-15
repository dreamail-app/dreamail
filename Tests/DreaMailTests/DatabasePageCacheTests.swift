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
}
