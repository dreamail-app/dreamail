import Foundation

/// Where a downloaded attachment goes without a save panel (#552, DEC-257):
/// Downloads, as Gmail in a browser with default settings, or a folder the
/// user chose, kept as an app-scoped security bookmark. The bookmark works
/// on this Mac only, so the settings backup leaves it out; "Ask where to
/// save each file" travels.
enum DownloadFolder {
    static let askKey = "askWhereToSaveAttachments"
    static let bookmarkKey = "downloadFolderBookmark"
    static let maxFilenameBytes = SafeFilename.maxBytes

    /// The user's real Downloads. In the sandbox `.downloadsDirectory` is the
    /// container's link to it; Finder should show the real folder.
    static var downloads: URL {
        if let entry = getpwuid(getuid()), let home = entry.pointee.pw_dir {
            return URL(fileURLWithPath: String(cString: home), isDirectory: true)
                .appendingPathComponent("Downloads", isDirectory: true)
        }
        return FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
    }

    /// The UI-test build never writes to the real Downloads: a folder in its
    /// own container stands in, emptied once per launch.
    static func uiTestFolder(environment: [String: String], bundleIdentifier: String?) -> URL? {
        guard UITestIdentity.allowsStateReset(environment: environment,
                                              bundleIdentifier: bundleIdentifier) else { return nil }
        return FileManager.default.temporaryDirectory
            .appendingPathComponent("UITestDownloads", isDirectory: true)
    }

    struct Resolution: Equatable {
        let folder: URL
        /// The chosen folder was gone or not writable: its bookmark is
        /// dropped, so this is true once.
        let lost: Bool
    }

    /// The folder to save into. A stale bookmark is made again; one that no
    /// longer resolves, or a folder that is gone or not writable, is dropped
    /// and Downloads used.
    static func resolve(defaults: UserDefaults = .standard,
                        resolveBookmark: (Data) throws -> (url: URL, stale: Bool) = DownloadFolder.resolveBookmark,
                        makeBookmark: (URL) throws -> Data = DownloadFolder.makeBookmark,
                        isWritableFolder: (URL) -> Bool = DownloadFolder.isWritableFolder) -> Resolution {
        guard let data = defaults.data(forKey: bookmarkKey) else {
            return Resolution(folder: downloads, lost: false)
        }
        guard let resolved = try? resolveBookmark(data) else { return drop(defaults) }
        let url = resolved.url
        let opened = url.startAccessingSecurityScopedResource()
        defer { if opened { url.stopAccessingSecurityScopedResource() } }
        guard isWritableFolder(url) else { return drop(defaults) }
        if resolved.stale, let fresh = try? makeBookmark(url) { defaults.set(fresh, forKey: bookmarkKey) }
        return Resolution(folder: url, lost: false)
    }

    private static func drop(_ defaults: UserDefaults) -> Resolution {
        defaults.removeObject(forKey: bookmarkKey)
        return Resolution(folder: downloads, lost: true)
    }

    /// Keeps `folder` as the download folder; Downloads itself needs no
    /// bookmark (the Downloads entitlement covers it).
    static func choose(_ folder: URL, defaults: UserDefaults = .standard,
                       makeBookmark: (URL) throws -> Data = DownloadFolder.makeBookmark) throws {
        if isSameFolder(folder, downloads) {
            defaults.removeObject(forKey: bookmarkKey)
        } else {
            defaults.set(try makeBookmark(folder), forKey: bookmarkKey)
        }
    }

    /// The chosen folder for Settings, without side effects (a lost one is
    /// reported by the next `resolve`).
    static func chosenFolder(defaults: UserDefaults = .standard) -> URL? {
        defaults.data(forKey: bookmarkKey).flatMap { try? resolveBookmark($0).url }
    }

    static func displayName(defaults: UserDefaults = .standard) -> String {
        displayName(of: chosenFolder(defaults: defaults) ?? downloads)
    }

    /// Finder's name ("Download" on an Italian Mac).
    static func displayName(of folder: URL) -> String {
        FileManager.default.displayName(atPath: folder.path)
    }

    static func resolveBookmark(_ data: Data) throws -> (url: URL, stale: Bool) {
        var stale = false
        let url = try URL(resolvingBookmarkData: data, options: [.withSecurityScope],
                          relativeTo: nil, bookmarkDataIsStale: &stale)
        return (url, stale)
    }

    static func makeBookmark(_ url: URL) throws -> Data {
        try url.bookmarkData(options: [.withSecurityScope],
                             includingResourceValuesForKeys: nil, relativeTo: nil)
    }

    static func isWritableFolder(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
            && isDirectory.boolValue && FileManager.default.isWritableFile(atPath: url.path)
    }

    static func isSameFolder(_ a: URL, _ b: URL) -> Bool {
        a.resolvingSymlinksInPath().standardizedFileURL.path
            == b.resolvingSymlinksInPath().standardizedFileURL.path
    }

    // MARK: - Names

    /// A free name in `folder` for a sender-chosen `filename`: sanitised
    /// (`SafeFilename`: no separators, `..`, leading dots,
    /// control or invisible characters, at most 255 bytes), then
    /// `name (1).pdf`, `name (2).pdf`… as browsers do. `exists` sees
    /// symbolic links too, dangling ones included.
    static func uniqueURL(in folder: URL, filename: String,
                          exists: (URL) -> Bool = { (try? FileManager.default
                              .attributesOfItem(atPath: $0.path)) != nil }) -> URL {
        let safe = SafeFilename.make(filename)
        let first = folder.appendingPathComponent(safe)
        guard exists(first) else { return first }
        let ns = safe as NSString
        let ext = ns.pathExtension
        let stem = ext.isEmpty ? safe : ns.deletingPathExtension
        for index in 1...9_999 {
            let candidate = folder.appendingPathComponent(numbered(stem, ext, index))
            if !exists(candidate) { return candidate }
        }
        return folder.appendingPathComponent(numbered(stem + " " + UUID().uuidString, ext, 1))
    }

    /// `stem (n).ext`, the stem cut so the name stays within 255 bytes.
    private static func numbered(_ stem: String, _ ext: String, _ index: Int) -> String {
        let tail = " (\(index))" + (ext.isEmpty ? "" : "." + ext)
        var cut = stem
        while !cut.isEmpty, cut.utf8.count + tail.utf8.count > maxFilenameBytes { cut.removeLast() }
        return cut + tail
    }
}
