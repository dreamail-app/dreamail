import Foundation

/// Where a downloaded attachment goes without a save panel (#552, DEC-257):
/// Downloads, as Gmail in a browser with default settings, or a folder the
/// user chose, kept as an app-scoped security bookmark. The bookmark works
/// on this Mac only, so the settings backup leaves it out; "Ask where to
/// save each file" travels.
enum DownloadFolder {
    static let askKey = "askWhereToSaveAttachments"
    static let bookmarkKey = "downloadFolderBookmark"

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
        var fallback: Fallback = .none
    }

    enum Fallback: Equatable {
        case none
        /// The chosen folder is gone, in the Trash or not writable: its
        /// bookmark is dropped, so this comes once.
        case lost
        /// On a disk or share that is not mounted: this file goes to
        /// Downloads, the choice stays for when it is back.
        case unreachable
    }

    /// The folder to save into. A stale bookmark is made again; a folder
    /// that is gone, in the Trash or not writable is dropped, and one on an
    /// unmounted volume kept; both save to Downloads meanwhile.
    static func resolve(defaults: UserDefaults = .standard,
                        resolveBookmark: (Data) throws -> (url: URL, stale: Bool) = DownloadFolder.resolveBookmark,
                        makeBookmark: (URL) throws -> Data = DownloadFolder.makeBookmark,
                        isWritableFolder: (URL) -> Bool = DownloadFolder.isWritableFolder,
                        isOnMissingVolume: (Data) -> Bool = DownloadFolder.isOnMissingVolume) -> Resolution {
        guard let data = defaults.data(forKey: bookmarkKey) else { return Resolution(folder: downloads) }
        guard let resolved = try? resolveBookmark(data) else {
            if isOnMissingVolume(data) { return Resolution(folder: downloads, fallback: .unreachable) }
            return drop(defaults)
        }
        let url = resolved.url
        guard !isInTrash(url) else { return drop(defaults) }
        let opened = url.startAccessingSecurityScopedResource()
        defer { if opened { url.stopAccessingSecurityScopedResource() } }
        guard isWritableFolder(url) else { return drop(defaults) }
        if resolved.stale, let fresh = try? makeBookmark(url) { defaults.set(fresh, forKey: bookmarkKey) }
        return Resolution(folder: url)
    }

    private static func drop(_ defaults: UserDefaults) -> Resolution {
        defaults.removeObject(forKey: bookmarkKey)
        return Resolution(folder: downloads, fallback: .lost)
    }

    /// A bookmark follows its folder into the Trash (`~/.Trash`, a
    /// volume's `.Trashes`), which is writable: that counts as gone.
    static func isInTrash(_ url: URL) -> Bool {
        url.standardizedFileURL.pathComponents.contains { $0 == ".Trash" || $0 == ".Trashes" }
    }

    /// The bookmark points into `/Volumes/<name>` and that volume is not
    /// mounted now (an external disk or a share), read from the bookmark
    /// itself without resolving it.
    static func isOnMissingVolume(_ data: Data) -> Bool {
        guard let path = URL.resourceValues(forKeys: [.pathKey], fromBookmarkData: data)?.path else {
            return false
        }
        let parts = URL(fileURLWithPath: path).pathComponents
        guard parts.count > 2, parts[1] == "Volumes" else { return false }
        // An unclean unmount can leave an empty `/Volumes/<name>` folder: only
        // a folder that is its own volume's root is a mounted volume.
        return !isVolumeRoot(URL(fileURLWithPath: "/Volumes/" + parts[2], isDirectory: true))
    }

    static func isVolumeRoot(_ folder: URL) -> Bool {
        let mount = folder.resolvingSymlinksInPath()
        guard let volume = try? mount.resourceValues(forKeys: [.volumeURLKey]).volume else { return false }
        return volume.standardizedFileURL.path == mount.standardizedFileURL.path
    }

    /// The folder's name as the bookmark recorded it, without resolving it.
    static func bookmarkedName(_ data: Data) -> String? {
        URL.resourceValues(forKeys: [.pathKey], fromBookmarkData: data)?.path
            .map { URL(fileURLWithPath: $0).lastPathComponent }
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

    /// The chosen folder's name for Settings; one on a disk that is not
    /// connected keeps its name, marked, since the choice is kept.
    static func displayName(defaults: UserDefaults = .standard,
                            resolveBookmark: (Data) throws -> (url: URL, stale: Bool) = DownloadFolder.resolveBookmark,
                            isOnMissingVolume: (Data) -> Bool = DownloadFolder.isOnMissingVolume) -> String {
        guard let data = defaults.data(forKey: bookmarkKey) else { return displayName(of: downloads) }
        if let url = try? resolveBookmark(data).url { return displayName(of: url) }
        if isOnMissingVolume(data), let name = bookmarkedName(data) { return name + " (not connected)" }
        return displayName(of: downloads)
    }

    /// Finder's name ("Download" on an Italian Mac).
    static func displayName(of folder: URL) -> String {
        FileManager.default.displayName(atPath: folder.path)
    }

    static func resolveBookmark(_ data: Data) throws -> (url: URL, stale: Bool) {
        var stale = false
        // Never mount a share or show UI: this runs on the main actor.
        let url = try URL(resolvingBookmarkData: data,
                          options: [.withSecurityScope, .withoutUI, .withoutMounting],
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
        let (stem, ext) = SafeFilename.split(safe)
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
        while !cut.isEmpty, cut.utf8.count + tail.utf8.count > SafeFilename.maxBytes { cut.removeLast() }
        return cut + tail
    }
}
