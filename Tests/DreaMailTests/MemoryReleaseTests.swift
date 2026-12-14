import AppKit
import XCTest

/// Leaving the app (another app in front, or Hide) releases what memory
/// pressure would: the parked web views, each holding a WebContent process.
@MainActor
final class MemoryReleaseTests: XCTestCase {
    func testResignActiveAndHideDrainParkedWebViews() {
        let delegate = AppDelegate()
        let events: [(Notification) -> Void] = [delegate.applicationDidResignActive,
                                                delegate.applicationDidHide]
        for event in events {
            let key = HTMLBodyLoadKey(contentID: "release-\(UUID().uuidString):full",
                                      allowRemoteImages: false, fontScale: 1)
            HTMLWebViewPool.parkPrerender(HTMLWebViewPool.dequeue(), for: key)
            defer { HTMLWebViewPool.discardAllPrerenders() }
            XCTAssertTrue(HTMLWebViewPool.hasPrerendered(for: key))
            event(Notification(name: NSApplication.didResignActiveNotification))
            XCTAssertFalse(HTMLWebViewPool.hasPrerendered(for: key))
        }
    }
}
