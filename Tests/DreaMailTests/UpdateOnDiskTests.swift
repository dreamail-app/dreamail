import AppKit
import XCTest

/// DreaMail replaced on disk by something else (`brew upgrade`) while it
/// runs: a restart notice instead of a download, and only for a complete
/// bundle from the same publisher. Every bundle is a stub in a temporary
/// directory; nothing is launched and nothing quits.
@MainActor
final class UpdateOnDiskTests: XCTestCase {

    private enum Disk { case version(String), halfWritten(String), noInfoPlist, missing }
    private enum GitHub { case release(String), none, offline }

    // MARK: - Which notice

    func testDecisionTable() async throws {
        // The running app is 1.0.0. Expected: the restart notice, the update.
        let cases: [(Disk, GitHub, restart: String?, update: String?)] = [
            (.version("1.1.0"), .release("1.1.0"), "1.1.0", nil),
            (.version("1.1.0"), .release("1.0.0"), "1.1.0", nil),
            (.version("1.1.0"), .none, "1.1.0", nil),
            (.version("1.1.0"), .offline, "1.1.0", nil),
            (.version("1.1.0"), .release("1.2.0"), nil, "1.2.0"),
            (.version("1.0.0"), .release("1.1.0"), nil, "1.1.0"),
            (.version("1.0.0"), .release("1.0.0"), nil, nil),
            (.version("1.0.0"), .offline, nil, nil),
            (.version("0.9.0"), .release("1.1.0"), nil, "1.1.0"),
            (.version("0.9.0"), .release("1.0.0"), nil, nil),
            (.version("0.9.0"), .offline, nil, nil),
            (.halfWritten("1.1.0"), .release("1.1.0"), nil, "1.1.0"),
            (.halfWritten("1.1.0"), .offline, nil, nil),
            (.noInfoPlist, .release("1.1.0"), nil, "1.1.0"),
            (.noInfoPlist, .offline, nil, nil),
            (.missing, .release("1.1.0"), nil, "1.1.0"),
            (.missing, .offline, nil, nil),
        ]
        for (disk, gitHub, restart, update) in cases {
            let checker = try makeChecker(disk: disk, gitHub: gitHub)
            let outcome = await checker.check(quietly: false)
            let label = "\(disk) x \(gitHub)"
            XCTAssertEqual(checker.restartVersion, restart, label)
            // The views show the update only without a restart notice.
            XCTAssertEqual(checker.restartVersion == nil ? checker.available?.version : nil, update, label)
            if restart != nil { XCTAssertNotEqual(checker.status, "You're up to date.", label) }
            if case .release = gitHub {
                XCTAssertEqual(outcome, restart ?? update == nil ? .upToDate : .updateFound, label)
            }
        }
    }

    /// What the sidebar and Settings show, read again at each activation.
    func testNoticeFollowsTheQuarantineOfTheRelauncher() async throws {
        let app = try makeApp(version: "1.1.0")
        let helper = try addRelauncher(to: app)
        try tag(helper, flags: "0181")
        let verified = Counter()
        let (checker, log) = try await checkerReadyToRestart(app: app, verify: { _, _ in verified.add() })
        let restart = "DreaMail 1.1.0 is installed. Restart to use it."
        let quit = "DreaMail 1.1.0 is installed. Quit and open it again to use it. "
            + "macOS may ask you to allow it in System Settings ▸ Privacy & Security."
        XCTAssertEqual(checker.restartNotice, quit)
        XCTAssertEqual(checker.restartButtonTitle, "Quit")

        checker.observeActivation()
        try tag(helper, flags: "01c1")
        try await activate(until: { checker.restartNotice == restart })
        XCTAssertEqual(checker.restartButtonTitle, "Restart")
        try tag(helper, flags: "0181")
        try await activate(until: { checker.restartNotice == quit })
        XCTAssertEqual(verified.count, 1, "a known version is not hashed again")
        XCTAssertEqual(log.events, [])
    }

    /// Noticed when the app becomes active, without network, once verified;
    /// gone when the newer bundle is.
    func testActivationFindsAndForgetsTheNewerBundle() async throws {
        let app = try makeApp(version: "1.0.0")
        let verified = Counter()
        let fetched = Counter()
        let checker = UpdateChecker(
            channel: UpdateChannel("example/app"), runningTeamID: "ABCDE12345",
            appURL: app, currentVersion: "1.0.0", verifyBundle: { _, _ in verified.add() },
            fetch: { _ in fetched.add(); throw URLError(.notConnectedToInternet) })
        // Not `startPeriodicChecks`: its launch check would outlive the test.
        checker.observeActivation()

        try writeInfo(version: "1.1.0", to: app)
        try await activate(until: { checker.restartVersion == "1.1.0" })
        await checker.checkDisk()
        XCTAssertEqual(verified.count, 1, "a known version is not hashed again")

        try writeInfo(version: "1.0.0", to: app)
        try await activate(until: { checker.restartVersion == nil })
        XCTAssertEqual(fetched.count, 0, "no network on activation")
    }

    func testANewNoticeClearsAnOlderStatus() async throws {
        let app = try makeApp(version: "1.0.0")
        let checker = UpdateChecker(
            channel: UpdateChannel("example/app"), runningTeamID: "ABCDE12345",
            appURL: app, currentVersion: "1.0.0", verifyBundle: { _, _ in }, fetch: Self.fetch(.release("1.0.0")))
        await checker.check()
        XCTAssertEqual(checker.status, "You're up to date.")
        try writeInfo(version: "1.1.0", to: app)
        await checker.checkDisk()
        XCTAssertEqual(checker.restartVersion, "1.1.0")
        XCTAssertNil(checker.status)
    }

    func testDiskScansDoNotOverlap() async throws {
        let scans = Counter()
        let checker = UpdateChecker(
            channel: UpdateChannel("example/app"), runningTeamID: "ABCDE12345",
            appURL: try makeApp(version: "1.1.0"), currentVersion: "1.0.0",
            verifyBundle: { _, _ in scans.add(); Thread.sleep(forTimeInterval: 0.2) })
        async let first: Void = checker.checkDisk()
        async let second: Void = checker.checkDisk()
        _ = await (first, second)
        XCTAssertEqual(scans.count, 1)
        XCTAssertEqual(checker.restartVersion, "1.1.0")
    }

    func testAnOversizedOrLinkedInfoPlistIsNotRead() throws {
        let linked = try makeApp(version: "1.1.0")
        let plist = linked.appendingPathComponent("Contents/Info.plist")
        let target = linked.appendingPathComponent("Contents/Real.plist")
        try FileManager.default.moveItem(at: plist, to: target)
        try FileManager.default.createSymbolicLink(at: plist, withDestinationURL: target)
        XCTAssertNil(UpdateChecker.bundleVersion(of: linked))

        let app = try makeApp(version: "1.1.0")
        let handle = try FileHandle(forWritingTo: app.appendingPathComponent("Contents/Info.plist"))
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(repeating: 0x20, count: 1_000_000))
        try handle.close()
        XCTAssertNil(UpdateChecker.bundleVersion(of: app))
    }

    func testAdHocCopyIgnoresTheDisk() async throws {
        let checker = UpdateChecker(
            channel: UpdateChannel("example/app"), runningTeamID: nil,
            appURL: try makeApp(version: "1.1.0"), currentVersion: "1.0.0", verifyBundle: { _, _ in })
        await checker.checkDisk()
        XCTAssertNil(checker.restartVersion)
    }

    // MARK: - Restart

    func testRestartClosesTheDatabaseThenQuitsAndDownloadsNothing() async throws {
        let (checker, log) = try await checkerReadyToRestart()
        checker.openUpdate()  // refused: the version is already here
        XCTAssertEqual(checker.activity, .idle)
        await checker.restartToInstalledVersion()
        XCTAssertEqual(log.events, ["relauncher", "prepareForQuit", "quit"])
    }

    func testOpenDraftIsAskedFirst() async throws {
        let (checker, log) = try await checkerReadyToRestart()
        checker.hasOpenDraft = { true }
        var answer = NSApplication.ModalResponse.alertSecondButtonReturn
        checker.runAlert = { alert in
            log.events.append("\(alert.messageText) \(alert.buttons.map(\.title))")
            return answer
        }
        let question = "Restart to use DreaMail 1.1.0? [\"Restart\", \"Cancel\"]"

        await checker.restartToInstalledVersion()
        XCTAssertEqual(log.events, [question])
        XCTAssertEqual(checker.restartVersion, "1.1.0", "cancelling keeps the notice")

        log.events = []
        answer = .alertFirstButtonReturn
        await checker.restartToInstalledVersion()
        XCTAssertEqual(log.events, [question, "relauncher", "prepareForQuit", "quit"])
    }

    /// One opened while the bundle is verified: no restart, notice kept.
    func testDraftOpenedAfterTheClickStopsTheRestart() async throws {
        let draftOpen = Flag(false)
        let clicked = Flag(false)
        let (checker, log) = try await checkerReadyToRestart(verify: { _, _ in
            if clicked.value { draftOpen.value = true }
        })
        checker.hasOpenDraft = { draftOpen.value }
        clicked.value = true
        await checker.restartToInstalledVersion()
        XCTAssertEqual(log.events, [])
        XCTAssertEqual(checker.restartVersion, "1.1.0")
        XCTAssertEqual(checker.activity, .idle)
    }

    /// The normal update starts the relauncher of the bundle on disk too:
    /// replaced by a newer version or by the same one, it must verify first.
    func testUpdateNeverStartsAnUnverifiedRelauncher() async throws {
        for version in ["1.1.0", "1.0.0"] {
            for valid in [false, true] {
                var started = 0
                let checker = UpdateChecker(
                    channel: UpdateChannel("example/app"), runningTeamID: "ABCDE12345",
                    appURL: try makeApp(version: version), currentVersion: "1.0.0",
                    verifyBundle: { _, found in
                        XCTAssertEqual(found, version)
                        if !valid { throw UpdateChecker.UpdateError.adHocDowngrade }
                    })
                checker.startRelauncher = { _ in started += 1 }
                do {
                    try await checker.startVerifiedRelauncher()
                    XCTAssertTrue(valid, version)
                } catch {
                    XCTAssertEqual(error as? UpdateChecker.UpdateError, .adHocDowngrade)
                }
                XCTAssertEqual(started, valid ? 1 : 0, version)
            }
        }
    }

    /// The bundle is verified again at the click, not trusted from the notice.
    func testBundleThatStopsVerifyingIsNeverStarted() async throws {
        let valid = Flag(true)
        let (checker, log) = try await checkerReadyToRestart(verify: { _, _ in
            if !valid.value { throw UpdateChecker.UpdateError.adHocDowngrade }
        })
        valid.value = false
        await checker.restartToInstalledVersion()
        XCTAssertEqual(log.events, ["DreaMail couldn't restart by itself"])
        XCTAssertNil(checker.restartVersion)

        // Quit on a blocked copy: DreaMail stays open too.
        valid.value = true
        let blocked = try makeApp(version: "1.1.0")
        try tag(try addRelauncher(to: blocked), flags: "0181")
        let (quitting, quitLog) = try await checkerReadyToRestart(app: blocked, verify: { _, _ in
            if !valid.value { throw UpdateChecker.UpdateError.adHocDowngrade }
        })
        valid.value = false
        await quitting.restartToInstalledVersion()
        XCTAssertEqual(quitLog.events, ["DreaMail didn't quit"])
        XCTAssertNil(quitting.restartVersion)
    }

    /// A relauncher that is missing or never answers leaves DreaMail open.
    func testRelauncherFailureDoesNotQuit() async throws {
        let (checker, log) = try await checkerReadyToRestart()
        checker.startRelauncher = { _ in throw UpdateInstaller.InstallError.relauncherMissing }
        await checker.restartToInstalledVersion()
        XCTAssertEqual(log.events, ["DreaMail couldn't restart by itself"])
        XCTAssertEqual(checker.activity, .idle)
    }

    /// Updating to a newer release would start the blocked relauncher.
    func testABlockedCopyWinsOverANewerRelease() async throws {
        let app = try makeApp(version: "1.1.0")
        let helper = try addRelauncher(to: app)
        try tag(helper, flags: "0181")
        let checker = UpdateChecker(
            channel: UpdateChannel("example/app"), runningTeamID: "ABCDE12345",
            appURL: app, currentVersion: "1.0.0", verifyBundle: { _, _ in }, fetch: Self.fetch(.release("1.2.0")))
        let outcome = await checker.check()
        XCTAssertEqual(outcome, .updateFound, "no alert from the menu")
        XCTAssertNil(checker.status)
        XCTAssertEqual(checker.restartVersion, "1.1.0")
        XCTAssertEqual(checker.restartButtonTitle, "Quit")

        try tag(helper, flags: "01c1")
        await checker.checkDisk()
        XCTAssertNil(checker.restartNotice)
        XCTAssertEqual(checker.available?.version, "1.2.0")
    }

    /// Approved just before the click: still a quit, and the button says so.
    func testQuitStaysQuitWhenTheCopyWasJustApproved() async throws {
        let app = try makeApp(version: "1.1.0")
        let helper = try addRelauncher(to: app)
        try tag(helper, flags: "0181")
        let (checker, log) = try await checkerReadyToRestart(app: app)
        checker.prepareForQuit = { log.events.append(checker.restartButtonTitle) }
        try tag(helper, flags: "01c1")
        await checker.restartToInstalledVersion()
        XCTAssertEqual(log.events, ["Quit", "quit"])
    }

    /// The button of a blocked copy quits, asking about an open draft first,
    /// and starts nothing.
    func testQuitOnABlockedCopyStartsNoRelauncher() async throws {
        let app = try makeApp(version: "1.1.0")
        let helper = try addRelauncher(to: app)
        try tag(helper, flags: "0181")
        let (checker, log) = try await checkerReadyToRestart(app: app)
        checker.hasOpenDraft = { true }
        var answer = NSApplication.ModalResponse.alertSecondButtonReturn
        checker.runAlert = { alert in
            log.events.append("\(alert.messageText) \(alert.buttons.map(\.title))")
            return answer
        }
        let question = "Quit DreaMail? [\"Quit\", \"Cancel\"]"
        await checker.restartToInstalledVersion()
        XCTAssertEqual(log.events, [question])

        log.events = []
        answer = .alertFirstButtonReturn
        await checker.restartToInstalledVersion()
        XCTAssertEqual(log.events, [question, "prepareForQuit", "quit"])
        XCTAssertEqual(quarantine(of: helper), "0181;00000000;test;")
    }

    /// Blocked between the notice and the click: the alert, then the notice
    /// that says to quit.
    func testRelauncherHeldByQuarantineIsNotStarted() async throws {
        let app = try makeApp(version: "1.1.0")
        let helper = try addRelauncher(to: app)
        XCTAssertFalse(UpdateInstaller.isRelauncherBlocked(inside: app))
        try tag(helper, flags: "01c1")
        XCTAssertFalse(UpdateInstaller.isRelauncherBlocked(inside: app), "approved by the user")

        let (checker, log) = try await checkerReadyToRestart(app: app)
        XCTAssertEqual(checker.restartButtonTitle, "Restart")
        try tag(helper, flags: "0181")
        XCTAssertTrue(UpdateInstaller.isRelauncherBlocked(inside: app))
        await checker.restartToInstalledVersion()
        XCTAssertEqual(log.events, ["DreaMail couldn't restart by itself"])
        XCTAssertEqual(checker.restartButtonTitle, "Quit")
        XCTAssertEqual(quarantine(of: helper), "0181;00000000;test;")
    }

    // MARK: - The real checks

    /// Another publisher's bundle (ad-hoc here: no test can sign with a
    /// team) gets no notice, runs nothing and keeps its quarantine; so does
    /// a copy with a file still missing.
    func testRealChecksRefuseForeignAndHalfWrittenBundles() async throws {
        let app = try makeApp(version: "1.1.0")
        try sign(app)
        try tag(app, flags: "0181")
        let check = { try UpdateChecker.checkBundle(
            app, expectedVersion: "1.1.0", running: .init(bundleID: "com.example.app", team: "ABCDE12345")) }
        XCTAssertThrowsError(try check()) {
            XCTAssertEqual($0 as? UpdateChecker.UpdateError, .adHocDowngrade)
        }

        let checker = UpdateChecker(channel: UpdateChannel("example/app"), runningTeamID: "ABCDE12345",
                                    appURL: app, currentVersion: "1.0.0")
        checker.startRelauncher = { _ in XCTFail("ran an unverified relauncher") }
        checker.quit = { XCTFail("quit") }
        await checker.checkDisk()
        XCTAssertNil(checker.restartVersion)
        await checker.restartToInstalledVersion()
        XCTAssertEqual(quarantine(of: app), "0181;00000000;test;")

        try FileManager.default.removeItem(at: app.appendingPathComponent("Contents/Resources/data.txt"))
        XCTAssertThrowsError(try check()) {
            guard case .invalidSignature = $0 as? UpdateChecker.UpdateError else { return XCTFail("\($0)") }
        }
    }

    // MARK: - Fixtures

    private final class Log { var events: [String] = [] }
    private final class Flag: @unchecked Sendable { var value: Bool; init(_ value: Bool) { self.value = value } }
    private final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0
        func add() { lock.withLock { value += 1 } }
        var count: Int { lock.withLock { value } }
    }

    private func checkerReadyToRestart(
        app: URL? = nil, verify: @escaping UpdateChecker.VerifyBundle = { _, _ in }
    ) async throws -> (UpdateChecker, Log) {
        let log = Log()
        let checker = UpdateChecker(
            channel: UpdateChannel("example/app"), runningTeamID: "ABCDE12345",
            appURL: try app ?? makeApp(version: "1.1.0"), currentVersion: "1.0.0", verifyBundle: verify,
            fetch: Self.fetch(.release("1.1.0")))
        checker.runAlert = { log.events.append($0.messageText); return .alertFirstButtonReturn }
        checker.startRelauncher = { _ in log.events.append("relauncher") }
        checker.prepareForQuit = { log.events.append("prepareForQuit") }
        checker.quit = { log.events.append("quit") }
        await checker.check(quietly: true)
        XCTAssertEqual(checker.restartVersion, "1.1.0")
        return (checker, log)
    }

    private func makeChecker(disk: Disk, gitHub: GitHub) throws -> UpdateChecker {
        let app: URL
        var complete = true
        switch disk {
        case .version(let version): app = try makeApp(version: version)
        case .halfWritten(let version): app = try makeApp(version: version); complete = false
        case .noInfoPlist: app = try makeApp(version: nil)
        case .missing: app = try makeApp(version: nil).appendingPathComponent("Gone.app")
        }
        return UpdateChecker(
            channel: UpdateChannel("example/app"), runningTeamID: "ABCDE12345",
            appURL: app, currentVersion: "1.0.0",
            verifyBundle: { [complete] _, _ in
                if !complete { throw UpdateChecker.UpdateError.invalidSignature(errSecCSResourcesInvalid) }
            },
            fetch: Self.fetch(gitHub))
    }

    private static func fetch(_ gitHub: GitHub) -> UpdateChecker.Fetch {
        { request in
            var code = 200
            var body = ""
            switch gitHub {
            case .offline: throw URLError(.notConnectedToInternet)
            case .none: code = 404
            case .release(let version):
                body = #"{"tag_name": "v\#(version)", "html_url": "https://example.com", "assets": []}"#
            }
            return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: code,
                                                     httpVersion: nil, headerFields: nil)!)
        }
    }

    private func activate(until done: () -> Bool) async throws {
        NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: nil)
        for _ in 0..<200 where !done() { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(done())
    }

    private func makeApp(version: String?) throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("UpdateOnDiskTests-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        let app = root.appendingPathComponent("DreaMail.app", isDirectory: true)
        try FileManager.default.createDirectory(at: app.appendingPathComponent("Contents"),
                                                withIntermediateDirectories: true)
        if let version { try writeInfo(version: version, to: app) }
        return app
    }

    private func addRelauncher(to app: URL) throws -> URL {
        let helper = UpdateInstaller.relauncherURL(inside: app)
        try FileManager.default.createDirectory(at: helper, withIntermediateDirectories: true)
        return helper
    }

    private func writeInfo(version: String, to app: URL) throws {
        try PropertyListSerialization.data(
            fromPropertyList: ["CFBundleShortVersionString": version, "CFBundleIdentifier": "com.example.app",
                               "CFBundleExecutable": "App", "CFBundlePackageType": "APPL"],
            format: .xml, options: 0)
            .write(to: app.appendingPathComponent("Contents/Info.plist"))
    }

    /// Ad-hoc signature over an executable and one resource.
    private func sign(_ app: URL) throws {
        let fm = FileManager.default
        for folder in ["MacOS", "Resources"] {
            try fm.createDirectory(at: app.appendingPathComponent("Contents/\(folder)"),
                                   withIntermediateDirectories: true)
        }
        try fm.copyItem(at: URL(fileURLWithPath: "/usr/bin/true"),
                        to: app.appendingPathComponent("Contents/MacOS/App"))
        try Data("data".utf8).write(to: app.appendingPathComponent("Contents/Resources/data.txt"))
        let codesign = Process()
        codesign.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        codesign.arguments = ["--force", "--sign", "-", app.path]
        codesign.standardError = FileHandle.nullDevice
        try codesign.run()
        codesign.waitUntilExit()
        XCTAssertEqual(codesign.terminationStatus, 0)
    }

    private func tag(_ url: URL, flags: String) throws {
        let value = "\(flags);00000000;test;"
        XCTAssertEqual(setxattr(url.path, "com.apple.quarantine", value, value.utf8.count, 0, XATTR_NOFOLLOW), 0)
    }

    private func quarantine(of url: URL) -> String? {
        var value = [UInt8](repeating: 0, count: 256)
        let size = getxattr(url.path, "com.apple.quarantine", &value, value.count, 0, XATTR_NOFOLLOW)
        return size < 0 ? nil : String(decoding: value.prefix(size), as: UTF8.self)
    }
}
