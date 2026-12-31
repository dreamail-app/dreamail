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

    private struct Conversation: View {
        let shell: ChatShell
        let chat: Chat
        let id: String

        var body: some View {
            let messages = chat.cached + (shell.outbox[id] ?? [])
            if chat.shown {
                VStack(spacing: 0) {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        let firstUnread = messages.firstIndex(where: \.unread)
                        ForEach(Array(messages.enumerated()), id: \.element.id) { index, message in
                            if index == firstUnread { Text("Unread").id(ChatTranscriptScroll.unreadId) }
                            VStack(alignment: .leading, spacing: 0) {
                                Text(message.text)
                                if shell.editing?.messageId == message.id { Color.clear.frame(height: 60) }
                                // Nothing until the card is there, as a link's.
                                Color.clear.frame(height: chat.cards.contains(message.text) ? 84 : 0)
                            }
                            .id(message.id)
                        }
                    }
                    .padding(12)
                    .modifier(ChatTranscriptScroll(shell: shell, spaceId: id, messages: messages))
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
                        text: Array(repeating: "Message \(n)", count: 1 + n * 7 % 5).joined(separator: "\n"),
                        unread: unread)
    }

    /// Opens a conversation of 40 messages, the last `unread` ones unread.
    private func open(unread: Int = 0) {
        shell = ChatShell(demo: true)
        shell.openedId = bo
        chat = Chat()
        chat.cached = (0..<40).map { message($0, unread: $0 >= 40 - unread) }
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 380, height: 500),
                          styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Conversation(shell: shell, chat: chat, id: bo))
        settle()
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
    }

    func testOpensAtTheUnreadLineAndARestoreKeepsThePlace() {
        open(unread: 25)
        XCTAssertEqual(shell.scrollAnchors[bo], ChatTranscriptScroll.unreadId)
        let line = gap
        XCTAssertGreaterThan(line, 100, "not at the end")
        func restore() {
            chat.shown = false
            settle()
            chat.shown = true
            settle()
        }
        restore()
        XCTAssertEqual(gap, line, accuracy: 1, "restored at the line")
        scroll(-300)
        let top = shell.scrollAnchors[bo]
        XCTAssertNotEqual(top, ChatTranscriptScroll.unreadId)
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
}
