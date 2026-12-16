import XCTest

/// DEC-270: DreaMail's own list of addresses that go through their own
/// SMTP server, prefilled from Gmail's "Send mail as", the routing of a
/// send, and the copy filed in Sent.
final class ExternalSendersTests: XCTestCase {
    private let account = "fabio@gmail.com"

    private func sendAs(_ email: String, primary: Bool = false, msa: GSendAs.SmtpMsa?) -> GSendAs {
        GSendAs(sendAsEmail: email, displayName: "Fabio", isPrimary: primary, isDefault: false,
                verificationStatus: "accepted", treatAsAlias: false, smtpMsa: msa)
    }

    private func sender(_ email: String, password: ExternalSender.Password) -> ExternalSender {
        ExternalSender(email: email, displayName: "Fabio", host: "smtp.uniba.it", port: 587,
                       security: .startTLS, username: "fabio", password: password)
    }

    // MARK: Prefill

    func testGmailAliasesWithTheirOwnServerPrefillTheList() throws {
        let json = """
        {"sendAs":[{"sendAsEmail":"fabio@gmail.com","isPrimary":true},
        {"sendAsEmail":"fabio.calefato@uniba.it","displayName":"Fabio Calefato","verificationStatus":"accepted",
         "smtpMsa":{"host":"smtp.uniba.it","port":587,"username":"fcalefato","securityMode":"starttls"}},
        {"sendAsEmail":"me@ssl.example","smtpMsa":{"host":"smtp.ssl.example","port":465,"securityMode":"ssl"}},
        {"sendAsEmail":"me@clear.example","smtpMsa":{"host":"smtp.clear.example","port":25,"securityMode":"none"}},
        {"sendAsEmail":"alias@gmail.com","verificationStatus":"accepted"}]}
        """
        struct List: Decodable { let sendAs: [GSendAs] }
        let rows = try JSONDecoder().decode(List.self, from: Data(json.utf8)).sendAs
        let list = ExternalSenders.prefilled([], from: rows)
        XCTAssertEqual(list.map(\.email), ["fabio.calefato@uniba.it", "me@ssl.example", "me@clear.example"])
        XCTAssertEqual(list[0], ExternalSender(email: "fabio.calefato@uniba.it", displayName: "Fabio Calefato",
                                               host: "smtp.uniba.it", port: 587, security: .startTLS,
                                               username: "fcalefato"))
        XCTAssertEqual(list[0].connectionText, "Secured connection on port 587 using TLS")
        XCTAssertEqual(list[1].security, .tls)
        XCTAssertEqual(list[1].username, "me@ssl.example", "no user name: the address")
        // Never in the clear: Gmail's "none" becomes STARTTLS.
        XCTAssertEqual(list[2].security, .startTLS)
        XCTAssertTrue(list.allSatisfy { $0.password == .notSaved })
    }

    func testTheListOutlivesGmailAndKeepsDreaMailsEdits() {
        var kept = sender("fabio.calefato@uniba.it", password: .saved)
        kept.host = "smtp-edited.uniba.it"
        // Gmail no longer lists it: it stays.
        XCTAssertEqual(ExternalSenders.prefilled([kept], from: []), [kept])
        // Gmail lists it with other values: DreaMail's stay.
        let gmail = sendAs("Fabio.Calefato@uniba.it",
                           msa: GSendAs.SmtpMsa(host: "smtp.uniba.it", port: 465, username: "x", securityMode: "ssl"))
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
    }

    // MARK: Routing

    func testOnlyAnAddressWithAPasswordGoesThroughItsOwnServer() {
        let list = [sender("fabio.calefato@uniba.it", password: .saved),
                    sender("none@uniba.it", password: .notSaved),
                    sender("refused@uniba.it", password: .rejected)]
        XCTAssertEqual(ExternalSenders.route(fromEmail: "Fabio.Calefato@UNIBA.it", in: list)?.email,
                       "fabio.calefato@uniba.it")
        // No password: Gmail, as before.
        XCTAssertNil(ExternalSenders.route(fromEmail: "none@uniba.it", in: list))
        // Refused: routed, so the send fails at once instead of going through Gmail.
        XCTAssertEqual(ExternalSenders.route(fromEmail: "refused@uniba.it", in: list)?.password, .rejected)
        // The Gmail address and the primary ("") stay on Gmail.
        XCTAssertNil(ExternalSenders.route(fromEmail: account, in: list))
        XCTAssertNil(ExternalSenders.route(fromEmail: "", in: list))
    }

    func testSignedMailHintOnlyWithoutAPassword() {
        let list = [sender("none@uniba.it", password: .notSaved), sender("set@uniba.it", password: .saved)]
        XCTAssertTrue(ExternalSenders.signedMailMayBeRejected(fromEmail: "none@uniba.it", in: list))
        XCTAssertFalse(ExternalSenders.signedMailMayBeRejected(fromEmail: "set@uniba.it", in: list))
        XCTAssertFalse(ExternalSenders.signedMailMayBeRejected(fromEmail: account, in: list))
    }

    func testFromMenuKeepsAnAddressGmailDroppedOnlyWithAPassword() {
        let gmail = SendIdentityResolver.identities(
            accountId: account, senderName: "Fabio",
            sendAs: [sendAs(account, primary: true, msa: nil), sendAs("listed@uniba.it", msa: nil)])
        let list = [sender("listed@uniba.it", password: .saved),
                    sender("dropped@uniba.it", password: .saved),
                    sender("nopassword@uniba.it", password: .notSaved)]
        let merged = ExternalSenders.identities(gmail, adding: list, accountId: account)
        XCTAssertEqual(merged.map(\.email), [account, "listed@uniba.it", "dropped@uniba.it"])
        XCTAssertEqual(merged.last?.accountId, account)
        XCTAssertEqual(merged.last?.fromHeader, "Fabio <dropped@uniba.it>")
    }

    // MARK: Storage

    func testListRoundTripsAndLeavesWithTheAccount() throws {
        let name = "ExternalSendersTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { UserDefaults().removePersistentDomain(forName: name) }
        let list = [sender("fabio.calefato@uniba.it", password: .saved)]
        ExternalSenders.save(list, accountId: account, defaults: defaults)
        XCTAssertEqual(ExternalSenders.load(accountId: account, defaults: defaults), list)
        XCTAssertTrue(ExternalSenders.load(accountId: "other@gmail.com", defaults: defaults).isEmpty)
        // Only the state is stored, never a password.
        let stored = try XCTUnwrap(defaults.data(forKey: ExternalSenders.defaultsKey(accountId: account)))
        XCTAssertFalse(String(decoding: stored, as: UTF8.self).contains("pw-"))
        XCTAssertTrue(AccountLifecycle.accountDefaultsKeys(accountId: account, in: defaults)
            .contains(ExternalSenders.defaultsKey(accountId: account)))
        XCTAssertEqual(ExternalSenders.passwordKey(accountId: account, email: "Fabio.Calefato@uniba.it"),
                       "smtpPassword.fabio@gmail.com.fabio.calefato@uniba.it")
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
        let raw = Data("From: fabio.calefato@uniba.it\r\nBcc: b@x.example\r\n\r\nbody".utf8)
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
