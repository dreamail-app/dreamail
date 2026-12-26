import XCTest
import GRDB

/// Conversation state x action x moment (DEC-313): the row the action writes
/// and the row a derive gives agree on `inSpam`, `inInbox` and `hasSpam`; a
/// good message is spam only when the user reports the conversation; the
/// blocked one leaves Spam only on "Not spam". Every failing cell is named.
final class SpamMatrixTests: XCTestCase {
    private let me = "me@example.com"
    private let t0 = Date(timeIntervalSince1970: 1_700_000_000)
    private let wake = Date(timeIntervalSince1970: 1_700_009_000)

    private struct State {
        var name: String
        var good: (from: String, labels: String)?
        var blocked = "SPAM"
        var snoozed = false
    }

    private let states = [
        State(name: "good + blocked", good: ("ok@example.com", "INBOX")),
        State(name: "good + blocked in the trash", good: ("ok@example.com", "INBOX"), blocked: "SPAM TRASH"),
        State(name: "only blocked"),
        State(name: "own reply + spam", good: ("me@example.com", "SENT")),
        State(name: "snoozed", good: ("ok@example.com", ""), snoozed: true),
        State(name: "archived", good: ("ok@example.com", "")),
    ]

    private enum Action: CaseIterable {
        case starGood, starBlocked, deleteGood, deleteBlocked, unreadGood, unreadBlocked, archive, moveToInbox,
             notSpam, reportSpam, snooze, snoozeAndWake
    }

    private enum Moment: CaseIterable {
        /// The edit still in the queue; Gmail has it and the sync ran; Gmail
        /// has it, no sync yet, and another message is starred, or the good
        /// one deleted.
        case queued, synced, thenStar, thenDeleteGood
    }

    private struct Flags: Equatable, CustomStringConvertible {
        var inSpam, inInbox, hasSpam: Bool
        init(_ t: MailThread) { (inSpam, inInbox, hasSpam) = (t.inSpam, t.inInbox, t.hasSpam) }
        var description: String { "spam \(inSpam) inbox \(inInbox) has \(hasSpam)" }
    }

    private var key: String { "\(me):t" }

    private func makeDB(_ state: State) throws -> DatabaseQueue {
        let q = try DatabaseQueue()
        try AppDatabase.migrator.migrate(q)
        try q.write { db in
            try Account(id: self.me, displayName: "A", historyId: nil, lastSyncAt: nil, senderName: "").save(db)
            var rows = [("b", "bad@example.com", state.blocked, 60.0)]
            if let good = state.good { rows.append(("g", good.from, good.labels, 0)) }
            for (id, from, labels, offset) in rows {
                try Message(
                    id: "\(self.me):\(id)", accountId: self.me, gmailId: id, threadId: self.key,
                    fromHeader: from, toHeader: self.me, ccHeader: "", bccHeader: "", subject: "S",
                    date: self.t0.addingTimeInterval(offset), snippet: id, bodyText: "", bodyHTML: nil,
                    messageIdHeader: "", referencesHeader: "", labelIds: labels,
                    isUnread: false, hasAttachment: false).save(db)
            }
            try SyncEngine.deriveThreads(db, for: [self.key], accountId: self.me)
            if state.snoozed {
                try db.execute(sql: "UPDATE thread SET snoozeUntil = ?", arguments: [self.wake])
            }
        }
        return q
    }

    private func row(_ db: Database) throws -> MailThread { try XCTUnwrap(MailThread.fetchOne(db, key: key)) }

    /// A conversation edit as `MailStore` writes it: the row only.
    private func edit(_ db: Database, from base: MailThread, _ local: (inout MailThread) -> Void) throws {
        var updated = base
        local(&updated)
        try OptimisticThreadWrite.updateChangedColumns(db, from: base, to: updated)
    }

    /// The action, and its undo when asked; the Gmail changes in order, or
    /// nil when the app does not offer it for this row.
    private func run(_ action: Action, undo: Bool, _ db: Database) throws -> [RemoteThreadChange]? {
        let original = try row(db)
        let ids = try String.fetchAll(db, sql: "SELECT gmailId FROM message")
        func message(_ id: String, add: [String], back: (add: [String], remove: [String])) throws
            -> [RemoteThreadChange]? {
            guard ids.contains(id) else { return nil }
            var sent: [RemoteThreadChange] = []
            for step in undo ? [(add: add, remove: []), back] : [(add: add, remove: [])] {
                try TrashedMessages.applyMessageEdit(db, thread: row(db), ids: [id], add: step.add, remove: step.remove)
                sent.append(.modifyMessages(ids: [id], add: step.add, remove: step.remove))
            }
            return sent
        }
        func thread(_ act: ThreadUndo.Action) throws -> [RemoteThreadChange] {
            let spamIds = try BlockedArrivals.spamIds(db, threads: [original])[original.id]
            try edit(db, from: original) { ThreadUndo.apply(act, &$0) }
            var remote = ThreadUndo.remote(act)
            if case .snooze = act { remote = ThreadUndo.snoozeRemote(original) }
            guard undo else { return [remote] }
            let isSpamEdit = act == .spam || act == .notSpam
            try edit(db, from: row(db)) {
                if isSpamEdit { ThreadUndo.restoreSpam(act, original: original, &$0) }
                else { ThreadUndo.restore(act, wasInInbox: original.inInbox, &$0) }
            }
            return [remote, isSpamEdit
                ? try XCTUnwrap(ThreadUndo.undoSpamRemote(act, original: original, spamIds: spamIds))
                : ThreadUndo.undoRemote(act, wasInInbox: original.inInbox)]
        }
        switch action {
        case .starGood: return try message("g", add: ["STARRED"], back: ([], ["STARRED"]))
        case .starBlocked: return try message("b", add: ["STARRED"], back: ([], ["STARRED"]))
        case .unreadGood: return try message("g", add: ["UNREAD"], back: ([], ["UNREAD"]))
        case .unreadBlocked: return try message("b", add: ["UNREAD"], back: ([], ["UNREAD"]))
        case .deleteGood, .deleteBlocked:
            guard let stored = try Message.fetchOne(db, key: "\(me):\(action == .deleteGood ? "g" : "b")"),
                  let state = try MessageActionPlan.State.load(db, message: stored),
                  case .message(let act, let back) = MessageActionPlan.delete(state) else { return nil }
            return try message(stored.gmailId, add: act.add, back: (back.add, back.remove))
        case .archive: return original.inInbox ? try thread(.archive) : nil
        case .moveToInbox:
            guard InboxMove.movable(original) else { return nil }
            let plan = InboxMove.Plan([original], fromPicker: true)
            try edit(db, from: original) { plan.apply(&$0) }
            guard undo else { return [try XCTUnwrap(plan.remotes[original.id])] }
            try edit(db, from: row(db)) { plan.restore(&$0) }
            return [try XCTUnwrap(plan.remotes[original.id]), try XCTUnwrap(plan.undoRemotes[original.id])]
        case .notSpam: return original.hasSpam ? try thread(.notSpam) : nil
        case .reportSpam: return original.inSpam ? nil : try thread(.spam)
        case .snooze: return try thread(.snooze(until: wake))
        case .snoozeAndWake:
            let sent = try thread(.snooze(until: wake))
            guard !undo, try !ThreadListQuery.dueSnoozes(now: wake).fetchAll(db).isEmpty else { return nil }
            try edit(db, from: row(db)) { ThreadUndo.unsnooze(&$0) }
            return sent + [.modify(add: ["INBOX"])]
        }
    }

    func testLocalRowAndDeriveAgreeInEveryCell() throws {
        var cells = 0
        var failures: [String] = []
        for state in states {
            for action in Action.allCases {
                for undo in [false, true] {
                    for moment in Moment.allCases {
                        try makeDB(state).write { db in
                            let before = Flags(try row(db))
                            // Gmail's side starts from the same labels.
                            let gmail = try Message.fetchAll(db)
                            guard let sent = try run(action, undo: undo, db) else { return }
                            var delete: MessageActionPlan.Edit?
                            if moment == .thenDeleteGood {
                                guard let good = try Message.fetchOne(db, key: "\(me):g"),
                                      let state = try MessageActionPlan.State.load(db, message: good),
                                      case .message(let edit, _) = MessageActionPlan.delete(state) else { return }
                                delete = edit
                            }
                            cells += 1
                            let cell = "\(state.name) / \(action)\(undo ? ", undone" : "") / \(moment)"
                            var local = Flags(try row(db))
                            var after = gmail.map { message in
                                sent.reduce(message) { SyncEngine.applyingLocalEdit($1, to: $0) }
                            }
                            /// The rows an edit left, against Gmail's.
                            func assertRowsMatchGmail() throws {
                                for message in after {
                                    let row = try XCTUnwrap(Message.fetchOne(db, key: message.id))
                                    for label in ["SPAM", "INBOX"]
                                    where SyncEngine.labelIdsContain(row.labelIds, label)
                                        != SyncEngine.labelIdsContain(message.labelIds, label) {
                                        failures.append("\(cell): \(message.gmailId) here \(row.labelIds), "
                                                        + "on Gmail \(message.labelIds)")
                                    }
                                }
                            }
                            switch moment {
                            case .queued:
                                for change in sent {
                                    try PendingThreadOp.enqueue(db, accountId: me, gmailThreadId: "t", change: change)
                                }
                                try SyncEngine.deriveThreads(db, for: [key], accountId: me)
                            case .synced:
                                for message in after { try message.save(db) }
                                try SyncEngine.deriveThreads(db, for: [key], accountId: me)
                            case .thenStar:
                                let id = state.good == nil || action == .deleteGood ? "b" : "g"
                                try TrashedMessages.applyMessageEdit(
                                    db, thread: row(db), ids: [id], add: ["STARRED"], remove: [])
                                try assertRowsMatchGmail()
                            case .thenDeleteGood:
                                let edit = try XCTUnwrap(delete)
                                try TrashedMessages.applyMessageEdit(
                                    db, thread: row(db), ids: edit.ids, add: edit.add, remove: edit.remove)
                                after = after.map {
                                    SyncEngine.applyingLocalEdit(
                                        .modifyMessages(ids: edit.ids, add: edit.add, remove: edit.remove), to: $0)
                                }
                                try assertRowsMatchGmail()
                                local = Flags(try row(db))
                                for message in after { try message.save(db) }
                                try SyncEngine.deriveThreads(db, for: [key], accountId: me)
                            }
                            let derived = Flags(try row(db))
                            if derived != local { failures.append("\(cell): row \(local), derive \(derived)") }
                            if undo, moment != .thenDeleteGood, derived != before { failures.append("\(cell): was \(before), now \(derived)") }

                            // What the messages say, here and on Gmail.
                            let stored = moment == .queued ? after : after + (try Message.fetchAll(db))
                            let reported = action == .reportSpam && !undo
                            let cleared = action == .notSpam && !undo
                            for message in stored {
                                let spam = SyncEngine.labelIdsContain(message.labelIds, "SPAM")
                                if message.gmailId == "g", spam != reported {
                                    failures.append("\(cell): good message \(message.labelIds)")
                                }
                                if message.gmailId == "b", spam == cleared {
                                    failures.append("\(cell): blocked message \(message.labelIds)")
                                }
                            }
                        }
                    }
                }
            }
        }
        XCTAssertEqual(failures, [], "\(failures.count) of \(cells) cells\n" + failures.joined(separator: "\n"))
        XCTAssertEqual(cells, 383, "an action is no longer offered, or newly is: check the new cells")
    }
}
