import XCTest

final class OllamaEndpointTests: XCTestCase {
    private var savedURL: String!
    private var savedAllow: Bool!
    private var savedEnabled: Any?

    override func setUp() {
        super.setUp()
        savedURL = Ollama.baseURL
        savedAllow = Ollama.allowRemoteEndpoint
        savedEnabled = UserDefaults.standard.object(forKey: Ollama.enabledKey)
        Ollama.setEnabled(true)
    }

    override func tearDown() {
        Ollama.baseURL = savedURL
        Ollama.allowRemoteEndpoint = savedAllow
        UserDefaults.standard.set(savedEnabled, forKey: Ollama.enabledKey)
        super.tearDown()
    }

    /// "Use Ollama" off: no request may reach the Ollama URL (DEC-167).
    func testSwitchedOffRefusesEveryRequest() async {
        Ollama.baseURL = "http://127.0.0.1:11434"
        Ollama.setEnabled(false)
        let url = URL(string: "\(Ollama.baseURL)/api/chat")!
        XCTAssertThrowsError(try Ollama.validateEndpoint(url)) { error in
            XCTAssertEqual(error as? Ollama.OllamaError, .switchedOff)
        }
        do {
            _ = try await Ollama.installedModels()
            XCTFail("listed models with Ollama off")
        } catch {
            XCTAssertEqual(error as? Ollama.OllamaError, .switchedOff)
        }
    }

    /// The first request asks Ollama where the model runs, once for all.
    func testTheOriginOfAModelIsReadOnceBeforeItIsUsed() async {
        Ollama.baseURL = "http://127.0.0.1:59001" // reads are kept per server
        let config = LLMProviderConfig(id: UUID(), kind: .ollama, label: "Local", baseURL: Ollama.baseURL,
                                       defaultModel: "m", authMode: .apiKey)
        let network = LLMRecordingTransport()
        network.dataBody = Data(#"{"models":[{"name":"here:1b"},{"name":"copy:1b","remote_host":"https://ollama.com"}]}"#.utf8)
        XCTAssertTrue(LLMRemotePolicy.hidesSensitiveValues(config, model: "here:1b"))
        async let first = Ollama.knowsOrigin(config, model: "here:1b", transport: network.transport)
        async let second = Ollama.knowsOrigin(config, model: "copy:1b", transport: network.transport)
        let known = await [first, second]
        XCTAssertEqual(known, [true, true])
        XCTAssertFalse(LLMRemotePolicy.hidesSensitiveValues(config, model: "here:1b"))
        XCTAssertTrue(LLMRemotePolicy.isOllamaCloudModel("copy:1b"))
        let other = await Ollama.knowsOrigin(config, model: "other:1b", transport: network.transport)
        XCTAssertFalse(other)
        XCTAssertEqual(network.requests.map(\.url?.path), ["/api/tags"])
    }

    func testAModelReadIsTriedAgainAfterAMinute() async {
        let origins = Ollama.ModelOrigins(), start = Date(), network = LLMRecordingTransport()
        for seconds in [0.0, 30, 61] {
            await origins.readOnce(now: start + seconds) {
                _ = try? await network.transport.data(URLRequest(url: URL(string: "http://127.0.0.1/")!))
            }
        }
        XCTAssertEqual(network.requests.count, 2)
    }

    /// `stream` itself asks, before it chooses what to hide.
    func testARequestToAnUnreadModelReadsItsOriginFirst() async {
        Ollama.baseURL = "http://127.0.0.1:59002"
        let config = LLMProviderConfig(id: UUID(), kind: .ollama, label: "Local", baseURL: Ollama.baseURL,
                                       defaultModel: "m", authMode: .apiKey)
        let network = LLMRecordingTransport()
        network.dataBody = Data(#"{"models":[{"name":"here:2b"}]}"#.utf8)
        let client = LLMClient(enabled: true, transport: network.transport)
        let stream = await client.stream(messages: [LLMMessage(role: .user, text: "Your code is 482915")], tools: [],
                                         config: config, model: "here:2b", task: .summaries)
        do { for try await _ in stream {} } catch {}
        XCTAssertEqual(network.requests.map(\.url?.path), ["/api/tags", "/api/chat"])
        let body = String(decoding: network.requests.last?.httpBody ?? Data(), as: UTF8.self)
        XCTAssertTrue(body.contains("482915"), body)
    }

    func testAnErrorSaysNothingOfWhereAModelRuns() async {
        Ollama.baseURL = "http://127.0.0.1:59003"
        Ollama.origins.record(model: "copy:3b", remote: true)
        let network = LLMRecordingTransport()
        network.dataBody = Data(#"{"error":"model not found"}"#.utf8)
        _ = await Ollama.supportsThinking(model: "copy:3b", transport: network.transport)
        XCTAssertEqual(network.requests.count, 1)
        XCTAssertEqual(Ollama.origins.isRemote("copy:3b"), true)
    }

    func testLoopbackAlwaysAllowed() throws {
        Ollama.baseURL = "http://127.0.0.1:11434"
        Ollama.allowRemoteEndpoint = false
        let url = URL(string: "\(Ollama.baseURL)/api/generate")!
        XCTAssertNoThrow(try Ollama.validateEndpoint(url))
    }

    func testRemoteHTTPRejected() {
        Ollama.baseURL = "http://evil.example:11434"
        Ollama.allowRemoteEndpoint = true
        let url = URL(string: "\(Ollama.baseURL)/api/generate")!
        XCTAssertThrowsError(try Ollama.validateEndpoint(url)) { error in
            XCTAssertEqual(error as? Ollama.OllamaError, .insecureEndpoint)
        }
    }

    func testRemoteHTTPSRequiresOptIn() {
        Ollama.baseURL = "https://gpu.example"
        Ollama.allowRemoteEndpoint = false
        let url = URL(string: "\(Ollama.baseURL)/api/generate")!
        XCTAssertThrowsError(try Ollama.validateEndpoint(url)) { error in
            XCTAssertEqual(error as? Ollama.OllamaError, .remoteNotAllowed)
        }

        Ollama.allowRemoteEndpoint = true
        XCTAssertNoThrow(try Ollama.validateEndpoint(url))
    }

    func testEnabledModelsFiltersDisabled() {
        let saved = Ollama.disabledModels
        defer { Ollama.disabledModels = saved }
        Ollama.disabledModels = ["llama3.2"]
        XCTAssertEqual(Ollama.enabledModels(installed: ["llama3.2", "qwen3"]), ["qwen3"])
        Ollama.disabledModels = []
        XCTAssertEqual(Ollama.enabledModels(installed: ["llama3.2"]), ["llama3.2"])
    }

    func testChat404BecomesModelMissingError() {
        let error = Ollama.chatFailure(status: 404, model: "llama3.2")
        XCTAssertEqual(error, .modelNotInstalled("llama3.2"))
        XCTAssertTrue(error?.errorDescription?.contains("llama3.2") == true)
        XCTAssertTrue(error?.errorDescription?.contains("ollama pull") == true)
    }

    func testNon404StatusesAreNotTranslated() {
        XCTAssertNil(Ollama.chatFailure(status: 500, model: "llama3.2"))
        XCTAssertNil(Ollama.chatFailure(status: 400, model: "llama3.2"))
    }
}

extension Ollama.OllamaError: Equatable {
    public static func == (lhs: Ollama.OllamaError, rhs: Ollama.OllamaError) -> Bool {
        switch (lhs, rhs) {
        case (.switchedOff, .switchedOff),
             (.insecureEndpoint, .insecureEndpoint),
             (.remoteNotAllowed, .remoteNotAllowed):
            return true
        case (.modelNotInstalled(let lhsModel), .modelNotInstalled(let rhsModel)):
            return lhsModel == rhsModel
        default:
            return false
        }
    }
}
