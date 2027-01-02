import AppKit
import Foundation
import GRDB
import Observation
import Security

/// One account's Chat connection, as Settings shows it.
enum ChatAccountStatus: Equatable, Sendable {
    /// The build has no Chat integration: nothing is shown.
    case off
    /// Not a personal Gmail account: Chat is not offered (DEC-116).
    case notOffered
    case notConnected
    case connected
    /// Google no longer accepts the grant (revoked, or the 7-day Testing
    /// expiry). Reconnecting fixes it.
    case needsConsent
    /// Connected with the PR 1 consent (list and count only): reading the
    /// conversations needs new permissions, so a new consent (§6.2).
    case needsUpgrade
    /// Google refused the account or the app (403): with its reason token.
    case unavailable(String)
}

/// The Chat folder's only door for the UI: connect, disconnect, the cached
/// conversations, opening one, marking read, and the polling of `ChatSync`.
/// The cache is `ChatStore`, in the encrypted database; this object holds
/// what the views show, read from it. Logs nothing. With the switch off, or
/// for an account that is not personal, every method refuses before any
/// request, Keychain read or browser.
@MainActor
@Observable
final class ChatIntegration {
    static let shared = ChatIntegration(dependencies: .live)

    struct Dependencies {
        var enabled: Bool
        var database: @MainActor () -> any DatabaseWriter
        var steps: ChatAuthorization.Steps
        var transport: ChatTransport
        var readRefreshToken: ChatTokenSource.ReadRefreshToken
        var refresh: ChatTokenSource.Refresh
        /// Deletes the account's Chat refresh token; the Keychain status.
        var deleteRefreshToken: @Sendable (_ accountId: String) -> OSStatus
        /// GIFs' hosts, under the remote-image rules (DEC-144).
        var gifTransport: RemoteImageTransport = .live
        /// Linked web pages and their images, under the same rules (DEC-147).
        var linkTransport: RemoteImageTransport = .live
        /// People's photos: the account photo's own session (no token, no
        /// cookies, no redirects).
        var avatarTransport: AccountPhotoTransport = .live

        static let live = Dependencies(
            enabled: ChatFeatures.isEnabled,
            database: { AppDatabase.shared.dbPool },
            steps: .live,
            transport: .live,
            readRefreshToken: { Keychain.read($0) },
            refresh: { try await OAuthService.refreshTokenResponse(refreshToken: $0) },
            deleteRefreshToken: {
                Keychain.deleteReportingStatus(ChatAuthorization.keychainKey(accountId: $0))
            })
    }

    /// Accounts with a saved Chat token, as last seen.
    private(set) var connected: Set<String> = []
    private(set) var needingConsent: Set<String> = []
    var needingUpgrade: Set<String> = []
    /// Google refused the account or the app: the reason token.
    private(set) var refused: [String: String] = [:]
    /// Accounts whose Chat consent is open in the browser.
    private(set) var connecting: Set<String> = []
    /// Each account's grant as the last poll found it: whether it sends,
    /// and whether a new consent would add sending or reactions (DEC-141).
    private(set) var grants: [String: ChatGrant] = [:]

    /// The cached conversations of the connected accounts, as the list
    /// shows them.
    private(set) var spaces: [ChatSpaceItem] = [] {
        didSet {
            let ids = ChatNotifications.settled(from: oldValue, to: spaces)
            if !ids.isEmpty { notifications.withdraw(ids) }
        }
    }
    /// The open conversation's cached messages, by `ChatSpaceItem.id`.
    var messages: [String: [ChatMessageItem]] = [:]
    /// The open conversation's members, for @mentions (DEC-150).
    var members: [String: [ChatMember]] = [:]
    /// Last complete poll per account: the staleness note.
    private(set) var polledAt: [String: Date] = [:]
    /// A failure the panel names, per account; never a response body.
    var failures: [String: String] = [:]
    /// People's stored photos, by "account|users/{id}".
    private(set) var avatars: [String: NSImage] = [:]

    let deps: Dependencies
    @ObservationIgnored var tokenSources: [String: ChatTokenSource] = [:]
    /// No Chat request for the account before this time (rate limit, or
    /// failures in a row).
    @ObservationIgnored private(set) var pausedUntil: [String: Date] = [:]
    /// Rate limits and server failures in a row: the backoff's exponent.
    @ObservationIgnored var failuresInARow: [String: Int] = [:]
    /// Bumped by connect, disconnect and removal: work started before must
    /// not write its results back.
    @ObservationIgnored var generation: [String: Int] = [:]
    /// Bumped when an edit or a delete starts and ends, and when a message is
    /// sent: a list read meanwhile may predate it and is not stored (DEC-154).
    @ObservationIgnored var changes: [String: Int] = [:]
    /// Messages deleted (or being deleted) here: no file copy is kept for them.
    @ObservationIgnored var deletedMessages: Set<String> = []
    /// Accounts whose read states were all read since launch (§12).
    @ObservationIgnored var swept: Set<String> = []
    /// The sound for new messages (DEC-263); set with the polling.
    @ObservationIgnored var sound = ChatSound(enabled: { false })
    /// The notifications for them (DEC-348); set with the polling.
    @ObservationIgnored var notifications = ChatNotifications()
    /// Accounts with a list poll running: one at a time per account.
    @ObservationIgnored var refreshing: Set<String> = []
    /// The conversation open in the panel: its messages are kept loaded.
    @ObservationIgnored var openKey: (accountId: String, space: String)?
    @ObservationIgnored var syncTask: Task<Void, Never>?
    /// The list round running, beside the open conversation's reads (DEC-339).
    @ObservationIgnored var listRound: Task<Void, Never>?
    /// The end of the last whole list round, and the start of the last round or check.
    @ObservationIgnored var listedAll = Date.distantPast
    @ObservationIgnored var listedAt = Date.distantPast
    /// Where in their random share the next ones fall (`ChatPolling.jittered`).
    @ObservationIgnored var listJitter = 0.0
    /// Conversations whose messages are being read.
    @ObservationIgnored var reading: Set<ChatSpaceItem.Key> = []
    /// Conversations whose activity moved and whose messages are still to
    /// read, per account: a round cut short does not lose them.
    @ObservationIgnored var behind: [String: Set<String>] = [:]
    /// Conversations whose own reads failed: how many in a row, and not
    /// read again before then (`setAside`).
    @ObservationIgnored var stumbles: [ChatSpaceItem.Key: (count: Int, until: Date)] = [:]
    /// The same for marks-as-read Google refused.
    @ObservationIgnored var markStumbles: [ChatSpaceItem.Key: (count: Int, until: Date)] = [:]
    /// Marks-as-read begun and ended: a read state asked before or during
    /// one may be older and is not stored.
    @ObservationIgnored var readMarks: [ChatSpaceItem.Key: (begun: Int, ended: Int)] = [:]
    /// Marked read here while the account was paused, or answered with a rate
    /// limit: Google is told at the next poll. `previous` is the read time before.
    /// shortcut: in memory, so quitting in the pause loses them; store them if that is reported.
    @ObservationIgnored var unsentMarks: [ChatSpaceItem.Key: (previous: Date?, upTo: Date)] = [:]
    /// `reload`s started, and the last one shown: they can end out of order.
    @ObservationIgnored private var reloads = (started: 0, shown: 0)
    @ObservationIgnored var pace = ChatPace()
    /// The panel's memory of an account (drafts, unsent messages, who
    /// reacted) goes with it: set by `ChatShell`.
    @ObservationIgnored var onForget: (@MainActor (String) -> Void)?
    /// Google refused the account: the panel drops its files (set by
    /// `ChatShell`).
    @ObservationIgnored var onRefusal: (@MainActor (String) -> Void)?
    @ObservationIgnored var pollRequested = false
    /// The polling loop's sleep, ended early by `wakeSync`.
    @ObservationIgnored var syncWake: CheckedContinuation<Void, Never>?
    @ObservationIgnored var syncWakeRequested = false
    /// Attachment downloads in flight (`maxMediaReads`).
    @ObservationIgnored var mediaReads = 0
    @ObservationIgnored var avatarsLoaded = false
    /// Link previews being fetched, by "account|url": each once at a time.
    @ObservationIgnored var linkPreviewsLoading: Set<String> = []
    @ObservationIgnored var lastMediaStart = Date.distantPast
    let now: @MainActor () -> Date
    /// The polling loop's sleep, in seconds.
    let sleep: @MainActor (TimeInterval) async -> Void

    init(dependencies: Dependencies, now: @escaping @MainActor () -> Date = { Date() },
         sleep: @escaping @MainActor (TimeInterval) async -> Void = {
             try? await Task.sleep(nanoseconds: UInt64($0 * 1_000_000_000))
         }) {
        deps = dependencies
        self.now = now
        self.sleep = sleep
    }

    func status(for accountId: String) -> ChatAccountStatus {
        guard deps.enabled else { return .off }
        guard ChatFeatures.isOffered(accountId: accountId) else { return .notOffered }
        guard connected.contains(accountId) else { return .notConnected }
        if needingConsent.contains(accountId) { return .needsConsent }
        if needingUpgrade.contains(accountId) { return .needsUpgrade }
        if let reason = refused[accountId] { return .unavailable(reason) }
        return .connected
    }

    /// Whether the account has a saved Chat token. No Keychain read with
    /// the switch off or for an account Chat is not offered to.
    func load(accountId: String) {
        guard deps.enabled, ChatFeatures.isOffered(accountId: accountId) else { return }
        switch deps.readRefreshToken(ChatAuthorization.keychainKey(accountId: accountId)) {
        case .notFound: connected.remove(accountId)
        case .value, .unavailable: connected.insert(accountId)
        }
    }

    /// The separate Chat consent in the browser, on an explicit user
    /// action, then a first poll. False when a consent for the account is
    /// already open (nothing was done).
    @discardableResult
    func connect(accountId: String) async throws -> Bool {
        guard deps.enabled else { throw ChatError.switchedOff }
        guard ChatFeatures.isOffered(accountId: accountId) else { throw ChatError.notOffered }
        guard !connecting.contains(accountId) else { return false }
        connecting.insert(accountId)
        defer { connecting.remove(accountId) }
        let started = generation[accountId, default: 0]
        let connection = try await ChatAuthorization.request(accountId: accountId, enabled: deps.enabled,
                                                             steps: deps.steps)
        // The account was removed (or disconnected) while the browser was
        // open: the token just saved must not outlive it (DEC-019).
        guard generation[accountId, default: 0] == started else {
            _ = deps.deleteRefreshToken(accountId)
            return false
        }
        generation[accountId, default: 0] += 1
        // A new token source, not an await on the old one: nothing may run
        // between the generation check and marking the account connected.
        tokenSources[accountId] = nil
        grants[accountId] = connection.grant
        connected.insert(accountId)
        needingConsent.remove(accountId)
        needingUpgrade.remove(accountId)
        refused[accountId] = nil
        pausedUntil[accountId] = nil
        failuresInARow[accountId] = nil
        failures[accountId] = nil
        swept.remove(accountId)
        // A round of the connection before no longer clears it.
        refreshing.remove(accountId)
        // The cache's row: a removal meanwhile deletes it (or the account
        // row is already gone and the insert fails), a disconnect too.
        do {
            try await deps.database().write {
                try ChatStore.connect($0, accountId: accountId, userName: connection.userName)
            }
        } catch {
            failures[accountId] = Self.message(for: error)
            return true
        }
        // The loop sleeps while no account is connected: it polls from now
        // on, its next list one period after this one (`refreshing` skips it).
        wakeSync()
        await refresh(accountId: accountId)
        return true
    }

    /// Forgets the token first, so nothing can use it, then the cache and
    /// the memory. The grant stays live at Google until C-129 shows that
    /// revoking it leaves the Gmail sign-in alone (§14).
    func disconnect(accountId: String) async throws {
        guard deps.enabled else { throw ChatError.switchedOff }
        let status = deps.deleteRefreshToken(accountId)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw ChatError.keychainUnavailable(status)
        }
        await forget(accountId: accountId)
    }

    /// Account removal and disconnect: the account's cache rows (the
    /// removal's purge deletes them too, through `account`) and its memory.
    /// The Keychain token goes with the account purge.
    func forget(accountId: String) async {
        generation[accountId, default: 0] += 1
        // Also before the first list load, when `spaces` names nothing to withdraw.
        notifications.withdrawAccount(accountId)
        onForget?(accountId)
        connected.remove(accountId)
        needingConsent.remove(accountId)
        needingUpgrade.remove(accountId)
        refused[accountId] = nil
        pausedUntil[accountId] = nil
        failuresInARow[accountId] = nil
        failures[accountId] = nil
        polledAt[accountId] = nil
        grants[accountId] = nil
        refreshing.remove(accountId)
        behind[accountId] = nil
        stumbles = stumbles.filter { $0.key.accountId != accountId }
        markStumbles = markStumbles.filter { $0.key.accountId != accountId }
        unsentMarks = unsentMarks.filter { $0.key.accountId != accountId }
        // A mark still running keeps its pair: cleared, `ended` would never meet `begun` again.
        readMarks = readMarks.filter { $0.key.accountId != accountId || $0.value.begun != $0.value.ended }
        pace.openStopped()
        swept.remove(accountId)
        spaces.removeAll { $0.accountId == accountId }
        messages = messages.filter { !$0.key.hasPrefix(accountId + "|") }
        members = members.filter { !$0.key.hasPrefix(accountId + "|") }
        avatars = avatars.filter { !$0.key.hasPrefix(accountId + "|") }
        if openKey?.accountId == accountId { openKey = nil }
        let source = tokenSources.removeValue(forKey: accountId)
        await source?.invalidate()
        if deps.enabled {
            try? await deps.database().write { try ChatStore.forget($0, accountId: accountId) }
        }
        // The copies of files opened from Chat (the images went with the
        // cache rows).
        _ = await Task.detached(priority: .utility) { AttachmentCache.removeChat(accountId: accountId) }.value
    }

    /// Sending is on for the account: connected, with `chat.messages.create`.
    func canSend(_ accountId: String) -> Bool {
        status(for: accountId) == .connected && grants[accountId]?.canSend == true
    }

    /// Reactions are on for the account: connected, with
    /// `chat.messages.reactions`. Without it they show read-only.
    func canReact(_ accountId: String) -> Bool {
        status(for: accountId) == .connected && grants[accountId]?.canReact == true
    }

    /// Editing and deleting the user's own messages is on for the account:
    /// connected, with `chat.messages` (DEC-154). Without it the menu has
    /// neither.
    func canEditOwn(_ accountId: String) -> Bool {
        status(for: accountId) == .connected && grants[accountId]?.canEditOwn == true
    }

    /// Connected before sending and reactions (or with them unticked):
    /// reading goes on; Settings offers to reconnect.
    func needsWriteScopes(_ accountId: String) -> Bool {
        status(for: accountId) == .connected && grants[accountId]?.lacksWriteScopes == true
    }

    /// The known grant cannot send: the panel asks to reconnect. Unknown
    /// until the first token refresh (only the refresh token is stored, not
    /// its scopes): nothing is asked then.
    func needsSendScope(_ accountId: String) -> Bool {
        status(for: accountId) == .connected && grants[accountId]?.canSend == false
    }

    /// The grant a token refresh named (polls, `ChatSync`).
    func noteGrant(_ grant: ChatGrant, accountId: String) {
        // Only when changed: a check that finds nothing must not redraw the panel.
        if grants[accountId] != grant { grants[accountId] = grant }
    }

    // MARK: What the views read

    /// The cache read again into `spaces`, the open conversation's
    /// `messages` and `polledAt`. Only connected accounts are shown.
    func reload() async {
        guard deps.enabled else { return }
        reloads.started += 1
        let turn = reloads.started
        let open = openKey
        let read = try? await deps.database().read { db in
            try (ChatStore.spaces(db),
                 ChatAccountRecord.fetchAll(db),
                 open.map { try ChatStore.messages(db, accountId: $0.accountId, space: $0.space) },
                 open.map { try ChatStore.mentionMembers(db, accountId: $0.accountId, space: $0.space) })
        }
        guard let read, turn > reloads.shown else { return }
        reloads.shown = turn
        // Set only when changed: the open conversation is read every 3 s,
        // and a read that changed nothing must not redraw the panel.
        let listed = read.0.filter { connected.contains($0.accountId) }
        if spaces != listed { spaces = listed }
        let polled = Dictionary(read.1.compactMap { row in row.polledAt.map { (row.accountId, $0) } },
                                uniquingKeysWith: { a, _ in a })
        if polledAt != polled { polledAt = polled }
        if let open, let list = read.2, openKey.map({ $0 == open }) == true {
            let key = open.accountId + "|" + open.space
            let shown = [key: list]
            if messages != shown { messages = shown }
            let people = [key: read.3 ?? []]
            if members != people { members = people }
        }
        if !avatarsLoaded { await loadAvatars() }
    }

    /// The open conversation read again after its 3 s tick; the list (heavy:
    /// every space's newest and unread messages) only when it changed.
    func reloadOpen() async {
        guard deps.enabled, let open = openKey else { return }
        let list = try? await deps.database().read {
            try ChatStore.messages($0, accountId: open.accountId, space: open.space)
        }
        // Empty: the space may have just gone (404), which the list must show.
        if list?.isEmpty != false || messages[open.accountId + "|" + open.space] != list { await reload() }
    }

    /// The stored photos into `avatars`: at the first reload, then after a
    /// refresh stores one.
    func loadAvatars() async {
        guard deps.enabled,
              let stored = try? await deps.database().read({ try ChatStore.avatarImages($0) }) else { return }
        avatarsLoaded = true
        avatars = stored.compactMapValues { NSImage(data: $0) }
    }

    /// Settings' line: "29 conversations, 2 unread", from the cache the
    /// polling keeps; nil before the first poll.
    func summary(accountId: String) -> String? {
        guard polledAt[accountId] != nil else { return nil }
        let listed = spaces.filter { $0.accountId == accountId && !$0.isBotDm }
        let conversations = listed.count == 1 ? "1 conversation" : "\(listed.count) conversations"
        return "\(conversations), \(listed.filter(\.unread).count) unread"
    }

    // MARK: Failures

    /// A rate limit or failures in a row pause the account (backoff);
    /// Google refusing the grant marks it as needing consent (the cache
    /// stays read-only, 7 days at most); Google refusing the account or the
    /// app wipes its cache at once (DEC-119). Being offline is no failure.
    /// Messages carry no response body.
    func noteFailure(_ error: Error, accountId: String) async {
        let at = now()
        switch error as? ChatError {
        case .notGranted?:
            needingConsent.insert(accountId)
            notifications.withdrawAccount(accountId)
            failures[accountId] = nil
            try? await deps.database().write { try ChatStore.markLost($0, accountId: accountId, at: at) }
        case .rateLimited(let retryAfter)?:
            pause(accountId, retryAfter: retryAfter)
            failures[accountId] = Self.busyMessage
        case .some(let e) where e.isRefusal:
            if case .http(_, let reason) = e { refused[accountId] = reason ?? "PERMISSION_DENIED" }
            // Now, as in `forget`: a quit before the reload below would leave them.
            notifications.withdrawAccount(accountId)
            failures[accountId] = nil
            try? await deps.database().write { try ChatStore.wipe($0, accountId: accountId) }
            avatars = avatars.filter { !$0.key.hasPrefix(accountId + "|") }
            // The panel's files too; typed text stays (reconnecting fixes it).
            onRefusal?(accountId)
            _ = await Task.detached(priority: .utility) { AttachmentCache.removeChat(accountId: accountId) }.value
            await reload()
        case .http(let code, _)? where code >= 500:
            skipRound(accountId)
        case .http(let code, _)? where code >= 400:
            // A request Google keeps refusing (400, 409…): named, and backed
            // off, not sent again every 3 s.
            failures[accountId] = Self.message(for: error)
            skipRound(accountId)
        default:
            if error is CancellationError || (error as? URLError)?.code == .cancelled { break }
            // A token refresh Google refuses, an odd listing, the Keychain:
            // named, and backed off as well.
            if !TransientNetworkError.isTransient(error) { failures[accountId] = Self.message(for: error) }
            skipRound(accountId)
        }
    }

    /// A server failure or a timeout skips this round; two in a row start
    /// the backoff (§9.2).
    private func skipRound(_ accountId: String) {
        if failuresInARow[accountId, default: 0] >= 1 {
            pause(accountId, retryAfter: nil)
        } else {
            failuresInARow[accountId] = 1
        }
    }

    private func pause(_ accountId: String, retryAfter: TimeInterval?) {
        let attempt = failuresInARow[accountId, default: 0] + 1
        failuresInARow[accountId] = attempt
        pace.openStopped()
        // Two reads can fail at once: the second never shortens the first's Retry-After.
        pausedUntil[accountId] = max(pausedUntil[accountId] ?? .distantPast, now().addingTimeInterval(
            ChatPolling.backoff(attempt: attempt, retryAfter: retryAfter, jitter: Double.random(in: 0...1))))
    }

    func isPaused(_ accountId: String) -> Bool {
        (pausedUntil[accountId] ?? .distantPast) > now()
    }

    /// A poll that worked: the backoff starts again from the beginning.
    func noteSuccess(_ accountId: String) {
        failuresInARow[accountId] = nil
        pausedUntil[accountId] = nil
        // The open conversation still fails: its notice stays.
        if let open = openKey, open.accountId == accountId,
           stumbles[ChatSpaceItem.Key(accountId: accountId, space: open.space)] != nil { return }
        failures[accountId] = nil
    }

    static let conversationMessage =
        "New messages in the open conversation can't be loaded from Google Chat. DreaMail will try again shortly."
    static let busyMessage = "Google Chat is busy. DreaMail will try again shortly."

    /// One sentence for the UI, never a response body: an OAuth failure
    /// can carry the token endpoint's body, so it is not repeated.
    static func message(for error: Error) -> String {
        if let chat = error as? ChatError { return chat.localizedDescription }
        if error is OAuthError { return "Google did not complete the Chat sign-in. Try again." }
        if error is URLError { return "Google Chat could not be reached. Check your connection and try again." }
        return "Google Chat could not be read."
    }

    func isCurrent(_ accountId: String, _ started: Int) -> Bool {
        generation[accountId, default: 0] == started
    }

    func tokenSource(_ accountId: String) -> ChatTokenSource {
        if let source = tokenSources[accountId] { return source }
        let source = ChatTokenSource(accountId: accountId, enabled: deps.enabled,
                                     readRefreshToken: deps.readRefreshToken, refresh: deps.refresh)
        tokenSources[accountId] = source
        return source
    }
}
