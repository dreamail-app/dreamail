import XCTest

/// Tracking pixels (DEC-220): found by size, hiding or a known open-tracking
/// URL, removed whole from the document, and never asked for by the app's
/// own image client. Images that contact nobody (`cid:`, `data:`) and real
/// images stay.
final class TrackingPixelsTests: XCTestCase {
    private func tracker(_ src: String?, srcset: String? = nil, width: String? = nil,
                         height: String? = nil, style: String? = nil,
                         hidden: Bool = false) -> Bool {
        TrackingPixels.isTracker(src: src, srcset: srcset, width: width, height: height,
                                 style: style, hidden: hidden)
    }

    // MARK: Detection

    func testOnePixelByAttributeOrStyleIsATracker() {
        XCTAssertTrue(tracker("https://news.example/p.gif", width: "1", height: "1"))
        XCTAssertTrue(tracker("https://news.example/p.gif", width: "0"))
        XCTAssertTrue(tracker("https://news.example/p.gif", height: " 1px "))
        XCTAssertTrue(tracker("https://news.example/p.gif", style: "width:1px; height:1px"))
        XCTAssertTrue(tracker("//news.example/p.gif", style: "HEIGHT: 0 !important"))
        XCTAssertTrue(tracker("http://news.example/p.gif", width: "1"))
        XCTAssertTrue(tracker(nil, srcset: "https://news.example/p.gif 1x", width: "1"))
    }

    func testHiddenImageIsATracker() {
        let src = "https://news.example/o.png"
        XCTAssertTrue(tracker(src, style: "display:none"))
        XCTAssertTrue(tracker(src, style: "color:red;visibility: hidden"))
        XCTAssertTrue(tracker(src, style: "opacity:0"))
        XCTAssertTrue(tracker(src, style: "max-height:0px;overflow:hidden"))
        XCTAssertTrue(tracker(src, hidden: true))
        XCTAssertFalse(tracker(src, style: "opacity:0.9;display:block;max-height:400px"))
    }

    func testKnownOpenTrackingPathIsATrackerWhateverItsSize() {
        XCTAssertTrue(tracker("https://example.us1.list-manage.com/track/open.php?u=abc&id=1",
                              width: "600", height: "1200"))
        XCTAssertTrue(tracker("https://u123.ct.sendgrid.net/wf/open?upn=xyz"))
        XCTAssertTrue(tracker("https://t.hubspotemail.net/e2t/to/abc"))
        XCTAssertTrue(tracker("https://xyz.r.us-east-1.awstrack.me/I0/0101/abc"))
        XCTAssertTrue(tracker("https://mandrillapp.com/track/open.php?u=1"))
    }

    func testANormalImageFromTheSameSenderHostStays() {
        XCTAssertFalse(tracker("https://example.us1.list-manage.com/images/logo.png",
                               width: "200", height: "50"))
        XCTAssertFalse(tracker("https://u123.ct.sendgrid.net/images/header.png"))
    }

    func testInlineImagesContactNobodyAndStay() {
        XCTAssertFalse(tracker("cid:logo@example", width: "1", height: "1"))
        XCTAssertFalse(tracker("data:image/gif;base64,R0lGODlhAQABAAAAACw=", width: "1"))
        XCTAssertFalse(tracker("cid:x", style: "display:none"))
        XCTAssertFalse(tracker(nil, width: "1"))
    }

    func testASizedNewsletterHeroStays() {
        XCTAssertFalse(tracker("https://news.example/hero.jpg", width: "600", height: "300",
                               style: "display:block;width:100%;max-width:600px"))
        XCTAssertFalse(tracker("https://news.example/hero.jpg", width: "10%"))
    }

    func testEveryListedPatternCompiles() {
        XCTAssertNotNil(TrackingPixels.rulesRegex)
        for rule in TrackingPixels.mailTrackerBlockerRules + TrackingPixels.ownRules {
            for pattern in rule.patterns {
                XCTAssertNoThrow(try NSRegularExpression(pattern: pattern), "\(rule.sender): \(pattern)")
            }
        }
    }

    func testSettingIsOnByDefault() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "tracking-\(UUID().uuidString)"))
        XCTAssertTrue(TrackingPixels.isEnabled(defaults))
        defaults.set(false, forKey: TrackingPixels.defaultsKey)
        XCTAssertFalse(TrackingPixels.isEnabled(defaults))
        // A launch argument (`-blockTrackingPixels NO`) arrives as a string.
        defaults.set("NO", forKey: TrackingPixels.defaultsKey)
        XCTAssertFalse(TrackingPixels.isEnabled(defaults))
    }

    // MARK: Removal from the document

    private let newsletter = """
        <p>Hi</p><img src="https://news.example/hero.jpg" width="600" height="300">\
        <IMG SRC="https://news.example/open/1.gif" WIDTH=1 HEIGHT=1 alt="">\
        <img src="cid:logo"><img style="display:none" src="//news.example/o.png"><p>Bye</p>
        """

    func testScanCountsTrackersAndLeavesThemOutOfTheCandidates() {
        let scan = RemoteImageHTML.scan(newsletter, blockingTrackers: true)
        XCTAssertEqual(scan.urls, ["https://news.example/hero.jpg"])
        XCTAssertEqual(scan.trackerCount, 2)
        let off = RemoteImageHTML.scan(newsletter, blockingTrackers: false)
        XCTAssertEqual(off.urls.count, 3)
        XCTAssertEqual(off.trackerCount, 0)
    }

    func testDocumentsLoseTheTrackerTagsWhole() {
        for html in [RemoteImageHTML.upgradingInsecureImageURLs(in: newsletter, blockingTrackers: true),
                     RemoteImageHTML.rewrite(newsletter, dataURLs: [:], blockingTrackers: true).html] {
            XCTAssertFalse(html.contains("open/1.gif"))
            XCTAssertFalse(html.contains("o.png"))
            XCTAssertTrue(html.contains("hero.jpg"))
            XCTAssertTrue(html.contains("cid:logo"))
            XCTAssertTrue(html.hasSuffix("<p>Bye</p>"))
        }
        XCTAssertTrue(RemoteImageHTML.upgradingInsecureImageURLs(in: newsletter, blockingTrackers: false)
            .contains("open/1.gif"))
    }

    func testTheAllowedDocumentHasNoTracker() {
        let allowed = HTMLBodyDocument.trustedWrapper(
            html: newsletter, cspMeta: HTMLBodyCSP.metaTag(allowRemoteImages: true), styleCSS: "")
        XCTAssertFalse(allowed.contains("open/1.gif"))
        XCTAssertTrue(allowed.contains("hero.jpg"))
    }

    // MARK: The app's own client

    final class Requests: @unchecked Sendable {
        private let lock = NSLock()
        private var urls: [String] = []
        var value: [String] { lock.withLock { urls } }
        func add(_ url: String) { lock.withLock { urls.append(url) } }
    }

    func testTrackerURLsNeverReachTheFetcher() async {
        let requests = Requests()
        let transport = RemoteImageTransport(fetch: { request, _, _ in
            requests.add(request.url?.absoluteString ?? "")
            return (Data(), HTTPURLResponse(url: request.url!, statusCode: 404,
                                            httpVersion: nil, headerFields: [:])!)
        }, resolve: { _ in [[93, 184, 216, 34]] })
        let html = newsletter
            + "<img src=\"https://example.us1.list-manage.com/track/open.php?u=1\">"
        XCTAssertTrue(TrackingPixels.isEnabled(), "this test runs with the default")
        _ = await RemoteImageResolver.fetchForNextOpen(
            messageId: "m", accountId: "a", baseHTML: html, preInlineBytes: html.utf8.count,
            baseIsCIDInlined: false, fontScale: 1, store: nil, transport: transport)
        XCTAssertEqual(requests.value, ["https://news.example/hero.jpg"])
    }
}
