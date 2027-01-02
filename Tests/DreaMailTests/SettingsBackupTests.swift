import XCTest
import GRDB
import UniformTypeIdentifiers

/// Settings → General → Export / Import settings (#499, DEC-243): the
/// round trip onto a clean profile, secrets never in the file, and a bad
/// file changing nothing.
final class SettingsBackupTests: XCTestCase {
    private var suites: [String] = []

    override func tearDown() {
        for name in suites { UserDefaults().removePersistentDomain(forName: name) }
        super.tearDown()
    }

    private func makeDefaults() -> UserDefaults {
        let name = "SettingsBackupTests.\(UUID().uuidString)"
        suites.append(name)
        return UserDefaults(suiteName: name)!
    }

    private func makeDB(accounts: [String] = []) throws -> DatabaseQueue {
        let q = try DatabaseQueue()
        try AppDatabase.migrator.migrate(q)
        try q.write { db in
            for id in accounts {
                try Account(id: id, displayName: id, historyId: nil, lastSyncAt: nil,
                            senderName: "").insert(db)
            }
        }
        return q
    }

    /// A profile with one of each kind of allow-listed value and local rows.
    private func seedProfile() throws -> (UserDefaults, DatabaseQueue) {
        let defaults = makeDefaults()
        defaults.set(true, forKey: "showSendAndArchive")
        defaults.set(1.25, forKey: "fontScale")
        defaults.set("dark", forKey: AppTheme.storageKey)
        defaults.set(30, forKey: "priorityWindowDays")
        defaults.set(false, forKey: TrackingPixels.defaultsKey)
        defaults.set(try JSONEncoder().encode(["archive": "y"]), forKey: KeyBindings.defaultsKey)
        defaults.set("Be brief.", forKey: AIWritingPreferences.storageKey)
        let q = try makeDB(accounts: ["a@x.com"])
        try q.write { db in
            var snippet = Snippet(id: nil, name: "Thanks", body: "Thanks, {name}!", movesToBcc: true)
            snippet.accountIds = ["a@x.com"]
            try snippet.insert(db)
            var chips = FilterChips()
            chips.fromEmailContains = "boss@"
            var view = SavedView.empty()
            view.name = "Boss"
            view.unreadOnly = true
            view.chipsJSON = try JSONEncoder().encode(chips)
            try view.insert(db)
            let sig = try SignatureStore.insert(db, accountId: "a@x.com", name: "Work", body: "Ann\n**Uni**")
            try SignatureStore.setDefault(db, accountId: "a@x.com", email: "a@x.com",
                                          use: .reply, choice: .signature(sig.id!))
        }
        return (defaults, q)
    }

    private func importInto(_ data: Data, defaults: UserDefaults, db: DatabaseQueue) throws -> SettingsBackup.Plan {
        let plan = try db.read { try SettingsBackup.plan(data, defaults: defaults, db: $0) }
        try db.write { try SettingsBackup.applyRows(plan, db: $0) }
        SettingsBackup.applyPreferences(plan, defaults: defaults)
        return plan
    }

    // MARK: - Round trip

    @MainActor
    func testExportThenImportOnACleanProfileRestoresTheSettings() throws {
        let (source, sourceDB) = try seedProfile()
        let data = try sourceDB.read { try SettingsBackup.export(defaults: source, db: $0) }

        let target = makeDefaults()
        let targetDB = try makeDB(accounts: ["A@x.com"])
        let plan = try importInto(data, defaults: target, db: targetDB)
        XCTAssertEqual(plan.skipped, 0)

        XCTAssertEqual(target.object(forKey: "showSendAndArchive") as? Bool, true)
        XCTAssertEqual(target.double(forKey: "fontScale"), 1.25)
        XCTAssertEqual(target.string(forKey: AppTheme.storageKey), "dark")
        XCTAssertEqual(target.object(forKey: "priorityWindowDays") as? Int, 30)
        XCTAssertEqual(target.object(forKey: TrackingPixels.defaultsKey) as? Bool, false)
        XCTAssertEqual(target.string(forKey: AIWritingPreferences.storageKey), "Be brief.")
        XCTAssertEqual(KeyBindings(defaults: target).key(for: .archive), "y")

        try targetDB.read { db in
            let snippet = try XCTUnwrap(Snippet.fetchOne(db))
            XCTAssertEqual(snippet.name, "Thanks")
            XCTAssertEqual(snippet.body, "Thanks, {name}!")
            XCTAssertTrue(snippet.movesToBcc)
            XCTAssertEqual(snippet.accountIds, ["a@x.com"])
            let view = try XCTUnwrap(SavedView.fetchOne(db))
            XCTAssertEqual(view.name, "Boss")
            XCTAssertTrue(view.unreadOnly)
            let chips = try JSONDecoder().decode(FilterChips.self, from: XCTUnwrap(view.chipsJSON))
            XCTAssertEqual(chips.fromEmailContains, "boss@")
            let book = try SignatureStore.load(db)
            XCTAssertEqual(book.signatures.map(\.body), ["Ann\n**Uni**"])
            // Stored under the account as signed in here.
            XCTAssertEqual(book.defaultSignature(use: .reply, accountId: "A@x.com", email: "A@x.com")?.name,
                           "Work")
        }

        // A second import changes nothing and adds no copies.
        let again = try targetDB.read { try SettingsBackup.plan(data, defaults: target, db: $0) }
        XCTAssertTrue(again.isEmpty)
    }

    func testSignaturesOfAccountsNotSignedInAreLeftOutAndCounted() throws {
        let (source, sourceDB) = try seedProfile()
        let data = try sourceDB.read { try SettingsBackup.export(defaults: source, db: $0) }
        let targetDB = try makeDB()
        let plan = try targetDB.read { try SettingsBackup.plan(data, defaults: self.makeDefaults(), db: $0) }
        XCTAssertTrue(plan.signatures.isEmpty)
        XCTAssertEqual(plan.signaturesWithoutAccount, 1)
        XCTAssertEqual(plan.snippets.count, 1)
        XCTAssertTrue(plan.summary.contains { $0.contains("sign in, then import again") })
    }

    /// DEC-348: an account's Chat notifications travel, for the accounts
    /// signed in here; a file without them (an earlier version) still reads.
    func testChatNotificationsTravelWithTheirAccount() throws {
        let source = try makeDB(accounts: ["a@x.com", "b@x.com", "c@x.com"])
        try source.write {
            for id in ["a@x.com", "b@x.com"] {
                try ChatNotificationSetting.set($0, accountId: id, on: true) { _ in }
            }
        }
        let data = try source.read { try SettingsBackup.export(defaults: self.makeDefaults(), db: $0) }
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("c@x.com"), "only accounts with a choice")
        let target = try makeDB(accounts: ["A@x.com", "c@x.com"])
        let plan = try target.read { try SettingsBackup.plan(data, defaults: self.makeDefaults(), db: $0) }
        XCTAssertFalse(plan.isEmpty)
        XCTAssertTrue(plan.summary.contains("Changes Chat notifications of 1 account."))
        XCTAssertTrue(plan.summary.contains { $0.contains("notification settings of 1 account not signed in") })
        try target.write { try SettingsBackup.applyNotifications(plan, db: $0) }
        let on = try target.read { try Account.fetchAll($0).filter(\.chatNotifications).map(\.id) }
        XCTAssertEqual(on, ["A@x.com"])
        XCTAssertTrue(try target.read { try SettingsBackup.plan(data, defaults: self.makeDefaults(), db: $0) }.isEmpty)

        var old = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        old["accountNotifications"] = nil
        let earlier = try JSONSerialization.data(withJSONObject: old)
        XCTAssertTrue(try target.read { try SettingsBackup.plan(earlier, defaults: self.makeDefaults(), db: $0) }.isEmpty)
    }

    /// The open panel offers a saved file: its type is the panels' type.
    func testASavedFileHasThePanelsType() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(UUID().uuidString).\(SettingsBackup.fileExtension)")
        try Data("{}".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let type = try XCTUnwrap(url.resourceValues(forKeys: [.contentTypeKey]).contentType)
        XCTAssertTrue(type.conforms(to: SettingsBackup.contentType))
    }

    func testASignatureDefaultAlreadyChosenHereStays() throws {
        let (source, sourceDB) = try seedProfile()
        let data = try sourceDB.read { try SettingsBackup.export(defaults: source, db: $0) }
        let targetDB = try makeDB(accounts: ["a@x.com"])
        try targetDB.write { db in
            let mine = try SignatureStore.insert(db, accountId: "a@x.com", name: "Mine", body: "M.")
            try SignatureStore.setDefault(db, accountId: "a@x.com", email: "a@x.com",
                                          use: .reply, choice: .signature(mine.id!))
        }
        _ = try importInto(data, defaults: makeDefaults(), db: targetDB)
        let book = try targetDB.read { try SignatureStore.load($0) }
        XCTAssertEqual(book.signatures.count, 2)
        XCTAssertEqual(book.defaultSignature(use: .reply, accountId: "a@x.com", email: "a@x.com")?.name, "Mine")
    }

    /// A padded file cannot hide a privacy change behind "and N more".
    func testPrivacyChangesAreAlwaysNamed() throws {
        var prefs = (0..<20).map { "\"accentColor\":\"x\($0)\"" }
        prefs = [prefs[0], #""blockTrackingPixels":false"#, #""appTheme":"junk""#,
                 #""badgeScope":"junk""#, #""autoClassifyEnabled":false"#,
                 #""ai.writingSuggestions":true"#, #""ai.suggestRepliesAutomatically":true"#,
                 #""ai.writeLikeMe":true"#, #""showFilterChip":false"#, #""askAI.modelIntelligenceFloor":"z""#,
                 #""calendarPanelShown":true"#, #""composePlainText":true"#,
                 #""composeSpellCheck":false"#]
        let json = #"{"format":"dreamail-settings","version":1,"preferences":{"#
            + prefs.joined(separator: ",") + #"},"snippets":[],"savedViews":[],"signatures":[]}"#
        let plan = try makeDB().read { try SettingsBackup.plan(self.file(json), defaults: self.makeDefaults(), db: $0) }
        XCTAssertEqual(plan.summary.first, "Changes " + ListFormatter.localizedString(byJoining: [
            "AI reading of your other sent messages", "AI writing suggestions", "automatic AI reply suggestions", "tracking-pixel blocking"]) + ".")
        XCTAssertTrue(plan.summary[1].hasPrefix("Also changes 9 settings"))
    }

    func testWriteLikeMeTravels() throws {
        let source = makeDefaults(), target = makeDefaults(), q = try makeDB()
        source.set(true, forKey: WritingStyle.settingKey)
        _ = try importInto(try q.read { try SettingsBackup.export(defaults: source, db: $0) },
                           defaults: target, db: q)
        XCTAssertEqual(target.object(forKey: WritingStyle.settingKey) as? Bool, true)
    }

    /// The automatic start of suggested replies travels; the older key (on by
    /// default) in a file saved before #694 is skipped, never carried over.
    func testSuggestRepliesAutomaticallyTravelsAndTheOlderKeyDoesNot() throws {
        let source = makeDefaults()
        source.set(true, forKey: SuggestedReplies.automaticKey)
        let q = try makeDB()
        let target = makeDefaults()
        _ = try importInto(try q.read { try SettingsBackup.export(defaults: source, db: $0) },
                           defaults: target, db: q)
        XCTAssertEqual(target.object(forKey: SuggestedReplies.automaticKey) as? Bool, true)

        let old = #"{"format":"dreamail-settings","version":1,"preferences":{"composeSuggestReplies":true},"#
            + #""snippets":[],"savedViews":[],"signatures":[]}"#
        let plan = try q.read { try SettingsBackup.plan(self.file(old), defaults: self.makeDefaults(), db: $0) }
        XCTAssertTrue(plan.isEmpty)
        XCTAssertEqual(plan.skipped, 1)
    }

    // MARK: - Secrets

    func testNoSecretEverReachesTheFile() throws {
        let (defaults, q) = try seedProfile()
        let marker = "SECRET-7f3a"
        // The names the app uses for its Keychain items and secret settings,
        // seeded in the defaults too, in case any were ever read from there.
        let secretKeys = ["oauth.clientSecret", "oauth.clientID", "refreshToken.a@x.com", "db.key",
                          "mcp.token", "llm.providers", LLMProviderStore.keychainKey(for: UUID()),
                          LLMProviderStore.oauthKeychainKey(for: UUID()), "ollama.url",
                          SMTPSendAuthorization.keychainKey(accountId: "a@x.com"), "pgp.secretKey",
                          // DEC-270: an address's SMTP password, and its server list.
                          ExternalSenders.passwordKey(accountId: "a@x.com", sender: ExternalSender(
                              email: "a@uni.example", displayName: "", host: "smtp.uni.example", port: 587,
                              security: .startTLS, username: "a")),
                          ExternalSenders.defaultsKey(accountId: "a@x.com"),
                          SenderImpersonation.looksSafeKey, "recentSearches"]
        for key in secretKeys {
            defaults.set(marker, forKey: key)
            XCTAssertNil(SettingsBackup.preferences[key], key)
        }
        // No allow-listed name looks like a secret.
        for key in SettingsBackup.preferences.keys {
            for word in ["token", "secret", "password", "oauth", "keychain", "llm.", "mcp.", "pgp", "ollama"] {
                XCTAssertFalse(key.lowercased().contains(word), "\(key) is allow-listed")
            }
        }
        try q.write { db in
            // Rows outside the allow-listed tables never travel.
            try db.execute(sql: "INSERT INTO vipSender (email) VALUES (?)", arguments: [marker + "@x.com"])
            try db.execute(sql: "UPDATE account SET senderName = ?", arguments: [marker])
        }
        let data = try q.read { try SettingsBackup.export(defaults: defaults, db: $0) }
        let text = try XCTUnwrap(String(data: data, encoding: .utf8))
        XCTAssertFalse(text.contains(marker))
        // The file is DreaMail's format only.
        let top = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(Set(top.keys), ["format", "version", "preferences", "snippets", "savedViews", "signatures",
                                      "accountNotifications"])
    }

    // MARK: - Bad files change nothing

    private func assertChangesNothing(_ data: Data, error expected: SettingsBackup.ImportError,
                                      file: StaticString = #filePath, line: UInt = #line) throws {
        let (defaults, q) = try seedProfile()
        let before = defaults.dictionaryRepresentation().description
        let rows = try q.read { try Int.fetchOne($0, sql: "SELECT (SELECT COUNT(*) FROM snippet) + (SELECT COUNT(*) FROM savedView) + (SELECT COUNT(*) FROM signature)") }
        XCTAssertThrowsError(try q.read { try SettingsBackup.plan(data, defaults: defaults, db: $0) },
                             file: file, line: line) { error in
            XCTAssertEqual(error as? SettingsBackup.ImportError, expected, file: file, line: line)
        }
        XCTAssertEqual(defaults.dictionaryRepresentation().description, before, file: file, line: line)
        XCTAssertEqual(try q.read { try Int.fetchOne($0, sql: "SELECT (SELECT COUNT(*) FROM snippet) + (SELECT COUNT(*) FROM savedView) + (SELECT COUNT(*) FROM signature)") },
                       rows, file: file, line: line)
    }

    private func file(_ json: String) -> Data { Data(json.utf8) }

    func testInvalidTamperedAndNewerFilesChangeNothing() throws {
        try assertChangesNothing(file("not json"), error: .notASettingsFile)
        try assertChangesNothing(file(#"{"format":"other","version":1}"#), error: .notASettingsFile)
        try assertChangesNothing(file(#"{"format":"dreamail-settings","version":2,"preferences":{}}"#),
                                 error: .otherVersion)
        try assertChangesNothing(file(#"{"format":"dreamail-settings","version":0}"#), error: .otherVersion)
        // Right header, broken body (a list that is not a list).
        try assertChangesNothing(file(#"{"format":"dreamail-settings","version":1,"preferences":{},"snippets":7,"savedViews":[],"signatures":[]}"#),
                                 error: .notASettingsFile)
        try assertChangesNothing(Data(count: SettingsBackup.maxFileSize + 1), error: .tooLarge)
    }

    func testUnknownKeysAndInvalidValuesAreSkipped() throws {
        let defaults = makeDefaults()
        let q = try makeDB(accounts: ["a@x.com"])
        let json = """
        {"format":"dreamail-settings","version":1,
         "preferences":{"appTheme":"dark","oauth.clientSecret":"x","mcp.enabled":true,
                        "fontScale":"big","priorityWindowDays":-5,"priorityMaxCount":2.5,
                        "showSendAndArchive":1,"keyBindings":["a"]},
         "snippets":[{"name":"Ok","body":"Hi"},{"body":"no name"},42],
         "savedViews":[{"name":"Broken","unreadOnly":false,"starredOnly":false,"hasAttachmentOnly":false,
                       "senderContains":"","showArchived":false,"excludePromotions":false,
                       "chipsJSON":"bm90IGNoaXBz"}],
         "signatures":[{"account":"a@x.com","name":"S","body":""}]}
        """
        let plan = try importInto(file(json), defaults: defaults, db: q)
        XCTAssertEqual(Array(plan.preferences.keys), ["appTheme"])
        XCTAssertEqual(defaults.string(forKey: AppTheme.storageKey), "dark")
        XCTAssertNil(defaults.object(forKey: "oauth.clientSecret"))
        XCTAssertNil(defaults.object(forKey: "mcp.enabled"))
        XCTAssertNil(defaults.object(forKey: "priorityWindowDays"))
        // 7 bad preferences, 2 unreadable snippets, 1 view, 1 empty signature.
        XCTAssertEqual(plan.skipped, 11)
        try q.read { db in
            XCTAssertEqual(try String.fetchAll(db, sql: "SELECT name FROM snippet"), ["Ok"])
            XCTAssertEqual(try SavedView.fetchCount(db), 0)
            XCTAssertEqual(try SignatureRecord.fetchCount(db), 0)
        }
    }

    /// Cancelling the confirmation applies nothing: the plan alone writes nothing.
    func testPlanningAloneWritesNothing() throws {
        let (source, sourceDB) = try seedProfile()
        let data = try sourceDB.read { try SettingsBackup.export(defaults: source, db: $0) }
        let target = makeDefaults()
        let targetDB = try makeDB(accounts: ["a@x.com"])
        let plan = try targetDB.read { try SettingsBackup.plan(data, defaults: target, db: $0) }
        XCTAssertFalse(plan.isEmpty)
        XCTAssertTrue(SettingsBackup.preferences.keys.allSatisfy { target.persistentDomain(forName: self.suites.last!)?[$0] == nil })
        XCTAssertEqual(try targetDB.read { try Snippet.fetchCount($0) }, 0)
    }
}
