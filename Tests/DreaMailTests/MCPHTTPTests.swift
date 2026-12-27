import XCTest

final class MCPHTTPTests: XCTestCase {

    func testParseCompleteRequest() {
        let raw = """
            POST /mcp HTTP/1.1\r
            Host: 127.0.0.1\r
            Content-Type: application/json\r
            Content-Length: 17\r
            Authorization: Bearer secret\r
            \r
            {"jsonrpc":"2.0"}
            """
        let req = MCPHTTP.parse(Data(raw.utf8))
        XCTAssertEqual(req?.method, "POST")
        XCTAssertEqual(req?.path, "/mcp")
        XCTAssertEqual(req?.headers["content-type"], "application/json")
        XCTAssertEqual(req?.headers["authorization"], "Bearer secret")
        XCTAssertEqual(String(data: req?.body ?? Data(), encoding: .utf8), #"{"jsonrpc":"2.0"}"#)
    }

    func testParseStripsQueryFromPath() {
        let raw = "GET /mcp?x=1 HTTP/1.1\r\nContent-Length: 0\r\n\r\n"
        let req = MCPHTTP.parse(Data(raw.utf8))
        XCTAssertEqual(req?.path, "/mcp")
    }

    func testParsePartialReturnsNil() {
        let partial = Data("POST /mcp HTTP/1.1\r\nContent-Length: 10\r\n\r\n{}".utf8)
        XCTAssertNil(MCPHTTP.parse(partial), "body shorter than Content-Length")
        let noHeadersEnd = Data("POST /mcp HTTP/1.1\r\nContent-Length: 0\r\n".utf8)
        XCTAssertNil(MCPHTTP.parse(noHeadersEnd))
    }

    func testParseEmptyBodyWithoutContentLength() {
        let raw = "GET /mcp HTTP/1.1\r\nHost: localhost\r\n\r\n"
        let req = MCPHTTP.parse(Data(raw.utf8))
        XCTAssertEqual(req?.method, "GET")
        XCTAssertEqual(req?.body.count, 0)
    }

    func testResponseFormatting() {
        let body = Data(#"{"ok":true}"#.utf8)
        let data = MCPHTTP.response(
            status: 200, reason: "OK", contentType: "application/json", body: body)
        let text = String(data: data, encoding: .utf8)!
        XCTAssertTrue(text.hasPrefix("HTTP/1.1 200 OK\r\n"))
        XCTAssertTrue(text.contains("Content-Length: \(body.count)\r\n"))
        XCTAssertTrue(text.contains("Connection: close\r\n"))
        XCTAssertTrue(text.contains("Content-Type: application/json\r\n"))
        XCTAssertTrue(text.hasSuffix("\r\n\r\n{\"ok\":true}") || text.contains("\r\n\r\n{\"ok\":true}"))
        // Body is exact tail after blank line: find \r\n\r\n
        let sep = Data([0x0D, 0x0A, 0x0D, 0x0A])
        let range = data.range(of: sep)!
        XCTAssertEqual(data.subdata(in: range.upperBound..<data.endIndex), body)
    }

    func testBearerTokenExtraction() {
        XCTAssertEqual(
            MCPHTTP.bearerToken(from: ["authorization": "Bearer abc123"]),
            "abc123")
        XCTAssertEqual(
            MCPHTTP.bearerToken(from: ["authorization": "bearer  tok "]),
            "tok")
        XCTAssertNil(MCPHTTP.bearerToken(from: ["authorization": "Basic x"]))
        XCTAssertNil(MCPHTTP.bearerToken(from: [:]))
        XCTAssertNil(MCPHTTP.bearerToken(from: ["authorization": "Bearer "]))
    }

    // MARK: - Who may call (DEC-302)

    /// Status line code of the refusal, nil when the request may run.
    private func refusal(_ requestLine: String = "POST /mcp", headers: [String],
                         agents: [MCPAgent] = [MCPAgent(name: "Other", keyHash: MCPAgent.hash("other")),
                                               MCPAgent(name: "Mine", keyHash: MCPAgent.hash("secret"))]) throws -> String? {
        let raw = (["\(requestLine) HTTP/1.1"] + headers).joined(separator: "\r\n") + "\r\n\r\n"
        let request = try XCTUnwrap(MCPHTTP.parse(Data(raw.utf8)))
        switch MCPHTTP.admit(request, agents: agents) {
        case .refused(let response):
            return String(decoding: response, as: UTF8.self).components(separatedBy: " ")[1]
        case .agent(let agent):
            XCTAssertEqual(agent.name, "Mine")
            return nil
        }
    }

    private let bearer = "Authorization: Bearer secret"

    func testNativeClientWithoutOriginMayRun() throws {
        XCTAssertNil(try refusal(headers: [bearer]))
        // What Node's fetch sends: a Fetch-metadata header is no Origin.
        XCTAssertNil(try refusal(headers: [bearer, "Host: localhost:8765", "Sec-Fetch-Mode: cors"]))
    }

    func testAnyOriginIsForbiddenEvenWithTheToken() throws {
        let origins = [
            "Origin: https://evil.example.com",
            "Origin: http://127.0.0.1:8765",
            "Origin: http://localhost:6274",
            "Origin: http://[::1]:3000",
            "Origin: null",
            "Origin: NULL",
            "Origin:",
            "Origin: not a url",
            "Origin: http://127.0.0.1, https://evil.example.com",
            "ORIGIN: https://evil.example.com",
            "origin : https://evil.example.com",
        ]
        for origin in origins {
            XCTAssertEqual(try refusal(headers: [bearer, origin]), "403", origin)
        }
        XCTAssertEqual(try refusal(headers: [bearer, "Origin: https://evil.example.com", "Origin:"]), "403",
                       "several Origin headers")
    }

    func testOriginIsCheckedBeforePathMethodAndToken() throws {
        let origin = "Origin: https://evil.example.com"
        XCTAssertEqual(try refusal("GET /other", headers: [origin]), "403")
        XCTAssertEqual(try refusal("OPTIONS /mcp", headers: [origin]), "403")
        XCTAssertEqual(try refusal(headers: [origin]), "403")
    }

    func testOtherGatesStillHold() throws {
        XCTAssertEqual(try refusal("POST /other", headers: [bearer]), "404")
        XCTAssertEqual(try refusal("GET /mcp", headers: [bearer]), "405")
        XCTAssertEqual(try refusal(headers: []), "401")
        XCTAssertEqual(try refusal(headers: ["Authorization: Bearer wrong"]), "401")
        XCTAssertEqual(try refusal(headers: [bearer], agents: []), "401")
    }
}
