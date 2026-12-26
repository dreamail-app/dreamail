import FoundationModels
import XCTest

/// Apple's on-device model as a provider. A fake session stands in for the
/// system model: no test runs a generation.
final class LLMWireAppleOnDeviceTests: XCTestCase {
    // MARK: Availability

    func testAvailabilityMapsEverySystemReason() {
        XCTAssertEqual(AppleOnDevice.Availability(.available), .available)
        XCTAssertEqual(AppleOnDevice.Availability(.unavailable(.deviceNotEligible)), .deviceNotEligible)
        XCTAssertEqual(AppleOnDevice.Availability(.unavailable(.appleIntelligenceNotEnabled)), .notEnabled)
        XCTAssertEqual(AppleOnDevice.Availability(.unavailable(.modelNotReady)), .notReady)
        XCTAssertNil(AppleOnDevice.Availability.available.message)
        XCTAssertEqual(AppleOnDevice.Availability.notEnabled.message,
                       "Turn on Apple Intelligence in System Settings.")
        XCTAssertNotNil(AppleOnDevice.Availability.deviceNotEligible.message)
        XCTAssertNotNil(AppleOnDevice.Availability.notReady.message)
    }

    func testUITestPinOnlyAppliesInTheUITestBuild() {
        let pinned = ["DREAMAIL_UI_TEST": "1", "DREAMAIL_UI_TEST_APPLE_AI": "notEnabled"]
        XCTAssertEqual(AppleOnDevice.availability(environment: pinned,
                                                  bundleIdentifier: UITestIdentity.bundleID,
                                                  system: { .available }), .notEnabled)
        XCTAssertEqual(AppleOnDevice.availability(environment: pinned,
                                                  bundleIdentifier: "io.github.bateman.DreaMail",
                                                  system: { .available }), .available)
        XCTAssertEqual(AppleOnDevice.availability(environment: [:], bundleIdentifier: nil,
                                                  system: { .unavailable(.modelNotReady) }), .notReady)

        // A runner without the model: only the pinned "available" gets a window.
        let available = ["DREAMAIL_UI_TEST": "1", "DREAMAIL_UI_TEST_APPLE_AI": "available"]
        XCTAssertEqual(AppleOnDevice.contextSize(environment: available,
                                                 bundleIdentifier: UITestIdentity.bundleID, system: { 0 }), 4_096)
        XCTAssertEqual(AppleOnDevice.contextSize(environment: available,
                                                 bundleIdentifier: "io.github.bateman.DreaMail", system: { 0 }), 0)
        XCTAssertEqual(AppleOnDevice.contextSize(environment: pinned,
                                                 bundleIdentifier: UITestIdentity.bundleID, system: { 0 }), 0)
    }

    // MARK: Tasks by context window

    func testOffersOnlyTheTasksThatFitTheWindow() {
        let small = LLMTask.allCases.filter { AppleOnDevice.offers($0, contextSize: 4_096) }
        XCTAssertEqual(Set(small), [.summaries, .triage])
        let large = LLMTask.allCases.filter { AppleOnDevice.offers($0, contextSize: 8_192) }
        XCTAssertEqual(Set(large), [.summaries, .triage, .drafts, .suggest])
        // Tools: never, whatever the window.
        XCTAssertFalse(AppleOnDevice.offers(.askAI, contextSize: 1_000_000))
        XCTAssertFalse(AppleOnDevice.offers(.handle, contextSize: 1_000_000))
        XCTAssertFalse(AppleOnDevice.offers(.summaries, contextSize: 2_048))
    }

    func testListedWhenAvailableOrAlreadyChosen() {
        XCTAssertTrue(AppleOnDevice.listed(for: .summaries, availability: .available,
                                           assigned: false, contextSize: 4_096))
        XCTAssertFalse(AppleOnDevice.listed(for: .summaries, availability: .notEnabled,
                                            assigned: false, contextSize: 4_096))
        XCTAssertTrue(AppleOnDevice.listed(for: .summaries, availability: .notEnabled,
                                           assigned: true, contextSize: 4_096))
        XCTAssertFalse(AppleOnDevice.listed(for: .drafts, availability: .available,
                                            assigned: true, contextSize: 4_096))
    }

    func testThreadBudgetLeavesRoomForInstructionsAndAnswer() {
        XCTAssertEqual(AppleOnDevice.threadContextBudget(contextSize: 4_096), 7_680)
        XCTAssertEqual(AppleOnDevice.threadContextBudget(contextSize: 1_024), 2_000)
        XCTAssertEqual(LLMPrompts.threadContextBudget(for: .ollama), LLMPrompts.localThreadContextBudget)
        XCTAssertEqual(LLMPrompts.threadContextBudget(for: .anthropic), LLMPrompts.hostedThreadContextBudget)
        XCTAssertEqual(LLMPrompts.threadContextBudget(for: nil), LLMPrompts.hostedThreadContextBudget)
        XCTAssertLessThanOrEqual(LLMPrompts.threadContextBudget(for: .appleOnDevice, local: 6_000), 6_000)
    }

    // MARK: Privacy

    func testRunsOnThisMac() {
        let config = AppleOnDevice.config()
        XCTAssertFalse(LLMRemotePolicy.sendsMailOffDevice(config))
        XCTAssertFalse(AITriage.shouldSkipSilentAutoSort(config: config))
        XCTAssertFalse(LLMProviderStore.load(from: UserDefaults(suiteName: UUID().uuidString)!)
            .contains { $0.id == AppleOnDevice.providerID }, "never in Ask AI's provider list")
    }

    // MARK: Request and response shaping

    func testRequestJoinsSystemIntoInstructionsAndCapsOutput() throws {
        let request = try AppleOnDeviceWire.request(
            messages: [LLMMessage(role: .system, text: "Summarize."),
                       LLMMessage(role: .user, text: "Thread text")],
            tools: [], maxOutputTokens: 32)
        XCTAssertEqual(request, .init(instructions: "Summarize.", prompt: "Thread text",
                                      maximumResponseTokens: 32))
        let uncapped = try AppleOnDeviceWire.request(
            messages: [LLMMessage(role: .user, text: "Hi")], tools: [], maxOutputTokens: 0)
        XCTAssertNil(uncapped.instructions)
        XCTAssertNil(uncapped.maximumResponseTokens)
    }

    func testRequestRefusesTools() {
        let tool = LLMToolSpec(name: "search", description: "", inputSchemaJSON: "{}")
        XCTAssertThrowsError(try AppleOnDeviceWire.request(
            messages: [LLMMessage(role: .user, text: "Hi")], tools: [tool], maxOutputTokens: nil)) {
            XCTAssertEqual($0 as? AppleOnDeviceWire.WireError, .toolsUnsupported)
        }
    }

    func testErrorsAboutTheTextAreToldApart() {
        let wire = { AppleOnDeviceWire.wireError($0) as? AppleOnDeviceWire.WireError }
        let guardrail = LanguageModelError.guardrailViolation(.init(debugDescription: ""))
        XCTAssertEqual(wire(guardrail), .declined(guardrail.localizedDescription), "keeps the system's words")
        XCTAssertEqual(wire(LanguageModelError.contextSizeExceeded(
            .init(contextSize: 1, tokenCount: 2, debugDescription: ""))), .tooLong)
        XCTAssertNil(wire(LanguageModelError.rateLimited(.init(resetDate: nil, debugDescription: ""))),
                     "a busy model is not about the text")
        XCTAssertNil(wire(URLError(.timedOut)))
    }

    func testStreamStateTurnsSnapshotsIntoDeltas() {
        var state = AppleOnDeviceWire.StreamState()
        XCTAssertEqual(state.consume(.init(text: "Ciao", usage: nil)), [.token("Ciao")])
        XCTAssertEqual(state.consume(.init(text: "Ciao Ada", usage: nil)), [.token(" Ada")])
        XCTAssertEqual(state.consume(.init(text: "Ciao Ada", usage: nil)), [], "no growth, no token")
        XCTAssertEqual(state.consume(.init(text: "Hello", usage: nil)), [], "a rewrite is not resent")
        let usage = LLMUsage(promptTokens: 120, completionTokens: 8)
        XCTAssertEqual(state.consume(.init(text: "Ciao Ada!", usage: usage)), [.token("!")])
        XCTAssertEqual(state.finish(), [.done(stopReason: "stop", usage: usage)])
    }

    // MARK: Through the client, with a fake session

    func testClientStreamsFromTheSessionWithoutTheNetwork() async throws {
        let net = LLMRecordingTransport()
        let secrets = LLMRecordingSecrets()
        let seen = RequestBox()
        let client = LLMClient(enabled: true, transport: net.transport, secrets: secrets.reader,
                               defaults: UserDefaults(suiteName: UUID().uuidString)!,
                               appleSession: { request in
                                   seen.set(request)
                                   return Self.snapshots(["Next:", "Next: reply"])
                               },
                               appleAvailability: { .available })
        let events = try await collect(client.stream(
            messages: [LLMMessage(role: .system, text: "S"), LLMMessage(role: .user, text: "U")],
            tools: [], config: AppleOnDevice.config(), model: AppleOnDevice.model, task: .triage))
        XCTAssertEqual(events, [.token("Next:"), .token(" reply"), .done(stopReason: "stop", usage: nil)])
        XCTAssertEqual(seen.value, .init(instructions: "S", prompt: "U", maximumResponseTokens: 32),
                       "triage keeps its output cap")
        XCTAssertTrue(net.requests.isEmpty)
        XCTAssertTrue(secrets.reads.isEmpty)
    }

    func testClientReportsTheReasonAndNeverStartsASession() async {
        let seen = RequestBox()
        let client = LLMClient(enabled: true, transport: LLMRecordingTransport().transport,
                               appleSession: { request in
                                   seen.set(request)
                                   return Self.snapshots([])
                               },
                               appleAvailability: { .notEnabled })
        do {
            _ = try await collect(client.stream(
                messages: [LLMMessage(role: .user, text: "U")], tools: [],
                config: AppleOnDevice.config(), model: AppleOnDevice.model, task: .summaries))
            XCTFail("expected the availability error")
        } catch {
            XCTAssertEqual(error.localizedDescription, "Turn on Apple Intelligence in System Settings.")
        }
        XCTAssertNil(seen.value)
    }

    func testClientRefusesWithAIOff() async {
        let seen = RequestBox()
        let client = LLMClient(enabled: false, transport: LLMRecordingTransport().transport,
                               appleSession: { request in
                                   seen.set(request)
                                   return Self.snapshots(["x"])
                               },
                               appleAvailability: { .available })
        do {
            _ = try await collect(client.stream(
                messages: [LLMMessage(role: .user, text: "U")], tools: [],
                config: AppleOnDevice.config(), model: AppleOnDevice.model, task: .summaries))
            XCTFail("expected aiDisabled")
        } catch {
            XCTAssertEqual(error.localizedDescription, AIFeatures.disabledMessage)
        }
        XCTAssertNil(seen.value)
    }

    // MARK: Helpers

    private static func snapshots(_ texts: [String]) -> AsyncThrowingStream<AppleOnDeviceSnapshot, Error> {
        AsyncThrowingStream { continuation in
            for text in texts { continuation.yield(.init(text: text, usage: nil)) }
            continuation.finish()
        }
    }

    private func collect(_ stream: AsyncThrowingStream<LLMEvent, Error>) async throws -> [LLMEvent] {
        var events: [LLMEvent] = []
        for try await event in stream { events.append(event) }
        return events
    }
}

private final class RequestBox: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: AppleOnDeviceWire.Request?
    var value: AppleOnDeviceWire.Request? { lock.lock(); defer { lock.unlock() }; return stored }
    func set(_ request: AppleOnDeviceWire.Request) { lock.lock(); stored = request; lock.unlock() }
}
