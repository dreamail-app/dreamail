import AppKit
import SwiftUI
import XCTest

/// "Edit contact" in two windows, from the pencil to the focused field:
/// `ContactFormFocus` on real text fields, in windows that are never shown,
/// over a stub of Google. Synchronous: SwiftUI's steps need the run loop.
@MainActor
final class ContactFormFocusTests: XCTestCase {
    private typealias T = PeopleContactsTests

    /// The panel's card: the form while there is one, beside mail's field.
    private struct Window: View {
        let shell: ContactsPanelShell
        let card: ContactsCard
        let people: ContactsIntegration
        @State private var mail = ""

        var body: some View {
            VStack {
                TextField("Mail", text: $mail)
                if let editor = shell.editor {
                    Form(editor: editor, shell: shell, card: card, people: people).id(ObjectIdentifier(editor))
                }
            }
            .frame(width: 200, height: 200)
            .background(Anchor(card: card))
        }
    }

    private struct Form: View {
        @Bindable var editor: ContactEditor
        let shell: ContactsPanelShell
        let card: ContactsCard
        let people: ContactsIntegration
        @FocusState private var focus: String?

        var body: some View {
            VStack {
                if editor.base != nil {
                    TextField("First name", text: $editor.draft.givenName)
                        .focused($focus, equals: ContactFormFocus.firstField)
                    ForEach(editor.draft.emails) { email in
                        TextField("Email", text: .constant(email.value)).focused($focus, equals: email.id.uuidString)
                    }
                } else {
                    Text("Loading")
                }
            }
            .modifier(ContactFormFocus(editor: editor, shell: shell, card: card, people: people, focus: $focus))
        }
    }

    private struct Anchor: NSViewRepresentable {
        let card: ContactsCard
        func makeNSView(context: Context) -> NSView { let view = NSView(); card.view = view; return view }
        func updateNSView(_ view: NSView, context: Context) {}
    }

    private let refused = T.Box(false)
    private lazy var stub = T.PeopleStub { [refused] request, _ in
        switch request.url!.path {
        case "/v1/otherContacts": (200, T.page(.other, [], sync: "O"))
        case "/v1/people/c1" where refused.value: (500, Data())
        case "/v1/people/c1": (200, Data(ContactEditingTests.fullPerson().utf8))
        default: (200, T.page(.saved, [T.person("people/c1", "sam@example.com")], sync: "S"))
        }
    }
    private let shell = ContactsPanelShell()
    private var people: ContactsIntegration!
    private let row = ContactsPanelRow(accountId: T.account, name: "Sam", email: "sam@example.com", starred: false,
                                       resourceName: "people/c1")
    private var windows: [(window: NSWindow, card: ContactsCard)] = []

    private func spin(_ seconds: TimeInterval = 5, until done: () -> Bool) {
        let end = Date().addingTimeInterval(seconds)
        while !done(), Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
    }

    /// What `work` does, then what SwiftUI makes of it.
    private func wait(_ work: @escaping @MainActor () async throws -> Void) {
        var done = false
        Task { @MainActor in
            do { try await work() } catch { XCTFail("\(error)") }
            done = true
        }
        spin { done }
        XCTAssertTrue(done)
        spin(0.3) { false }
    }

    /// Two windows with the panel open, connected, Google not answering yet.
    private func open() throws {
        let people = ContactsIntegration(dependencies: T.dependencies(try T.database(), stub: stub))
        self.people = people
        wait { [stub] in
            _ = try await people.connect(accountId: T.account)
            await stub.gate.close()
        }
        shell.panelShown = true
        windows = (0..<2).map { _ in
            let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 200, height: 200), styleMask: .borderless,
                                  backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            let card = ContactsCard()
            shell.cards.add(card)
            window.contentView = NSHostingView(rootView: Window(shell: shell, card: card, people: people))
            return (window, card)
        }
        spin(0.2) { false }
    }

    /// The window's text fields, from the top: mail's, then the form's.
    private func fields(_ window: NSWindow) -> [NSTextField] {
        func all(_ view: NSView) -> [NSTextField] {
            (view as? NSTextField).map { [$0] } ?? view.subviews.flatMap(all)
        }
        return all(window.contentView!).sorted {
            $0.convert($0.bounds, to: nil).midY > $1.convert($1.bounds, to: nil).midY
        }
    }

    private func typing(in window: NSWindow) -> Int? {
        guard let editor = window.firstResponder as? NSTextView else { return nil }
        return fields(window).firstIndex { editor.isDescendant(of: $0) }
    }

    func testOnlyTheWindowWhereEditWasChosenTakesTheFocus() throws {
        try open()
        let (a, b) = (windows[0], windows[1])
        XCTAssertTrue(a.window.makeFirstResponder(fields(a.window)[0]))
        shell.edit(row, in: a.card)
        spin(0.3) { false }
        // While Google answers, `#` in A is not mail's; in B it is.
        XCTAssertTrue(shell.ownsKeys(in: a.window, modifiers: .option))
        XCTAssertFalse(shell.ownsKeys(in: b.window))
        XCTAssertEqual(fields(a.window).count, 1)
        wait { [stub] in await stub.gate.open() }

        XCTAssertEqual(fields(b.window).count, 4, "the form shows in both")
        XCTAssertEqual(typing(in: a.window), 1)
        XCTAssertTrue(a.card.editorHasFocus)
        XCTAssertFalse(shell.ownsKeys(in: a.window), "the field has them now")
        XCTAssertNil(typing(in: b.window))
        XCTAssertFalse(b.card.editorHasFocus)
        // Esc in B's mail leaves the form typed in A; in A it asks, then closes it.
        shell.editor?.draft.givenName = "Typed"
        XCTAssertFalse(shell.escape(from: b.window))
        XCTAssertTrue(shell.escape(from: a.window))
        shell.closeGuard.discard()
        XCTAssertNil(shell.editor)
        XCTAssertTrue(a.card.refocusSearch)
        XCTAssertFalse(b.card.refocusSearch)
    }

    func testASlowReadLeavesTheFocusWhereTheUserWent() throws {
        try open()
        let a = windows[0]
        shell.edit(row, in: a.card)
        spin(0.3) { false }
        XCTAssertTrue(a.window.makeFirstResponder(fields(a.window)[0]))
        XCTAssertFalse(shell.ownsKeys(in: a.window))
        wait { [stub] in await stub.gate.open() }
        XCTAssertEqual(fields(a.window).count, 4)
        XCTAssertEqual(typing(in: a.window), 0, "still in mail")
        XCTAssertFalse(a.card.editorHasFocus)
    }

    /// No network: the form goes, its error is above the list, and the keys
    /// go to the search of the window where Edit was chosen, if still there.
    func testAFailedReadClosesTheFormAndSaysWhy() throws {
        try open()
        refused.value = true
        let (a, b) = (windows[0], windows[1])
        for moved in [false, true] {
            wait { [stub] in await stub.gate.close() }
            a.card.refocusSearch = false
            shell.edit(row, in: a.card)
            XCTAssertNil(shell.notice)
            spin(0.3) { false }
            if moved { XCTAssertTrue(a.window.makeFirstResponder(fields(a.window)[0])) }
            wait { [stub] in await stub.gate.open() }
            XCTAssertNil(shell.editor)
            XCTAssertTrue(shell.panelShown)
            XCTAssertEqual(shell.notice?.text.hasPrefix("Google Contacts error 500"), true)
            XCTAssertNil(shell.notice?.reconnect)
            XCTAssertEqual(a.card.refocusSearch, !moved)
            XCTAssertFalse(b.card.refocusSearch)
        }
    }

    /// A key typed elsewhere ends the wait, even if that field then goes.
    func testAUserWhoTypedElsewhereNoLongerWaitsForTheForm() throws {
        try open()
        let a = windows[0]
        shell.edit(row, in: a.card)
        spin(0.3) { false }
        XCTAssertTrue(a.window.makeFirstResponder(fields(a.window)[0]))
        XCTAssertFalse(shell.ownsKeys(in: a.window))
        XCTAssertTrue(a.window.makeFirstResponder(nil))
        XCTAssertFalse(shell.ownsKeys(in: a.window))
        wait { [stub] in await stub.gate.open() }
        XCTAssertEqual(fields(a.window).count, 4)
        XCTAssertNil(typing(in: a.window))
    }

    /// A form another account context parked comes back without the focus,
    /// and so does one whose card is built again.
    func testARestoredFormLeavesTheFocus() throws {
        try open()
        let a = windows[0]
        wait { [stub] in await stub.gate.open() }
        shell.edit(row, in: a.card)
        spin { a.card.editorHasFocus }
        let form = shell.editor
        shell.editor = nil
        spin(0.3) { false }
        XCTAssertNil(typing(in: a.window))
        shell.editor = form
        spin(0.3) { false }
        XCTAssertEqual(fields(a.window).count, 4)
        XCTAssertNil(typing(in: a.window))
        XCTAssertFalse(shell.ownsKeys(in: a.window))
    }

    func testEscWhileTheFormLoadsGivesTheSearchTheFocus() throws {
        try open()
        let (a, b) = (windows[0], windows[1])
        shell.edit(row, in: a.card)
        XCTAssertTrue(shell.escape(from: a.window))
        XCTAssertTrue(a.card.refocusSearch)
        XCTAssertFalse(b.card.refocusSearch)
        XCTAssertFalse(shell.ownsKeys(in: a.window))
        wait { [stub] in await stub.gate.open() }
    }

    func testRemovingTheAddressTypedInMovesTheFocusToTheFirstField() throws {
        try open()
        let a = windows[0]
        wait { [stub] in await stub.gate.open() }
        shell.edit(row, in: a.card)
        spin { a.card.editorHasFocus }
        let editor = try XCTUnwrap(shell.editor)
        XCTAssertTrue(a.window.makeFirstResponder(fields(a.window)[3]))
        spin(0.2) { false }
        // Another row's minus leaves the focus; the focused row's moves it.
        editor.removeEmail(editor.draft.emails[0].id)
        spin(0.3) { false }
        XCTAssertEqual(typing(in: a.window), 2)
        editor.removeEmail(editor.draft.emails[0].id)
        spin(0.3) { false }
        XCTAssertEqual(typing(in: a.window), 1)
        XCTAssertTrue(a.card.editorHasFocus)
    }
}
