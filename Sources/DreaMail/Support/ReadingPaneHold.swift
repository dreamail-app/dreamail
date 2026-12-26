import Observation

/// Keeps the conversation on screen until the newest body of the one just
/// opened has a height, then changes once. Without it the new conversation
/// was drawn around a reserved height and moved (up to 363 pt) when WebKit
/// reported the real one. Idea from MishMail (74671db, MIT), adapted.
///
/// Driven by `MailStore.openDetail`, not by a view's `.task(id:)`: in a burst
/// of opens SwiftUI sometimes did not start the task of the last one, and the
/// pane stayed on another conversation.
/// shortcut: the first body of a session still opens in two steps (the pane's
/// width is not known yet), measure the pane itself if that shows.
@MainActor
@Observable
final class ReadingPaneHold {
    /// A slow body opens in steps rather than leave a click without effect.
    private let limit: Duration

    init(limit: Duration = .milliseconds(300)) { self.limit = limit }

    /// The conversation still on screen; nil: the opened one is.
    private(set) var heldId: String?
    /// Kept while other conversations are opened: a burst holds the pane no
    /// longer than one open.
    @ObservationIgnored private var end: ContinuousClock.Instant?
    @ObservationIgnored private var task: Task<Void, Never>?

    /// Never on the first open, nor for a conversation that left the list
    /// (archived, deleted): `isListed` is asked for both.
    static func holds(opened: String?, shown: String?,
                      isListed: (String) -> Bool, isReady: (String) -> Bool) -> Bool {
        guard let opened, let shown, shown != opened,
              isListed(shown), isListed(opened) else { return false }
        return !isReady(opened)
    }

    /// `previous` was on screen until now; nil: no conversation was.
    func opened(_ id: String?, previous: String?,
                isListed: (String) -> Bool, isReady: (String) -> Bool,
                prepare: @escaping @MainActor (String) async -> Void) {
        task?.cancel()
        let shown = previous == nil ? nil : heldId ?? previous
        guard let id, Self.holds(opened: id, shown: shown,
                                 isListed: isListed, isReady: isReady) else { return release() }
        if heldId != shown { heldId = shown }
        let end = end ?? .now + limit
        self.end = end
        task = Task {
            async let timeout: Void = release(at: end)
            await prepare(id)
            if !Task.isCancelled { release() }
            await timeout
        }
    }

    private func release(at end: ContinuousClock.Instant) async {
        try? await Task.sleep(until: end, clock: .continuous)
        if !Task.isCancelled { release() }
    }

    private func release() {
        if heldId != nil { heldId = nil }
        end = nil
    }
}
