import Foundation

/// After a save, Gmail on the web lets the browser keep the download and
/// opens no Finder window. "Show saved files in Finder" (off by default)
/// brings the old reveal back.
enum SavedFileReveal {
    static let settingKey = "showSavedFilesInFinder"

    static func notice(forFile name: String) -> String { "Saved “\(name)”" }
}
