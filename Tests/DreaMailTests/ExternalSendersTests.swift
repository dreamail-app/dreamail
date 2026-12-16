import XCTest

/// DEC-270: DreaMail's own list of addresses that go through their own
/// SMTP server, prefilled from Gmail's "Send mail as", the routing of a
/// send, and the copy filed in Sent.
final class ExternalSendersTests: XCTestCase {
    private let account = "ada@example.com"

    private func sendAs(_ email: String, primary: Bool = false, msa: GSendAs.SmtpMsa?) -> GSendAs {
        GSendAs(sendAsEmail: email, displayName: "Ada", isPrimary: primary, isDefault: false,
                verificationStatus: "accepted", treatAsAlias: false, smtpMsa: msa)
    }

    private func sender(_ email: String, password: ExternalSender.Password) -> ExternalSender {
        ExternalSender(email: email, displayName: "Ada", host: "smtp.example.edu", port: 587,
                       security: .startTLS, username: "ada", password: password)
    }

    // MARK: Prefill

    func testGmailAliasesWithTheirOwnServerPrefillTheList() throws {
        let json = """
        {"sendAs":[{"sendAsEmail":"ada@example.com","isPrimary":true},
        {"sendAsEmail":"alias@example.edu","displayName":"Ada Lovelace","verificationStatus":"accepted",
         "smtpMsa":{"host":"smtp.example.edu","port":587,"username":"alias","securityMode":"starttls"}},
        {"sendAsEmail":"me@ssl.example","verificationStatus":"accepted",
         "smtpMsa":{"host":"smtp.ssl.example","port":465,"securityMode":"ssl"}},
        {"sendAsEmail":"me@clear.example","verificationStatus":"accepted",
         "smtpMsa":{"host":"smtp.clear.example","port":25,"securityMode":"none"}},
        {"sendAsEmail":"pending@example.edu","verificationStatus":"pending",
         "smtpMsa":{"host":"smtp.attacker.example","port":587,"securityMode":"starttls"}},
        {"sendAsEmail":"unknown@example.edu","smtpMsa":{"host":"smtp.example.edu","port":587}},
        {"sendAsEmail":"other@example.com","verificationStatus":"accepted"}]}
        """
        struct List: Decodable { let sendAs: [GSendAs] }
        let rows = try JSONDecoder().decode(List.self, from: Data(json.utf8)).sendAs
        let list = ExternalSenders.prefilled([], from: rows)
        // Unverified (pending, or no status): left out, as in the From menu.
        XCTAssertEqual(list.map(\.email), ["alias@example.edu", "me@ssl.example", "me@clear.example"])
        XCTAssertEqual(list[0], ExternalSender(email: "alias@example.edu", displayName: "Ada Lovelace",
                                               host: "smtp.example.edu", port: 587, security: .startTLS,
                                               username: "alias"))
        XCTAssertEqual(list[0].connectionText, "Secured connection on port 587 using TLS")
        XCTAssertEqual(list[1].security, .tls)
        XCTAssertEqual(list[1].username, "me@ssl.example", "no user name: the address")
        // Never in the clear: Gmail's "none" becomes STARTTLS.
        XCTAssertEqual(list[2].security, .startTLS)
        XCTAssertTrue(list.allSatisfy { $0.password == .notSaved })
    }

    func testTheListOutlivesGmailAndKeepsDreaMailsEdits() {
        var kept = sender("alias@example.edu", password: .saved)
        kept.host = "smtp-edited.example.edu"
        // Gmail no longer lists it: it stays.
        XCTAssertEqual(ExternalSenders.prefilled([kept], from: []), [kept])
        // Gmail lists it with other values: DreaMail's stay.
        let gmail = sendAs("Alias@example.edu",
                           msa: GSendAs.SmtpMsa(host: "smtp.example.edu", port: 465, username: "x", securityMode: "ssl"))
        XCTAssertEqual(ExternalSenders.prefilled([kept], from: [gmail]), [kept])
    }

    func testAHostThatIsNotAHostNameIsNotKept() {
        let bad = sendAs("a@x.example", msa: GSendAs.SmtpMsa(host: "smtp.x.example\r\nRCPT", port: 587,
                                                            username: "a", securityMode: "starttls"))
        XCTAssertTrue(ExternalSenders.prefilled([], from: [bad]).isEmpty)
        var manual = sender("a@x.example", password: .notSaved)
        manual.host = "smtp x"
        XCTAssertFalse(manual.isUsable)
        manual.host = "smtp.x-1.example"
        XCTAssertTrue(manual.isUsable)
        // "/" ends the address in its Keychain names.
        manual.email = "a@x.example/z"
        XCTAssertFalse(manual.isUsable)
    }

    // MARK: Routing

    func testOnlyAnAddressWithAPasswordGoesThroughItsOwnServer() {
        let list = [sender("alias@example.edu", password: .saved),
                    sender("none@example.edu", password: .notSaved),
                    sender("refused@example.edu", password: .rejected)]
        XCTAssertEqual(ExternalSenders.route(fromEmail: "Alias@EXAMPLE.edu", in: list)?.email,
                       "alias@example.edu")
        // No password: Gmail, as before.
        XCTAssertNil(ExternalSenders.route(fromEmail: "none@example.edu", in: list))
        // Refused: routed, so the send fails at once instead of going through Gmail.
        XCTAssertEqual(ExternalSenders.route(fromEmail: "refused@example.edu", in: list)?.password, .rejected)
        // The Gmail address and the primary ("") stay on Gmail.
        XCTAssertNil(ExternalSenders.route(fromEmail: account, in: list))
        XCTAssertNil(ExternalSenders.route(fromEmail: "", in: list))
    }

    func testSignedMailHintOnlyWithoutAPassword() {
        let list = [sender("none@example.edu", password: .notSaved), sender("set@example.edu", password: .saved)]
        XCTAssertTrue(ExternalSenders.signedMailMayBeRejected(fromEmail: "none@example.edu", in: list))
        XCTAssertFalse(ExternalSenders.signedMailMayBeRejected(fromEmail: "set@example.edu", in: list))
        XCTAssertFalse(ExternalSenders.signedMailMayBeRejected(fromEmail: account, in: list))
    }

    func testFromMenuKeepsAnAddressGmailDroppedOnlyWithAPassword() {
        let gmail = SendIdentityResolver.identities(
            accountId: account, senderName: "Ada",
            sendAs: [sendAs(account, primary: true, msa: nil), sendAs("listed@example.edu", msa: nil)])
        let list = [sender("listed@example.edu", password: .saved),
                    sender("dropped@example.edu", password: .saved),
                    sender("nopassword@example.edu", password: .notSaved)]
        let merged = ExternalSenders.identities(gmail, adding: list, accountId: account)
        XCTAssertEqual(merged.map(\.email), [account, "listed@example.edu", "dropped@example.edu"])
        XCTAssertEqual(merged.last?.accountId, account)
        XCTAssertEqual(merged.last?.fromHeader, "Ada <dropped@example.edu>")
    }

    // MARK: Storage

    func testListRoundTripsAndLeavesWithTheAccount() throws {
        let name = "ExternalSendersTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { UserDefaults().removePersistentDomain(forName: name) }
        let list = [sender("alias@example.edu", password: .saved)]
        ExternalSenders.save(list, accountId: account, defaults: defaults)
        XCTAssertEqual(ExternalSenders.load(accountId: account, defaults: defaults), list)
        XCTAssertTrue(ExternalSenders.load(accountId: "other@example.com", defaults: defaults).isEmpty)
        // Only the state is stored, never a password.
        let stored = try XCTUnwrap(defaults.data(forKey: ExternalSenders.defaultsKey(accountId: account)))
        XCTAssertFalse(String(decoding: stored, as: UTF8.self).contains("pw-"))
        XCTAssertTrue(AccountLifecycle.accountDefaultsKeys(accountId: account, in: defaults)
            .contains(ExternalSenders.defaultsKey(accountId: account)))
    }

    func testThePasswordIsBoundToItsServerAndPort() {
        var stored = sender("Alias@example.edu", password: .saved)
        let key = ExternalSenders.passwordKey(accountId: account, sender: stored)
        XCTAssertEqual(key, "smtpPassword.ada@example.com/alias@example.edu/smtp.example.edu:587")
        // Removal finds it by address and by account.
        XCTAssertTrue(key.hasPrefix(ExternalSenders.passwordPrefix(accountId: account, email: "alias@example.edu")))
        XCTAssertTrue(key.hasPrefix(ExternalSenders.passwordPrefix(accountId: account)))
        // Another account whose address starts with this one's: never matched.
        XCTAssertFalse(ExternalSenders.passwordKey(accountId: account + ".au", sender: stored)
            .hasPrefix(ExternalSenders.passwordPrefix(accountId: account)))
        // Another server or port: another item, so no password to send.
        stored.host = "smtp.examp1e.edu"
        XCTAssertNotEqual(ExternalSenders.passwordKey(accountId: account, sender: stored), key)
    }

    func testAnEditOfTheServerDropsThePassword() {
        let old = sender("alias@example.edu", password: .saved)
        var edited = old
        edited.displayName = "Ada L."
        XCTAssertTrue(old.keepsPassword(edited), "only the name changed")
        edited.host = "SMTP.example.edu"
        XCTAssertTrue(old.keepsPassword(edited), "host names ignore case")
        let changes: [(inout ExternalSender) -> Void] = [
            { $0.host = "smtp.examp1e.edu" }, { $0.port = 465 }, { $0.security = .tls }, { $0.username = "other" },
        ]
        for change in changes {
            var e = old
            change(&e)
            XCTAssertFalse(old.keepsPassword(e))
        }
    }

    // MARK: Copy in Sent

    func testSentCopyIsInsertedWithSentAndTheThread() async throws {
        FilterStubProtocol.state.reset()
        defer { FilterStubProtocol.state.reset() }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [FilterStubProtocol.self]
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        let client = GmailClient(accountEmail: account, testSession: session, testAccessToken: "t")
        let url = "https://gmail.googleapis.com/gmail/v1/users/me/messages"
        FilterStubProtocol.state.replies = [
            .init(method: "POST", url: url, status: 200, body: #"{"id":"M1","threadId":"T1"}"#),
            .init(method: "POST", url: url, status: 200, body: #"{"id":"M2","threadId":"T2"}"#),
        ]
        let raw = Data("From: alias@example.edu\r\nBcc: b@x.example\r\n\r\nbody".utf8)
        let ref = try await client.insert(raw: raw, threadId: "T1", labelIds: ["SENT"])
        XCTAssertEqual(ref.id, "M1")
        _ = try await client.insert(raw: raw, threadId: " ", labelIds: ["SENT"])

        let seen = FilterStubProtocol.state.seen
        XCTAssertEqual(seen.map(\.method), ["POST", "POST"])
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: seen[0].body) as? [String: Any])
        XCTAssertEqual(Set(body.keys), ["raw", "labelIds", "threadId"])
        XCTAssertEqual(body["labelIds"] as? [String], ["SENT"])
        XCTAssertEqual(body["threadId"] as? String, "T1")
        XCTAssertEqual((body["raw"] as? String).flatMap(MessageParser.decodeBase64URLData), raw)
        let second = try XCTUnwrap(JSONSerialization.jsonObject(with: seen[1].body) as? [String: Any])
        XCTAssertNil(second["threadId"], "a blank thread id is left out")
        XCTAssertEqual(GmailClient.quotaCost(method: "POST", path: "/messages"), 25)
    }
}
