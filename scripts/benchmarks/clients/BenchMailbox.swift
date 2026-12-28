import Foundation
import GRDB

/// The mailbox of the mail client comparison (docs/performance.md). Not part
/// of the app: `clients/mailbox.py patch` copies this file into a throwaway
/// source tree and makes `DemoSeed` use it. The mail is in
/// `bench-mailbox.json`, a resource of that build.
enum BenchMailbox {
    private struct Mail: Decodable {
        let messages: [Message]
        let attachments: [AttachmentRow]
    }

    private static let mail: Mail? = {
        guard let url = Bundle.main.url(forResource: "bench-mailbox", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        do { return try JSONDecoder().decode(Mail.self, from: data) } catch {
            NSLog("DreaMail: benchmark mailbox unreadable — %@", String(describing: error))
            return nil
        }
    }()

    static func messages() -> [Message] { mail?.messages ?? [] }
    private static let files = Dictionary(grouping: mail?.attachments ?? [], by: \.messageId)
    static func attachments(for message: Message) -> [AttachmentRow] { files[message.id] ?? [] }

    /// The mail is there from an earlier launch: a launch then opens a
    /// synced mailbox, as the other apps do, and does not seed it again.
    static func isSeeded(_ db: DatabasePool) -> Bool {
        let sql = "SELECT count(*) FROM message WHERE gmailId LIKE 'bench%'"
        return ((try? db.read { try Int.fetchOne($0, sql: sql) }) ?? 0) > 0
    }
}
