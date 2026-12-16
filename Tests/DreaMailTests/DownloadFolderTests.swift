import XCTest

/// Downloads without a save panel (#552, DEC-257): free names as browsers
/// pick them, sanitised sender names, the bookmark's fallback to Downloads,
/// and the defaults.
final class DownloadFolderTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suite = ""

    override func setUp() {
        suite = "DownloadFolderTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
    }

    private let folder = URL(fileURLWithPath: "/tmp/dl", isDirectory: true)

    private func name(_ filename: String, taken: Set<String> = []) -> String {
        DownloadFolder.uniqueURL(in: folder, filename: filename,
                                 exists: { taken.contains($0.lastPathComponent) }).lastPathComponent
    }

    // MARK: - Names

    func testAClashGetsTheBrowsersNumber() {
        XCTAssertEqual(name("report.pdf"), "report.pdf")
        XCTAssertEqual(name("report.pdf", taken: ["report.pdf"]), "report (1).pdf")
        XCTAssertEqual(name("report.pdf", taken: ["report.pdf", "report (1).pdf"]), "report (2).pdf")
        XCTAssertEqual(name("README", taken: ["README"]), "README (1)")
    }

    func testANumberedNameStaysWithinTheLengthCap() {
        let long = String(repeating: "a", count: 300) + ".pdf"
        let first = name(long)
        let second = name(long, taken: [first])
        XCTAssertLessThanOrEqual(first.utf8.count, 255)
        XCTAssertLessThanOrEqual(second.utf8.count, 255)
        XCTAssertTrue(second.hasSuffix(" (1).pdf"), second)
    }

    func testRealFilesAndDanglingLinksCountAsTaken() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try Data("x".utf8).write(to: dir.appendingPathComponent("a.txt"))
        try FileManager.default.createSymbolicLink(
            at: dir.appendingPathComponent("b.txt"),
            withDestinationURL: dir.appendingPathComponent("missing"))
        XCTAssertEqual(DownloadFolder.uniqueURL(in: dir, filename: "a.txt").lastPathComponent, "a (1).txt")
        XCTAssertEqual(DownloadFolder.uniqueURL(in: dir, filename: "b.txt").lastPathComponent, "b (1).txt")
    }

    /// The name comes from the sender: it never leaves the folder, hides
    /// itself or carries control characters.
    func testSenderNamesAreSanitised() {
        let cases: [(String, String)] = [
            ("../../Library/LaunchAgents/x.plist", "_.._Library_LaunchAgents_x.plist"),
            ("..", "attachment"),
            (".hidden.sh", "hidden.sh"),
            ("a\u{0}b\u{7}c\n.pdf", "abc.pdf"),
            ("fdp\u{202E}.exe", "fdp.exe"),
            ("", "attachment"),
        ]
        for (raw, expected) in cases {
            let saved = DownloadFolder.uniqueURL(in: folder, filename: raw, exists: { _ in false })
            XCTAssertEqual(saved.lastPathComponent, expected, raw.debugDescription)
            XCTAssertEqual(saved.deletingLastPathComponent().path, folder.path, raw.debugDescription)
            XCTAssertFalse(saved.lastPathComponent.hasPrefix("."), raw.debugDescription)
        }
    }

    // MARK: - The folder

    func testDefaultsAreDownloadsWithoutAsking() {
        XCTAssertFalse(defaults.bool(forKey: DownloadFolder.askKey))
        XCTAssertEqual(DownloadFolder.resolve(defaults: defaults),
                       .init(folder: DownloadFolder.downloads))
        XCTAssertEqual(DownloadFolder.downloads.lastPathComponent, "Downloads")
        XCTAssertFalse(DownloadFolder.downloads.path.contains("/Library/Containers/"))
    }

    func testAChosenFolderIsUsed() {
        let chosen = URL(fileURLWithPath: "/tmp/chosen", isDirectory: true)
        defaults.set(Data([1]), forKey: DownloadFolder.bookmarkKey)
        let result = DownloadFolder.resolve(defaults: defaults,
                                            resolveBookmark: { _ in (chosen, false) },
                                            makeBookmark: { _ in XCTFail("not stale"); return Data() },
                                            isWritableFolder: { _ in true })
        XCTAssertEqual(result, .init(folder: chosen))
        XCTAssertEqual(defaults.data(forKey: DownloadFolder.bookmarkKey), Data([1]))
    }

    func testAStaleBookmarkIsMadeAgain() {
        let chosen = URL(fileURLWithPath: "/tmp/chosen", isDirectory: true)
        defaults.set(Data([1]), forKey: DownloadFolder.bookmarkKey)
        let result = DownloadFolder.resolve(defaults: defaults,
                                            resolveBookmark: { _ in (chosen, true) },
                                            makeBookmark: { _ in Data([2]) },
                                            isWritableFolder: { _ in true })
        XCTAssertEqual(result.folder, chosen)
        XCTAssertEqual(defaults.data(forKey: DownloadFolder.bookmarkKey), Data([2]))
    }

    func testAGoneOrReadOnlyFolderFallsBackToDownloadsOnce() {
        struct Gone: Error {}
        let gone: [(Data) throws -> (url: URL, stale: Bool)] = [
            { _ in throw Gone() },
            { _ in (URL(fileURLWithPath: "/tmp/read-only"), false) },
        ]
        for resolver in gone {
            defaults.set(Data([1]), forKey: DownloadFolder.bookmarkKey)
            let first = DownloadFolder.resolve(defaults: defaults, resolveBookmark: resolver,
                                               isWritableFolder: { _ in false },
                                               isOnMissingVolume: { _ in false })
            XCTAssertEqual(first, .init(folder: DownloadFolder.downloads, fallback: .lost))
            XCTAssertNil(defaults.data(forKey: DownloadFolder.bookmarkKey))
            // Said once: the next save is a plain one into Downloads.
            XCTAssertEqual(DownloadFolder.resolve(defaults: defaults, resolveBookmark: resolver).fallback, .none)
        }
    }

    /// The bookmark follows a folder into the Trash, which is writable:
    /// downloads must not land there.
    func testAFolderInTheTrashCountsAsGone() {
        for path in ["/Users/someone/.Trash/Invoices", "/Volumes/Backup/.Trashes/501/Invoices"] {
            defaults.set(Data([1]), forKey: DownloadFolder.bookmarkKey)
            let result = DownloadFolder.resolve(defaults: defaults,
                                                resolveBookmark: { _ in (URL(fileURLWithPath: path), false) },
                                                isWritableFolder: { _ in true })
            XCTAssertEqual(result, .init(folder: DownloadFolder.downloads, fallback: .lost), path)
            XCTAssertNil(defaults.data(forKey: DownloadFolder.bookmarkKey), path)
        }
        XCTAssertFalse(DownloadFolder.isInTrash(URL(fileURLWithPath: "/Users/someone/Trash talk")))
    }

    /// A disk or share that is not mounted: this download goes to Downloads,
    /// the choice is kept for when it comes back.
    func testAnUnmountedFolderKeepsTheChoice() {
        struct NotMounted: Error {}
        defaults.set(Data([1]), forKey: DownloadFolder.bookmarkKey)
        for _ in 0..<2 {
            let result = DownloadFolder.resolve(defaults: defaults,
                                                resolveBookmark: { _ in throw NotMounted() },
                                                isOnMissingVolume: { _ in true })
            XCTAssertEqual(result, .init(folder: DownloadFolder.downloads, fallback: .unreachable))
            XCTAssertEqual(defaults.data(forKey: DownloadFolder.bookmarkKey), Data([1]))
        }
    }

    /// A real bookmark of a folder under /Volumes whose volume is not
    /// mounted reads as unreachable; one under the home folder does not.
    func testTheMissingVolumeIsReadFromTheBookmark() throws {
        let home = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        let local = try home.bookmarkData()
        XCTAssertFalse(DownloadFolder.isOnMissingVolume(local))
        XCTAssertFalse(DownloadFolder.isOnMissingVolume(Data([1])), "unreadable data is not a volume")
    }

    /// The choice is kept while its disk is unplugged, so Settings keeps
    /// showing it, marked, read from the bookmark data.
    func testSettingsNamesAnUnpluggedFolder() throws {
        struct NotMounted: Error {}
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("Backup-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        defaults.set(try folder.bookmarkData(), forKey: DownloadFolder.bookmarkKey)
        XCTAssertEqual(DownloadFolder.displayName(defaults: defaults, resolveBookmark: { _ in throw NotMounted() },
                                                  isOnMissingVolume: { _ in true }),
                       folder.lastPathComponent + " (not connected)")
        XCTAssertEqual(DownloadFolder.displayName(defaults: defaults, resolveBookmark: { _ in throw NotMounted() },
                                                  isOnMissingVolume: { _ in false }),
                       DownloadFolder.displayName(of: DownloadFolder.downloads))
    }

    /// An empty folder left in /Volumes after an unclean unmount is not a
    /// mounted volume.
    func testOnlyAVolumeRootCountsAsMounted() throws {
        XCTAssertTrue(DownloadFolder.isVolumeRoot(URL(fileURLWithPath: "/")))
        let leftover = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: leftover, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: leftover) }
        XCTAssertFalse(DownloadFolder.isVolumeRoot(leftover))
    }

    func testALongCompoundNameKeepsItsWholeExtension() {
        let cut = SafeFilename.make(String(repeating: "b", count: 300) + ".tar.gz")
        XCTAssertLessThanOrEqual(cut.utf8.count, SafeFilename.maxBytes)
        XCTAssertTrue(cut.hasSuffix("b.tar.gz"), cut)
    }

    func testCompoundExtensionsStayWhole() {
        XCTAssertEqual(name("archive.tar.gz", taken: ["archive.tar.gz"]), "archive (1).tar.gz")
        XCTAssertEqual(name("logs.TAR.XZ", taken: ["logs.TAR.XZ"]), "logs (1).TAR.XZ")
        XCTAssertEqual(name("notes.gz", taken: ["notes.gz"]), "notes (1).gz")
    }

    func testChoosingDownloadsDropsTheBookmark() throws {
        defaults.set(Data([1]), forKey: DownloadFolder.bookmarkKey)
        try DownloadFolder.choose(DownloadFolder.downloads, defaults: defaults,
                                  makeBookmark: { _ in XCTFail("no bookmark for Downloads"); return Data() })
        XCTAssertNil(defaults.data(forKey: DownloadFolder.bookmarkKey))
        try DownloadFolder.choose(URL(fileURLWithPath: "/tmp/other"), defaults: defaults,
                                  makeBookmark: { _ in Data([3]) })
        XCTAssertEqual(defaults.data(forKey: DownloadFolder.bookmarkKey), Data([3]))
    }

    /// The bookmark opens a folder on this Mac only; the switch travels.
    func testTheBackupKeepsTheSwitchNotTheBookmark() {
        XCTAssertEqual(SettingsBackup.preferences[DownloadFolder.askKey], .bool)
        XCTAssertNil(SettingsBackup.preferences[DownloadFolder.bookmarkKey])
    }

    func testTheUITestBuildNeverUsesTheRealDownloads() {
        let env = ["DREAMAIL_UI_TEST": "1"]
        let test = DownloadFolder.uiTestFolder(environment: env, bundleIdentifier: UITestIdentity.bundleID)
        XCTAssertNotNil(test)
        XCTAssertNotEqual(test, DownloadFolder.downloads)
        XCTAssertNil(DownloadFolder.uiTestFolder(environment: env, bundleIdentifier: "io.github.bateman.DreaMail"))
        XCTAssertNil(DownloadFolder.uiTestFolder(environment: [:], bundleIdentifier: UITestIdentity.bundleID))
    }
}
