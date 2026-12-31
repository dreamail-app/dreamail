import GRDB
import XCTest

/// Web link previews in Chat (C3, DEC-147): which link, the Open Graph
/// parser, the fetch under the remote-image rules, the cache with its
/// expiry and purges, and the setting.
@MainActor
final class ChatLinkPreviewTests: XCTestCase {
    typealias Harness = ChatConnectTests.Harness
    nonisolated static let account = ChatConnectTests.account
    nonisolated static let clock = ChatConnectTests.clock
    nonisolated static let page = "https://news.example.com/story"
    nonisolated static let pageURL = URL(string: page)!

    override func setUp() {
        super.setUp()
        RemoteStubProtocol.state.reset([:])
        UserDefaults.standard.removeObject(forKey: ChatLinkPreviews.enabledKey)
    }

    override func tearDown() {
        UserDefaults.standard.removeObject(forKey: ChatLinkPreviews.enabledKey)
        super.tearDown()
    }

    nonisolated private static func html(_ head: String, body: String = "<p>text</p>") -> Data {
        Data("<!doctype html><html><head>\(head)</head><body>\(body)</body></html>".utf8)
    }

    /// On while unset; a launch argument's string "NO" is off.
    func testTheSettingIsOnByDefaultAndAStringNoIsOff() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "ChatLinkPreviewTests.\(UUID().uuidString)"))
        XCTAssertTrue(ChatLinkPreviews.enabled(defaults))
        defaults.set("NO", forKey: ChatLinkPreviews.enabledKey)
        XCTAssertFalse(ChatLinkPreviews.enabled(defaults))
    }

    // MARK: - Which link

    private func link(_ text: String, chips: [String] = []) -> String? {
        ChatLinkPreviews.link(in: ChatMarkup.parse(text, syntax: .chat),
                              richLinks: chips.map { ChatRichLink(kind: .drive, uri: $0) })
    }

    func testTheCardIsForTheFirstHTTPSLinkThatIsNoChip() {
        XCTAssertEqual(link("see https://A.example.com/x#top and https://b.example.com"), "https://a.example.com/x")
        XCTAssertEqual(link("<https://c.example.com/p|the page> then https://d.example.com"),
                       "https://c.example.com/p", "a text link counts")
        XCTAssertEqual(link("http://plain.example.com and https://e.example.com"), "https://e.example.com",
                       "http is never fetched")
        XCTAssertEqual(link("https://docs.google.com/d/1 https://f.example.com",
                            chips: ["https://docs.google.com/d/1"]), "https://f.example.com",
                       "a Google chip has no card")
        XCTAssertNil(link("no link here"))
        XCTAssertNil(link("`https://code.example.com`"), "not in code")
        for refused in ["https://127.0.0.1/x", "https://router.local/x", "https://example.com:8443/x",
                        "https://user:pw@example.com/x", "https://intranet/x"] {
            XCTAssertNil(ChatLinkPreviews.normalized(refused), refused)
        }
        XCTAssertEqual(ChatLinkPreviews.normalized("HTTPS://Example.COM:443/A?b=1#c"), "https://example.com/A?b=1")
    }

    // MARK: - Parser

    func testOpenGraphTagsWithEntitiesAndARelativeImage() throws {
        let page = try XCTUnwrap(ChatLinkPreviews.parse(Self.html("""
            <title>Fallback</title>
            <meta property="og:title" content="Rain &amp; sun: the &#8220;week&#x201D;">
            <meta content='Example News' property='og:site_name'>
            <meta name="description" content="Plain description">
            <meta property="og:description"
                  content="A   long
                  description">
            <meta property="og:image" content="/img/cover.jpg?w=1&amp;h=2">
            """), pageURL: Self.pageURL))
        XCTAssertEqual(page.title, "Rain & sun: the \u{201C}week\u{201D}")
        XCTAssertEqual(page.siteName, "Example News")
        XCTAssertEqual(page.summary, "A long description", "white space collapsed; og: before description")
        XCTAssertEqual(page.imageURL, "https://news.example.com/img/cover.jpg?w=1&h=2")
    }

    func testFallbacksTwitterTagsTitleAndHost() throws {
        let twitter = try XCTUnwrap(ChatLinkPreviews.parse(Self.html("""
            <META NAME="twitter:title" CONTENT="Tweet title"><meta name=twitter:image content=//cdn.example.net/a.png>
            """), pageURL: URL(string: "https://www.blog.example.com/p")!))
        XCTAssertEqual(twitter.title, "Tweet title")
        XCTAssertNil(twitter.siteName, "no og:site_name: the card shows the host alone")
        XCTAssertEqual(ChatLinkPreviews.host(of: "https://www.blog.example.com/p"), "blog.example.com")
        XCTAssertEqual(twitter.imageURL, "https://cdn.example.net/a.png", "protocol-relative resolved")
        XCTAssertNil(twitter.summary)
        let plain = try XCTUnwrap(ChatLinkPreviews.parse(Self.html("<title>\n  Just a  title\n</title>"),
                                                         pageURL: Self.pageURL))
        XCTAssertEqual(plain.title, "Just a title")
        XCTAssertNil(plain.imageURL)
    }

    func testMalformedOrEmptyPagesGiveNoPreview() {
        for raw in ["", "not html at all", "<html><head><meta property=\"og:title\"></head></html>",
                    "<title></title>", "<meta property=\"og:title\" content=\"   \">",
                    "<head><title>unclosed", "\u{FF}\u{FE}<<<>>>"] {
            XCTAssertNil(ChatLinkPreviews.parse(Data(raw.utf8), pageURL: Self.pageURL), raw)
        }
        XCTAssertNil(ChatLinkPreviews.parse(Data([0xC3, 0x28, 0xFF, 0x00]), pageURL: Self.pageURL),
                     "invalid UTF-8")
        // Tags after </head> (a page's body) are not the page's.
        XCTAssertNil(ChatLinkPreviews.parse(Self.html("", body: "<meta property=\"og:title\" content=\"x\">"),
                                            pageURL: Self.pageURL))
    }

    func testUnsafeImagesAndTextAreCleaned() throws {
        let page = try XCTUnwrap(ChatLinkPreviews.parse(Self.html("""
            <meta property="og:title" content="Safe\u{202E}txt.exe\u{200B} title">
            <meta property="og:image" content="http://news.example.com/a.png">
            <meta property="twitter:image" content="https://192.168.1.1/a.png">
            """), pageURL: Self.pageURL))
        XCTAssertFalse(page.title.unicodeScalars.contains { $0.value == 0x202E || $0.value == 0x200B }, page.title)
        XCTAssertNil(page.imageURL, "http and private images are dropped")
        let long = String(repeating: "word ", count: 500)
        let bounded = try XCTUnwrap(ChatLinkPreviews.parse(Self.html("<title>\(long)</title>"), pageURL: Self.pageURL))
        XCTAssertLessThanOrEqual(bounded.title.unicodeScalars.count, ChatLinkPreviews.titleLimit + 1)
    }

    func testHugePagesAreReadOnlyUpToTheCap() throws {
        let filler = String(repeating: "<!-- padding padding padding -->", count: 40_000)  // ~1.3 MB
        let late = Self.html(filler + "<title>Too late</title>")
        XCTAssertGreaterThan(late.count, ChatLinkPreviews.maxPageBytes * 2)
        XCTAssertNil(ChatLinkPreviews.parse(late, pageURL: Self.pageURL), "a head past the cap is not read")
        let early = Self.html("<title>Early</title>", body: filler)
        let started = Date()
        XCTAssertEqual(ChatLinkPreviews.parse(early, pageURL: Self.pageURL)?.title, "Early")
        XCTAssertLessThan(Date().timeIntervalSince(started), 2)
    }

    /// Tags left open (`<meta <meta …`, `<title <title …`) must not make the
    /// scan quadratic: 512 KB of them parse in well under a second.
    func testUnclosedTagsDoNotBlowUpTheScan() {
        for opener in ["<meta ", "<title ", "<meta charset=x <meta "] {
            let page = Data(String(repeating: opener, count: 512 * 1_024 / opener.count).utf8)
            let started = Date()
            XCTAssertNil(ChatLinkPreviews.parse(page, pageURL: Self.pageURL))
            XCTAssertLessThan(Date().timeIntervalSince(started), 1, opener)
        }
    }

    func testCharsetFromTheServerOrTheMetaTagElseUTF8() throws {
        let latin = try XCTUnwrap("<title>Perché</title>".data(using: .isoLatin1))
        XCTAssertEqual(ChatLinkPreviews.parse(latin, pageURL: Self.pageURL, charset: "iso-8859-1")?.title, "Perché")
        let tagged = try XCTUnwrap("<meta charset=\"ISO-8859-1\"><title>Perché</title>".data(using: .isoLatin1))
        XCTAssertEqual(ChatLinkPreviews.parse(tagged, pageURL: Self.pageURL)?.title, "Perché")
        XCTAssertEqual(ChatLinkPreviews.parse(Data("<title>Perché</title>".utf8), pageURL: Self.pageURL)?.title,
                       "Perché")
        XCTAssertEqual(ChatLinkPreviews.parse(Data("<title>Perché</title>".utf8), pageURL: Self.pageURL,
                                              charset: "no-such-charset")?.title, "Perché")
    }

    // MARK: - Fetch (real URLSession, stub protocol)

    private func streaming(timeout: TimeInterval = 5) -> (RemoteImageTransport, URLSession) {
        let config = RemoteImageSession.configuration(requestTimeout: timeout, resourceTimeout: timeout)
        config.protocolClasses = [RemoteStubProtocol.self]
        let session = RemoteImageSession.makeSession(configuration: config)
        return (.streaming(session: session, resolve: RemoteImageFetchTests.publicResolver), session)
    }

    func testFetchReadsThePageAndItsImageWithoutCookies() async throws {
        let image = "https://news.example.com/cover.png"
        RemoteStubProtocol.state.reset([
            Self.page: .init(status: 200, headers: ["Content-Type": "text/html; charset=utf-8"],
                             body: Self.html("<meta property=\"og:title\" content=\"Story\"><meta property=\"og:image\" content=\"/cover.png\">")),
            image: .init(status: 200, headers: ["Content-Type": "image/png"],
                         body: RemoteImageFetchTests.image(width: 400, height: 300)),
        ])
        let (transport, session) = streaming()
        defer { session.finishTasksAndInvalidate() }
        let preview = try await ChatLinkPreviews.fetch(Self.page, transport: transport)
        XCTAssertEqual(preview?.title, "Story")
        XCTAssertNil(preview?.siteName ?? nil)
        let thumb = try XCTUnwrap(preview?.image)
        let size = try XCTUnwrap(NSImage(data: thumb)?.representations.first)
        XCTAssertLessThanOrEqual(max(size.pixelsWide, size.pixelsHigh), ChatLinkPreviews.thumbnailSide, "downscaled")
        let seen = RemoteStubProtocol.state.requests
        XCTAssertEqual(seen.map { $0.url?.absoluteString }, [Self.page, image])
        XCTAssertEqual(seen.first?.value(forHTTPHeaderField: "Accept"), ChatLinkPreviews.acceptHeader)
        XCTAssertEqual(seen.last?.value(forHTTPHeaderField: "Accept"), RemoteImageFetchPolicy.acceptHeader)
        for request in seen {
            XCTAssertNil(request.value(forHTTPHeaderField: "Cookie"))
            XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
            XCTAssertNil(request.value(forHTTPHeaderField: "Referer"))
            XCTAssertEqual(request.value(forHTTPHeaderField: "User-Agent"), RemoteImageFetchPolicy.userAgent)
        }
    }

    func testARedirectKeepsTheHTMLAcceptAndIsCheckedAgain() async throws {
        let hop = "https://www.news.example.com/story"
        RemoteStubProtocol.state.reset([
            Self.page: .init(status: 301, headers: ["Location": hop], body: Data(), redirectTo: URL(string: hop)),
            hop: .init(status: 200, headers: ["Content-Type": "text/html"], body: Self.html("<title>Moved</title>")),
        ])
        let (transport, session) = streaming()
        defer { session.finishTasksAndInvalidate() }
        let preview = try await ChatLinkPreviews.fetch(Self.page, transport: transport)
        XCTAssertEqual(preview?.title, "Moved")
        XCTAssertEqual(RemoteStubProtocol.state.requests.map { $0.value(forHTTPHeaderField: "Accept") },
                       [ChatLinkPreviews.acceptHeader, ChatLinkPreviews.acceptHeader])
    }

    func testPrivateAddressesAreNeverContacted() async throws {
        let (transport, session) = streaming(timeout: 1)
        defer { session.finishTasksAndInvalidate() }
        // A name that resolves to a private address, or a literal one: no
        // request, and no preview (remembered as such).
        for refused in ["https://lan.example.com/x", "https://10.0.0.1/x"] {
            let preview = try await ChatLinkPreviews.fetch(refused, transport: transport)
            XCTAssertNil(preview, refused)
        }
        XCTAssertTrue(RemoteStubProtocol.state.requests.isEmpty)
        // A redirect to a private host, http or another port is not followed.
        for target in ["https://lan.example.com/x", "https://127.0.0.1/x", "http://news.example.com/x",
                       "https://news.example.com:8443/x"] {
            RemoteStubProtocol.state.reset([
                Self.page: .init(status: 302, headers: ["Location": target], body: Data(),
                                 redirectTo: URL(string: target)),
                target: .init(status: 200, headers: ["Content-Type": "text/html"], body: Self.html("<title>In</title>")),
            ])
            let preview = try? await ChatLinkPreviews.fetch(Self.page, transport: transport)
            XCTAssertNil(preview ?? nil, target)
            XCTAssertEqual(RemoteStubProtocol.state.requests.map { $0.url?.absoluteString }, [Self.page],
                           "no request to \(target)")
        }
    }

    func testABigStreamedPageIsCutAndNonHTMLHasNoPreview() async throws {
        let big = Self.html("<title>Big</title>", body: String(repeating: "x", count: 2 * 1_024 * 1_024))
        RemoteStubProtocol.state.reset([
            Self.page: .init(status: 200, headers: ["Content-Type": "text/html"], body: big, chunked: true),
            "https://news.example.com/file.pdf": .init(status: 200, headers: ["Content-Type": "application/pdf"],
                                                       body: Self.html("<title>Not a page</title>")),
        ])
        let (transport, session) = streaming()
        defer { session.finishTasksAndInvalidate() }
        let cut = try await ChatLinkPreviews.fetch(Self.page, transport: transport)
        XCTAssertEqual(cut?.title, "Big")
        let pdf = try await ChatLinkPreviews.fetch("https://news.example.com/file.pdf", transport: transport)
        XCTAssertNil(pdf)
        // A page that declares its length beyond the cap is cut too.
        RemoteStubProtocol.state.reset([
            Self.page: .init(status: 200, headers: ["Content-Type": "text/html", "Content-Length": "\(big.count)"],
                             body: big),
        ])
        let declared = try await ChatLinkPreviews.fetch(Self.page, transport: transport)
        XCTAssertEqual(declared?.title, "Big")
    }

    // MARK: - YouTube (DEC-280)

    nonisolated static let videoID = "abcdEFGH_12"
    nonisolated static let thumbnail = "https://i.ytimg.com/vi/abcdEFGH_12/hqdefault.jpg"

    nonisolated private static func oEmbed(_ fields: String) -> Data { Data("{\(fields)}".utf8) }
    nonisolated private static let goodOEmbed = oEmbed("""
        "title":"Quarterly update","author_name":"Sample Channel","provider_name":"YouTube","type":"video",
        "thumbnail_url":"\(thumbnail)","html":"<iframe></iframe>"
        """)

    func testYouTubeVideoLinksAreKnownByAValidID() {
        for link in ["https://www.youtube.com/watch?v=abcdEFGH_12", "https://youtube.com/watch?t=42s&v=abcdEFGH_12",
                     "https://m.youtube.com/watch?v=abcdEFGH_12&si=x1", "https://music.youtube.com/watch?v=abcdEFGH_12",
                     "https://youtu.be/abcdEFGH_12", "https://youtu.be/abcdEFGH_12?si=x1&t=10",
                     "https://www.youtube.com/shorts/abcdEFGH_12", "https://youtube.com/shorts/abcdEFGH_12/?feature=share",
                     "https://www.youtube.com/watch?v=abcdEFGH_12&list=PL1&index=2",
                     "https://www.youtube.com/live/abcdEFGH_12?si=x1"] {
            XCTAssertEqual(ChatLinkPreviews.youTubeVideoID(link), Self.videoID, link)
        }
        let typed = ChatLinkPreviews.normalized("HTTPS://WWW.YouTube.COM/watch?v=abcdEFGH_12#t=5")
        XCTAssertEqual(typed.flatMap(ChatLinkPreviews.youTubeVideoID), Self.videoID, "as the card's link")
        for other in ["https://youtube.com.evil.example/watch?v=abcdEFGH_12", "https://notyoutube.com/watch?v=abcdEFGH_12",
                      "https://youtu.be.evil.example/abcdEFGH_12", "https://evil.example/youtu.be/abcdEFGH_12",
                      "https://evil.example/watch?v=abcdEFGH_12", "http://www.youtube.com/watch?v=abcdEFGH_12",
                      "https://www.youtube.com/watch?v=abcdEFGH_1", "https://www.youtube.com/watch?v=abcdEFGH_123",
                      "https://www.youtube.com/watch?v=abcd.FGH_12", "https://www.youtube.com/watch?v=abcd%20FGH_12",
                      "https://www.youtube.com/watch?v=abcdEFGH_1%C3%A9", "https://www.youtube.com/watch?v=",
                      "https://www.youtube.com/watch", "https://www.youtube.com/watch/abcdEFGH_12",
                      "https://www.youtube.com/shorts/", "https://www.youtube.com/shorts/abcdEFGH_12/more",
                      "https://youtu.be/abcdEFGH_12/more", "https://youtu.be/", "https://www.youtube.com/@channel",
                      "https://www.youtube.com/abcdEFGH_12", "https://gaming.youtube.com/watch?v=abcdEFGH_12"] {
            XCTAssertNil(ChatLinkPreviews.youTubeVideoID(other), other)
        }
        XCTAssertEqual(ChatLinkPreviews.oEmbedURL(videoID: Self.videoID),
                       "https://www.youtube.com/oembed?format=json&url=https%3A%2F%2Fwww.youtube.com%2Fwatch%3Fv%3DabcdEFGH_12")
    }

    func testOEmbedGivesTitleChannelAndThumbnail() throws {
        let page = try XCTUnwrap(ChatLinkPreviews.parseOEmbed(Self.goodOEmbed))
        XCTAssertEqual(page, .init(siteName: "YouTube", title: "Quarterly update", summary: "Sample Channel",
                                   imageURL: Self.thumbnail))
        let bare = try XCTUnwrap(ChatLinkPreviews.parseOEmbed(Self.oEmbed(#""title":"Only a title""#)))
        XCTAssertEqual(bare, .init(siteName: "YouTube", title: "Only a title", summary: nil, imageURL: nil))
    }

    func testOEmbedThatIsMalformedOrHostileIsCleanedOrRefused() throws {
        for raw in ["", "not json", "[]", "\"Quarterly update\"", "{", "{\"title\":42}", "{\"title\":null}",
                    "{\"title\":[\"Quarterly update\"]}", "{\"title\":\"   \"}", "{\"author_name\":\"Sample Channel\"}"] {
            XCTAssertNil(ChatLinkPreviews.parseOEmbed(Data(raw.utf8)), raw)
        }
        let wrongTypes = try XCTUnwrap(ChatLinkPreviews.parseOEmbed(Self.oEmbed(
            #""title":"Quarterly update","author_name":7,"thumbnail_url":{"url":"https://i.ytimg.com/a.jpg"}"#)))
        XCTAssertNil(wrongTypes.summary)
        XCTAssertNil(wrongTypes.imageURL)
        for unsafe in ["http://i.ytimg.com/vi/a.jpg", "https://10.0.0.1/a.jpg", "https://i.ytimg.com:8443/a.jpg",
                       "/vi/abcdEFGH_12/hqdefault.jpg", "javascript:alert(1)", "https://user@i.ytimg.com/a.jpg"] {
            let page = ChatLinkPreviews.parseOEmbed(Self.oEmbed(#""title":"Quarterly update","thumbnail_url":"\#(unsafe)""#))
            XCTAssertNil(page?.imageURL ?? nil, unsafe)
        }
        let long = String(repeating: "word ", count: 500)
        let hostile = try XCTUnwrap(ChatLinkPreviews.parseOEmbed(Self.oEmbed(
            "\"title\":\"Safe\u{202E}txt.exe\u{200B}\\n\\ttitle\",\"author_name\":\"\(long)\"")))
        XCTAssertEqual(hostile.title, "Safetxt.exe title", "hidden and bidi characters dropped, white space collapsed")
        XCTAssertLessThanOrEqual(hostile.summary?.unicodeScalars.count ?? .max, ChatLinkPreviews.summaryLimit + 1)
    }

    func testAYouTubeLinkAsksOEmbedThenTheThumbnailWithoutCookies() async throws {
        let oEmbed = ChatLinkPreviews.oEmbedURL(videoID: Self.videoID)
        RemoteStubProtocol.state.reset([
            oEmbed: .init(status: 200, headers: ["Content-Type": "application/json"], body: Self.goodOEmbed),
            Self.thumbnail: .init(status: 200, headers: ["Content-Type": "image/jpeg"],
                                  body: RemoteImageFetchTests.image(width: 480, height: 360)),
        ])
        let (transport, session) = streaming()
        defer { session.finishTasksAndInvalidate() }
        let preview = try await ChatLinkPreviews.fetch("https://youtu.be/abcdEFGH_12?si=x1", transport: transport)
        XCTAssertEqual(preview?.title, "Quarterly update")
        XCTAssertEqual(preview?.siteName ?? nil, "YouTube")
        XCTAssertEqual(preview?.summary ?? nil, "Sample Channel")
        let thumb = try XCTUnwrap(preview?.image)
        let size = try XCTUnwrap(NSImage(data: thumb)?.representations.first)
        XCTAssertLessThanOrEqual(max(size.pixelsWide, size.pixelsHigh), ChatLinkPreviews.thumbnailSide, "downscaled")
        let seen = RemoteStubProtocol.state.requests
        XCTAssertEqual(seen.map { $0.url?.absoluteString }, [oEmbed, Self.thumbnail], "never the video's page")
        XCTAssertEqual(seen.first?.value(forHTTPHeaderField: "Accept"), ChatLinkPreviews.oEmbedAccept)
        for request in seen {
            XCTAssertNil(request.value(forHTTPHeaderField: "Cookie"))
            XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
            XCTAssertNil(request.value(forHTTPHeaderField: "Referer"))
            XCTAssertEqual(request.value(forHTTPHeaderField: "User-Agent"), RemoteImageFetchPolicy.userAgent)
        }
        // A video YouTube does not describe (private, removed): no preview,
        // remembered as such; a failure that may pass: nothing.
        RemoteStubProtocol.state.reset([oEmbed: .init(status: 404, headers: [:], body: Data())])
        let missing = try await ChatLinkPreviews.fetch("https://www.youtube.com/watch?v=abcdEFGH_12", transport: transport)
        XCTAssertNil(missing)
        RemoteStubProtocol.state.reset([oEmbed: .init(status: 503, headers: [:], body: Data())])
        do {
            _ = try await ChatLinkPreviews.fetch("https://www.youtube.com/shorts/abcdEFGH_12", transport: transport)
            XCTFail("a 503 may pass: it throws, nothing is stored")
        } catch {}
        // Too long an answer is refused, even streamed.
        let huge = Self.oEmbed(#""title":"Quarterly update","pad":""# + String(repeating: "x", count: 40_000) + "\"")
        RemoteStubProtocol.state.reset([oEmbed: .init(status: 200, headers: ["Content-Type": "application/json"],
                                                      body: huge, chunked: true)])
        let refused = try await ChatLinkPreviews.fetch("https://youtu.be/abcdEFGH_12", transport: transport)
        XCTAssertNil(refused)
    }

    func testALookAlikeYouTubeHostKeepsThePagePath() async throws {
        let lookAlike = "https://youtube.com.evil.example/watch?v=abcdEFGH_12"
        RemoteStubProtocol.state.reset([
            lookAlike: .init(status: 200, headers: ["Content-Type": "text/html"], body: Self.html("<title>Page</title>")),
        ])
        let (transport, session) = streaming()
        defer { session.finishTasksAndInvalidate() }
        let preview = try await ChatLinkPreviews.fetch(lookAlike, transport: transport)
        XCTAssertEqual(preview?.title, "Page")
        XCTAssertNil(preview?.siteName ?? nil)
        XCTAssertEqual(RemoteStubProtocol.state.requests.map { $0.url?.absoluteString }, [lookAlike])
        XCTAssertEqual(RemoteStubProtocol.state.requests.first?.value(forHTTPHeaderField: "Accept"),
                       ChatLinkPreviews.acceptHeader)
    }

    // MARK: - Reddit (DEC-336)

    nonisolated static let redditPost = "https://www.reddit.com/r/samplegardens/comments/1abc2d/"
    nonisolated static let redditOEmbed =
        "https://www.reddit.com/oembed?url=https%3A%2F%2Fwww.reddit.com%2Fr%2Fsamplegardens%2Fcomments%2F1abc2d%2F"
    /// For a link that names no community.
    nonisolated static let redditOEmbedNoSub =
        "https://www.reddit.com/oembed?url=https%3A%2F%2Fwww.reddit.com%2Fr%2Freddit%2Fcomments%2F1abc2d%2F"
    /// Reddit's answer in its recorded shape, with an invented post.
    nonisolated private static let goodRedditOEmbed = oEmbed("""
        "author_name":"sample_gardener","html":"\\u003cblockquote\\u003eNever shown\\u003c/blockquote\\u003e",
        "provider_name":"reddit","provider_url":"https://www.reddit.com","title":"My first \u{2019}tomatoes\u{2019}",
        "type":"rich","height":316,"thumbnail_url":"https://i.example.com/a.png"
        """)

    func testRedditLinksAreKnownByTheirHostAndCheckedParts() {
        let post = ChatLinkPreviews.RedditLink.post(sub: "samplegardens", id: "1abc2d")
        for link in [Self.redditPost, "https://reddit.com/r/samplegardens/comments/1abc2d",
                     "https://old.reddit.com/r/samplegardens/comments/1abc2d/my_first/?utm_source=share",
                     "https://new.reddit.com/r/samplegardens/comments/1abc2d/my_first/",
                     "https://m.reddit.com/r/samplegardens/comments/1abc2d/my_first/k9xyz/?context=3"] {
            XCTAssertEqual(ChatLinkPreviews.redditLink(link), post, link)
        }
        XCTAssertEqual(ChatLinkPreviews.redditLink("https://www.reddit.com/r/samplegardens/s/AbCdEf1234?share_id=x"),
                       .share(sub: "samplegardens", token: "AbCdEf1234"))
        for link in ["https://redd.it/1abc2d", "https://www.reddit.com/comments/1abc2d",
                     "https://www.reddit.com/comments/1abc2d/my_first/?utm_source=share",
                     "https://www.reddit.com/gallery/1abc2d"] {
            XCTAssertEqual(ChatLinkPreviews.redditLink(link), .post(sub: nil, id: "1abc2d"), link)
        }
        for other in ["https://www.reddit.com/", "https://www.reddit.com/r/samplegardens/",
                      "https://www.reddit.com/user/sample_gardener/", "https://redd.it/", "https://redd.it/1abc2d/more",
                      "https://redd.it/1ABC2D", "https://www.reddit.com/gallery/", "https://www.reddit.com/comments/1abc%26x",
                      "https://www.reddit.com/r/samplegardens/about/1abc2d/",
                      "https://www.reddit.com/r/sample%E2%84%AA/comments/1abc2d/",
                      "https://www.reddit.com/r/samplegardens/comments/", "https://www.reddit.com/r/a/comments/1abc2d/",
                      "https://www.reddit.com/r/sample%26x/comments/1abc2d/",
                      "https://www.reddit.com/r/samplegardens/comments/1abc%0A/",
                      "https://www.reddit.com/r/samplegardens/comments/1abc%26url/",
                      "https://www.reddit.com/r/samplegardens/comments/12345678901/",
                      "https://www.reddit.com/r/samplegardens/s/Ab%3FcD", "https://www.reddit.com/r/samplegardens/s/Ab/x"] {
            XCTAssertEqual(ChatLinkPreviews.redditLink(other), .other, other)
        }
        for page in ["https://reddit.com.evil.example/r/samplegardens/comments/1abc2d/",
                     "https://notreddit.com/r/samplegardens/comments/1abc2d/",
                     "https://evil.example/www.reddit.com/r/samplegardens/comments/1abc2d/",
                     "http://www.reddit.com/r/samplegardens/comments/1abc2d/"] {
            XCTAssertNil(ChatLinkPreviews.redditLink(page), page)
        }
        XCTAssertEqual(ChatLinkPreviews.redditOEmbedURL(sub: "samplegardens", id: "1abc2d"), Self.redditOEmbed)
        XCTAssertEqual(ChatLinkPreviews.redditOEmbedURL(sub: nil, id: "1abc2d"), Self.redditOEmbedNoSub)
    }

    func testARedditPostAsksOnlyOEmbedAndShowsTitleAuthorAndCommunity() async throws {
        let (transport, session) = streaming()
        defer { session.finishTasksAndInvalidate() }
        func fetch(_ body: Data) async throws -> ChatLinkPreview? {
            RemoteStubProtocol.state.reset([
                Self.redditOEmbed: .init(status: 200, headers: ["Content-Type": "application/json"], body: body),
            ])
            return try await ChatLinkPreviews.fetch(
                "https://old.reddit.com/r/samplegardens/comments/1abc2d/my_first/?utm_source=share", transport: transport)
        }
        let preview = try await fetch(Self.goodRedditOEmbed)
        XCTAssertEqual(preview, ChatLinkPreview(siteName: "Reddit", title: "My first \u{2019}tomatoes\u{2019}",
                                                summary: "u/sample_gardener in r/samplegardens", image: nil))
        let seen = RemoteStubProtocol.state.requests
        XCTAssertEqual(seen.map { $0.url?.absoluteString }, [Self.redditOEmbed], "no page, no image, no tracking")
        XCTAssertEqual(seen.first?.value(forHTTPHeaderField: "Accept"), ChatLinkPreviews.oEmbedAccept)
        XCTAssertEqual(seen.first?.value(forHTTPHeaderField: "User-Agent"), RemoteImageFetchPolicy.userAgent)
        XCTAssertNil(seen.first?.value(forHTTPHeaderField: "Cookie"))
        // Wrong types and hidden characters.
        let odd = try await fetch(Self.oEmbed("\"title\":\"Safe\u{202E}txt\\n title\",\"author_name\":7"))
        XCTAssertEqual(odd?.title, "Safetxt title")
        XCTAssertEqual(odd?.summary, "r/samplegardens")
        let untitled = try await fetch(Self.oEmbed(#""title":42,"author_name":"sample_gardener""#))
        XCTAssertNil(untitled)
        let huge = try await fetch(Self.oEmbed(#""title":"Long","pad":""# + String(repeating: "x", count: 40_000) + "\""))
        XCTAssertNil(huge, "too long an answer is refused")
    }

    func testARedditShareLinkIsResolvedAndItsTrackingDropped() async throws {
        let share = "https://www.reddit.com/r/samplegardens/s/AbCdEf1234"
        let (transport, session) = streaming()
        defer { session.finishTasksAndInvalidate() }
        func fetch(landingAt target: String) async throws -> ChatLinkPreview? {
            RemoteStubProtocol.state.reset([
                share: .init(status: 301, headers: ["Location": target], body: Data(), redirectTo: URL(string: target)),
                target: .init(status: 200, headers: ["Content-Type": "text/html"], body: Self.html("<title>Reddit</title>")),
                Self.redditOEmbed: .init(status: 200, headers: ["Content-Type": "application/json"],
                                         body: Self.goodRedditOEmbed),
            ])
            return try await ChatLinkPreviews.fetch(share + "?utm_name=x", transport: transport)
        }
        let full = Self.redditPost + "my_first/?share_id=TRACK&utm_source=share"
        let preview = try await fetch(landingAt: full)
        XCTAssertEqual(preview?.summary, "u/sample_gardener in r/samplegardens")
        XCTAssertEqual(RemoteStubProtocol.state.requests.map { $0.url?.absoluteString }, [share, full, Self.redditOEmbed])
        // An expired token lands on the community; any other site is not asked about.
        for target in ["https://www.reddit.com/r/samplegardens/", "https://news.example.com/r/samplegardens/comments/1abc2d/"] {
            let none = try await fetch(landingAt: target)
            XCTAssertNil(none, target)
            XCTAssertEqual(RemoteStubProtocol.state.requests.map { $0.url?.absoluteString }, [share, target])
        }
    }

    func testARedditPostLinkWithoutACommunityShowsOnlyTheAuthor() async throws {
        let (transport, session) = streaming()
        defer { session.finishTasksAndInvalidate() }
        for (body, summary) in [(Self.goodRedditOEmbed, "u/sample_gardener"), (Self.oEmbed(#""title":"Untold""#), nil)] {
            RemoteStubProtocol.state.reset([
                Self.redditOEmbedNoSub: .init(status: 200, headers: ["Content-Type": "application/json"], body: body),
            ])
            let preview = try await ChatLinkPreviews.fetch("https://redd.it/1abc2d", transport: transport)
            XCTAssertNotNil(preview)
            XCTAssertEqual(preview?.summary, summary)
            XCTAssertEqual(RemoteStubProtocol.state.requests.map { $0.url?.absoluteString }, [Self.redditOEmbedNoSub])
        }
    }

    /// A shortener, or a Reddit host that is not listed: the page's final
    /// address decides.
    func testALinkThatEndsOnRedditFollowsTheRedditRules() async throws {
        let (transport, session) = streaming()
        defer { session.finishTasksAndInvalidate() }
        func fetch(_ link: String, landingAt target: String) async throws -> ChatLinkPreview? {
            RemoteStubProtocol.state.reset([
                link: .init(status: 301, headers: ["Location": target], body: Data(), redirectTo: URL(string: target)),
                target: .init(status: 200, headers: ["Content-Type": "text/html"], body: Self.html("<title>Reddit</title>")),
                Self.redditOEmbed: .init(status: 200, headers: ["Content-Type": "application/json"],
                                         body: Self.goodRedditOEmbed),
            ])
            return try await ChatLinkPreviews.fetch(link, transport: transport)
        }
        let np = "https://np.reddit.com/r/samplegardens/comments/1abc2d/"
        let post = try await fetch(np, landingAt: Self.redditPost)
        XCTAssertEqual(post?.summary, "u/sample_gardener in r/samplegardens")
        XCTAssertEqual(RemoteStubProtocol.state.requests.map { $0.url?.absoluteString },
                       [np, Self.redditPost, Self.redditOEmbed])
        let community = "https://www.reddit.com/r/samplegardens/"
        let none = try await fetch(Self.page, landingAt: community)
        XCTAssertNil(none, "no card that says only Reddit")
        XCTAssertEqual(RemoteStubProtocol.state.requests.map { $0.url?.absoluteString }, [Self.page, community])
    }

    func testARedditLinkWithNothingToSayHasNoCard() async throws {
        let (transport, session) = streaming()
        defer { session.finishTasksAndInvalidate() }
        // A community or a profile: no card, and no request.
        for link in ["https://www.reddit.com/r/samplegardens/", "https://www.reddit.com/user/sample_gardener/"] {
            RemoteStubProtocol.state.reset([
                link: .init(status: 200, headers: ["Content-Type": "text/html"], body: Self.html("<title>Reddit</title>")),
            ])
            let none = try await ChatLinkPreviews.fetch(link, transport: transport)
            XCTAssertNil(none, link)
            XCTAssertTrue(RemoteStubProtocol.state.requests.isEmpty, link)
        }
        // Refused (private, deleted): none, remembered. A 429 may pass: it throws.
        for status in [403, 404] {
            RemoteStubProtocol.state.reset([Self.redditOEmbed: .init(status: status, headers: [:], body: Data())])
            let none = try await ChatLinkPreviews.fetch(Self.redditPost, transport: transport)
            XCTAssertNil(none, "\(status)")
        }
        RemoteStubProtocol.state.reset([Self.redditOEmbed: .init(status: 429, headers: [:], body: Data())])
        do {
            _ = try await ChatLinkPreviews.fetch(Self.redditPost, transport: transport)
            XCTFail("a 429 may pass: it throws, nothing is stored")
        } catch {}
    }

    func testStoredRedditCardsAreDroppedOnceByTheMigration() throws {
        let q = try DatabaseQueue()
        try AppDatabase.migrator.migrate(q, upTo: "v112")
        let kept = ["https://news.example.com/?u=https://www.reddit.com/r/samplegardens/", "https://news.example.com/story",
                    "https://notreddit.com/r/samplegardens/"]
        try q.write { db in
            try db.execute(sql: "INSERT INTO account (id, displayName) VALUES ('a@example.com', 'A')")
            try db.execute(sql: "INSERT INTO googleChatAccount (accountId) VALUES ('a@example.com')")
            for url in kept + [Self.redditPost, "https://www.reddit.com", "https://reddit.com?x=1",
                               "https://old.reddit.com/r/samplegardens/", "https://new.reddit.com/", "https://m.reddit.com/",
                               "https://redd.it/1abc2d", "https://np.reddit.com/r/samplegardens/"] {
                // Only the `np.` row goes for its title.
                let title = url.contains("//np.") ? "Reddit" : "Reddit gardens"
                try ChatLinkPreviewRecord(accountId: "a@example.com", url: url, fetchedAt: Self.clock, title: title,
                                          siteName: nil, summary: nil, imageData: nil, byteCount: 10).insert(db)
            }
        }
        try AppDatabase.migrator.migrate(q)
        let left = try q.read { try String.fetchAll($0, sql: "SELECT url FROM googleChatLinkPreview ORDER BY url") }
        XCTAssertEqual(left, kept)
    }

    // MARK: - Cache

    /// A transport that serves one page (with a title unless `titled` is
    /// false) and counts its requests.
    private final class FakeWeb: @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0
        var titled = true
        /// Set: the page names an image, answered with this status.
        var imageStatus: Int?
        var requests: Int { lock.withLock { count } }
        var transport: RemoteImageTransport {
            RemoteImageTransport(fetch: { [self] request, _, _ in
                let (titled, imageStatus) = lock.withLock { () -> (Bool, Int?) in
                    count += 1
                    return (self.titled, self.imageStatus)
                }
                if request.url?.path == "/i.png" {
                    return (Data(), HTTPURLResponse(url: request.url!, statusCode: imageStatus ?? 404,
                                                    httpVersion: nil, headerFields: ["Content-Type": "image/png"])!)
                }
                let image = imageStatus == nil ? "" : "<meta property=\"og:image\" content=\"/i.png\">"
                let body = ChatLinkPreviewTests.html((titled ? "<title>Cached</title>" : "") + image)
                return (body, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil,
                                              headerFields: ["Content-Type": "text/html"])!)
            }, resolve: { _ in [[93, 184, 216, 34]] })
        }
    }

    private final class LinkClock {
        var now: Date
        init(_ now: Date) { self.now = now }
    }

    private func integration(_ h: Harness, web: FakeWeb, clock: LinkClock) -> ChatIntegration {
        var deps = h.chat.deps
        deps.linkTransport = web.transport
        let chat = ChatIntegration(dependencies: deps, now: { clock.now })
        chat.load(accountId: Self.account)
        return chat
    }

    func testPreviewsAreCachedUntilTheyExpireNoPreviewToo() async throws {
        let h = try Harness()
        try h.connectedAccount()
        let web = FakeWeb()
        let clock = LinkClock(Self.clock)
        let chat = integration(h, web: web, clock: clock)
        let first = await chat.linkPreview(accountId: Self.account, url: Self.page)
        XCTAssertEqual(first?.title, "Cached")
        let again = await chat.linkPreview(accountId: Self.account, url: Self.page)
        XCTAssertEqual(again, first)
        XCTAssertEqual(web.requests, 1, "the cache answered")
        // A page without a preview is remembered too.
        let other = "https://news.example.com/none"
        web.titled = false
        let none = await chat.linkPreview(accountId: Self.account, url: other)
        XCTAssertNil(none)
        let noneAgain = await chat.linkPreview(accountId: Self.account, url: other)
        XCTAssertNil(noneAgain)
        XCTAssertEqual(web.requests, 2)
        XCTAssertEqual(try h.count("googleChatLinkPreview"), 2)
        // Past the lifetime: fetched again.
        clock.now = Self.clock.addingTimeInterval(ChatLinkPreviews.lifetime + 60)
        web.titled = true
        let fresh = await chat.linkPreview(accountId: Self.account, url: other)
        XCTAssertEqual(fresh?.title, "Cached")
        XCTAssertEqual(web.requests, 3)
        // An unnormalized URL is refused before any request.
        let odd = await chat.linkPreview(accountId: Self.account, url: "https://NEWS.example.com/story#x")
        XCTAssertNil(odd)
        XCTAssertEqual(web.requests, 3)
    }

    /// An image that fails for a reason that may pass (503) saves nothing:
    /// no image-less card for a week. A refused one (404) is "no image".
    func testAnImageFailureThatMayPassStoresNothing() async throws {
        let h = try Harness()
        try h.connectedAccount()
        let web = FakeWeb()
        web.imageStatus = 503
        let chat = integration(h, web: web, clock: LinkClock(Self.clock))
        let failed = await chat.linkPreview(accountId: Self.account, url: Self.page)
        XCTAssertNil(failed)
        XCTAssertEqual(web.requests, 2, "the page and its image")
        XCTAssertEqual(try h.count("googleChatLinkPreview"), 0)
        web.imageStatus = 404
        let refused = await chat.linkPreview(accountId: Self.account, url: Self.page)
        XCTAssertEqual(refused?.title, "Cached")
        XCTAssertNil(refused?.image)
        XCTAssertEqual(try h.count("googleChatLinkPreview"), 1)
    }

    func testSettingOffMeansNoRequestAndNoCard() async throws {
        UserDefaults.standard.set(false, forKey: ChatLinkPreviews.enabledKey)
        let h = try Harness()
        try h.connectedAccount()
        let web = FakeWeb()
        let chat = integration(h, web: web, clock: LinkClock(Self.clock))
        let preview = await chat.linkPreview(accountId: Self.account, url: Self.page)
        XCTAssertNil(preview)
        XCTAssertEqual(web.requests, 0)
        XCTAssertEqual(try h.count("googleChatLinkPreview"), 0)
        // The demo's shell neither.
        let shell = ChatShell(demo: true)
        await shell.loadLinkPreview(ChatDemo.linkPage, in: ChatDemo.account + "|spaces/demoGarden")
        XCTAssertTrue(shell.linkPreviews.isEmpty)
    }

    func testChatOffMeansNoRequest() async throws {
        let h = try Harness(enabled: false)
        let web = FakeWeb()
        let chat = integration(h, web: web, clock: LinkClock(Self.clock))
        let preview = await chat.linkPreview(accountId: Self.account, url: Self.page)
        XCTAssertNil(preview)
        XCTAssertEqual(web.requests, 0)
    }

    private func store(_ h: Harness, _ url: String, at: Date, bytes: Int = 4, budget: Int = ChatLinkPreviews.budgetBytes) throws {
        try h.db.write { db in
            try ChatStore.saveLinkPreview(db, accountId: Self.account, url: url,
                                          preview: ChatLinkPreview(siteName: "s", title: "t", summary: nil,
                                                                   image: Data(count: bytes)),
                                          at: at, budget: budget)
        }
    }

    /// A cached message linking to `urls`.
    private func seedLinks(_ h: Harness, _ urls: [String]) throws {
        try h.seedSpace()
        try h.db.write { db in
            try db.execute(sql: "UPDATE googleChatMessage SET text = ?",
                           arguments: ["see " + urls.joined(separator: " and ")])
        }
    }

    func testEveryPurgeOfTheChatCacheTakesThePreviews() throws {
        let h = try Harness()
        try h.connectedAccount()
        let old = "https://news.example.com/old"
        // The message spells the link differently from its normalized key.
        try seedLinks(h, ["https://NEWS.example.com/story#top", old])
        try store(h, Self.page, at: Self.clock)
        try store(h, old, at: Self.clock.addingTimeInterval(-ChatLinkPreviews.lifetime - 60))
        try store(h, "https://news.example.com/unlinked", at: Self.clock)
        try h.db.write { try ChatStore.purge($0, now: Self.clock) }
        XCTAssertEqual(try h.db.read { try String.fetchAll($0, sql: "SELECT url FROM googleChatLinkPreview") },
                       [Self.page], "the hourly purge drops expired ones and those no message links to")
        // Deleted means gone: the message goes, its preview with it.
        try h.db.write { db in
            try db.execute(sql: "DELETE FROM googleChatMessage")
            try ChatStore.purge(db, now: Self.clock)
        }
        XCTAssertEqual(try h.count("googleChatLinkPreview"), 0)
        for purge: (Database) throws -> Void in [
            { try ChatStore.purgeAtLaunch($0, enabled: false, now: Self.clock) },   // Chat off
            { try ChatStore.forget($0, accountId: Self.account) },                  // disconnect
            { try ChatStore.wipe($0, accountId: Self.account) },                    // Google refused
            { _ = try Account.deleteOne($0, key: Self.account) },                   // account removed
        ] {
            let again = try Harness()
            try again.connectedAccount()
            try store(again, Self.page, at: Self.clock)
            try again.db.write { try purge($0) }
            XCTAssertEqual(try again.count("googleChatLinkPreview"), 0)
        }
        // Not stored for an account that is not connected.
        let none = try Harness()
        try store(none, Self.page, at: Self.clock)
        XCTAssertEqual(try none.count("googleChatLinkPreview"), 0)
    }

    func testTheBudgetDropsTheOldestFirst() throws {
        let h = try Harness()
        try h.connectedAccount()
        let budget = 200
        try store(h, "https://a.example.com/", at: Self.clock, bytes: 100, budget: budget)
        try store(h, "https://b.example.com/", at: Self.clock.addingTimeInterval(1), bytes: 100, budget: budget)
        XCTAssertEqual(try h.db.read { try String.fetchAll($0, sql: "SELECT url FROM googleChatLinkPreview") },
                       ["https://b.example.com/"])
    }

    // MARK: - Demo

    func testTheDemoLinkHasACardFromItsFakeSite() async throws {
        let shell = ChatShell(demo: true)
        let id = ChatDemo.account + "|spaces/demoGarden"
        let message = try XCTUnwrap(shell.messages[id]?.first { $0.id == "g3" })
        let url = try XCTUnwrap(ChatLinkPreviews.link(in: ChatMarkup.parse(message.text, syntax: .chat),
                                                      richLinks: message.richLinks))
        XCTAssertEqual(url, ChatDemo.linkPage)
        await shell.loadLinkPreview(url, in: id)
        let shown = try XCTUnwrap(shell.linkPreviews[ChatShell.linkPreviewKey(accountId: ChatDemo.account, url: url)])
        XCTAssertEqual(shown.preview.title, "Lake Loop & Ridge Trail")
        XCTAssertEqual(shown.preview.siteName, "Example Trails")
        XCTAssertNotNil(shown.image, "the relative og:image was fetched from the fake")
        // Another demo link: the fake answers 404, no card.
        await shell.loadLinkPreview("https://travel.example.com/trip_2027/tickets", in: id)
        XCTAssertEqual(shell.linkPreviews.count, 1)
        // The YouTube link: from the fake oEmbed answer (DEC-280).
        let video = try XCTUnwrap(shell.messages[id]?.first { $0.id == "g4" })
        XCTAssertEqual(ChatLinkPreviews.link(in: ChatMarkup.parse(video.text, syntax: .chat), richLinks: []),
                       ChatDemo.videoLink)
        await shell.loadLinkPreview(ChatDemo.videoLink, in: id)
        let card = try XCTUnwrap(shell.linkPreviews[ChatShell.linkPreviewKey(accountId: ChatDemo.account,
                                                                              url: ChatDemo.videoLink)])
        XCTAssertEqual(card.preview.title, "Quarterly update")
        XCTAssertEqual(card.preview.summary, "Sample Channel")
        XCTAssertNotNil(card.image, "the thumbnail was fetched from the fake")
    }

    func testLinkPreviewCodeHasNoLogging() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Sources/DreaMail/Chat/ChatLinkPreviews.swift"),
                                encoding: .utf8)
        for forbidden in ["NSLog", "os_log", "Logger(", "print(", "DiagnosticLog", "PerfMetrics"] {
            XCTAssertFalse(source.contains(forbidden), forbidden)
        }
    }
}
