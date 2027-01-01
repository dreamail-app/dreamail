import AppKit
import SwiftUI
import XCTest

/// Closing the last main window hides it, and everything that opens the
/// window finds the hidden one (DEC-344). No window of these tests is shown:
/// `FakeWindow` only says it is.
@MainActor
final class MainWindowTests: XCTestCase {
    private final class FakeWindow: NSWindow {
        var shown = true, fullScreen = false, inDock = false
        var closed = 0, leftFullScreen = 0
        var question: NSWindow?
        override var attachedSheet: NSWindow? { question }
        override var isVisible: Bool { shown }
        override var isMiniaturized: Bool { inDock }
        override var styleMask: NSWindow.StyleMask {
            get { fullScreen ? super.styleMask.union(.fullScreen) : super.styleMask }
            set { super.styleMask = newValue }
        }
        override func orderOut(_ sender: Any?) { shown = false }
        override func makeKeyAndOrderFront(_ sender: Any?) { shown = true }
        override func toggleFullScreen(_ sender: Any?) { leftFullScreen += 1 }
        override func close() { closed += 1; shown = false }
    }

    /// Stands for SwiftUI's own delegate.
    private final class Original: NSObject, NSWindowDelegate {
        var asked = 0, resized = 0, closing = 0
        func windowShouldClose(_ sender: NSWindow) -> Bool { asked += 1; return true }
        func windowDidResize(_ notification: Notification) { resized += 1 }
        func windowWillClose(_ notification: Notification) { closing += 1 }
    }

    private var windows: [FakeWindow] = []
    private var closers: [MainWindowCloser] = []
    /// The window's Calendar session, while its event has changes.
    private var changedSession: CalendarPanelSession?

    override func setUp() {
        _ = NSApplication.shared
    }

    override func tearDown() {
        windows.forEach { $0.shown = false; $0.inDock = false; $0.delegate = nil }
        windows = []
        closers = []
        MainWindow.shared.hidden = nil
        MainWindow.shared.leavingFullScreen = nil
        CalendarPanelCloseGuard.shared.keep()
        CalendarPanelCloseGuard.shared.editorHasChanges = false
    }

    private func mainWindow(_ original: Original = Original(), id: String = "main-AppWindow-1") -> FakeWindow {
        let window = FakeWindow(contentRect: .init(x: 0, y: 0, width: 300, height: 200),
                                styleMask: [.titled, .closable], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.identifier = .init(id)
        window.delegate = original
        let closer = MainWindowCloser(changedSession: { [unowned self] in changedSession })
        closer.join(window)
        windows.append(window)
        closers.append(closer)
        return window
    }

    private func clickX(_ window: NSWindow) throws {
        let close = try XCTUnwrap(window.standardWindowButton(.closeButton))
        NSApp.sendAction(try XCTUnwrap(close.action), to: close.target, from: close)
    }

    func testTheXAndPerformCloseHideTheLastWindow() throws {
        let original = Original(), window = mainWindow(original)
        try clickX(window)
        XCTAssertFalse(window.isVisible)
        XCTAssertTrue(MainWindow.shared.hidden === window)
        XCTAssertEqual(window.closed, 0)
        MainWindow.show()
        XCTAssertTrue(window.isVisible, "the same window comes back")
        XCTAssertFalse(MainWindow.isHidden)
        window.performClose(nil)   // ⌘W and File > Close
        XCTAssertTrue(MainWindow.shared.hidden === window)
        XCTAssertEqual(window.closed, 0)
        XCTAssertEqual(original.asked, 0, "SwiftUI is not told of a close that does not happen")
    }

    func testAWindowThatIsNotTheLastReallyCloses() {
        let original = Original(), window = mainWindow(original)
        let other = mainWindow(id: "main-AppWindow-2")
        window.performClose(nil)
        XCTAssertEqual(window.closed, 1)
        XCTAssertEqual(original.asked, 1)
        XCTAssertFalse(MainWindow.isHidden)
        other.performClose(nil)
        XCTAssertEqual(other.closed, 0)
        XCTAssertTrue(MainWindow.shared.hidden === other)
    }

    func testAWindowInTheDockCountsAndSettingsDoesNot() {
        let window = mainWindow()
        let other = mainWindow(id: "main-AppWindow-2")
        other.shown = false
        other.inDock = true
        XCTAssertFalse(MainWindow.isLast(window))
        other.identifier = .init("com_apple_SwiftUI_Settings_window")
        XCTAssertTrue(MainWindow.isLast(window))
    }

    func testFullScreenIsLeftBeforeHiding() {
        let window = mainWindow()
        window.fullScreen = true
        window.performClose(nil)
        XCTAssertEqual(window.leftFullScreen, 1)
        XCTAssertTrue(window.isVisible, "not before the animation ends")
        window.fullScreen = false
        NotificationCenter.default.post(name: NSWindow.didExitFullScreenNotification, object: window)
        XCTAssertTrue(MainWindow.shared.hidden === window)
        // Left by the user later: the window stays.
        MainWindow.show()
        NotificationCenter.default.post(name: NSWindow.didExitFullScreenNotification, object: window)
        XCTAssertTrue(window.isVisible)
    }

    /// A notification clicked during the animation: the window stays.
    func testShowingTheWindowDuringTheAnimationKeepsIt() {
        let window = mainWindow()
        window.fullScreen = true
        window.performClose(nil)
        MainWindow.show()
        window.fullScreen = false
        NotificationCenter.default.post(name: NSWindow.didExitFullScreenNotification, object: window)
        XCTAssertTrue(window.isVisible)
        XCTAssertFalse(MainWindow.isHidden)
    }

    func testAnotherWindowOpenedDuringTheAnimationClosesThisOne() {
        let window = mainWindow()
        window.fullScreen = true
        window.performClose(nil)
        let other = mainWindow(id: "main-AppWindow-2")
        window.fullScreen = false
        NotificationCenter.default.post(name: NSWindow.didExitFullScreenNotification, object: window)
        XCTAssertEqual(window.closed, 1)
        XCTAssertTrue(other.isVisible)
        XCTAssertFalse(MainWindow.isHidden)
    }

    /// The red X, ⌘W and File > Close: one question, in the delegate.
    func testAnEventWithChangesIsAskedAboutFirst() throws {
        let window = mainWindow()
        let calendar = CalendarPanelCloseGuard.shared
        // Its own changes count, also when another window cleared the flag.
        calendar.editorHasChanges = false
        let session = CalendarPanelSession()
        changedSession = session
        window.performClose(nil)
        XCTAssertTrue(calendar.asks(session))
        XCTAssertFalse(calendar.asks(CalendarPanelSession()), "the other windows do not ask")
        XCTAssertTrue(window.isVisible)
        calendar.keep()
        XCTAssertTrue(window.isVisible)
        try clickX(window)
        XCTAssertNotNil(calendar.pending)
        XCTAssertTrue(window.isVisible)
        // Another window's event is not this one's.
        let other = mainWindow(id: "main-AppWindow-2")
        changedSession = nil
        other.performClose(nil)
        XCTAssertEqual(other.closed, 1)
        calendar.discard()
        XCTAssertTrue(MainWindow.shared.hidden === window)
    }

    /// "Discard" runs while the alert's sheet is still attached, and AppKit
    /// closes no window with a sheet: the close waits for the sheet's end.
    func testDiscardClosesOnceTheQuestionHasGone() {
        for fullScreen in [false, true] {
            let original = Original(), window = mainWindow(original)
            window.fullScreen = fullScreen
            changedSession = CalendarPanelSession()
            window.performClose(nil)
            window.question = NSWindow()
            changedSession = nil
            CalendarPanelCloseGuard.shared.discard()
            XCTAssertTrue(window.isVisible)
            XCTAssertEqual(window.leftFullScreen, 0)
            window.question = nil
            for _ in 0..<2 { NotificationCenter.default.post(name: NSWindow.didEndSheetNotification, object: window) }
            XCTAssertEqual(window.leftFullScreen, fullScreen ? 1 : 0, "once")
            XCTAssertEqual(MainWindow.shared.hidden === window, !fullScreen)
            XCTAssertEqual(window.closed, 0)
            XCTAssertEqual(original.asked, 0)
            window.shown = false
            MainWindow.shared.hidden = nil
        }
    }

    func testSwiftUIsDelegateStillGetsItsMessagesAndComesBack() {
        let original = Original(), window = mainWindow(original)
        NotificationCenter.default.post(name: NSWindow.didResizeNotification, object: window)
        XCTAssertEqual(original.resized, 1)
        closers[0].leave(window)
        XCTAssertTrue(window.delegate === original)
    }

    func testAWindowThatClosesGivesTheDelegateBackAndTellsItOnce() {
        let original = Original(), window = mainWindow(original)
        closers[0].join(window)   // once more: never its own original
        NotificationCenter.default.post(name: NSWindow.willCloseNotification, object: window)
        XCTAssertEqual(original.closing, 1)
        XCTAssertTrue(window.delegate === original)
        // No delegate of its own, and joined twice.
        let bare = mainWindow(id: "main-AppWindow-2"), closer = closers[1]
        closer.leave(bare)
        bare.delegate = nil
        closer.join(bare)
        closer.join(bare)
        XCTAssertFalse(closer.responds(to: #selector(NSWindowDelegate.windowDidMove(_:))))
    }

    /// A draft held until the OpenPGP default is known (DEC-106): hiding
    /// saves it encrypted on this Mac, and the card keeps its own switches.
    func testHidingSavesAHeldDraftWithoutTurningEncryptOn() throws {
        let compose = try ForkIdentityTests.repoFile("Sources/DreaMail/UI/ComposeView.swift")
        let held = try XCTUnwrap(compose.range(of: "        if holdsPlaintextForPGPDefault {\n"))
        let on = try XCTUnwrap(compose.range(of: "encryptOn = true", range: held.upperBound..<compose.endIndex))
        XCTAssertTrue(compose[held.upperBound..<on.lowerBound].contains(
            "if silent, MainWindow.isHidden { return await performEncryptedPersist(silent: true) }"))
        XCTAssertTrue(compose.contains("row.signed = signsOutgoing || holdsPlaintextForPGPDefault"))
    }

    /// `MailStore` and the compose card are not in this target: their
    /// sources are read. Archived from a notification, the open conversation
    /// leaves nothing open: neither line may open the next one.
    func testRemovingTheOpenConversationWhileHiddenOpensNothing() throws {
        let store = try ForkIdentityTests.repoFile("Sources/DreaMail/App/MailStore+Mutations.swift")
        let start = try XCTUnwrap(store.range(of: "private func advanceForRemoval("))
        let end = try XCTUnwrap(store.range(of: "interval.end(", range: start.upperBound..<store.endIndex))
        let body = store[start.upperBound..<end.lowerBound]
        XCTAssertTrue(body.contains("openDetail(MainWindow.isHidden ? nil : destinations.openedId)"))
        XCTAssertTrue(body.contains("intent: MainWindow.isHidden ? .quiet : .autoAdvance)"))
        let content = try ForkIdentityTests.repoFile("Sources/DreaMail/UI/ContentView.swift")
        let focus = try XCTUnwrap(content.range(of: "private func handleListFocusChange() {"))
        let quiet = try XCTUnwrap(content.range(of: "if intent == .quiet { return }",
                                                range: focus.upperBound..<content.endIndex))
        let before = content[focus.upperBound..<quiet.lowerBound]
        XCTAssertFalse(before.contains("openDetail(") || before.contains("openClickedThread("), "nothing opens before it")
    }

    /// A signed message deletes the draft there is when it goes, not the one
    /// there was when it was packaged: a save may have replaced it meanwhile.
    func testASignedSendDeletesTheLatestDraft() throws {
        let compose = try ForkIdentityTests.repoFile("Sources/DreaMail/UI/ComposeView.swift")
        let start = try XCTUnwrap(compose.range(of: "private func completeProtected("))
        let latest = try XCTUnwrap(compose.range(of: "pending.replacingDraft = liveDraft",
                                                 range: start.upperBound..<compose.endIndex))
        for use in ["store.queueSend(pending)", "store.scheduleSend(pending, at: date"] {
            let at = try XCTUnwrap(compose.range(of: use, range: start.upperBound..<compose.endIndex))
            XCTAssertLessThan(latest.lowerBound, at.lowerBound, use)
        }
    }

    /// A mailto: link orders the hidden window in by itself; one opened past
    /// the hidden one takes its place, so there is never a second.
    func testAnyWindowInFrontEndsTheHiding() {
        let window = mainWindow()
        window.performClose(nil)
        window.shown = true
        MainWindow.cameForward(window)
        XCTAssertFalse(MainWindow.isHidden)
        XCTAssertEqual(window.closed, 0)
        window.performClose(nil)
        let other = mainWindow(id: "main-AppWindow-2")
        MainWindow.cameForward(other)
        XCTAssertFalse(MainWindow.isHidden)
        XCTAssertEqual(window.closed, 1)
    }

    /// What a hidden window shows stays current, and its views learn that it
    /// is hidden: SwiftUI runs `onChange` in a window that is not on screen.
    func testViewsInAWindowOffScreenFollowTheirState() {
        final class Seen { var hidden: [Bool] = [] }
        // A view of its own: state is followed only when a body reads it.
        struct Content: View {
            let seen: Seen
            var body: some View {
                Text("list").onChange(of: MainWindow.isHidden) { _, hidden in seen.hidden.append(hidden) }
            }
        }
        let seen = Seen()
        let window = mainWindow()
        func settle() {
            window.contentView?.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        }
        window.contentView = NSHostingView(rootView: Content(seen: seen))
        settle()
        window.performClose(nil)
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        XCTAssertEqual(seen.hidden, [true])
    }

    /// Chat marks nothing read and slows down: a card in a window that is
    /// not on screen is not in view.
    func testAChatCardInAHiddenWindowIsNotOnScreen() {
        let shell = ChatShell(demo: true), card = ChatCard(), window = mainWindow()
        window.performClose(nil)
        card.view = window.contentView
        shell.cards.add(card)
        XCTAssertFalse(shell.onScreen)
        XCTAssertFalse(shell.inFront())
    }
}
