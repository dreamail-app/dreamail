import Foundation
import GRDB

/// Settings → General → Export / Import settings (`SettingsBackup`).
extension MailStore {
    func exportSettings() throws -> Data {
        try db.read { try SettingsBackup.export(defaults: .standard, db: $0) }
    }

    /// Reads and checks a picked file. Writes nothing.
    func planSettingsImport(from url: URL) throws -> SettingsBackup.Plan {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        // Refused unread when far too large (the plan checks the bytes again).
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size <= SettingsBackup.maxFileSize else { throw SettingsBackup.ImportError.tooLarge }
        let data = try Data(contentsOf: url)
        return try db.read { try SettingsBackup.plan(data, defaults: .standard, db: $0) }
    }

    /// Rows in one transaction first, then the preferences: a failed write
    /// changes nothing.
    func applySettingsImport(_ plan: SettingsBackup.Plan) throws {
        guard cacheAcceptsWrites(silent: true) else { throw SignatureWriteError.readOnly }
        try db.write {
            try SettingsBackup.applyRows(plan, db: $0)
            try SettingsBackup.applyNotifications(plan, db: $0) {
                Notifier.removeNotifications(forAccount: $0, kinds: [.chat])
            }
        }
        reloadAccounts()
        SettingsBackup.applyPreferences(plan, defaults: .standard)
        // What is read once at launch rather than watched.
        keyBindings.reload()
        unifiedInboxEnabled = UnifiedInbox.isEnabled()
        reloadSnippets()
        reloadSavedViews()
        reloadSignatures()
        // What Settings does on change, which is not on screen here.
        AppTheme.apply(.from(raw: UserDefaults.standard.string(forKey: AppTheme.storageKey) ?? ""))
        refreshBadge()
        refreshMenuBar()
        releaseMemoryUnderPressure()
    }
}
