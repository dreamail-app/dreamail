import Foundation
import GRDB

// MARK: - Cadence

/// How often Chat is read (§9.2, DEC-119, DEC-152, DEC-339). `panelShown`
/// here means that the panel can be seen (`ChatPollContext`). Polling, not push: the
/// Workspace Events API needs a Pub/Sub server (§9.1).
enum ChatPolling {
    /// The open conversation, with the panel on screen and the app
    /// frontmost: one messages.list a tick, 20 a minute (DEC-152).
    static let openConversation: TimeInterval = 3
    /// The same with another app frontmost: the user may be looking at it,
    /// at 12 a minute (DEC-339).
    static let openConversationInactive: TimeInterval = 5
    /// The same in Low Power Mode, as before DEC-152.
    static let openConversationLowPower: TimeInterval = 10
    /// The whole list round, with the panel on screen.
    static let panelList: TimeInterval = 30
    /// Between two rounds, with the panel on screen: `spaces.list` alone,
    /// then only the conversations that moved (DEC-339).
    static let listCheck: TimeInterval = 8
    static let listCheckLowPower: TimeInterval = 30
    /// Conversations one quick check reads at most, the newest first; the
    /// others wait for the next one.
    static let checkReads = 20
    /// Marks-as-read made in a pause that one poll sends at most.
    static let unsentMarks = 20
    /// The retention rules run this often, network or not (§9.3).
    static let purgeEvery: TimeInterval = 3600
    /// Truncated exponential backoff (§5.4): 2, 4, 8 … 64 s.
    static let maxBackoff: TimeInterval = 64
    /// A Retry-After longer than this is not taken at its word (§9.2).
    static let maxRetryAfter: TimeInterval = 900
    /// Members and the whole cached window are read again once a day (§9.3).
    static let daily: TimeInterval = 24 * 3600

    /// The whole round's period: 30 s with the panel on screen, then as mail
    /// (`PollCadence`: 60 s frontmost, 180 s background, 300 s Low Power).
    static func listInterval(panelShown: Bool, appActive: Bool, lowPower: Bool) -> TimeInterval {
        if lowPower { return PollCadence.lowPower }
        if panelShown { return panelList }
        return appActive ? PollCadence.active : PollCadence.background
    }

    /// The quick check's period; nil while the panel cannot be seen.
    static func listCheckInterval(panelShown: Bool, lowPower: Bool) -> TimeInterval? {
        guard panelShown else { return nil }
        return lowPower ? listCheckLowPower : listCheck
    }

    /// The open conversation's period; nil while the panel cannot be seen:
    /// then only the list polls (`listInterval`).
    static func openInterval(panelShown: Bool, appActive: Bool, lowPower: Bool) -> TimeInterval? {
        guard panelShown else { return nil }
        if lowPower { return openConversationLowPower }
        return appActive ? openConversation : openConversationInactive
    }

    /// When the loop next has work: the purge, and online the list and the
    /// open conversation (`openPeriod`: one open on screen). Without a
    /// connected account or offline, the purge alone (hourly), until `wakeSync`.
    static func nextWake(list: Date, open: Date, purge: Date, connected: Bool, offline: Bool,
                         openPeriod: TimeInterval?) -> Date {
        guard connected, !offline else { return purge }
        return min(purge, list, openPeriod == nil ? .distantFuture : open)
    }

    /// `interval` ±25 % (`fraction` in −1…1, random in the app), as
    /// Calendar does: Google asks clients to vary their schedules. The quick
    /// check only ±10 %: its longest wait is the one the user sees.
    static func jittered(_ interval: TimeInterval, fraction: Double, share: Double = 0.25) -> TimeInterval {
        interval * (1 + share * min(max(fraction, -1), 1))
    }

    /// The pause after the `attempt`-th failure in a row (1, 2, …): 2, 4,
    /// 8 … 64 s plus up to a second of `jitter` (0…1); Google's Retry-After
    /// when longer, capped at 15 minutes, plus up to 25 % (every Mac on the
    /// shared quota gets the same one).
    static func backoff(attempt: Int, retryAfter: TimeInterval?, jitter: Double) -> TimeInterval {
        let share = min(max(jitter, 0), 1)
        let base = min(pow(2, Double(min(max(attempt, 1), 10))), maxBackoff) + share
        guard let retryAfter, retryAfter > base else { return base }
        return min(retryAfter, maxRetryAfter) * (1 + 0.25 * share)
    }

    /// "Updated 10:42" once the last poll is older than two periods, with
    /// their jitter; "Offline · as of 10:42" offline (§15). Per account in
    /// the unified view: the oldest one speaks.
    static func staleness(polled: [Date?], offline: Bool, period: TimeInterval, now: Date,
                          time: (Date) -> String) -> String? {
        let known = polled.compactMap { $0 }
        let oldest = known.count == polled.count ? known.min() : nil
        if offline { return oldest.map { "Offline · as of \(time($0))" } ?? (polled.isEmpty ? nil : "Offline") }
        guard let oldest, now.timeIntervalSince(oldest) > 2 * period * 1.25 else { return nil }
        return "Updated \(time(oldest))"
    }
}

/// What the polling needs to know of the app, read at each tick.
struct ChatPollContext: Sendable {
    /// The accounts the app has (Chat is read for the connected ones).
    var accountIds: [String]
    /// The panel can be seen: open, in a window on screen (not covered,
    /// minimized, or behind a locked or dark screen), whatever app is frontmost.
    var panelShown: Bool
    /// The conversation open in the panel.
    var openSpace: ChatSpaceItem.Key?
    /// DreaMail is frontmost and its window can be seen.
    var appActive: Bool
    var lowPower: Bool
    var offline: Bool
}

extension ChatSpaceItem {
    struct Key: Hashable, Sendable {
        var accountId: String
        var space: String
    }

    var key: Key { Key(accountId: accountId, space: name) }
}

/// How long a list round takes and how often the open conversation is read,
/// since launch: numbers only, in memory, for Settings → Diagnostics. Chat
/// writes no log (DEC-121).
struct ChatPace {
    struct Stat {
        private var count = 0, sum = 0.0, longest = 0.0

        mutating func add(_ seconds: TimeInterval) {
            count += 1
            sum += seconds
            longest = max(longest, seconds)
        }

        var text: String {
            String(format: "n=%d average=%.1fs longest=%.1fs", count, count > 0 ? sum / Double(count) : 0, longest)
        }
    }

    var listRounds = Stat(), listChecks = Stat()
    private(set) var openGaps = Stat()
    private var lastOpen: (key: ChatSpaceItem.Key, at: Date)?

    /// A read of the open conversation: the time since the one before.
    mutating func openRead(_ key: ChatSpaceItem.Key, at: Date) {
        if let last = lastOpen, last.key == key { openGaps.add(at.timeIntervalSince(last.at)) }
        lastOpen = (key, at)
    }

    /// None is on screen: the next read has no gap to measure.
    mutating func openStopped() { lastOpen = nil }

    var text: String {
        "list rounds \(listRounds.text); list checks \(listChecks.text); "
            + "time between open conversation reads \(openGaps.text)"
    }
}

// MARK: - Sync

/// The polling of §9 (`ChatSync` in the plan), through `ChatIntegration`,
/// the Chat folder's only door: the same token sources, pause and
/// generation counter as connecting.
///
/// - Each list poll reads `spaces.list` (all pages), then, for spaces whose
///   last activity moved, still unread here, or all of them on the first
///   poll after launch: the read state, the members of a DM or group chat
///   (once a day), and the newest messages (the whole cached window once a
///   day). App DMs are kept, never read further (DEC-118).
/// - With the panel on screen, a quick check between two rounds lists the
///   spaces and reads only those that moved; with none it writes nothing
///   (DEC-339).
/// - Every write is made only if the account's generation is unchanged
///   since the poll started, and only while its `googleChatAccount` row
///   exists (`ChatStore` checks): a poll in flight when the user
///   disconnects or removes the account writes nothing back.
/// - A listing cut by an error deletes nothing; a space that answers 404
///   goes with its messages.
/// - The list round runs in its own task: the open conversation is read on
///   time meanwhile (DEC-339). A conversation is read by one of them at a
///   time (`reading`), so no older answer lands on a newer one.
/// - Purges run at start and hourly, whatever the network or the grant.
extension ChatIntegration {

    /// Starts the polling loop once. `context` is asked at each tick.
    func startSync(context: @escaping @MainActor () -> ChatPollContext) {
        guard deps.enabled, syncTask == nil else { return }
        syncTask = Task { [weak self] in await self?.runSync(context: context) }
    }

    /// Stops the loop: the task to await before the database closes.
    func stopSync() -> Task<Void, Never>? {
        let task = syncTask
        task?.cancel()
        listRound?.cancel()
        syncTask = nil
        wakeSync()
        return task
    }

    /// Opening Chat, the app becoming active, waking the Mac: the list is
    /// polled at once (§9.2).
    func pollNow() {
        pollRequested = true
        wakeSync()
    }

    /// The loop reads the app's state again now (a window shown or covered,
    /// a conversation opened, an account connected, back online), not at its
    /// next due time.
    func wakeSync() {
        syncWakeRequested = true
        syncWake?.resume()
        syncWake = nil
    }

    /// Sleeps until `due` or the next `wakeSync`.
    private func sleepSync(until due: Date) async {
        guard !syncWakeRequested, !Task.isCancelled else { return }
        let seconds = min(max(due.timeIntervalSince(now()), 0), ChatPolling.purgeEvery)
        let timer = Task { [weak self, sleep] in
            await sleep(seconds)
            if !Task.isCancelled { self?.wakeSync() }
        }
        await withCheckedContinuation { syncWake = $0 }
        timer.cancel()
    }

    private func runSync(context: @MainActor () -> ChatPollContext) async {
        var nextOpen = Date.distantPast
        var nextPurge = Date.distantPast
        // The Keychain is read once per account; connecting and
        // disconnecting keep `connected` up to date after that.
        var loaded = Set<String>()
        while !Task.isCancelled {
            syncWakeRequested = false
            let ctx = context()
            for id in ctx.accountIds where !loaded.contains(id) {
                load(accountId: id)
                loaded.insert(id)
                // No token, but a cache: a disconnect cut short (quit, a
                // failed write). Nothing may stay (DEC-019).
                if !connected.contains(id) {
                    notifications.withdrawAccount(id)
                    try? await deps.database().write { try ChatStore.forget($0, accountId: id) }
                }
            }
            if now() >= nextPurge {
                await purge()
                nextPurge = now().addingTimeInterval(ChatPolling.purgeEvery)
            }
            // Stopped meanwhile: a round begun now would be cancelled by nobody.
            guard !Task.isCancelled else { break }
            if pollRequested, listRound == nil {
                pollRequested = false
                listedAll = .distantPast
            }
            // From the state now, not when the last round ended: a window
            // shown again is checked at once.
            let roundDue = listedAll.addingTimeInterval(ChatPolling.jittered(ChatPolling.listInterval(
                panelShown: ctx.panelShown, appActive: ctx.appActive, lowPower: ctx.lowPower), fraction: listJitter))
            let checkEvery = ChatPolling.listCheckInterval(panelShown: ctx.panelShown, lowPower: ctx.lowPower)
                .map { ChatPolling.jittered($0, fraction: listJitter, share: 0.1) }
            let listDue = min(roundDue, checkEvery.map { listedAt.addingTimeInterval($0) } ?? .distantFuture)
            let openPeriod = ChatPolling.openInterval(panelShown: ctx.panelShown, appActive: ctx.appActive,
                                                      lowPower: ctx.lowPower)
            let ids = ctx.accountIds.filter(connected.contains)
            if ctx.openSpace == nil || openPeriod == nil || ctx.offline { pace.openStopped() }
            if !ctx.offline {
                if !ids.isEmpty, listRound == nil, now() >= listDue {
                    startListRound(ids, full: now() >= roundDue, checkEvery: checkEvery)
                }
                if let open = ctx.openSpace, let period = openPeriod, now() >= nextOpen {
                    // Marked read by the panel alone, after its 1 s dwell (`ChatShell.markSeen`).
                    await refreshOpen(open)
                    nextOpen = now().addingTimeInterval(period)
                }
            }
            // No 1 s tick: the main actor stays asleep between due times.
            await sleepSync(until: ChatPolling.nextWake(
                list: listRound == nil ? listDue : .distantFuture, open: nextOpen, purge: nextPurge,
                connected: !ids.isEmpty, offline: ctx.offline, openPeriod: ctx.openSpace == nil ? nil : openPeriod))
        }
        // The database closes after this task: no round may outlive it.
        await listRound?.value
    }

    /// One round (`full`) or quick check of the list, the accounts side by
    /// side, in its own task; it wakes the loop at its end.
    private func startListRound(_ ids: [String], full: Bool, checkEvery: TimeInterval?) {
        let started = now()
        // From the start: what the round takes does not delay the next check.
        listedAt = started
        listRound = Task {
            await withTaskGroup(of: Void.self) { group in
                for id in ids { group.addTask { await self.refresh(accountId: id, full: full, checkEvery: checkEvery) } }
            }
            listJitter = .random(in: -1...1)
            let took = now().timeIntervalSince(started)
            if full {
                listedAll = now()
                pace.listRounds.add(took)
            } else {
                pace.listChecks.add(took)
            }
            listRound = nil
            wakeSync()
        }
    }

    /// The retention rules (§9.3), then the views read the cache again,
    /// only when something went (and at the first purge, which fills them).
    func purge() async {
        guard deps.enabled else { return }
        let at = now()
        let removed = (try? await deps.database().write { db in
            let before = db.totalChangesCount
            try ChatStore.purge(db, now: at)
            return db.totalChangesCount != before
        }) ?? true
        guard removed || !avatarsLoaded else { return }
        await reload()
        // Photos of people the purge removed leave memory too.
        if removed { await loadAvatars() }
    }

    /// One list poll of one account; not `full`, a quick check: only the
    /// conversations that moved, and nothing else read or written. A whole
    /// round longer than `checkEvery` makes the check itself (`inRound`),
    /// between two conversations.
    func refresh(accountId: String, full: Bool = true, checkEvery: TimeInterval? = nil, inRound: Bool = false) async {
        guard status(for: accountId) == .connected, !isPaused(accountId),
              inRound || !refreshing.contains(accountId) else { return }
        // The first round reads them all: a check never stands in for it.
        guard full || swept.contains(accountId) else { return }
        let started = generation[accountId, default: 0]
        refreshing.insert(accountId)
        defer { if !inRound, isCurrent(accountId, started) { refreshing.remove(accountId) } }
        var nextCheck = checkEvery.map { now().addingTimeInterval($0) } ?? .distantFuture
        let tokens = tokenSource(accountId)
        let db = deps.database()
        let firstPoll = !swept.contains(accountId)
        var newIncoming: [ChatSpaceItem.Key: [ChatMessageRecord]] = [:]
        do {
            let grant = try await tokens.currentGrant()
            guard isCurrent(accountId, started) else { return }
            noteGrant(grant, accountId: accountId)
            let account = try await db.read { try ChatStore.account($0, accountId: accountId) }
            guard isCurrent(accountId, started) else { return }
            // The PR 1 consent, or a token from before the cache: a new
            // consent is needed to read the conversations (§6.2).
            guard grant.canReadMessages, let account else {
                needingUpgrade.insert(accountId)
                notifications.withdrawAccount(accountId)
                return
            }
            let client = ChatClient(grant: grant, tokens: tokens, transport: deps.transport)
            let listed = try await client.spaces()
            guard isCurrent(accountId, started) else { return }
            let (moved, changed) = try await db.write { db in
                let before = db.totalChangesCount
                let moved = try ChatStore.saveSpaces(db, accountId: accountId, spaces: listed)
                return (moved, db.totalChangesCount != before)
            }
            guard isCurrent(accountId, started) else { return }
            behind[accountId, default: []].formUnion(moved)
            // New activity, a new name or a conversation left shows at once.
            if changed { await reload() }
            guard full || behind[accountId, default: []].contains(where: {
                !isSetAside(ChatSpaceItem.Key(accountId: accountId, space: $0))
            }) else {
                if !inRound { await sendUnsentMarks(accountId: accountId, started: started) }
                return
            }
            let (rows, cached) = try await db.read { db in
                try (ChatSpaceRecord.filter(Column("accountId") == accountId).fetchAll(db),
                     Set(String.fetchAll(db, sql: """
                         SELECT DISTINCT spaceName FROM googleChatMessage WHERE accountId = ?
                         """, arguments: [accountId])))
            }
            let unreadHere = Set(spaces.filter { $0.accountId == accountId && $0.unread }.map(\.name))
            let at = now()
            var checked = 0
            let work = rows
                .filter { !$0.botDm && !ChatSpaceOrder.isNeverUsed($0.lastActive) }
                .sorted { ($0.lastActive ?? .distantPast) > ($1.lastActive ?? .distantPast) }
                .prefix(ChatClient.maxReadStates)
            // The others are never read: they would keep each check busy.
            behind[accountId]?.formIntersection(work.map(\.name))
            for row in work {
                // Not for a connection made meanwhile: its `refreshing` would stay set.
                if full, let checkEvery, now() >= nextCheck, isCurrent(accountId, started) {
                    nextCheck = now().addingTimeInterval(checkEvery)
                    await refresh(accountId: accountId, full: false, inRound: true)
                }
                let key = ChatSpaceItem.Key(accountId: accountId, space: row.name)
                let reconcile = full && cached.contains(row.name) && Self.isDue(row.reconciledAt, at: at)
                let readMessages = behind[accountId]?.contains(row.name) == true || reconcile
                guard readMessages || full && (firstPoll || unreadHere.contains(row.name)),
                      !isSetAside(key) else { continue }
                guard isCurrent(accountId, started), !Task.isCancelled else { return }
                // The open conversation's read met a rate limit or a lost grant meanwhile: this round stops too.
                guard status(for: accountId) == .connected, !isPaused(accountId) else { throw CancellationError() }
                checked += 1
                guard full || checked <= ChatPolling.checkReads else { break }
                do {
                    guard let fresh = try await refreshSpace(
                        client, grant: grant, accountId: accountId, row: row,
                        pageSize: readMessages
                            ? (reconcile ? ChatClient.cacheWindow : ChatClient.pollWindow) : nil,
                        userName: account.userName, started: started) else { continue }
                    if readMessages { behind[accountId]?.remove(row.name) }
                    if !fresh.isEmpty { newIncoming[key] = fresh }
                } catch where isCurrent(accountId, started) && setAside(key, after: error) {
                    // Still behind; the others go on.
                }
            }
            guard isCurrent(accountId, started) else { return }
            await announce(newIncoming, firstSync: firstPoll, accountId: accountId, started: started)
            guard isCurrent(accountId, started) else { return }
            // The grant can go during the last read: marking the account polled would undo `markLost` (DEC-119).
            if full, status(for: accountId) == .connected {
                try await db.write { try ChatStore.markPolled($0, accountId: accountId, at: at) }
                swept.insert(accountId)
                // A pause set meanwhile by another read stands.
                if !isPaused(accountId) { noteSuccess(accountId) }
                await refreshAvatars(accountId: accountId, started: started)
            }
            if !inRound { await sendUnsentMarks(accountId: accountId, started: started) }
        } catch {
            if isCurrent(accountId, started) {
                // A round cut short keeps what it stored: its sound too.
                await announce(newIncoming, firstSync: firstPoll, accountId: accountId, started: started)
                if isCurrent(accountId, started) { await noteFailure(error, accountId: accountId) }
            }
        }
        if isCurrent(accountId, started) { await reload() }
    }

    /// The marks-as-read made in a pause, after the poll's own reads: a rate
    /// limit on them alone never stops the list.
    private func sendUnsentMarks(accountId: String, started: Int) async {
        for key in unsentMarks.keys.filter({ $0.accountId == accountId }).prefix(ChatPolling.unsentMarks) {
            // Looked up again: gone or replaced while the one before was sent.
            guard isCurrent(accountId, started), status(for: accountId) == .connected, !isPaused(accountId),
                  !Task.isCancelled else { return }
            if let mark = unsentMarks[key] { await markRead(key, unsent: mark) }
        }
    }

    /// An error of one conversation's own answer (not a rate limit, the
    /// grant or the network) sets that conversation aside with the backoff:
    /// it neither stops a round nor pauses the account, and a refusal wipes
    /// nothing (the listing just worked). A server failure only at the
    /// second in a row: the first may be Google's as a whole.
    private func setAside(_ key: ChatSpaceItem.Key, after error: Error) -> Bool {
        var passing = false
        switch error as? ChatError {
        case .badResponse?: break
        case .http(let code, _)?: passing = code >= 500
        default: return false
        }
        let count = stumbles[key, default: (0, .distantPast)].count + 1
        guard !passing || count > 1 else {
            stumbles[key] = (count, .distantPast)
            return false
        }
        stumbles[key] = (count, now().addingTimeInterval(
            ChatPolling.backoff(attempt: count, retryAfter: nil, jitter: .random(in: 0...1))))
        pace.openStopped()
        return true
    }

    private func isSetAside(_ key: ChatSpaceItem.Key) -> Bool {
        stumbles[key].map { $0.until > now() } ?? false
    }

    /// The open conversation between list polls: its newest messages, one
    /// messages.list (new ones, edits, reactions and deletions of the last
    /// 50). Not its read state: the panel marks it read, the list poll
    /// reads it.
    func refreshOpen(_ key: ChatSpaceItem.Key) async {
        let accountId = key.accountId
        // Being read right now by the list round or its opening: that read brings the news.
        guard status(for: accountId) == .connected, !isPaused(accountId), !isSetAside(key),
              !reading.contains(key) else { return }
        pace.openRead(key, at: now())
        await read(key, pageSize: ChatClient.pollWindow, readState: false)
    }

    /// Opening a conversation: its cached messages at once, then the whole
    /// cached window read again (§9.3: edits and deletions of the last 200).
    func open(_ key: ChatSpaceItem.Key) async {
        openKey = (key.accountId, key.space)
        await reload()
        // Its 3 s reads start now, not at the loop's next due time.
        wakeSync()
        guard status(for: key.accountId) == .connected, !isPaused(key.accountId) else { return }
        await read(key, pageSize: ChatClient.cacheWindow)
    }

    func close() {
        openKey = nil
        messages = [:]
        members = [:]
    }

    private func read(_ key: ChatSpaceItem.Key, pageSize: Int, readState: Bool = true) async {
        let accountId = key.accountId
        let started = generation[accountId, default: 0]
        let tokens = tokenSource(accountId)
        let db = deps.database()
        do {
            let grant = try await tokens.currentGrant()
            guard grant.canReadMessages, isCurrent(accountId, started) else { return }
            let found = try await db.read { db in
                try (ChatStore.account(db, accountId: accountId),
                     ChatSpaceRecord.fetchOne(db, key: ["accountId": accountId, "name": key.space]))
            }
            guard let account = found.0, let row = found.1, isCurrent(accountId, started) else { return }
            let client = ChatClient(grant: grant, tokens: tokens, transport: deps.transport)
            let fresh = try await refreshSpace(client, grant: grant, accountId: accountId, row: row,
                                               pageSize: pageSize, readState: readState,
                                               userName: account.userName, started: started)
            // The notice is about the open conversation: this one reads well.
            if fresh != nil, failures[accountId] == Self.conversationMessage { failures[accountId] = nil }
            // Only the open conversation's 3 s reads, after the first list poll.
            if !readState, let fresh, !fresh.isEmpty, swept.contains(accountId) {
                // Read on the phone already? This read did not ask. A failure
                // counts as unread: the list poll tells it.
                if notifications.enabled(accountId), !notifications.viewing(key) {
                    _ = try? await refreshSpace(client, grant: grant, accountId: accountId, row: row, pageSize: nil,
                                                userName: account.userName, started: started)
                    guard isCurrent(accountId, started) else { return }
                }
                await announce([key: fresh], firstSync: false, accountId: accountId, started: started)
            }
        } catch {
            if isCurrent(accountId, started) {
                if !setAside(key, after: error) {
                    await noteFailure(error, accountId: accountId)
                } else {
                    failures[accountId] = Self.conversationMessage
                }
            }
        }
        guard isCurrent(accountId, started) else { return }
        // The 3 s tick (no read state) reads the heavy list again only when the conversation changed.
        if readState { await reload() } else { await reloadOpen() }
    }

    /// The sound (DEC-263), then the notifications (DEC-348) for the new
    /// messages from others that one read of the account stored.
    private func announce(_ fresh: [ChatSpaceItem.Key: [ChatMessageRecord]], firstSync: Bool, accountId: String,
                          started: Int) async {
        sound.notify(newIncoming: fresh.mapValues(\.count), firstSync: firstSync)
        guard !firstSync, !fresh.isEmpty, notifications.enabled(accountId) else { return }
        // Names and what is still unread, as the list shows them.
        await reload()
        let senders = Set(fresh.values.joined().compactMap(\.senderName))
        let (names, own) = (try? await deps.database().read {
            try (ChatStore.displayNames($0, accountId: accountId, users: Array(senders)),
                 Set(ChatAccountRecord.fetchAll($0).compactMap(\.userName)))
        }) ?? ([:], [])
        guard isCurrent(accountId, started), status(for: accountId) == .connected else { return }
        // Nor what the user wrote from another of their accounts.
        let others = fresh.mapValues { $0.filter { $0.senderName.map(own.contains) != true } }
        let items = notifications.items(fresh: others, spaces: spaces, names: names)
        if !items.isEmpty { await notifications.post(items) }
    }

    /// One space: read state, members (DMs and group chats, and a
    /// conversation being opened, for @mentions; daily), and
    /// with `pageSize` its newest messages. A 404: the space is gone. The
    /// new incoming messages; nil when its messages are not stored.
    private func refreshSpace(_ client: ChatClient, grant: ChatGrant, accountId: String, row: ChatSpaceRecord,
                              pageSize: Int?, readState: Bool = true, userName: String?,
                              started: Int) async throws -> [ChatMessageRecord]? {
        let db = deps.database()
        let space = row.name
        let key = ChatSpaceItem.Key(accountId: accountId, space: space)
        var fresh: [ChatMessageRecord] = []
        do {
            if readState, grant.canReadReadState {
                let marks = readMarks[key, default: (0, 0)]
                let read = try await client.readState(space: space).flatMap(ChatClient.parseTime)
                guard isCurrent(accountId, started) else { return nil }
                // Marked read here meanwhile, or not told to Google yet: this answer may be older.
                if marks.begun == marks.ended, readMarks[key, default: (0, 0)].begun == marks.begun,
                   unsentMarks[key] == nil {
                    try await db.write {
                        try ChatStore.saveReadState($0, accountId: accountId, space: space, lastRead: read)
                    }
                }
            }
            let naming = row.kind != "SPACE" && row.displayName.isEmpty
            // On opening (the whole window), not each 10 s refresh: a refusal is asked again only then.
            let opened = pageSize == ChatClient.cacheWindow
                && openKey.map { $0.accountId == accountId && $0.space == space } ?? false
            if naming || opened, grant.canReadMembers, Self.isDue(row.membersAt, at: now()) {
                // Only for @mentions: a refusal never keeps the messages from loading.
                let read = naming ? try await client.members(space: space) : try? await client.members(space: space)
                guard isCurrent(accountId, started) else { return nil }
                if let members = read {
                    let at = now()
                    try await db.write {
                        try ChatStore.saveMembers($0, accountId: accountId, space: space, members: members, at: at)
                    }
                }
            }
            if let pageSize {
                // One read of a conversation at a time: each starts after the one before is stored.
                while reading.contains(key) { try await Task.sleep(nanoseconds: 50_000_000) }
                guard isCurrent(accountId, started), !isPaused(accountId) else { return nil }
                reading.insert(key)
                defer { reading.remove(key) }
                let change = changes[accountId, default: 0]
                let list = try await client.messages(space: space, pageSize: pageSize)
                // An edit or delete meanwhile: this list may show the old text or the deleted row.
                guard isCurrent(accountId, started), changes[accountId, default: 0] == change else { return nil }
                let at = now()
                fresh = try await db.write {
                    try ChatStore.saveMessages($0, accountId: accountId, space: space, messages: list,
                                               pageSize: pageSize, userName: userName, at: at)
                }
            }
        } catch ChatError.http(let code, _) where code == 404 {
            // Left or deleted: it goes with its messages.
            guard isCurrent(accountId, started) else { return nil }
            try await db.write { try ChatStore.deleteSpace($0, accountId: accountId, space: space) }
        }
        stumbles[key] = nil
        return fresh
    }

    /// Photos fetched per list poll at most.
    static let maxAvatarFetches = 10

    /// People's photos due a refresh (new, or 24 h old; an hour after a
    /// failure with none stored), one at a time, through the account
    /// photo's fetcher: allowlisted hosts only, no token, no cookies. The
    /// first failure ends the round (the host is likely unreachable).
    func refreshAvatars(accountId: String, started: Int) async {
        let db = deps.database()
        let at = now()
        guard let due = try? await db.read({ try ChatStore.dueAvatars($0, accountId: accountId, now: at) })
        else { return }
        var stored = false
        for row in due.prefix(Self.maxAvatarFetches) {
            guard !Task.isCancelled, isCurrent(accountId, started) else { return }
            // Stored only once allowlisted; checked again before any request.
            guard let url = AccountPhotoPolicy.validatedURL(row.url) else { continue }
            let image = try? await AccountPhotoFetcher.fetch(url, transport: deps.avatarTransport,
                                                            maxPixelSize: ChatStore.avatarPixels)
            guard !Task.isCancelled, isCurrent(accountId, started) else { return }
            let stamp = now()
            try? await db.write {
                try ChatStore.saveAvatar($0, accountId: accountId, userName: row.userName, url: row.url,
                                         image: image, at: stamp)
            }
            guard image != nil else { break }
            stored = true
        }
        if stored { await loadAvatars() }
    }

    static func isDue(_ last: Date?, at: Date) -> Bool {
        guard let last else { return true }
        return at.timeIntervalSince(last) >= ChatPolling.daily
    }

    // MARK: Read state

    /// Marks a conversation read (§12): here at once, then on Google up to
    /// its newest message. Without `chat.users.readstate` only here (§7).
    /// When Google refuses, the conversation is unread again here and the
    /// panel says why. `automatic` (seen, not asked for) goes no further than
    /// the newest message loaded in the panel and never back, and waits the
    /// backoff after a failure: unread again, it would be tried every second.
    /// During a pause, or when Google asks for one, only here: the next poll
    /// sends it (`unsent`).
    func markRead(_ key: ChatSpaceItem.Key, automatic: Bool = false,
                  unsent: (previous: Date?, upTo: Date)? = nil) async {
        let accountId = key.accountId
        let seen = automatic ? messages[accountId + "|" + key.space]?.map(\.created).max() : nil
        if automatic, markWait(key) > 0 { return }
        guard status(for: accountId) == .connected || status(for: accountId) == .needsConsent,
              unsent != nil || spaces.first(where: { $0.key == key })?.unread == true else { return }
        let started = generation[accountId, default: 0]
        let db = deps.database()
        // The read time before, once it was changed here.
        var restore: Date?? = nil
        var written: Date?
        var turn = 0
        do {
            let found = try await db.read { db in
                try (ChatStore.newestMessage(db, accountId: accountId, space: key.space),
                     ChatSpaceRecord.fetchOne(db, key: ["accountId": accountId, "name": key.space]))
            }
            guard isCurrent(accountId, started) else { return }
            // A waiting mark replaced meanwhile by a newer one.
            if let unsent, unsentMarks[key]?.upTo != unsent.upTo { return }
            guard let row = found.1, let newest = unsent?.upTo ?? seen ?? found.0 ?? row.lastActive else {
                unsentMarks[key] = nil
                return
            }
            if automatic {
                // Nothing loaded: only when there is nothing to load (messages expired, history off).
                guard seen != nil || found.0 == nil && (row.reconciledAt ?? .distantPast) >= newest else { return }
                // Read this far already, here or elsewhere: never back.
                if let read = row.lastRead, read >= newest { return await reload() }
            }
            // This mark takes the place of one still to send.
            unsentMarks[key] = nil
            readMarks[key, default: (0, 0)].begun += 1
            turn = readMarks[key, default: (0, 0)].begun
            defer { readMarks[key, default: (0, 0)].ended += 1 }
            if unsent == nil {
                try await db.write {
                    try ChatStore.saveReadState($0, accountId: accountId, space: key.space, lastRead: newest)
                }
            }
            let previous = unsent.map(\.previous) ?? row.lastRead
            restore = .some(previous)
            written = newest
            await reload()
            guard status(for: accountId) == .connected else { return }
            guard !isPaused(accountId) else {
                if isCurrent(accountId, started) { unsentMarks[key] = (previous, newest) }
                return
            }
            let tokens = tokenSource(accountId)
            let grant = try await tokens.currentGrant()
            guard grant.canMarkRead, isCurrent(accountId, started) else { return }
            // A millisecond past it: the stored time is cut to milliseconds,
            // and Google moves a later time back to the newest message.
            let client = ChatClient(grant: grant, tokens: tokens, transport: deps.transport)
            // Read further elsewhere since: an older time would make it unread there.
            if unsent != nil, let read = try await client.readState(space: key.space).flatMap(ChatClient.parseTime),
               read >= newest { return }
            // A newer mark begun meanwhile goes further than this one.
            guard isCurrent(accountId, started), readMarks[key]?.begun == turn else { return }
            try await client.markRead(space: key.space, at: ChatClient.formatTime(newest.addingTimeInterval(0.001)))
            markStumbles[key] = nil
        } catch {
            guard isCurrent(accountId, started), !(error is CancellationError),
                  (error as? URLError)?.code != .cancelled else { return }
            if case ChatError.rateLimited = error, let previous = restore, let mine = written {
                // Not refused, only later: still read here.
                if readMarks[key]?.begun == turn { unsentMarks[key] = (previous, mine) }
                return await noteFailureQuietly(error, accountId: accountId)
            }
            let count = markStumbles[key, default: (0, .distantPast)].count + 1
            markStumbles[key] = (count, now().addingTimeInterval(
                ChatPolling.backoff(attempt: count, retryAfter: nil, jitter: .random(in: 0...1))))
            // Google kept it unread: so does the cache, until the next poll,
            // unless a poll has saved Google's own read time meanwhile.
            if case .some(let previous) = restore, let mine = written {
                try? await db.write {
                    try ChatStore.restoreReadState($0, accountId: accountId, space: key.space,
                                                   lastRead: previous, ifStill: mine)
                }
            }
            failures[accountId] = Self.markReadMessage(error)
            await noteFailureQuietly(error, accountId: accountId)
            await reload()
        }
    }

    /// How long an automatic mark-as-read still waits after a failed one.
    func markWait(_ key: ChatSpaceItem.Key) -> TimeInterval {
        max(markStumbles[key]?.until.timeIntervalSince(now()) ?? 0, 0)
    }

    static func markReadMessage(_ error: Error) -> String {
        "Couldn't mark the conversation as read in Google Chat. " + message(for: error)
    }

    // MARK: Sending

    /// Sends a message (§10.5) and puts Google's copy in the cache; the
    /// created message's name. Throws what failed: the panel keeps the
    /// message as not sent. While the account is paused (a 429 or failures
    /// in a row) nothing is sent: the backoff holds for writes too.
    func send(_ key: ChatSpaceItem.Key, text: String, thread: String?, messageId: String,
              attachments: [GChatAttachmentRef] = []) async throws -> String {
        let accountId = key.accountId
        let started = generation[accountId, default: 0]
        let sent = try await withClient(key, allowed: \.canSend) {
            try await $0.create(space: key.space, text: text, thread: thread, messageId: messageId,
                                attachments: attachments)
        }
        guard isCurrent(accountId, started) else { return sent.name }
        // A message list asked before the send lacks it: not stored (`changes`).
        changes[accountId, default: 0] += 1
        // Sent: a cache write that fails only delays it to the next poll.
        try? await deps.database().write { db in
            try ChatStore.saveSent(db, accountId: accountId, space: key.space, message: sent,
                                   userName: ChatStore.account(db, accountId: accountId)?.userName)
        }
        await reload()
        return sent.name
    }

    /// Uploads a file for a message in the space (media.upload), with the
    /// send scope and the same backoff as sending.
    func upload(_ key: ChatSpaceItem.Key, filename: String, contentType: String, data: Data,
                progress: @escaping @Sendable (Double) -> Void) async throws -> GChatAttachmentRef {
        try await withClient(key, allowed: \.canSend) {
            try await $0.upload(space: key.space, filename: filename, contentType: contentType, data: data,
                                progress: progress)
        }
    }

    // MARK: Edit and delete (DEC-154)

    /// Edits the text of one of the user's own cached messages, never
    /// anyone else's (checked against the cache before any request), and
    /// keeps Google's new text. Throws what failed: the panel puts the
    /// original back. The backoff holds as for sending.
    func editMessage(_ key: ChatSpaceItem.Key, message: String, text: String) async throws {
        try await requireOwn(key, message)
        let accountId = key.accountId
        let started = generation[accountId, default: 0]
        changes[accountId, default: 0] += 1
        defer { changes[accountId, default: 0] += 1 }
        let edited = try await withClient(key, allowed: \.canEditOwn) {
            try await $0.updateText(message: message, text: text)
        }
        guard isCurrent(accountId, started) else { return }
        let at = edited.lastUpdateTime.flatMap(ChatClient.parseTime) ?? now()
        let saved = edited.text ?? text
        let mentions = ChatStore.mentions(edited, text: saved)
        try? await deps.database().write {
            try ChatStore.saveEdited($0, accountId: accountId, name: message, text: saved, mentions: mentions, at: at)
        }
        await reload()
    }

    /// Deletes one of the user's own cached messages on Google, then here:
    /// its row, images, link previews no other message links to, and the
    /// copies of its files. A 404 is already gone: it goes here too.
    func deleteMessage(_ key: ChatSpaceItem.Key, message: String) async throws {
        let row = try await requireOwn(key, message)
        let accountId = key.accountId
        let started = generation[accountId, default: 0]
        changes[accountId, default: 0] += 1
        defer { changes[accountId, default: 0] += 1 }
        deletedMessages.insert(message)
        do {
            try await withClient(key, allowed: \.canEditOwn) { try await $0.deleteMessage(message) }
        } catch ChatError.http(404, _) {
        } catch {
            deletedMessages.remove(message)
            throw error
        }
        guard isCurrent(accountId, started) else { return }
        try? await deps.database().write { try ChatStore.deleteMessage($0, accountId: accountId, name: message) }
        let refs = (row.attachments ?? []).map(\.ref)
        _ = await Task.detached(priority: .utility) {
            AttachmentCache.removeChat(accountId: accountId, message: message, refs: refs)
        }.value
        await reload()
    }

    /// The cached row of `message` when it is the user's own in `key`'s
    /// space; else nothing is sent.
    @discardableResult
    private func requireOwn(_ key: ChatSpaceItem.Key, _ message: String) async throws -> ChatMessageRecord {
        let accountId = key.accountId
        guard message.hasPrefix(key.space + "/messages/"),
              let row = try await deps.database().read({
                  try ChatStore.ownMessage($0, accountId: accountId, name: message)
              }) else { throw ChatError.badResponse }
        return row
    }

    // MARK: Reactions

    /// Adds the user's `emoji` to a message, or takes it off: its name
    /// comes from reactions.list filtered on the emoji and the user. Throws
    /// what failed; the panel rolls its change back (DEC-142).
    func react(_ key: ChatSpaceItem.Key, message: String, emoji: String, add: Bool) async throws {
        guard message.hasPrefix(key.space + "/messages/") else { throw ChatError.badResponse }
        if add {
            _ = try await withClient(key, allowed: \.canReact) {
                try await $0.addReaction(message: message, emoji: emoji)
            }
            return
        }
        let accountId = key.accountId
        guard let me = try await deps.database().read({ try ChatStore.account($0, accountId: accountId)?.userName })
        else { throw ChatError.badResponse }
        let filter = try ChatClient.reactionFilter(emoji: emoji, user: me)
        try await withClient(key, allowed: \.canReact) { client in
            // One normally; a page of them at most.
            // Only what the filter asked for, whatever the server answers.
            for reaction in try await client.reactions(message: message, filter: filter).reactions
            where reaction.user?.name == me && reaction.emoji?.unicode == emoji {
                if let name = reaction.name, name.hasPrefix(message + "/reactions/") {
                    try await client.deleteReaction(name)
                }
            }
        }
    }

    /// Who reacted to a message (reactions.list's first page), named from
    /// the cache, with the user's own reactions; read on demand only.
    func reactions(_ key: ChatSpaceItem.Key, message: String,
                   summary: [ChatReaction]) async throws -> (reactions: [ChatReaction], names: [String: [String]]) {
        guard message.hasPrefix(key.space + "/messages/") else { throw ChatError.badResponse }
        let page = try await withClient(key, allowed: \.canReadReactions) { try await $0.reactions(message: message) }
        let users = Array(Set(page.reactions.compactMap { $0.user?.name }))
        let accountId = key.accountId
        let known = try await deps.database().read { db in
            (try ChatStore.account(db, accountId: accountId)?.userName,
             try ChatStore.displayNames(db, accountId: accountId, users: users))
        }
        return ChatReactions.fromList(page.reactions, more: page.more, summary: summary, me: known.0, names: known.1)
    }

    // MARK: Attachments (DEC-144)

    /// Downloads in flight at once: Google allows 15 reads a second per
    /// space, shared with message reads, and a 429 pauses the account.
    static let maxMediaReads = 3
    /// Downloads start at least this far apart: with the polling's reads
    /// they stay well under Google's 15 a second per space.
    static let mediaSpacing: TimeInterval = 0.15

    /// An image of a cached message: from the cache, else downloaded once
    /// (media.download, or the GIF's host under the remote-image rules),
    /// checked, downscaled and kept. One that can never be shown (too
    /// large, not an image, refused by the rules) is remembered as such and
    /// not downloaded again. Nil on any failure: the tile stays empty.
    func image(_ key: ChatSpaceItem.Key, message: String, attachment: ChatAttachment) async -> Data? {
        let accountId = key.accountId
        guard attachment.isImage, message.hasPrefix(key.space + "/messages/"),
              status(for: accountId) == .connected else { return nil }
        if let row = try? await deps.database().read({
            try ChatStore.image($0, accountId: accountId, message: message, ref: attachment.ref)
        }) {
            return row.data.isEmpty ? nil : row.data
        }
        // The real clock: the injected one stands still in the tests.
        while mediaReads >= Self.maxMediaReads || Date().timeIntervalSince(lastMediaStart) < Self.mediaSpacing,
              !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        guard !Task.isCancelled else { return nil }
        mediaReads += 1
        lastMediaStart = Date()
        defer { mediaReads -= 1 }
        let started = generation[accountId, default: 0]
        // Nil with `refused` false: a failure that may pass (offline, 429).
        var kept: (data: Data, mimeType: String)?
        var refused = false
        if attachment.kind == .gif {
            // Already checked and capped (2 MB) by the fetcher: kept as
            // served, so it still moves.
            do {
                let gif = try await RemoteImageFetcher.fetch(attachment.ref, transport: deps.gifTransport)
                kept = (gif.data, gif.mimeType)
            } catch {
                refused = RemoteImageFetcher.isRefusal(error)
            }
        } else {
            do {
                let data = try await withClient(key, allowed: \.canReadMessages) {
                    try await $0.media(resourceName: attachment.ref, maxBytes: ChatAttachments.maxImageBytes)
                }
                kept = await Task.detached(priority: .utility) { ChatAttachments.thumbnail(data) }.value
                refused = kept == nil
            } catch {
                refused = (error as? ChatError) == .tooLarge
            }
        }
        guard isCurrent(accountId, started), kept != nil || refused else { return nil }
        let at = now()
        let mark = kept ?? (Data(), ChatStore.refusedImage)
        try? await deps.database().write { db in
            try ChatStore.saveImage(db, accountId: accountId, message: message, ref: attachment.ref,
                                    mimeType: mark.1, data: mark.0, at: at)
        }
        return kept?.data
    }

    /// The private copy of an uploaded file or image (a GIF: the bytes
    /// shown), downloaded once into the attachment cache, to open or to
    /// show in Quick Look.
    func file(_ key: ChatSpaceItem.Key, message: String, attachment: ChatAttachment) async throws -> URL {
        let accountId = key.accountId
        guard attachment.kind != .drive, message.hasPrefix(key.space + "/messages/") else {
            throw ChatError.badResponse
        }
        let started = generation[accountId, default: 0]
        let dir = AttachmentCache.chatDirectory(accountId: accountId, message: message, ref: attachment.ref)
        // An image's copy is named by its checked type, never the sender's
        // name: Quick Look must read it as an image.
        let name: String
        switch attachment.kind {
        case .gif: name = "image.gif"
        case .image:
            guard let typed = ChatAttachments.imageCopyName(attachment) else { throw ChatError.badResponse }
            name = typed
        default: name = attachment.name
        }
        let url = try await AttachmentCache.copy(
            named: name, in: dir,
            mayStore: {
                self.isCurrent(accountId, started) && self.status(for: accountId) == .connected
                    && !self.deletedMessages.contains(message)
            },
            download: {
                if attachment.kind == .gif {
                    guard let data = await self.image(key, message: message, attachment: attachment) else {
                        throw ChatError.badResponse
                    }
                    return data
                }
                let data = try await self.withClient(key, allowed: \.canReadMessages) {
                    try await $0.media(resourceName: attachment.ref, maxBytes: ChatAttachments.maxFileBytes)
                }
                return attachment.kind == .image ? try ChatAttachments.checkedImage(data, for: attachment) : data
            })
        // Deleted while the copy was written: it goes too.
        guard !deletedMessages.contains(message) else {
            _ = await Task.detached(priority: .utility) {
                AttachmentCache.removeChat(accountId: accountId, message: message, refs: [attachment.ref])
            }.value
            throw CancellationError()
        }
        return url
    }

    /// One write or on-demand read for a connected account, with a grant
    /// that `allowed`. While the account is paused (a 429 or failures in a
    /// row) nothing is sent: the backoff holds for these too. A grant
    /// without the scope is no lost grant: reading goes on.
    private func withClient<T: Sendable>(_ key: ChatSpaceItem.Key, allowed: (ChatGrant) -> Bool,
                                         _ call: (ChatClient) async throws -> T) async throws -> T {
        let accountId = key.accountId
        guard status(for: accountId) == .connected else { throw ChatError.notGranted }
        guard !isPaused(accountId) else { throw ChatError.rateLimited(retryAfter: nil) }
        let started = generation[accountId, default: 0]
        let tokens = tokenSource(accountId)
        let grant: ChatGrant
        do {
            grant = try await tokens.currentGrant()
        } catch {
            if isCurrent(accountId, started) { await noteFailureQuietly(error, accountId: accountId) }
            throw error
        }
        guard allowed(grant) else { throw ChatError.notGranted }
        do {
            return try await call(ChatClient(grant: grant, tokens: tokens, transport: deps.transport))
        } catch {
            if isCurrent(accountId, started) { await noteFailureQuietly(error, accountId: accountId) }
            throw error
        }
    }

    /// A rate limit or a lost grant during a mark-read, a send or a
    /// reaction counts as for a poll; other failures keep their own message.
    private func noteFailureQuietly(_ error: Error, accountId: String) async {
        switch error as? ChatError {
        case .notGranted?, .rateLimited?: await noteFailure(error, accountId: accountId)
        default: break
        }
    }
}
