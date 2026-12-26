import Foundation

/// After a save, Gmail on the web lets the browser keep the download and
/// opens no Finder window. "Show saved files in Finder" (off by default)
/// brings the old reveal back; off, the notice offers "Show in Finder".
enum SavedFileReveal {
    static let settingKey = "showSavedFilesInFinder"

    static func notice(forFile url: URL) -> String {
        "Saved “\(url.lastPathComponent)” to \(DownloadFolder.displayName(of: url.deletingLastPathComponent()))"
    }
}

/// The one button a notice toast may carry.
struct NoticeAction {
    let title: String
    /// `UnblockOffer.threadIds`, when the button is "Unblock".
    var unblockThreadIds: Set<String> = []
    var offersUnblock: Bool { !unblockThreadIds.isEmpty }
    let run: () -> Void
}
