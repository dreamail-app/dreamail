import Foundation
import FoundationModels

/// Apple's on-device model (Apple Intelligence, `FoundationModels`, macOS 27
/// SDK): a built-in provider with no key, no download and no network. It is
/// never stored in `llm.providers` and never listed by
/// `LLMProviderStore.load()`, so Ask AI's menus never see it; Settings →
/// AI adds it to the per-task pickers that `offers` allows.
enum AppleOnDevice {
    static let providerID = UUID(uuidString: "00000000-0000-0000-0000-0000000A991E")!
    static let label = "Apple (on this Mac)"
    /// The one system model. Stored in task assignments and usage rows.
    static let model = "apple-on-device"

    static func config() -> LLMProviderConfig {
        LLMProviderConfig(id: providerID, kind: .appleOnDevice, label: label,
                          baseURL: "", defaultModel: model, authMode: .apiKey)
    }

    enum Availability: String, Equatable, Sendable {
        case available, deviceNotEligible, notEnabled, notReady

        init(_ raw: SystemLanguageModel.Availability) {
            switch raw {
            case .available: self = .available
            case .unavailable(.deviceNotEligible): self = .deviceNotEligible
            case .unavailable(.appleIntelligenceNotEnabled): self = .notEnabled
            case .unavailable(.modelNotReady): self = .notReady
            // A reason added after the macOS 27 SDK: not usable yet.
            case .unavailable: self = .notReady
            }
        }

        /// The reason shown in Settings → AI and as the task's error.
        var message: String? {
            switch self {
            case .available: return nil
            case .deviceNotEligible: return "This Mac cannot run Apple Intelligence."
            case .notEnabled: return "Turn on Apple Intelligence in System Settings."
            case .notReady: return "Apple Intelligence is still getting ready on this Mac. Try again later."
            }
        }
    }

    /// UI tests pin the state with `DREAMAIL_UI_TEST_APPLE_AI` (a raw
    /// value), only in the UI-test build; everyone else asks the system.
    static func availability(environment: [String: String] = ProcessInfo.processInfo.environment,
                             bundleIdentifier: String? = Bundle.main.bundleIdentifier,
                             system: () -> SystemLanguageModel.Availability = {
                                 SystemLanguageModel.default.availability
                             }) -> Availability {
        pinned(environment, bundleIdentifier) ?? Availability(system())
    }

    private static func pinned(_ environment: [String: String], _ bundleIdentifier: String?) -> Availability? {
        guard UITestIdentity.allowsStateReset(environment: environment, bundleIdentifier: bundleIdentifier)
        else { return nil }
        return environment["DREAMAIL_UI_TEST_APPLE_AI"].flatMap(Availability.init(rawValue:))
    }

    static var contextSize: Int { contextSize() }

    /// Pinned to available, the window is pinned too (macOS 27's size): a CI
    /// runner has no model, so no usable window, and the menus skip Apple.
    static func contextSize(environment: [String: String] = ProcessInfo.processInfo.environment,
                            bundleIdentifier: String? = Bundle.main.bundleIdentifier,
                            system: () -> Int = { SystemLanguageModel.default.contextSize }) -> Int {
        pinned(environment, bundleIdentifier) == .available ? 4_096 : system()
    }

    /// Context tokens a task needs on this model. Ask AI and Handle with AI
    /// run an agent loop with tools and long tool results; DreaMail's tool
    /// specs are raw JSON Schema, which this wire does not map. Drafts and
    /// writing suggestions send style samples and quoted text that the
    /// thread trimming does not bound, so they wait for a larger window.
    static func minimumContext(for task: LLMTask) -> Int? {
        switch task {
        case .askAI, .handle: return nil
        case .summaries, .triage: return 4_096
        case .drafts, .suggest: return 8_192
        }
    }

    /// True when the per-task picker lists this model for `task`.
    static func offers(_ task: LLMTask, contextSize: Int = AppleOnDevice.contextSize) -> Bool {
        minimumContext(for: task).map { contextSize >= $0 } ?? false
    }

    /// Listed in a task's picker when it fits and can run now, or when the
    /// task already uses it, so the picker never shows another choice than
    /// the one that runs.
    static func listed(for task: LLMTask, availability: Availability, assigned: Bool,
                       contextSize: Int = AppleOnDevice.contextSize) -> Bool {
        offers(task, contextSize: contextSize) && (availability == .available || assigned)
    }

    /// Characters of thread text for `LLMPrompts.threadContext`: the window
    /// less room for instructions and the answer, at a conservative 2.5
    /// characters per token (Italian and other Latin-script languages).
    static func threadContextBudget(contextSize: Int = AppleOnDevice.contextSize) -> Int {
        max(2_000, (contextSize - 1_024) * 5 / 2)
    }
}

/// The text a session streams: the whole answer so far, as FoundationModels
/// snapshots are cumulative, and the usage the snapshot reports.
struct AppleOnDeviceSnapshot: Equatable, Sendable {
    var text: String
    var usage: LLMUsage?
}

/// One generation on the system model. Injected so tests never call it.
typealias AppleOnDeviceSession = @Sendable (AppleOnDeviceWire.Request)
    -> AsyncThrowingStream<AppleOnDeviceSnapshot, Error>

/// Pure codec for the on-device model, plus the live session.
enum AppleOnDeviceWire {
    struct Request: Equatable, Sendable {
        var instructions: String?
        var prompt: String
        var maximumResponseTokens: Int?
    }

    enum WireError: LocalizedError, Equatable {
        case toolsUnsupported
        case tooLong
        /// The model will not process this text: its safety check, a refusal
        /// or a language it does not know. Carries the system's own message.
        case declined(String)

        var errorDescription: String? {
            switch self {
            case .toolsUnsupported:
                return "Apple's on-device model cannot use tools. Pick another model for this task in Settings → AI."
            case .tooLong:
                return "This is too long for Apple's on-device model. Pick another model for this task in Settings → AI."
            case .declined(let message):
                return message
            }
        }
    }

    /// System messages become the session's instructions; the rest, in
    /// order, the prompt. One-shot tasks send one system and one user
    /// message. `maxOutputTokens` 0 or nil leaves the model's own limit.
    static func request(messages: [LLMMessage], tools: [LLMToolSpec],
                        maxOutputTokens: Int?) throws -> Request {
        guard tools.isEmpty else { throw WireError.toolsUnsupported }
        let system = messages.filter { $0.role == .system }.map(\.text).filter { !$0.isEmpty }
        let rest = messages.filter { $0.role != .system }.map(\.text)
        return Request(instructions: system.isEmpty ? nil : system.joined(separator: "\n\n"),
                       prompt: rest.joined(separator: "\n\n"),
                       maximumResponseTokens: maxOutputTokens.flatMap { $0 > 0 ? $0 : nil })
    }

    /// Turns cumulative snapshots into the `.token` deltas every other wire
    /// emits.
    struct StreamState {
        private(set) var emitted = ""
        private(set) var usage: LLMUsage?

        mutating func consume(_ snapshot: AppleOnDeviceSnapshot) -> [LLMEvent] {
            if let next = snapshot.usage { usage = next }
            // shortcut: tokens already sent cannot be taken back, so a snapshot
            // that rewrites them sends nothing until a later one grows the text
            // already sent again; upgrade if the system model is seen
            // replacing segments in plain-text answers (seen appending only).
            guard snapshot.text.hasPrefix(emitted), snapshot.text.count > emitted.count else { return [] }
            let delta = String(snapshot.text.dropFirst(emitted.count))
            emitted = snapshot.text
            return [.token(delta)]
        }

        func finish() -> [LLMEvent] { [.done(stopReason: "stop", usage: usage)] }
    }

    /// The whole request on this Mac: availability, shaping, streaming.
    /// Nothing here opens a network connection.
    static func run(messages: [LLMMessage], tools: [LLMToolSpec], maxOutputTokens: Int?,
                    availability: AppleOnDevice.Availability,
                    session: AppleOnDeviceSession,
                    yield: @Sendable (LLMEvent) -> Void) async throws {
        if let reason = availability.message { throw LLMClientError.http(0, reason) }
        let request = try request(messages: messages, tools: tools, maxOutputTokens: maxOutputTokens)
        var state = StreamState()
        for try await snapshot in session(request) {
            try Task.checkCancellation()
            state.consume(snapshot).forEach(yield)
        }
        state.finish().forEach(yield)
    }

    /// The system's errors about the text itself as `WireError`; the others
    /// (busy, model not ready) unchanged.
    static func wireError(_ error: Error) -> Error {
        switch error as? LanguageModelError {
        case .contextSizeExceeded: WireError.tooLong
        case .guardrailViolation, .refusal, .unsupportedLanguageOrLocale:
            WireError.declined(error.localizedDescription)
        default: error
        }
    }

    static let liveSession: AppleOnDeviceSession = { request in
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    // The system model only: never `PrivateCloudComputeLanguageModel`.
                    let session = LanguageModelSession(model: SystemLanguageModel.default,
                                                       instructions: request.instructions)
                    let options = GenerationOptions(maximumResponseTokens: request.maximumResponseTokens)
                    for try await snapshot in session.streamResponse(to: request.prompt, options: options) {
                        let usage = LLMUsage(promptTokens: snapshot.usage.input.totalTokenCount,
                                             completionTokens: snapshot.usage.output.totalTokenCount)
                        continuation.yield(AppleOnDeviceSnapshot(text: snapshot.content, usage: usage))
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: wireError(error))
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
