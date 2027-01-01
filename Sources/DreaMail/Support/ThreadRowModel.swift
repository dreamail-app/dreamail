import Foundation

/// Pre-resolved label chip so rows don't hit `MailStore` during body eval:
/// the label's name and its display colors (Gmail's, or the local pick).
struct ThreadRowLabelChip: Equatable {
    let name: String
    let colors: LabelColors
}

/// The account of a row, in a list that mixes accounts: the name and color
/// it has everywhere else (`AccountLabelColor`).
struct ThreadRowAccountMark: Equatable {
    let name: String
    let hex: String

    /// Account id → mark; empty with fewer than two accounts, where there is
    /// nothing to tell apart. Accounts that share a name show their address.
    static func marks(_ accounts: [Account]) -> [String: ThreadRowAccountMark] {
        guard accounts.count > 1 else { return [:] }
        let uses = Dictionary(accounts.map { (AccountLabelColor.title($0).lowercased(), 1) },
                              uniquingKeysWith: +)
        return Dictionary(uniqueKeysWithValues: accounts.map { account in
            let title = AccountLabelColor.title(account)
            return (account.id, ThreadRowAccountMark(
                name: uses[title.lowercased()] == 1 ? title : account.id,
                hex: AccountLabelColor.resolvedHex(stored: account.labelColor, accountId: account.id)))
        })
    }
}

/// Row strings computed once per layout pass (see `recomputeLayout`), not
/// per row body: HTML-entity decoding of subject/snippet, the sorted label
/// chips, and the VoiceOver label (which formats the date).
struct ThreadRowDisplay: Equatable {
    let subject: String
    let snippet: String
    /// Padlock and label: only with the build switch on.
    let isEncrypted: Bool
    /// The snippet is the "Encrypted message" stand-in: shown in italics.
    let snippetIsEncrypted: Bool
    /// The seal's text ("Latest message body signed by …") when the newest
    /// message's verified reading is the green "Body signed by …"
    /// (`PGPCenter.listSeals`); nil otherwise. Never with the padlock.
    let signedText: String?
    var isSigned: Bool { signedText != nil }
    let accessibilityLabel: String
    /// The sender column, addresses as shown (`LinkHoverLabel.displayAddress`).
    let participants: String
    let labels: [ThreadRowLabelChip]
    /// Only in a list that mixes accounts; nil elsewhere.
    let account: ThreadRowAccountMark?

    /// `seals`: the messages whose verified reading earns the seal
    /// (`PGPCenter.listSeals`); the row takes it only for its newest one.
    init(thread: MailThread, labels: [ThreadRowLabelChip], seals: [PGPCenter.ListSealKey: String] = [:],
         account: ThreadRowAccountMark? = nil) {
        subject = thread.subject.isEmpty ? "(no subject)" : thread.subject.decodingHTMLEntities()
        snippet = thread.snippet.decodingHTMLEntities()
        isEncrypted = PGPFeatures.isEnabled && thread.isEncrypted
        snippetIsEncrypted = isEncrypted && thread.snippet == Message.encryptedSnippet
        signedText = PGPDisplay.listSealText(for: thread, seals: seals)
        self.labels = labels
        self.account = account
        participants = LinkHoverLabel.displayAddress(
            thread.participants.isEmpty ? thread.fromDisplay : thread.participants)
        var parts = [thread.isUnread ? "Unread" : "Read", participants,
                     thread.subject.isEmpty ? "No subject" : thread.subject]
        parts.append(thread.messageCount == 1
            ? "1 message" : "\(thread.messageCount) messages")
        if thread.hasAttachment { parts.append("Has attachment") }
        if isEncrypted { parts.append("Encrypted") }
        if let signedText { parts.append(signedText) }
        if thread.isStarred { parts.append("Starred") }
        if thread.isImportant { parts.append("Important") }
        if thread.reminderAt != nil { parts.append("Reminder set") }
        if let account { parts.append("Account \(account.name)") }
        // Captures "today" at layout time; the list recomputes on
        // NSCalendarDayChanged, same as its date sections.
        parts.append(thread.lastDate.formatted(thread.lastDate.threadListFormat))
        accessibilityLabel = parts.joined(separator: ", ")
    }
}

/// Display + focus snapshot for one list row. Equatable so key-repeat can
/// skip body rebuilds for rows whose focus/check/content did not change.
struct ThreadRowModel: Equatable {
    let thread: MailThread
    /// Set by `FocusedThreadRow`, the only place that reads list focus.
    var isFocused: Bool
    let isChecked: Bool
    let category: String?
    let display: ThreadRowDisplay

    var userLabels: [ThreadRowLabelChip] { display.labels }
}
