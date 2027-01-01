import AppKit
import GRDB
import XCTest

/// Editing Google contacts (DEC-281): the update body keeps what the form
/// does not show, an etag mismatch never overwrites, one write at a time,
/// the form's checks, and the cache after an edit, a copy and a delete. A
/// stub stands in for Google; no network.
@MainActor
final class ContactEditingTests: XCTestCase {
    typealias T = PeopleContactsTests
    private let account = PeopleContactsTests.account

    /// A person as `people.get` answers with the CONTACT source asked for,
    /// plus a PROFILE entry that must never go back.
    nonisolated static func fullPerson(etag: String = "E1", label: String = "work") -> String {
        #"""
        {"resourceName":"people/c1","etag":"P\#(etag)",
         "metadata":{"sources":[{"type":"CONTACT","id":"c1","etag":"\#(etag)"},{"type":"PROFILE","id":"99"}]},
         "names":[{"metadata":{"source":{"type":"CONTACT","id":"c1"}},"givenName":"Sam","familyName":"Saved",
                   "middleName":"Q","honorificPrefix":"Dr.","phoneticGivenName":"Sahm","unstructuredName":"Dr. Sam Q Saved",
                   "displayName":"Sam Saved"},
                  {"metadata":{"source":{"type":"PROFILE","id":"99"}},"givenName":"Profile"}],
         "emailAddresses":[{"metadata":{"primary":true,"source":{"type":"CONTACT","id":"c1"}},"value":"sam@example.com","type":"\#(label)"},
                           {"metadata":{"source":{"type":"CONTACT","id":"c1"}},"value":"old@example.com","type":"home"},
                           {"metadata":{"source":{"type":"PROFILE","id":"99"}},"value":"profile@example.com"}]}
        """#
    }

    private func body(_ base: ContactEditBase, _ draft: ContactDraft) throws -> [String: Any] {
        try XCTUnwrap(try JSONSerialization.jsonObject(with: ContactEditing.updateBody(base: base, draft: draft))
            as? [String: Any])
    }

    // MARK: - The update body

    func testTheUpdateKeepsEveryFieldTheFormDoesNotChange() throws {
        let base = try ContactEditing.base(from: Data(Self.fullPerson().utf8))
        XCTAssertEqual(base.etag, "E1", "the CONTACT source's etag")
        XCTAssertEqual(base.draft.givenName, "Sam")
        XCTAssertEqual(base.draft.emails.map(\.value), ["sam@example.com", "old@example.com"],
                       "profile addresses are not the contact's to edit")
        var draft = base.draft
        draft.familyName = "Sample"
        draft.emails[1].value = "new@example.com"
        draft.emails.append(.init(original: nil, value: " added@example.com "))
        draft.emails.append(.init(original: nil, value: "   "))
        let sent = try body(base, draft)

        XCTAssertEqual(sent["resourceName"] as? String, "people/c1")
        XCTAssertEqual(sent["etag"] as? String, "PE1")
        let sources = try XCTUnwrap((sent["metadata"] as? [String: Any])?["sources"] as? [[String: Any]])
        XCTAssertEqual(sources.map { $0["type"] as? String }, ["CONTACT"])
        XCTAssertEqual(sources.first?["etag"] as? String, "E1")

        let names = try XCTUnwrap(sent["names"] as? [[String: Any]])
        XCTAssertEqual(names.count, 1, "names is a singleton; the profile name is not sent")
        XCTAssertEqual(names[0]["givenName"] as? String, "Sam")
        XCTAssertEqual(names[0]["familyName"] as? String, "Sample")
        XCTAssertEqual(names[0]["middleName"] as? String, "Q")
        XCTAssertEqual(names[0]["honorificPrefix"] as? String, "Dr.")
        XCTAssertEqual(names[0]["phoneticGivenName"] as? String, "Sahm")
        XCTAssertNil(names[0]["unstructuredName"], "the old free-form name would contradict the new one")

        let emails = try XCTUnwrap(sent["emailAddresses"] as? [[String: Any]])
        XCTAssertEqual(emails.map { $0["value"] as? String }, ["sam@example.com", "new@example.com", "added@example.com"])
        XCTAssertEqual(emails[0]["type"] as? String, "work")
        XCTAssertEqual((emails[0]["metadata"] as? [String: Any])?["primary"] as? Bool, true)
        XCTAssertEqual(emails[1]["type"] as? String, "home", "a changed address keeps its label")
        XCTAssertFalse(emails.contains { $0["value"] as? String == "profile@example.com" })
    }

    func testAnUntouchedNameGoesBackAsReadAndARemovedAddressGoes() throws {
        let base = try ContactEditing.base(from: Data(Self.fullPerson().utf8))
        var draft = base.draft
        draft.emails.remove(at: 0)
        let sent = try body(base, draft)
        let name = try XCTUnwrap((sent["names"] as? [[String: Any]])?.first)
        XCTAssertEqual(name["unstructuredName"] as? String, "Dr. Sam Q Saved")
        XCTAssertEqual(name["familyName"] as? String, "Saved")
        XCTAssertEqual((sent["emailAddresses"] as? [[String: Any]])?.map { $0["value"] as? String }, ["old@example.com"])

        var unnamed = base.draft
        unnamed.givenName = ""
        unnamed.familyName = ""
        let cleared = try XCTUnwrap((try body(base, unnamed)["names"] as? [[String: Any]])?.first)
        XCTAssertNil(cleared["givenName"])
        XCTAssertEqual(cleared["middleName"] as? String, "Q", "only what the form showed is cleared")
    }

    func testAContactWithAFreeFormNameOnlyShowsIt() throws {
        let json = #"{"resourceName":"people/c2","metadata":{"sources":[{"type":"CONTACT","etag":"E"}]},"names":[{"unstructuredName":"Pat Free"}]}"#
        let base = try ContactEditing.base(from: Data(json.utf8))
        XCTAssertEqual(base.draft.givenName, "Pat Free")
        var draft = base.draft
        draft.emails.append(.init(original: nil, value: "pat@example.com"))
        let name = try XCTUnwrap((try body(base, draft)["names"] as? [[String: Any]])?.first)
        XCTAssertEqual(name["unstructuredName"] as? String, "Pat Free", "the name was not edited")
        XCTAssertNil(name["givenName"])
    }

    func testAReadWithoutAnEtagOrForAnotherKindIsRefused() {
        for json in [#"{"resourceName":"people/c1"}"#,
                     #"{"resourceName":"otherContacts/o1","etag":"E"}"#,
                     #"{"resourceName":"people/c1:deleteContact","etag":"E"}"#, "[]"] {
            XCTAssertThrowsError(try ContactEditing.base(from: Data(json.utf8)), json)
        }
    }

    func testRequestsNameOneContactAndTheirFieldMasks() throws {
        XCTAssertTrue(PeopleClient.isResourceName("people/c12_ab-3", source: .saved))
        for bad in ["people/", "people/c1:deleteContact", "people/../me", "people/c1/x", "otherContacts/o1",
                    "people/c%31"] {
            XCTAssertFalse(PeopleClient.isResourceName(bad, source: .saved), bad)
        }
        XCTAssertThrowsError(try PeopleClient.contactRequest("DELETE", "people/c1:x", source: .saved,
                                                             action: "deleteContact", query: [], accessToken: "AT"))
        let patch = try PeopleClient.contactRequest(
            "PATCH", "people/c1", source: .saved, action: "updateContact",
            query: [("updatePersonFields", ContactEditing.updateFields)], accessToken: "AT")
        XCTAssertEqual(patch.url?.path, "/v1/people/c1:updateContact")
        XCTAssertEqual(patch.httpMethod, "PATCH")
        XCTAssertEqual(T.query(patch)["updatePersonFields"], "names,emailAddresses")
        XCTAssertEqual(patch.value(forHTTPHeaderField: "Authorization"), "Bearer AT")
    }

    // MARK: - Validation

    func testTheFormChecksAddressesNamesAndLimits() {
        var draft = ContactDraft(givenName: "Sam")
        XCTAssertNil(draft.problem)
        draft.emails = [.init(original: nil, value: "  ")]
        XCTAssertNil(draft.problem, "an empty row is left out")
        draft.emails = [.init(original: nil, value: "not an address")]
        XCTAssertNotNil(draft.problem)
        draft.emails = [.init(original: nil, value: "sam@localhost")]
        XCTAssertNotNil(draft.problem, "the repo's address rule: a domain of two labels")
        draft.emails = [.init(original: nil, value: "sam@example.com")]
        XCTAssertNil(draft.problem)
        XCTAssertEqual(ContactDraft().problem, "Add a name or an email address.")
        XCTAssertEqual(ContactDraft(givenName: "  ", emails: [.init(original: nil, value: " ")]).problem,
                       "Add a name or an email address.")
        XCTAssertNil(ContactDraft(emails: [.init(original: nil, value: "a@example.com")]).problem)
        XCTAssertNotNil(ContactDraft(givenName: String(repeating: "a", count: 201)).problem)
        XCTAssertNotNil(ContactDraft(givenName: "Sam\nSaved").problem)
        // An address Google keeps but DreaMail's rule refuses does not
        // block saving the rest; changing it does.
        var kept = ContactDraft(givenName: "Sam", emails: [.init(original: "odd@localhost", value: "odd@localhost")])
        XCTAssertNil(kept.problem)
        kept.emails[0].value = "odd2@localhost"
        XCTAssertNotNil(kept.problem)
        let many = (0...ContactDraft.maxEmails).map { ContactDraft.Email(original: nil, value: "p\($0)@example.com") }
        XCTAssertNotNil(ContactDraft(emails: many).problem)
    }

    // MARK: - Writes

    /// Google: `c1` (sam@example.com, new@example.com once updated) and
    /// other contact `o1`; `update` answers the PATCH.
    private func google(etag: @escaping @Sendable () -> String = { "E1" },
                        label: @escaping @Sendable () -> String = { "work" },
                        update: @escaping @Sendable (URLRequest) -> (Int, Data) = { _ in
                            (200, Data(T.person("people/c1", "new@example.com").utf8))
                        }) -> T.PeopleStub {
        let updated = T.Box(false)
        return T.PeopleStub { request, _ in
            let path = request.url!.path
            switch (request.httpMethod ?? "GET", path) {
            case (_, "/v1/otherContacts"):
                return (200, T.page(.other, [T.person("otherContacts/o1", "olive@example.com")], sync: "O"))
            case (_, "/v1/people/me/connections"):
                let email = updated.value ? "new@example.com" : "sam@example.com"
                return (200, T.page(.saved, [T.person("people/c1", email)], sync: "S"))
            case ("GET", "/v1/people/c1"):
                return (200, Data(Self.fullPerson(etag: etag(), label: label()).utf8))
            case ("PATCH", "/v1/people/c1:updateContact"):
                let answer = update(request)
                if answer.0 == 200 { updated.value = true }
                return answer
            case ("POST", "/v1/otherContacts/o1:copyOtherContactToMyContactsGroup"):
                return (200, Data(T.person("people/c9", "olive@example.com").utf8))
            case ("DELETE", "/v1/people/c1:deleteContact"):
                return (200, Data("{}".utf8))
            default:
                return (404, Data())
            }
        }
    }

    /// The stub's answer to `path` is made at once but handed back only
    /// when `gate` opens (`arrived` says it is waiting): an answer read
    /// before what happens meanwhile.
    private final class Hold: @unchecked Sendable {
        var path: String?
        var arrived = false
        let gate = T.Gate()
    }

    private func connected(_ stub: T.PeopleStub, hold: Hold? = nil) async throws -> (ContactsIntegration, DatabaseQueue) {
        let db = try T.database()
        var deps = T.dependencies(db, stub: stub)
        let inner = stub.send
        if let hold {
            deps.send = { request in
                let answer = try await inner(request)
                if request.url!.path == hold.path {
                    hold.path = nil
                    hold.arrived = true
                    await hold.gate.pass()
                }
                return answer
            }
        }
        let contacts = ContactsIntegration(dependencies: deps)
        _ = try await contacts.connect(accountId: account)
        XCTAssertEqual(contacts.saved.map(\.email), ["sam@example.com"])
        return (contacts, db)
    }

    private func requests(_ stub: T.PeopleStub, _ method: String) async -> [URLRequest] {
        await stub.requests.filter { $0.httpMethod == method }
    }

    func testASaveReadsFreshSendsTheMergeAndUpdatesTheCacheAtOnce() async throws {
        let stub = google()
        let (contacts, db) = try await connected(stub)
        let base = try await contacts.contactForEditing(accountId: account, resourceName: "people/c1")
        var draft = base.draft
        draft.emails[0].value = "new@example.com"
        let outcome = try await contacts.saveContact(accountId: account, base: base, draft: draft)
        XCTAssertEqual(outcome, .saved)
        let gets = await requests(stub, "GET").filter { $0.url!.path == "/v1/people/c1" }
        XCTAssertEqual(gets.count, 2, "the form's read, then a fresh one right before saving")
        XCTAssertEqual(T.query(gets[1])["sources"], "READ_SOURCE_TYPE_CONTACT")
        XCTAssertEqual(T.query(gets[1])["personFields"], "names,emailAddresses,metadata")
        let patches = await requests(stub, "PATCH")
        let patch = try XCTUnwrap(patches.first)
        XCTAssertEqual(T.query(patch)["updatePersonFields"], "names,emailAddresses")
        let sent = try XCTUnwrap(try JSONSerialization.jsonObject(with: patch.httpBody ?? Data()) as? [String: Any])
        XCTAssertEqual((sent["emailAddresses"] as? [[String: Any]])?.first?["type"] as? String, "work")
        XCTAssertEqual(contacts.saved.map(\.email), ["new@example.com"], "the cache, without waiting for a sync")
        let stored = try await db.read { try ContactRecord.fetchOne($0, key: ["accountId": self.account, "resourceName": "people/c1"]) }
        XCTAssertEqual(stored?.addresses, "new@example.com")
        XCTAssertTrue(contacts.mutating.isEmpty)
    }

    func testAnEtagChangedSinceTheFormNeverOverwrites() async throws {
        let etag = T.Box("E1")
        let stub = google(etag: { etag.value })
        let (contacts, _) = try await connected(stub)
        let base = try await contacts.contactForEditing(accountId: account, resourceName: "people/c1")
        etag.value = "E2"
        var draft = base.draft
        draft.givenName = "Samuel"
        let outcome = try await contacts.saveContact(accountId: account, base: base, draft: draft)
        guard case .changedElsewhere(let fresh) = outcome else { return XCTFail("\(outcome)") }
        XCTAssertEqual(fresh.etag, "E2")
        let patches = await requests(stub, "PATCH")
        XCTAssertTrue(patches.isEmpty, "nothing written")
        XCTAssertEqual(contacts.saved.map(\.email), ["sam@example.com"])
    }

    func testAnEtagRefusedByGoogleRereadsAndNeverOverwrites() async throws {
        for body in [#"{"error":{"code":400,"status":"FAILED_PRECONDITION"}}"#,
                     #"{"error":{"code":400,"errors":[{"reason":"failedPrecondition"}]}}"#] {
            let refuse = T.Box(true)
            let etag = T.Box("E1")
            let labels = T.Box("work")
            // The refusal comes with a change at Google: a new etag and label.
            let stub = google(etag: { etag.value }, label: { labels.value }, update: { _ in
                guard refuse.value else { return (200, Data(T.person("people/c1", "sam@example.com").utf8)) }
                etag.value = "E2"
                labels.value = "other"
                return (400, Data(body.utf8))
            })
            let (contacts, _) = try await connected(stub)
            let editor = ContactEditor(accountId: account, resourceName: "people/c1")
            await editor.load(contacts)
            editor.draft.givenName = "Samuel"
            let saved = await editor.save(contacts)
            XCTAssertFalse(saved)
            XCTAssertFalse(editor.saved)
            XCTAssertTrue(editor.changedElsewhere, "the user is told to review")
            XCTAssertEqual(editor.draft.givenName, "Samuel", "Google's name did not change: the typed one stays")
            XCTAssertTrue(editor.canSave, "saving again is the user's choice")
            let reads = await requests(stub, "GET").filter { $0.url!.path == "/v1/people/c1" }.count
            XCTAssertEqual(reads, 3, "form, fresh read, re-read after the refusal")
            XCTAssertEqual(contacts.saved.map(\.email), ["sam@example.com"])

            // Saving again goes over Google's current version.
            refuse.value = false
            let reviewed = await editor.save(contacts)
            XCTAssertTrue(reviewed, editor.error ?? "")
            XCTAssertTrue(editor.saved, "a form parked meanwhile does not come back (DEC-288)")
            let patches = await requests(stub, "PATCH")
            let last = try XCTUnwrap(patches.last)
            let sent = try XCTUnwrap(try JSONSerialization.jsonObject(with: last.httpBody ?? Data()) as? [String: Any])
            let source = ((sent["metadata"] as? [String: Any])?["sources"] as? [[String: Any]])?.first
            XCTAssertEqual(source?["etag"] as? String, "E2", "the fresh etag")
            XCTAssertEqual((sent["emailAddresses"] as? [[String: Any]])?.first?["type"] as? String, "other",
                           "the fresh entry's label")
            XCTAssertEqual((sent["names"] as? [[String: Any]])?.first?["givenName"] as? String, "Samuel")
        }
    }

    func testAfterAConflictTypedValuesStayOnlyWhereGoogleDidNotChange() {
        let old = ContactDraft(givenName: "Sam", familyName: "Saved",
                               emails: [.init(original: "sam@example.com", value: "sam@example.com")])
        var typed = old
        typed.givenName = "Samuel"
        typed.familyName = "Sample"
        typed.emails[0].value = "samuel@example.com"
        // Google changed the last name and the addresses meanwhile.
        let fresh = ContactDraft(givenName: "Sam", familyName: "Other",
                                 emails: [.init(original: "sam@example.com", value: "sam@example.com"),
                                          .init(original: "two@example.com", value: "two@example.com")])
        let draft = ContactEditor.rebased(typed, from: old, onto: fresh)
        XCTAssertEqual(draft.givenName, "Samuel", "unchanged at Google: typed")
        XCTAssertEqual(draft.familyName, "Other", "changed at Google: Google's")
        XCTAssertEqual(draft.emails.map(\.value), ["sam@example.com", "two@example.com"])
        // Addresses unchanged at Google: the typed rows stay.
        let sameAddresses = ContactDraft(givenName: "Sam", familyName: "Saved", emails: old.emails)
        XCTAssertEqual(ContactEditor.rebased(typed, from: old, onto: sameAddresses).emails.map(\.value),
                       ["samuel@example.com"])
    }

    func testALateSaveClosesOnlyItsOwnFormAndEscClosesTheForm() async throws {
        let shell = ContactsPanelShell()
        let main = NSWindow()
        let compose = NSWindow()
        let card = ContactsCard()
        card.view = main.contentView
        shell.cards.add(card)
        shell.panelShown = true
        let a = ContactEditor(accountId: account, resourceName: "people/c1")
        let b = ContactEditor(accountId: account, resourceName: "people/c2")
        shell.editor = a
        shell.editor = b // A was cancelled while its save ran; B is open.
        shell.closeEditor(a)
        XCTAssertTrue(shell.editor === b, "A's save does not close B")
        // B never loaded (offline, a 403): nothing to lose, Esc closes it.
        XCTAssertTrue(shell.escape(from: main))
        XCTAssertNil(shell.editor)

        // A loaded form, with typing.
        let (contacts, _) = try await connected(google())
        let c = ContactEditor(accountId: account, resourceName: "people/c1")
        await c.load(contacts)
        XCTAssertNotNil(c.base)
        shell.editor = c
        // Focus elsewhere in the window (compose field, mail search, list).
        XCTAssertFalse(shell.escape(from: main))
        XCTAssertTrue(shell.editor === c, "the form and its typing stay")
        card.editorHasFocus = true
        // Esc in another window (a compose window, Settings) is not ours,
        // even with the form's focus state still set.
        XCTAssertFalse(shell.escape(from: compose))
        XCTAssertFalse(shell.escape(from: nil))
        XCTAssertTrue(shell.editor === c)
        XCTAssertTrue(shell.escape(from: main))
        XCTAssertNil(shell.editor)
        XCTAssertFalse(card.editorHasFocus)
        XCTAssertTrue(shell.takesSearchFocus(card, key: main), "Esc from the form gives the search the focus")
        // A save ending after the user went to type elsewhere does not.
        shell.editor = c
        shell.closeEditor(c)
        XCTAssertFalse(shell.takesSearchFocus(card, key: main), "the form had no focus: the keys stay where they are")
        XCTAssertTrue(shell.panelShown, "Esc closed the form, not the panel")
        // The search path is held to the panel's window too.
        card.hasFocus = true
        XCTAssertFalse(shell.escape(from: compose))
        XCTAssertTrue(shell.panelShown)
        XCTAssertTrue(shell.escape(from: main))
        XCTAssertFalse(shell.panelShown)
    }

    /// Two main windows show the panel, each with its own focus.
    func testEachWindowKeepsItsOwnKeys() async throws {
        let shell = ContactsPanelShell()
        let windows = [NSWindow(), NSWindow()], cards = [ContactsCard(), ContactsCard()]
        for (window, card) in zip(windows, cards) {
            card.view = window.contentView
            shell.cards.add(card)
        }
        let (a, b) = (cards[0], cards[1])
        shell.panelShown = true
        // Opened from A: B's search leaves the keys to B's mail.
        XCTAssertFalse(shell.takesSearchFocus(b, key: windows[0]))
        XCTAssertTrue(shell.takesSearchFocus(a, key: windows[0]))
        XCTAssertFalse(shell.takesSearchFocus(a, key: windows[0]), "once")

        a.hasFocus = true
        a.listFocused = true
        XCTAssertTrue(shell.ownsKeys(in: windows[0]))
        XCTAssertFalse(shell.ownsKeys(in: windows[1]), "B's keys are its mail's")
        XCTAssertFalse(shell.escape(from: windows[1]))
        XCTAssertTrue(shell.panelShown)

        // The form is typed in A: Esc in B's mail does not throw it away.
        let (contacts, _) = try await connected(google())
        let form = ContactEditor(accountId: account, resourceName: "people/c1")
        await form.load(contacts)
        shell.editor = form
        a.editorHasFocus = true
        XCTAssertFalse(shell.escape(from: windows[1]))
        XCTAssertTrue(shell.editor === form)
        // Saved after the user went to B: A's search takes the focus, not B's.
        shell.closeEditor(form)
        XCTAssertFalse(shell.takesSearchFocus(b, key: windows[1]))
        XCTAssertTrue(shell.takesSearchFocus(a, key: windows[1]))

        // B closes, or its card collapses: A's list keeps its keys.
        b.view = nil
        XCTAssertTrue(shell.ownsKeys(in: windows[0]))
        XCTAssertFalse(shell.ownsKeys(in: windows[1]))
        XCTAssertFalse(shell.ownsKeys(in: nil))
        XCTAssertTrue(shell.escape(from: windows[0]))
        XCTAssertFalse(shell.panelShown)
        XCTAssertFalse(shell.ownsKeys(in: windows[0]))
    }

    /// `#` is ⌥à on the Italian layout, `[` ⌥è: typed in the list they are
    /// the list's; ⌥⌘P still closes the panel.
    func testTheListKeepsTheKeysTypedWithOption() {
        let shell = ContactsPanelShell(), window = NSWindow(), card = ContactsCard()
        card.view = window.contentView
        shell.cards.add(card)
        shell.panelShown = true
        for modifiers: NSEvent.ModifierFlags in [[], .option, .shift, [.option, .shift]] {
            card.listFocused = true
            XCTAssertTrue(shell.ownsKeys(in: window, modifiers: modifiers))
            card.listFocused = false
            XCTAssertFalse(shell.ownsKeys(in: window, modifiers: modifiers))
        }
        card.listFocused = true
        for modifiers: NSEvent.ModifierFlags in [.command, .control, [.command, .option]] {
            XCTAssertFalse(shell.ownsKeys(in: window, modifiers: modifiers))
        }
    }

    /// Two windows ask Google for the same form: the later answer, or its
    /// failure, leaves what was typed after the first.
    func testASecondAnswerKeepsWhatWasTyped() async throws {
        for fails in [false, true] {
            let hold = Hold(), refused = T.Box(false)
            let inner = google()
            let stub = T.PeopleStub { request, n in
                refused.value && request.url!.path == "/v1/people/c1" ? (500, Data()) : inner.answer(request, n)
            }
            let (contacts, _) = try await connected(stub, hold: hold)
            let editor = ContactEditor(accountId: account, resourceName: "people/c1")
            hold.path = "/v1/people/c1"
            await hold.gate.close()
            refused.value = fails
            let late = Task { await editor.load(contacts) }
            while !hold.arrived { await Task.yield() }
            refused.value = false
            await editor.load(contacts)
            XCTAssertEqual(editor.draft.givenName, "Sam")
            editor.draft.givenName = "Typed"
            await hold.gate.open()
            await late.value
            XCTAssertEqual(editor.draft.givenName, "Typed", "fails: \(fails)")
            XCTAssertNil(editor.error)
            XCTAssertTrue(editor.canSave)
        }
    }

    /// The bar in one window leaves the opening's focus to the search of the
    /// window in front; alone, no later expand takes it.
    func testTheBarLeavesTheFocusToTheOtherWindowsSearch() {
        let shell = ContactsPanelShell(), window = NSWindow(), card = ContactsCard(), bar = ContactsCard()
        card.view = window.contentView
        shell.cards.add(card)
        shell.cards.add(bar)
        shell.panelShown = true
        shell.barAppeared(key: window)
        XCTAssertTrue(shell.takesSearchFocus(card, key: window))
        shell.panelShown = false
        shell.panelShown = true
        shell.barAppeared(key: NSWindow())
        XCTAssertFalse(shell.takesSearchFocus(card, key: window))
    }

    /// ⌥⌘P and Chat opening ask before they discard a changed form.
    func testClosingAChangedFormAsksFirst() async throws {
        let shell = ContactsPanelShell()
        let (contacts, _) = try await connected(google())
        shell.panelShown = true
        let form = ContactEditor(accountId: account, resourceName: "people/c1")
        shell.editor = form
        await form.load(contacts)
        form.draft.givenName = "Typed"
        shell.toggle()
        XCTAssertTrue(shell.panelShown)
        XCTAssertNotNil(shell.closeGuard.pending, "the question is up")
        shell.closeGuard.keep()
        XCTAssertTrue(shell.panelShown && shell.editor === form)
        XCTAssertEqual(form.draft.givenName, "Typed")
        shell.close()
        shell.closeGuard.discard()
        XCTAssertFalse(shell.panelShown)
        XCTAssertNil(shell.editor)
        // While a save runs too: it may still fail.
        let held = Hold()
        let (slow, _) = try await connected(google(), hold: held)
        let saving = ContactEditor(accountId: account, resourceName: "people/c1")
        await saving.load(slow)
        saving.draft.givenName = "Typed"
        shell.panelShown = true
        shell.editor = saving
        held.path = "/v1/people/c1:updateContact"
        await held.gate.close()
        let save = Task { await saving.save(slow) }
        while !held.arrived { await Task.yield() }
        XCTAssertFalse(saving.canSave)
        var closed = false
        shell.close { closed = true }
        XCTAssertNotNil(shell.closeGuard.pending)
        await held.gate.open()
        _ = await save.value
        XCTAssertFalse(closed)
        // Saved: nothing left to ask, the close goes on.
        shell.closeEditor(saving)
        XCTAssertTrue(closed)
        XCTAssertNil(shell.closeGuard.pending)
        XCTAssertFalse(shell.panelShown)
        // Under Esc's question it closes the form alone.
        shell.panelShown = true
        shell.editor = saving
        saving.draft.familyName = "More"
        shell.cancelEdit()
        XCTAssertNotNil(shell.closeGuard.pending)
        shell.closeEditor(saving)
        XCTAssertNil(shell.closeGuard.pending)
        XCTAssertNil(shell.editor)
        XCTAssertTrue(shell.panelShown)
        shell.panelShown = false
        // Nothing typed: no question.
        shell.panelShown = true
        shell.editor = ContactEditor(accountId: account, resourceName: "people/c1")
        shell.toggle()
        XCTAssertFalse(shell.panelShown)
        XCTAssertNil(shell.closeGuard.pending)
    }

    /// Chat opens in the panel's place only once the changed form may go.
    func testChatWaitsForTheAnswerToOpen() async throws {
        let shell = ContactsPanelShell.shared, chat = ChatShell(demo: true)
        defer { shell.panelShown = false }
        let (contacts, _) = try await connected(google())
        shell.panelShown = true
        let form = ContactEditor(accountId: account, resourceName: "people/c1")
        shell.editor = form
        await form.load(contacts)
        form.draft.givenName = "Typed"
        chat.toggle()
        XCTAssertFalse(chat.panelShown, "the question is up")
        shell.closeGuard.keep()
        XCTAssertFalse(chat.panelShown)
        XCTAssertTrue(shell.panelShown && shell.editor === form)
        chat.toggle()
        shell.closeGuard.discard()
        XCTAssertTrue(chat.panelShown)
        XCTAssertFalse(shell.panelShown)
        chat.toggle()
        XCTAssertFalse(chat.panelShown)
        // Nothing to ask: the list just goes.
        shell.panelShown = true
        chat.toggle()
        XCTAssertTrue(chat.panelShown)
        XCTAssertFalse(shell.panelShown)
        // Nor with the panel closed.
        chat.toggle()
        chat.toggle()
        XCTAssertTrue(chat.panelShown)
    }

    /// Esc and Cancel ask for a changed form only; the question goes with
    /// its form (an account switch brings another), and "Discard" takes the
    /// form it asked about, whose card's search takes the focus.
    func testEscAndCancelAskForAChangedFormOnly() async throws {
        let shell = ContactsPanelShell(), window = NSWindow(), card = ContactsCard()
        card.view = window.contentView
        shell.cards.add(card)
        shell.panelShown = true
        let (contacts, _) = try await connected(google())
        func form(_ name: String?) async -> ContactEditor {
            let form = ContactEditor(accountId: account, resourceName: "people/c1")
            await form.load(contacts)
            if let name { form.draft.givenName = name }
            shell.editor = form
            card.editorHasFocus = true
            return form
        }
        _ = await form(nil)
        XCTAssertTrue(shell.escape(from: window))
        XCTAssertNil(shell.editor, "unchanged: at once")
        shell.editor = ContactEditor(accountId: account, resourceName: "people/c1")
        shell.cancelEdit()
        XCTAssertNil(shell.editor, "loading: at once")

        let asked = await form("Typed")
        XCTAssertTrue(shell.escape(from: window))
        XCTAssertNotNil(shell.closeGuard.pending)
        XCTAssertTrue(shell.editor === asked)
        shell.closeGuard.keep()
        XCTAssertTrue(shell.editor === asked)
        XCTAssertEqual(asked.draft.givenName, "Typed")

        shell.cancelEdit()
        let other = await form("Other")
        XCTAssertNil(shell.closeGuard.pending, "the question was about the other form")
        shell.closeGuard.discard()
        XCTAssertTrue(shell.editor === other)

        card.refocusSearch = false
        shell.cancelEdit()
        shell.closeGuard.discard()
        XCTAssertNil(shell.editor)
        XCTAssertTrue(shell.panelShown)
        XCTAssertTrue(card.refocusSearch)
    }

    func testAnAccountGoneTakesItsFormAndDeleteQuestion() {
        let shell = ContactsPanelShell()
        let row = ContactsPanelRow(accountId: account, name: "Sam", email: "sam@example.com", starred: false)
        shell.editor = ContactEditor(accountId: account, resourceName: "people/c1")
        shell.pendingDelete = row
        shell.forget(accountId: "other@example.com")
        XCTAssertNotNil(shell.editor)
        XCTAssertNotNil(shell.pendingDelete)
        shell.forget(accountId: account)
        XCTAssertNil(shell.editor)
        XCTAssertNil(shell.pendingDelete)
    }

    func testNetworkErrorsKeepTheFormAndAMissingScopeOffersReconnect() async throws {
        let failing = T.Box<Int?>(nil)
        let stub = google(update: { _ in (failing.value ?? 500, Data(#"{"error":{"errors":[{"reason":"insufficientPermissions"}]}}"#.utf8)) })
        let (contacts, _) = try await connected(stub)
        let editor = ContactEditor(accountId: account, resourceName: "people/c1")
        await editor.load(contacts)
        editor.draft.familyName = "Typed"
        failing.value = 403
        let saved = await editor.save(contacts)
        XCTAssertFalse(saved)
        XCTAssertTrue(editor.needsReconnect)
        XCTAssertEqual(editor.error, ContactEditor.needsWriteNotice)
        XCTAssertEqual(editor.draft.familyName, "Typed", "what the user typed stays")
        XCTAssertEqual(contacts.status(for: account), .connected, "reading still works: no consent banner")

        failing.value = 500
        let again = await editor.save(contacts)
        XCTAssertFalse(again)
        XCTAssertFalse(editor.needsReconnect)
        XCTAssertEqual(editor.draft.familyName, "Typed")
        XCTAssertEqual(editor.error?.hasPrefix("Google Contacts error 500"), true, "never the server's body")

        editor.draft.emails[0].value = "nope"
        let invalid = await editor.save(contacts)
        XCTAssertFalse(invalid)
        XCTAssertEqual(editor.error, editor.draft.problem)
    }

    func testAddToContactsStoresTheNewSavedContact() async throws {
        let stub = google()
        let (contacts, db) = try await connected(stub)
        try await contacts.addToContacts(accountId: account, resourceName: "otherContacts/o1")
        let posts = await requests(stub, "POST")
        let copy = try XCTUnwrap(posts.first)
        let sent = try XCTUnwrap(try JSONSerialization.jsonObject(with: copy.httpBody ?? Data()) as? [String: Any])
        XCTAssertEqual(sent["copyMask"] as? String, "names,emailAddresses,phoneNumbers")
        XCTAssertEqual(Set(contacts.saved.map(\.email)), ["sam@example.com", "olive@example.com"])
        let sections = ContactsPanelModel.sections(saved: contacts.saved, other: contacts.other,
                                                   accounts: [account], matching: "")
        XCTAssertTrue(sections.other.isEmpty, "the address now shows under Contacts")
        let source = try await db.read { try ContactRecord.fetchOne($0, key: ["accountId": self.account, "resourceName": "people/c9"])?.source }
        XCTAssertEqual(source, .saved)
    }

    func testADeleteDropsTheRowAndPhotoAndALaggingSyncCannotBringItBack() async throws {
        let stub = google()
        let (contacts, db) = try await connected(stub)
        try await db.write {
            try ContactPhotoRecord(accountId: self.account, resourceName: "people/c1", url: "https://lh3.googleusercontent.com/x",
                                   imageData: Data([1]), fetchedAt: Date()).insert($0)
        }
        try await contacts.deleteContact(accountId: account, resourceName: "people/c1")
        XCTAssertTrue(contacts.saved.isEmpty)
        let photos = try await db.read { try ContactPhotoRecord.fetchCount($0) }
        XCTAssertEqual(photos, 0)
        // Google's list still has it (the stub's full page): it stays gone.
        _ = try await db.write { try ContactAccountRecord.filter(key: self.account).updateAll($0, Column("savedSyncToken").set(to: nil)) }
        await contacts.sync(accountId: account)
        XCTAssertTrue(contacts.saved.isEmpty)
        XCTAssertEqual(contacts.other.map(\.email), ["olive@example.com"])
    }

    func testASyncReadBeforeAnEditDoesNotRevertIt() async throws {
        let hold = Hold()
        let stub = google()
        let (contacts, _) = try await connected(stub, hold: hold)
        let base = try await contacts.contactForEditing(accountId: account, resourceName: "people/c1")
        var draft = base.draft
        draft.emails[0].value = "new@example.com"
        // A sync reads Google's old list, then waits while the edit is saved.
        await hold.gate.close()
        hold.path = "/v1/people/me/connections"
        let sync = Task { await contacts.sync(accountId: account) }
        while !hold.arrived { await Task.yield() }
        let outcome = try await contacts.saveContact(accountId: account, base: base, draft: draft)
        XCTAssertEqual(outcome, .saved)
        XCTAssertEqual(contacts.saved.map(\.email), ["new@example.com"])
        await hold.gate.open()
        await sync.value
        XCTAssertEqual(contacts.saved.map(\.email), ["new@example.com"], "the old answer was not stored")
    }

    func testOneWriteAtATimePerAccount() async throws {
        let hold = Hold()
        let stub = google()
        let (contacts, _) = try await connected(stub, hold: hold)
        let base = try await contacts.contactForEditing(accountId: account, resourceName: "people/c1")
        var draft = base.draft
        draft.givenName = "Samuel"
        await hold.gate.close()
        hold.path = "/v1/people/c1"
        let save = Task { try await contacts.saveContact(accountId: account, base: base, draft: draft) }
        while !hold.arrived { await Task.yield() }
        XCTAssertEqual(contacts.mutating, [account])
        do {
            try await contacts.deleteContact(accountId: account, resourceName: "people/c1")
            XCTFail("a second write while one runs")
        } catch {
            XCTAssertEqual(error as? ContactsError, .busy)
        }
        let deletes = await requests(stub, "DELETE")
        XCTAssertTrue(deletes.isEmpty)
        await hold.gate.open()
        let outcome = try await save.value
        XCTAssertEqual(outcome, .saved)
        XCTAssertTrue(contacts.mutating.isEmpty)
        try await contacts.deleteContact(accountId: account, resourceName: "people/c1")
        XCTAssertTrue(contacts.saved.isEmpty)
    }

    func testWritesNeedTheContactsScope() async throws {
        let db = try T.database()
        let stub = google()
        var deps = T.dependencies(db, stub: stub)
        deps.steps = T.steps(scopes: ContactsScope.otherReadOnly)
        let contacts = ContactsIntegration(dependencies: deps)
        _ = try await contacts.connect(accountId: account)
        do {
            try await contacts.addToContacts(accountId: account, resourceName: "otherContacts/o1")
            XCTFail("no write without the contacts scope")
        } catch {
            XCTAssertEqual(error as? ContactsError, .notGranted)
        }
        let posts = await requests(stub, "POST")
        XCTAssertTrue(posts.isEmpty)
    }

    // MARK: - Demo, logs, DEC-145

    func testTheDemoKeepsEditsCopiesAndDeletesInMemory() async throws {
        let demo = ContactsDemo.makeIntegration()
        await demo.reload()
        await demo.syncIfDue(accountIds: [DemoSeed.account])
        let base = try await demo.contactForEditing(accountId: DemoSeed.account, resourceName: "people/c2")
        XCTAssertEqual(base.draft.givenName, "Robin")
        var draft = base.draft
        draft.familyName = "Edited"
        draft.emails[0].value = "robin.edited@example.com"
        let outcome = try await demo.saveContact(accountId: DemoSeed.account, base: base, draft: draft)
        XCTAssertEqual(outcome, .saved)
        XCTAssertTrue(demo.saved.contains { $0.name == "Robin Edited" && $0.email == "robin.edited@example.com" })
        // A stale form now meets a changed etag.
        let stale = try await demo.saveContact(accountId: DemoSeed.account, base: base, draft: draft)
        guard case .changedElsewhere = stale else { return XCTFail("\(stale)") }

        try await demo.addToContacts(accountId: DemoSeed.account, resourceName: "otherContacts/o1")
        XCTAssertTrue(demo.saved.contains { $0.email == "olive.other@example.com" })
        try await demo.deleteContact(accountId: DemoSeed.account, resourceName: "people/c3")
        XCTAssertFalse(demo.saved.contains { $0.email == "sam@example.com" })
        // A full sync of the demo's Google side agrees with the cache.
        await demo.sync(accountId: DemoSeed.account)
        XCTAssertTrue(demo.saved.contains { $0.email == "robin.edited@example.com" })
        XCTAssertFalse(demo.saved.contains { $0.email == "sam@example.com" })
    }

    func testLogLinesNeverCarryWhatTheUserTyped() {
        XCTAssertEqual(DiagnosticLog.describe(ContactsError.invalidContact("\u{201C}secret@example.com\u{201D} is not valid")),
                       "error=invalidContact")
        XCTAssertFalse(DiagnosticLog.describe(ContactsError.changedElsewhere).contains("@"))
    }

    func testEditingStaysOutOfAIMCPAndSearch() throws {
        let dir = ForkIdentityTests.repoRoot.appendingPathComponent("Sources/DreaMail/MCP")
        var files = try FileManager.default.contentsOfDirectory(atPath: dir.path)
            .filter { $0.hasSuffix(".swift") }.map { "Sources/DreaMail/MCP/" + $0 }
        files += ["Sources/DreaMail/App/MailStore+AI.swift", "Sources/DreaMail/Support/AskAIController.swift"]
        for file in files {
            let text = try ForkIdentityTests.repoFile(file)
            for name in ["ContactEditing", "ContactEditor", "saveContact", "deleteContact", "addToContacts"] {
                XCTAssertFalse(text.contains(name), "\(file) uses \(name)")
            }
        }
    }
}
