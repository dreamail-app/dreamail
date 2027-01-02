import Foundation
import GRDB
import UniformTypeIdentifiers

/// Settings → General → Export / Import settings (#499, DEC-243): one
/// `.dreamail-settings` JSON file with DreaMail's own preferences, on the
/// allow-list below, plus the local snippets, saved views and signatures, and
/// each account's Chat notifications.
/// Never in it: tokens, the Google client secret, AI provider keys and
/// endpoints, encryption keys, mail, caches or any other table. The import
/// reads and checks the whole file before it writes anything.
enum SettingsBackup {
    static let fileExtension = "dreamail-settings"
    static let format = "dreamail-settings"
    static let version = 1
    /// The type macOS gives a file with this extension, so the panels offer
    /// only these. Not `conformingTo: .json`: that is another dynamic type,
    /// and the open panel would grey the files out.
    static let contentType = UTType(filenameExtension: fileExtension) ?? .json
    /// A real file is well under 1 MB; anything larger is refused unread.
    static let maxFileSize = 8 << 20
    static let maxEntries = 2_000
    static let maxTextLength = 100_000
    static let maxNameLength = 200

    enum Kind: Equatable {
        case bool
        case int(ClosedRange<Int>)
        case double(ClosedRange<Double>)
        case string(maxLength: Int)
        /// Stored as the JSON bytes of `[String: String]` (shortcut overrides).
        case stringMap
    }

    /// The preferences that travel, by key. Left out on purpose: anything
    /// per account (accounts are signed in again), secrets, AI providers and
    /// Ollama (endpoints a file must not set), MCP, "looks safe" senders,
    /// and state such as the open Settings pane or recent searches.
    /// Literal keys belong to app/UI types the unit tests do not compile.
    static let preferences: [String: Kind] = {
        let short = Kind.string(maxLength: 200)
        let width = Kind.double(0...10_000)
        var p: [String: Kind] = [:]
        // General
        p["showSendAndArchive"] = .bool
        p[SavedFileReveal.settingKey] = .bool
        // Not the download folder's bookmark: it opens a folder on this Mac only.
        p[DownloadFolder.askKey] = .bool
        p[MailCheckFrequency.storageKey] = short
        // Appearance and reading
        p["fontScale"] = .double(0.5...3)
        p[AppTheme.storageKey] = short
        p[AccentPreference.storageKey] = short
        p[ListDensity.storageKey] = short
        p[SidebarDensity.storageKey] = short
        p[ImportanceMarkers.markersKey] = .bool
        p[ImportanceMarkers.indicatorsKey] = .bool
        p[ThreadOpenStyle.storageKey] = short
        p[MarkReadDelay.storageKey] = short
        p[RemoteImagePolicy.defaultsKey] = short
        p[TrackingPixels.defaultsKey] = .bool
        p[SenderLogoSettings.defaultsKey] = .bool
        p[ChatLinkPreviews.enabledKey] = .bool
        p[ChatSound.enabledKey] = .bool
        p[ChatSound.nameKey] = short
        p[UnifiedInbox.enabledKey] = .bool
        p[AccountRailMetrics.showAddAccountKey] = .bool
        p["priorityMode"] = short
        p["vipAlwaysPins"] = .bool
        p["priorityWindowDays"] = .int(0...3_650)
        p["priorityMaxCount"] = .int(0...1_000)
        p["groupBy"] = short
        p["showFilterChip"] = .bool
        p["showCategoryChip"] = .bool
        // Notifications and badges
        p["badgeScope"] = short
        p[NotificationStyle.storageKey] = short
        p[NotchDisplays.storageKey] = short
        p[NotchPillDuration.storageKey] = short
        p[MenuBarContent.storageKey] = .bool
        p[NotificationActions.autoCopyKey] = .bool
        p[NotificationActions.deleteAfterCopyKey] = .bool
        // Compose
        p["composePlainText"] = .bool
        p["composeDefaultFullScreen"] = .bool
        p[ComposeToolbarVisibility.storageKey] = .string(maxLength: 2_000)
        p[ComposeToolbarVisibility.orderKey] = .string(maxLength: 2_000)
        p[ComposeSpellCheck.spellingKey] = .bool
        p[ComposeSpellCheck.grammarKey] = .bool
        p[ComposeSpellLanguages.storageKey] = .string(maxLength: 2_000)
        p[GreetingAutocomplete.settingKey] = .bool
        // Encryption: how passphrases are remembered, never a passphrase
        p["rememberPassphraseDuration"] = short
        p["forgetPassphraseOnLockOrSleep"] = .bool
        // Keyboard shortcuts
        p[KeyBindings.defaultsKey] = .stringMap
        // AI preferences (not providers, models or keys)
        p[AITriage.autoClassifyKey] = .bool
        p[SuggestedReplies.automaticKey] = .bool
        p[InlineSuggestions.settingKey] = .bool
        p[WritingStyle.settingKey] = .bool
        p[AIWritingPreferences.storageKey] = .string(maxLength: AIWritingPreferences.characterLimit)
        p[ThreadSummaryPolicy.autoSummarizeKey] = .bool
        p[AskAIModelMenu.floorKey] = short
        // Layout
        p["sidebarHidden"] = .bool
        p["readingPaneHidden"] = .bool
        p["splitSidebarWidth"] = width
        p["splitListWidth"] = width
        p[SidebarDisclosure.moreKey] = .bool
        p[CalendarPanelLayout.shownKey] = .bool
        p[CalendarPanelLayout.widthKey] = width
        return p
    }()

    /// Preferences the confirmation always names, in words.
    static let notable: [String: String] = [
        TrackingPixels.defaultsKey: "tracking-pixel blocking",
        RemoteImagePolicy.defaultsKey: "when images from the web load",
        NotificationActions.autoCopyKey: "automatic copying of codes",
        NotificationActions.deleteAfterCopyKey: "deleting code mails after copying",
        KeyBindings.defaultsKey: "keyboard shortcuts",
        AIWritingPreferences.storageKey: "AI writing instructions",
        SuggestedReplies.automaticKey: "automatic AI reply suggestions",
        InlineSuggestions.settingKey: "AI writing suggestions",
        WritingStyle.settingKey: "AI reading of your other sent messages",
        "rememberPassphraseDuration": "how long passphrases are remembered",
        "forgetPassphraseOnLockOrSleep": "forgetting passphrases when the Mac locks or sleeps",
    ]

    /// One preference value as written in the file.
    enum Value: Codable, Equatable {
        case bool(Bool)
        case number(Double)
        case string(String)
        case map([String: String])
        /// Anything else: always skipped.
        case other

        init(from decoder: Decoder) throws {
            let c = try decoder.singleValueContainer()
            if let b = try? c.decode(Bool.self) { self = .bool(b) }
            else if let d = try? c.decode(Double.self) { self = .number(d) }
            else if let s = try? c.decode(String.self) { self = .string(s) }
            else if let m = try? c.decode([String: String].self) { self = .map(m) }
            else { self = .other }
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.singleValueContainer()
            switch self {
            case .bool(let b): try c.encode(b)
            // Whole numbers as integers, so the file reads "7", not "7.0".
            case .number(let d): if let i = Int(exactly: d) { try c.encode(i) } else { try c.encode(d) }
            case .string(let s): try c.encode(s)
            case .map(let m): try c.encode(m)
            case .other: try c.encodeNil()
            }
        }
    }

    /// One entry of a list; nil when it could not be read (then skipped).
    struct Lossy<T: Codable>: Codable {
        var value: T?
        init(_ value: T) { self.value = value }
        init(from decoder: Decoder) throws { value = try? T(from: decoder) }
        func encode(to encoder: Encoder) throws { try value.encode(to: encoder) }
    }

    struct Signature: Codable, Equatable {
        var account: String
        var name: String
        var body: String
        var html: String?
        /// The sending addresses and uses (`SignatureUse`) it is the default of.
        var defaultFor: [Default] = []

        struct Default: Codable, Equatable {
            var address: String
            var use: String
        }
    }

    /// One account's notification choices that are not the default.
    struct AccountNotifications: Codable, Equatable {
        var account: String
        var chatNotifications: Bool?
    }

    private struct Header: Decodable {
        var format: String
        var version: Int
    }

    struct File: Codable {
        var format = SettingsBackup.format
        var version = SettingsBackup.version
        var preferences: [String: Value]
        var snippets: [Lossy<SnippetImport.Item>]
        var savedViews: [Lossy<SavedView>]
        var signatures: [Lossy<Signature>]
        /// Nil in files of earlier versions.
        var accountNotifications: [Lossy<AccountNotifications>]?
    }

    enum ImportError: LocalizedError, Equatable {
        case tooLarge, notASettingsFile, otherVersion

        var errorDescription: String? {
            switch self {
            case .tooLarge:
                return "This file is too large to be a DreaMail settings file. Nothing was changed."
            case .notASettingsFile:
                return "This isn’t a DreaMail settings file, or it is damaged. Nothing was changed."
            case .otherVersion:
                return "This file comes from another version of DreaMail. Nothing was changed."
            }
        }
    }

    // MARK: - Export

    static func export(defaults: UserDefaults, db: Database) throws -> Data {
        var prefs: [String: Value] = [:]
        for (key, kind) in preferences {
            // Only what an import would take back (types and limits).
            if let value = defaults.object(forKey: key).flatMap({ value(of: $0, as: kind) }),
               storedValue(value, as: kind) != nil {
                prefs[key] = value
            }
        }
        let snippets = try Snippet.order(Column("name")).fetchAll(db).map {
            Lossy(SnippetImport.Item(name: $0.name, body: $0.body, movesToBcc: $0.movesToBcc,
                                     accountIds: $0.accountIds.isEmpty ? nil : $0.accountIds))
        }
        let views = try SavedView.order(Column("name")).fetchAll(db).map { view -> Lossy<SavedView> in
            var v = view
            v.id = nil
            return Lossy(v)
        }
        let book = try SignatureStore.load(db)
        let signatures = book.signatures.map { s in
            Lossy(Signature(
                account: s.accountId, name: s.name, body: s.body, html: s.html,
                defaultFor: book.defaults.filter { $0.signatureId == s.id }
                    .map { Signature.Default(address: $0.sendAsEmail, use: $0.use) }))
        }
        let notifications = try Account.order(Column("id")).fetchAll(db).filter(\.chatNotifications).map {
            Lossy(AccountNotifications(account: $0.id, chatNotifications: true))
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(File(preferences: prefs, snippets: snippets,
                                       savedViews: views, signatures: signatures,
                                       accountNotifications: notifications))
    }

    /// A stored preference as the file writes it; nil for a value of
    /// another type (e.g. a launch argument's string for a switch).
    static func value(of object: Any, as kind: Kind) -> Value? {
        switch kind {
        case .bool:
            guard let n = object as? NSNumber, CFGetTypeID(n) == CFBooleanGetTypeID() else { return nil }
            return .bool(n.boolValue)
        case .int, .double:
            guard let n = object as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() else { return nil }
            return .number(n.doubleValue)
        case .string:
            return (object as? String).map(Value.string)
        case .stringMap:
            return (object as? Data)
                .flatMap { try? JSONDecoder().decode([String: String].self, from: $0) }
                .map(Value.map)
        }
    }

    /// The value to store for `value` read from a file, or nil when it is
    /// the wrong type or out of bounds (then skipped).
    static func storedValue(_ value: Value, as kind: Kind) -> Any? {
        switch (kind, value) {
        case (.bool, .bool(let b)):
            return b
        case (.int(let range), .number(let d)):
            guard let i = Int(exactly: d), range.contains(i) else { return nil }
            return i
        case (.double(let range), .number(let d)):
            return d.isFinite && range.contains(d) ? d : nil
        case (.string(let max), .string(let s)):
            return s.count <= max ? s : nil
        case (.stringMap, .map(let m)):
            guard m.count <= 500, m.allSatisfy({ $0.key.count <= 100 && $0.value.count <= 100 })
            else { return nil }
            return try? JSONEncoder().encode(m)
        default:
            return nil
        }
    }

    // MARK: - Import

    struct PlannedSignature {
        var account: String
        var name: String
        var body: String
        var html: String?
        var defaults: [(address: String, use: SignatureUse)]
    }

    /// What an import will change, checked and ready to write.
    struct Plan {
        /// Only preferences whose value differs from this Mac's.
        var preferences: [String: Any] = [:]
        var snippets: [SnippetImport.Item] = []
        var savedViews: [SavedView] = []
        var signatures: [PlannedSignature] = []
        /// Only what differs from this Mac's, under the account as signed in here.
        var accountNotifications: [AccountNotifications] = []
        var notificationsWithoutAccount = 0
        /// Signatures of accounts not signed in here.
        var signaturesWithoutAccount = 0
        /// Unknown keys and entries DreaMail cannot read or keep.
        var skipped = 0

        var isEmpty: Bool {
            preferences.isEmpty && snippets.isEmpty && savedViews.isEmpty && signatures.isEmpty
                && accountNotifications.isEmpty
        }

        /// The lines the confirmation shows.
        var summary: [String] {
            var lines: [String] = []
            // Named on their own line, never hidden in "and N more": a file
            // from someone else could weaken privacy or remap keys.
            let notable = preferences.keys.compactMap { SettingsBackup.notable[$0] }.sorted()
            if !notable.isEmpty {
                lines.append("Changes " + ListFormatter.localizedString(byJoining: notable) + ".")
            }
            let keys = preferences.keys.filter { SettingsBackup.notable[$0] == nil }.sorted()
            if !keys.isEmpty {
                let shown = keys.prefix(8).joined(separator: ", ")
                let more = keys.count > 8 ? " and \(keys.count - 8) more" : ""
                lines.append("\(notable.isEmpty ? "Changes" : "Also changes") \(count(keys.count, "setting")): \(shown)\(more).")
            }
            let added = [(snippets.count, "snippet"), (savedViews.count, "saved view"),
                         (signatures.count, "signature")]
                .filter { $0.0 > 0 }.map { count($0.0, $0.1) }
            if !added.isEmpty {
                lines.append("Adds " + ListFormatter.localizedString(byJoining: added) + ".")
            }
            if !accountNotifications.isEmpty {
                lines.append("Changes Chat notifications of \(count(accountNotifications.count, "account")).")
            }
            if notificationsWithoutAccount > 0 {
                lines.append("Leaves out the notification settings of \(count(notificationsWithoutAccount, "account")) "
                             + "not signed in here: sign in, then import again.")
            }
            if signaturesWithoutAccount > 0 {
                lines.append("Leaves out \(count(signaturesWithoutAccount, "signature")) of accounts "
                             + "not signed in here: sign in, then import again.")
            }
            if skipped > 0 {
                lines.append("Skips \(count(skipped, "entry", plural: "entries")) DreaMail can’t use.")
            }
            lines.append("Accounts, passwords and keys aren’t in the file: sign in to each account again.")
            return lines
        }

        private func count(_ n: Int, _ noun: String, plural: String? = nil) -> String {
            "\(n) " + (n == 1 ? noun : plural ?? noun + "s")
        }
    }

    /// Reads and checks a whole file against this Mac's settings. Writes
    /// nothing: a file it throws for, or a plan never applied, changes nothing.
    static func plan(_ data: Data, defaults: UserDefaults, db: Database) throws -> Plan {
        guard data.count <= maxFileSize else { throw ImportError.tooLarge }
        let decoder = JSONDecoder()
        guard let header = try? decoder.decode(Header.self, from: data),
              header.format == format else { throw ImportError.notASettingsFile }
        guard header.version == version else { throw ImportError.otherVersion }
        guard let file = try? decoder.decode(File.self, from: data) else {
            throw ImportError.notASettingsFile
        }
        guard file.preferences.count <= maxEntries, file.snippets.count <= maxEntries,
              file.savedViews.count <= maxEntries, file.signatures.count <= maxEntries,
              (file.accountNotifications?.count ?? 0) <= maxEntries else {
            throw ImportError.tooLarge
        }
        var plan = Plan()

        for (key, value) in file.preferences {
            guard let kind = preferences[key], let stored = storedValue(value, as: kind) else {
                plan.skipped += 1
                continue
            }
            let current = defaults.object(forKey: key).flatMap { Self.value(of: $0, as: kind) }
            if current != value { plan.preferences[key] = stored }
        }

        let snippets = file.snippets.compactMap(\.value).filter {
            $0.name.count <= maxNameLength && $0.body.count <= maxTextLength
                && ($0.accountIds?.count ?? 0) <= 100
                && ($0.accountIds ?? []).allSatisfy { $0.count <= 320 }
        }
        plan.skipped += file.snippets.count - snippets.count
        // Same rule as Settings → Snippets → Import: a name already here stays.
        plan.snippets = SnippetImport.plan(
            snippets, existingNames: try String.fetchAll(db, sql: "SELECT name FROM snippet"))

        var viewNames = Set(try String.fetchAll(db, sql: "SELECT name FROM savedView")
            .map { $0.lowercased() })
        for entry in file.savedViews {
            guard var view = entry.value, isUsable(view) else {
                plan.skipped += 1
                continue
            }
            view.id = nil
            guard viewNames.insert(view.name.lowercased()).inserted else { continue }
            plan.savedViews.append(view)
        }

        let accounts = try String.fetchAll(db, sql: "SELECT id FROM account")
        var signatureKeys = Set(try SignatureRecord.fetchAll(db)
            .map { "\($0.accountId.lowercased())\n\($0.name.lowercased())" })
        for entry in file.signatures {
            guard let s = entry.value, (s.html?.count ?? 0) <= maxTextLength,
                  s.defaultFor.count <= 100,
                  let clean = try? SignatureStore.normalized(name: s.name, body: s.body) else {
                plan.skipped += 1
                continue
            }
            guard let account = accounts.first(where: {
                $0.caseInsensitiveCompare(s.account) == .orderedSame
            }) else {
                plan.signaturesWithoutAccount += 1
                continue
            }
            guard signatureKeys.insert("\(account.lowercased())\n\(clean.name.lowercased())")
                .inserted else { continue }
            let uses = s.defaultFor.compactMap { d -> (address: String, use: SignatureUse)? in
                guard let use = SignatureUse(rawValue: d.use), d.address.contains("@"),
                      d.address.count <= 320 else { return nil }
                return (d.address, use)
            }
            plan.signatures.append(PlannedSignature(account: account, name: clean.name,
                                                    body: clean.body, html: s.html,
                                                    defaults: uses))
        }

        let here = try Account.fetchAll(db)
        for entry in file.accountNotifications ?? [] {
            guard var item = entry.value else {
                plan.skipped += 1
                continue
            }
            guard let account = here.first(where: {
                $0.id.caseInsensitiveCompare(item.account) == .orderedSame
            }) else {
                plan.notificationsWithoutAccount += 1
                continue
            }
            item.account = account.id
            if item.chatNotifications == account.chatNotifications { item.chatNotifications = nil }
            if item.chatNotifications != nil { plan.accountNotifications.append(item) }
        }
        return plan
    }

    /// A saved view the app can show: a name, bounded text, and filters it
    /// can read back.
    private static func isUsable(_ view: SavedView) -> Bool {
        let texts = [view.name, view.accountId ?? "", view.labelId ?? "", view.senderContains,
                     view.category ?? ""]
        guard !view.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              view.name.count <= maxNameLength,
              texts.allSatisfy({ $0.count <= 1_000 }) else { return false }
        guard let chips = view.chipsJSON else { return true }
        return chips.count <= 64 << 10
            && (try? JSONDecoder().decode(FilterChips.self, from: chips)) != nil
    }

    /// Writes the plan's rows. Call inside one write transaction, before
    /// `applyPreferences`, so a failure leaves both untouched.
    static func applyRows(_ plan: Plan, db: Database) throws {
        for item in plan.snippets {
            var row = Snippet(id: nil, name: item.name.trimmingCharacters(in: .whitespaces),
                              body: item.body, movesToBcc: item.movesToBcc ?? false)
            row.accountIds = item.accountIds ?? []
            try row.insert(db)
        }
        for view in plan.savedViews {
            let row = view
            try row.insert(db)
        }
        for s in plan.signatures {
            let row = try SignatureStore.insert(db, accountId: s.account, name: s.name,
                                                body: s.body, html: s.html)
            guard let id = row.id else { continue }
            // A default already chosen on this Mac stays.
            for d in s.defaults where try SignatureDefaultRecord.filter(
                Column("accountId") == s.account && Column("sendAsEmail") == d.address.lowercased()
                    && Column("use") == d.use.rawValue).fetchCount(db) == 0 {
                try SignatureStore.setDefault(db, accountId: s.account, email: d.address,
                                              use: d.use, choice: .signature(id))
            }
        }
    }

    /// `withdraw`: an account whose Chat notifications go off.
    static func applyNotifications(_ plan: Plan, db: Database, withdraw: (String) -> Void = { _ in }) throws {
        for item in plan.accountNotifications {
            if let on = item.chatNotifications {
                try ChatNotificationSetting.set(db, accountId: item.account, on: on, withdraw: withdraw)
            }
        }
    }

    static func applyPreferences(_ plan: Plan, defaults: UserDefaults) {
        for (key, value) in plan.preferences {
            defaults.set(value, forKey: key)
        }
    }
}
