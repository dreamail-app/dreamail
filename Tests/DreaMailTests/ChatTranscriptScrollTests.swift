import AppKit
import SwiftUI
import XCTest

/// `ChatTranscriptScroll` around a real scroll view, in a window that is
/// never shown: at the end it stays at the end, whatever grows; scrolled up
/// to read, nothing moves (C-563).
@MainActor
final class ChatTranscriptScrollTests: XCTestCase {
    private let bo = ChatDemo.account + "|spaces/demoBo"

    /// The cache's messages, the link cards loaded, by text, and the compose
    /// box's height.
    @Observable
    final class Chat {
        var cached: [ChatMessageItem] = []
        var cards: Set<String> = []
        var composeHeight: CGFloat = 40
        var shown = true
    }

    /// Finds a row in the window.
    private struct RowMark: NSViewRepresentable {
        final class Mark: NSView { var id = "" }
        let id: String
        func makeNSView(context: Context) -> Mark { Mark() }
        func updateNSView(_ view: Mark, context: Context) { view.id = id }
    }

    private struct Conversation: View {
        let shell: ChatShell
        let card: ChatCard
        let chat: Chat
        let id: String

        var body: some View {
            let messages = chat.cached + (shell.outbox[id] ?? [])
            if chat.shown {
                VStack(spacing: 0) {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        let firstUnread = messages.firstIndex(where: \.unread)
                        ForEach(Array(messages.enumerated()), id: \.element.id) { index, message in
                            VStack(alignment: .leading, spacing: 6) {
                                if index == firstUnread { Text("Unread") }
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(message.text)
                                    if shell.editing?.messageId == message.id { Color.clear.frame(height: 60) }
                                    // Nothing until the card is there, as a link's.
                                    Color.clear.frame(height: chat.cards.contains(message.text) ? 84 : 0)
                                }
                                .background(RowMark(id: message.id))
                            }
                            .modifier(ChatTranscriptScroll.Row(id: message.id))
                            .id(message.id)
                        }
                    }
                    .padding(12)
                    .modifier(ChatTranscriptScroll(shell: shell, card: card, spaceId: id, messages: messages))
                    Color.clear.frame(height: chat.composeHeight)
                }
            } else {
                Color.clear
            }
        }
    }

    private var shell: ChatShell!
    private var chat: Chat!
    private var window: NSWindow!

    private func message(_ n: Int, unread: Bool = false) -> ChatMessageItem {
        ChatMessageItem(id: "m\(n)", senderName: "Bo", isOwn: false, created: Date(timeIntervalSince1970: Double(n)),
                        text: Array(repeating: "Message \(n)", count: 1 + abs(n) * 7 % 5).joined(separator: "\n"),
                        unread: unread)
    }

    /// Opens a conversation of 40 messages, the last `unread` ones unread.
    private func open(unread: Int = 0) {
        open(cached: (0..<40).map { message($0, unread: $0 >= 40 - unread) })
    }

    private func open(cached: [ChatMessageItem]) {
        shell = ChatShell(demo: true)
        shell.openedId = bo
        chat = Chat()
        chat.cached = cached
        window = makeWindow()
        settle()
    }

    private func makeWindow(_ card: ChatCard? = nil) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 380, height: 500),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Conversation(shell: shell, card: card ?? ChatCard(), chat: chat, id: bo))
        return window
    }

    /// The card minimized to its bar and back.
    private func restore() {
        chat.shown = false
        settle()
        chat.shown = true
        settle()
    }

    /// Where a message's row is, from the top of the view; nil: not drawn.
    private func place(of id: String) -> (top: CGFloat, bottom: CGFloat)? {
        func find(_ view: NSView) -> NSView? {
            (view as? RowMark.Mark)?.id == id ? view : view.subviews.lazy.compactMap { find($0) }.first
        }
        guard let mark = find(scrollView) else { return nil }
        let top = scrollView.convert(scrollView.bounds, to: nil).maxY, frame = mark.convert(mark.bounds, to: nil)
        return (top - frame.maxY, top - frame.minY)
    }

    private func settle(_ seconds: TimeInterval = 0.4) {
        window.contentView?.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
        window.contentView?.layoutSubtreeIfNeeded()
    }

    private var scrollView: NSScrollView {
        func find(_ view: NSView?) -> NSScrollView? {
            (view as? NSScrollView) ?? view?.subviews.lazy.compactMap { find($0) }.first
        }
        return find(window.contentView)!
    }

    private var offset: CGFloat { scrollView.contentView.bounds.minY }

    /// How far the end is below the view: 0 at the end.
    private var gap: CGFloat { scrollView.documentView!.frame.height - scrollView.contentView.bounds.maxY }

    /// Scrolls by hand: positive, towards the start. On the clip view: wheel
    /// events do nothing while the screen is locked. Again when the view was
    /// still settling and took no scroll.
    private func scroll(_ points: CGFloat) {
        let before = offset, clip = scrollView.contentView
        for _ in 0..<3 where offset == before {
            let end = scrollView.documentView!.frame.height - clip.bounds.height
            clip.scroll(to: NSPoint(x: 0, y: min(max(before - points, 0), end)))
            scrollView.reflectScrolledClipView(clip)
            settle()
        }
        XCTAssertNotEqual(offset, before, "scrolled")
    }

    /// Send in the compose box, up to the server's answer.
    private func send(_ text: String) async {
        shell.drafts[bo] = text
        await shell.send(bo)
        settle()
    }

    private func assertAtEnd(_ what: String, line: UInt = #line) {
        XCTAssertEqual(gap, 0, accuracy: 1, what, line: line)
    }

    /// The owner's case: after a scroll by hand, each send and each card
    /// that loaded later went back to where the hand had left the view.
    func testSendsAndTheirLateCardsStayInView() async {
        open()
        assertAtEnd("opened at the end")
        scroll(60)
        scroll(-600)
        // Whatever message a scroll by hand recorded has no say at the end.
        shell.scrollAnchors[bo] = "m20"
        for n in 1...4 {
            let text = "https://trails.example.org/\(n)"
            await send(text)
            assertAtEnd("send \(n)")
            chat.cards.insert(text)
            settle()
            assertAtEnd("card \(n)")
        }
    }

    /// Google's name replaces the client's and the outbox empties at once,
    /// the message being in the cache already: before the view drew it, too.
    func testAMessageThatLeavesTheOutboxAtOnceStaysInView() async throws {
        open()
        for n in 1...3 {
            shell.drafts[bo] = "Sent \(n)\nsecond line\nthird line"
            await shell.send(bo)
            chat.cached.append(try XCTUnwrap(shell.outbox[bo]?.last))
            shell.outbox[bo] = nil
            settle()
            assertAtEnd("send \(n)")
        }
    }

    func testScrolledUpAnIncomingMessageDoesNotMoveTheViewAndASendGoesToTheEnd() async {
        open()
        scroll(500)
        let place = offset
        for n in 40...42 {
            chat.cached.append(message(n))
            settle()
            XCTAssertEqual(offset, place, accuracy: 1, "message \(n) arrived")
        }
        await send("From up here")
        assertAtEnd("the message sent shows")
        chat.cached.append(message(43))
        settle()
        assertAtEnd("and the view follows again")
    }

    func testAtTheEndTheViewFollowsMessagesAndTheComposeBox() {
        open()
        chat.cached.append(message(41))
        settle()
        assertAtEnd("a message arrived")
        for height in [57, 74, 160, 40] as [CGFloat] {
            chat.composeHeight = height
            settle(0.1)
            assertAtEnd("compose box \(height)")
        }
    }

    /// A message being edited stays where it is when another arrives; closed,
    /// the view that was at the end is there again, and follows.
    func testAMessageBeingEditedDoesNotMove() {
        open()
        let edit = ChatShell.Editing(spaceId: bo, messageId: "m39")
        shell.editing = edit
        settle(0.8)
        shell.editing = nil
        settle()
        assertAtEnd("closed")
        chat.cached.append(message(40))
        settle()
        assertAtEnd("a message arrived after")
        shell.editing = edit
        settle(0.8)
        let place = offset
        chat.cached.append(message(41))
        settle()
        XCTAssertEqual(offset, place, accuracy: 1, "a message arrived while editing")
        scroll(-600)
        assertAtEnd("scrolled to the end while editing")
        let end = offset
        chat.cached.append(message(42))
        settle()
        XCTAssertEqual(offset, end, accuracy: 1, "and another")
    }

    func testOpensAtTheUnreadLineAndARestoreKeepsThePlace() {
        open(unread: 25)
        XCTAssertEqual(shell.scrollAnchors[bo], "m15")
        XCTAssertEqual(place(of: "m15")?.top ?? 0, 22, accuracy: 1, "below the line")
        let line = gap
        XCTAssertGreaterThan(line, 100, "not at the end")
        restore()
        XCTAssertEqual(gap, line, accuracy: 1, "restored at the line")
        scroll(-300)
        let top = shell.scrollAnchors[bo]
        XCTAssertNotEqual(top, "m15")
        // The message at the top, in full: at most its height away.
        let place = gap
        restore()
        XCTAssertEqual(shell.scrollAnchors[bo], top)
        XCTAssertEqual(gap, place, accuracy: 90, "restored where it was scrolled")
        scroll(-3000)
        // Read meanwhile, as after a second on screen.
        chat.cached = chat.cached.indices.map { message($0) }
        settle()
        restore()
        assertAtEnd("restored at the end")
    }

    // MARK: - Read at the end

    private var unread: Bool {
        get { shell.demoSpaces.first { $0.id == bo }!.unread }
        set { shell.demoSpaces[shell.demoSpaces.firstIndex { $0.id == bo }!].unread = newValue }
    }

    /// A message that came below the view is read when the end is reached,
    /// by a scroll or by a send. Not async: the view's steps on the main
    /// queue would wait for the test.
    func testReachingTheEndMarksTheConversationRead() {
        for sends in [false, true] {
            open()
            shell.panelShown = true
            scroll(500)
            unread = true
            chat.cached.append(message(40, unread: true))
            settle()
            scroll(-100)
            XCTAssertTrue(unread, "still below")
            if sends { shell.sends[bo, default: 0] += 1; settle() } else { scroll(-3000) }
            XCTAssertTrue(shell.atEnd, "sent \(sends)")
            XCTAssertFalse(unread, "at the end, sent \(sends)")
        }
    }

    /// Restored at the "Unread" line of a message that fits: the end is in
    /// view, and no scroll says so.
    func testARestoreThatShowsTheEndIsAtTheEnd() {
        open()
        chat.shown = false
        settle()
        shell.panelShown = true
        unread = true
        chat.cached.append(message(40, unread: true))
        chat.shown = true
        settle()
        XCTAssertTrue(shell.atEnd)
        XCTAssertFalse(unread)
        chat.shown = false
        settle()
        unread = true
        chat.cached += (41..<70).map { message($0, unread: true) }
        chat.shown = true
        settle()
        XCTAssertFalse(shell.atEnd, "the line is far from the end")
        XCTAssertTrue(unread)
    }

    /// While a message is edited the view does not follow: what comes below
    /// is read once the edit is closed. Also in a full window, where each new
    /// message takes the oldest away and the rows are held in place.
    func testAMessageBelowTheOneBeingEditedIsReadAfterTheEdit() {
        for full in [false, true] {
            let count = full ? 200 : 40
            open(cached: (0..<count).map { message($0) })
            shell.panelShown = true
            shell.editing = .init(spaceId: bo, messageId: "m\(count - 1)")
            settle(0.8)
            XCTAssertTrue(shell.atEnd, "the end is still in view, full \(full)")
            unread = true
            // Five lines each: more than what still counts as the end, also
            // once the edit's field is gone.
            let new = [2, 7, 12].map { message(count + $0, unread: true) }
            XCTAssertEqual(new.map { $0.text.components(separatedBy: "\n").count }, [5, 5, 5])
            chat.cached = (full ? Array(chat.cached.dropFirst(new.count)) : chat.cached) + new
            settle()
            XCTAssertFalse(shell.atEnd, "full \(full)")
            XCTAssertTrue(unread, "full \(full)")
            shell.editing = nil
            settle()
            assertAtEnd("closed, full \(full)")
            XCTAssertTrue(shell.atEnd, "full \(full)")
            XCTAssertFalse(unread, "full \(full)")
        }
    }

    /// Deleted elsewhere while edited: `editing` stays set, and the view
    /// follows again, so what comes is seen.
    func testAnEditedMessageThatIsGoneLeavesTheEndInView() {
        open()
        shell.editing = .init(spaceId: bo, messageId: "m39")
        settle(0.8)
        chat.cached.append(message(42, unread: true))
        settle()
        XCTAssertFalse(shell.atEnd)
        chat.cached.removeAll { $0.id == "m39" }
        settle()
        XCTAssertNotNil(shell.editing)
        XCTAssertTrue(shell.atEnd)
        chat.cached.append(message(47, unread: true))
        settle()
        assertAtEnd("a message after")
        XCTAssertTrue(shell.atEnd)
    }

    /// The same in a conversation shorter than the view.
    func testARestoredShortConversationIsRead() {
        open(cached: (0..<3).map { message($0) })
        chat.shown = false
        settle()
        shell.panelShown = true
        unread = true
        chat.cached.append(message(3, unread: true))
        chat.shown = true
        settle()
        XCTAssertLessThan(scrollView.documentView!.frame.height, scrollView.frame.height + 1, "all in view")
        XCTAssertTrue(shell.atEnd)
        XCTAssertFalse(unread)
    }

    // MARK: - Leaving the end, and coming back

    /// The last, tiny steps of a scroll are a scroll too: no size changed.
    func testASlowScrollUpIsNotPulledBack() {
        for steps in [[30, 0.5], [12, 9, 6, 4, 2, 1, 0.5, 0.5]] as [[CGFloat]] {
            open()
            for step in steps { scroll(step) }
            XCTAssertEqual(gap, steps.reduce(0, +), accuracy: 1, "\(steps)")
        }
    }

    /// A double click on the open conversation's row opens it again.
    func testOpeningTheOpenConversationAgainKeepsThePlace() {
        open(unread: 25)
        let place = offset
        shell.openedId = bo
        XCTAssertFalse(shell.atEnd)
        XCTAssertEqual(shell.scrollAnchors[bo], "m15")
        chat.cached.append(message(40, unread: true))
        chat.cards.insert(message(39).text)
        settle()
        XCTAssertEqual(offset, place, accuracy: 1)
        shell.openedId = nil
        XCTAssertTrue(shell.atEnd, "another opening starts at the end")
    }

    /// Two main windows on one conversation: each has its own place.
    func testAnotherWindowAtTheEndDoesNotPullThisOne() {
        open()
        let other = makeWindow()
        settle()
        scroll(500)
        let place = offset
        let reading: NSWindow = window
        for n in 40...42 {
            chat.cached.append(message(n))
            settle()
            XCTAssertEqual(offset, place, accuracy: 1, "message \(n)")
            window = other
            assertAtEnd("message \(n), the other window")
            window = reading
        }
    }

    /// Each window's card says whether its own end is in view, and reaching
    /// it marks the conversation read, wherever the other one is.
    func testEachWindowKnowsItsOwnEnd() {
        open()
        let cards = [ChatCard(), ChatCard()], windows = cards.map { makeWindow($0) }
        settle()
        shell.panelShown = true
        window = windows[0]
        scroll(500)
        XCTAssertEqual(cards.map(\.atEnd), [false, true])
        unread = true
        chat.cached.append(message(42, unread: true))
        settle()
        XCTAssertEqual(cards.map(\.atEnd), [false, true])
        // The other one speaks last, still at its end.
        window = windows[1]
        scroll(20)
        XCTAssertTrue(shell.atEnd)
        XCTAssertTrue(unread)
        window = windows[0]
        scroll(-3000)
        XCTAssertEqual(cards.map(\.atEnd), [true, true])
        XCTAssertFalse(unread)
    }

    /// Nothing in it, its end is in view; the first messages to load say
    /// where the view is.
    func testAnEmptyConversationIsAtItsEnd() {
        open(cached: [])
        let card = ChatCard()
        window = makeWindow(card)
        settle()
        XCTAssertTrue(card.atEnd)
        chat.cached = (0..<40).map { message($0, unread: $0 >= 15) }
        settle()
        XCTAssertFalse(card.atEnd, "at the unread line")
    }

    /// The message being edited is deleted elsewhere: `editing` stays set.
    func testTheViewFollowsAgainWhenTheEditedMessageIsGone() {
        open()
        shell.editing = .init(spaceId: bo, messageId: "m39")
        settle(0.8)
        chat.cached.removeLast()
        settle()
        chat.composeHeight = 90
        settle()
        assertAtEnd("the compose box grew")
        for n in 40...42 {
            chat.cached.append(message(n))
            settle()
            assertAtEnd("message \(n)")
        }
    }

    /// The order SwiftUI gave after a width change.
    func testTheTopIsTheFirstMessageInWhateverOrderTheRowsCome() {
        let messages = (0..<40).map { message($0) }
        func top(_ ids: String...) -> String? { ChatTranscriptScroll.top(of: ids, in: messages) }
        XCTAssertEqual(top("m27", "m31", "m28", "m22", "m23", "m26"), "m22")
        XCTAssertNil(top())
    }

    func testARestoreAfterAWidthChangeKeepsThePlace() throws {
        open()
        scroll(500)
        for width in [300, 520, 260, 380] as [CGFloat] {
            window.setContentSize(NSSize(width: width, height: 500))
            settle()
            scroll(60)
            let top = try XCTUnwrap(chat.cached.first { (place(of: $0.id)?.bottom ?? 0) > 1 })
            XCTAssertEqual(shell.scrollAnchors[bo], top.id, "\(width)")
            restore()
            XCTAssertEqual(try XCTUnwrap(place(of: top.id)).top, 0, accuracy: 1, "\(width)")
        }
    }

    /// Reading further up while a message above is edited shorter, deleted,
    /// or grows: the rows stay under the pointer.
    func testAChangeAboveDoesNotMoveTheRows() throws {
        for above in [1, 2, 8] {
            for change in ["shorter", "deleted", "longer"] {
                open()
                scroll(500)
                let top = try XCTUnwrap(chat.cached.firstIndex { (place(of: $0.id)?.bottom ?? 0) > 1 })
                let row = chat.cached[top + 2].id, index = top - above
                let before = try XCTUnwrap(place(of: row)).top
                switch change {
                case "shorter": chat.cached[index].text = "Short"
                case "deleted": chat.cached.remove(at: index)
                default: chat.cached[index].text += String(repeating: "\nmore", count: 5)
                }
                settle()
                XCTAssertEqual(try XCTUnwrap(place(of: row)).top, before, accuracy: 1, "\(change), \(above) above")
            }
        }
    }

    func testAVeryLongMessageAtTheEndIsFollowed() {
        open()
        var long = message(40)
        long.text = Array(repeating: "line", count: 5000).joined(separator: "\n")
        chat.cached.append(long)
        settle(1)
        assertAtEnd("the long message")
        chat.cached.append(message(41))
        settle(1)
        assertAtEnd("a short one after it")
    }

    // MARK: - Older messages above

    /// The cached messages show first, then up to 200 from Google.
    private func addOlder(_ count: Int) {
        chat.cached = (1...count).reversed().map { message(-$0) } + chat.cached
        settle()
    }

    private func assertStays(_ row: String, at top: CGFloat, accuracy: CGFloat = 1, _ what: String,
                             line: UInt = #line) throws {
        XCTAssertEqual(try XCTUnwrap(place(of: row), what, line: line).top, top, accuracy: accuracy, what, line: line)
    }

    func testOlderMessagesAboveDoNotMoveTheRows() throws {
        for count in [1, 5, 20, 50, 150] {
            for unread in [25, 0] {
                open(unread: unread)
                if unread == 0 { scroll(500) }
                let row = try XCTUnwrap(chat.cached.first { (place(of: $0.id)?.top ?? -1) > 50 }).id
                let top = try XCTUnwrap(place(of: row)).top, saved = shell.scrollAnchors[bo]
                addOlder(count)
                try assertStays(row, at: top, "\(count) older, \(unread) unread")
                XCTAssertEqual(shell.scrollAnchors[bo], saved, "\(count) older, \(unread) unread")
                chat.cached.append(message(40))
                settle()
                try assertStays(row, at: top, "then a new one, \(count) older, \(unread) unread")
            }
        }
    }

    func testOlderMessagesAboveDoNotMoveTheMessageBeingEdited() throws {
        for count in [1, 10, 150] {
            for id in ["m39", "m36"] {
                open()
                shell.editing = .init(spaceId: bo, messageId: id)
                settle(0.8)
                let top = try XCTUnwrap(place(of: id)).top
                addOlder(count)
                // At the very end, up to the next layout, SwiftUI may count
                // the new content a few points short.
                try assertStays(id, at: top, accuracy: 10, "\(count) older, editing \(id)")
                shell.editing = nil
                settle()
                assertAtEnd("closed, \(count) older, \(id)")
            }
        }
    }

    func testOlderMessagesAboveLeaveTheViewAtTheEnd() {
        for count in [1, 50, 150] {
            open()
            addOlder(count)
            assertAtEnd("\(count) older")
        }
    }

    /// A row that comes back to the view is where it was, and says nothing.
    func testOlderMessagesAboveAfterScrollingUpAndDownDoNotMoveTheRows() throws {
        open()
        scroll(600)
        for _ in 0..<4 { for step in [300, 300, -300, -300] as [CGFloat] { scroll(step) } }
        let row = try XCTUnwrap(chat.cached.first { (place(of: $0.id)?.top ?? -1) > 50 }).id
        let top = try XCTUnwrap(place(of: row)).top, saved = shell.scrollAnchors[bo]
        addOlder(150)
        try assertStays(row, at: top, "150 older")
        XCTAssertEqual(shell.scrollAnchors[bo], saved)
    }

    func testThePlacesOfMessagesThatLeftAreDropped() {
        let layout = ChatTranscriptScroll.Layout()
        for n in 0..<500 {
            layout.rows["m\(n)"] = .zero
            layout.update((n..<n + 40).map { message($0) }, holds: true)
        }
        XCTAssertLessThanOrEqual(layout.rows.count, 40)
        XCTAssertNotNil(layout.rows["m499"])
    }

    /// Sent while the older messages load: the send wins.
    func testASendInTheSameUpdateAsOlderMessagesGoesToTheEnd() {
        open()
        scroll(500)
        shell.sends[bo, default: 0] += 1
        addOlder(50)
        assertAtEnd("sent")
    }

    /// A full window drops its oldest message for each new one, many at once
    /// after sleep.
    func testTheOldestMessagesDroppedForNewOnesDoNotMoveTheRows() throws {
        for count in [1, 5, 20, 50, 100] {
            open(cached: (0..<200).map { message($0) })
            scroll(3000)
            let row = try XCTUnwrap(chat.cached.first { (place(of: $0.id)?.top ?? -1) > 50 }).id
            let top = try XCTUnwrap(place(of: row)).top, saved = shell.scrollAnchors[bo]
            for round in 0..<(count == 1 ? 3 : 1) {
                let next = 200 + round * count
                chat.cached = Array(chat.cached.dropFirst(count)) + (next..<next + count).map { message($0) }
                settle()
                try assertStays(row, at: top, "\(count) at once, \(row)")
                XCTAssertEqual(shell.scrollAnchors[bo], saved, "\(count) at once")
            }
        }
    }

    // MARK: - Back to the end

    /// The compose box grew during the edit by more than its field takes.
    func testTheEditClosedNearTheEndGoesToTheEnd() {
        open()
        shell.editing = .init(spaceId: bo, messageId: "m39")
        settle(0.8)
        chat.composeHeight = 140
        settle()
        shell.editing = nil
        settle()
        assertAtEnd("closed")
    }

    func testAShortUnreadConversationFollowsATallMessage() {
        open(cached: [message(0), message(1), message(2, unread: true)])
        var tall = message(3)
        tall.text = Array(repeating: "line", count: 60).joined(separator: "\n")
        chat.cached.append(tall)
        settle()
        assertAtEnd("the tall message")
        chat.cached.append(message(4))
        settle()
        assertAtEnd("and the next")
    }
}
