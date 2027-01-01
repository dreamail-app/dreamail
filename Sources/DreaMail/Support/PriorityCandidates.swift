import Foundation
import GRDB

/// Deterministic Priority candidate fetch, independent of the list page window.
///
/// The inbox list page is a date-desc window (`ThreadListPaging.pageSize`).
/// `PrioritySplit` only sees that page, so hiding a category (which shrinks
/// the unstarred set) used to pull older stars into the page and hoist them.
/// Fetching candidates with their own query, capped in `fetch`, keeps the
/// Priority set stable across category-hide toggles.
///
/// Hostless (no AppKit) — same pattern as `CategoryHide` / `SidebarCounts`.
enum PriorityCandidates {
    /// Bound when `maxCount` is uncapped (`PrioritySplit.cap` is nil).
    static let uncappedFetchLimit = 200

    /// Normalize the SQL fetch limit: positive cap → that many; `<= 0` → hard bound.
    static func fetchLimit(maxCount: Int) -> Int {
        PrioritySplit.cap(maxCount) ?? uncappedFetchLimit
    }

    /// The newest `request` rows: up to `maxCount` (`fetchLimit`), VIPs not
    /// counted, as in `PrioritySplit.partition`. `exemptVIPs`: the active VIP
    /// addresses, empty when VIPs do not always pin. The cursor stops at the
    /// cap; past `uncappedFetchLimit` VIPs are skipped, not the stars.
    static func fetch(_ db: Database, _ request: QueryInterfaceRequest<MailThread>,
                      maxCount: Int, exemptVIPs: Set<String>) throws -> [MailThread] {
        let limit = fetchLimit(maxCount: maxCount)
        var out: [MailThread] = []
        var capped = 0
        var vips = 0
        let rows = try request.fetchCursor(db)
        while capped < limit, let thread = try rows.next() {
            if VIPMembership.threadIds(in: [thread], activeVIP: exemptVIPs).isEmpty {
                capped += 1
            } else {
                vips += 1
                if vips > uncappedFetchLimit { continue }
            }
            out.append(thread)
        }
        return out
    }

    /// Priority candidates for `mode` on an already-filtered list request
    /// (base + widen + chips + account), newest first, for `fetch`.
    /// Returns `nil` for modes that do not need a separate candidate query (`.off`, `.vips` — VIP pins stay on
    /// the page + `vipThreadIds`).
    ///
    /// - `.starred`: starred only; `lastDate >= newerThan` when set.
    /// - `.starredImportant`: starred, or IMPORTANT within the window and not
    ///   sitting in a hidden category (IMPORTANT-only; stars always qualify).
    ///   Hidden membership matches `PrioritySplit` / `CategoryHide` (denorm
    ///   promo/social; `labelIds LIKE` for Updates/Forums).
    static func request(
        _ base: QueryInterfaceRequest<MailThread>,
        mode: PrioritySplit.Mode,
        hiddenCategories: Set<String> = [],
        categoryRowsOff: Set<String> = [],
        newerThan: Date? = nil
    ) -> QueryInterfaceRequest<MailThread>? {
        var q: QueryInterfaceRequest<MailThread>
        switch mode {
        case .off, .vips:
            return nil
        case .starred:
            q = base.filter(Column("isStarred") == true)
        case .starredImportant:
            q = applyStarredImportantFilter(
                base, hiddenCategories: hiddenCategories, categoryRowsOff: categoryRowsOff)
        }
        if let newerThan {
            q = q.filter(Column("lastDate") >= newerThan)
        }
        return q.order(sql: ThreadListQuery.orderSQL)
    }

    /// The VIP conversations Priority pins among `rows` (`PrioritySplit`).
    /// They have no query of their own: a VIP is looked for in the newest
    /// `ThreadListPaging.lookupDepth` rows, more than a page shows.
    static func vips(in rows: [MailThread], mode: PrioritySplit.Mode, alwaysPin: Bool,
                     maxCount: Int, activeVIP: Set<String>) -> [MailThread] {
        guard mode == .vips || (mode != .off && alwaysPin) else { return [] }
        return PrioritySplit.partition(
            rows, mode: .vips, vipThreadIds: VIPMembership.threadIds(in: rows, activeVIP: activeVIP),
            vipAlwaysPins: alwaysPin, maxCount: maxCount).priority
    }

    /// Union `candidates` into `page` by thread id. Page rows win on conflict.
    /// Output stays sorted newest-first by the same key as the list query
    /// (`areInListOrder` is true when the first thread should appear before
    /// the second). Candidates already on the page are ignored.
    static func merge(
        page: [MailThread],
        candidates: [MailThread],
        areInListOrder: (MailThread, MailThread) -> Bool
    ) -> [MailThread] {
        if candidates.isEmpty { return page }
        let pageIds = Set(page.map(\.id))
        let extras = candidates.filter { !pageIds.contains($0.id) }
        if extras.isEmpty { return page }

        var result: [MailThread] = []
        result.reserveCapacity(page.count + extras.count)
        var i = 0
        var j = 0
        while i < page.count && j < extras.count {
            if areInListOrder(page[i], extras[j]) {
                result.append(page[i])
                i += 1
            } else {
                result.append(extras[j])
                j += 1
            }
        }
        if i < page.count { result.append(contentsOf: page[i...]) }
        if j < extras.count { result.append(contentsOf: extras[j...]) }
        return result
    }

    /// Merge using list sort: activity date DESC, then id DESC.
    static func merge(
        page: [MailThread],
        candidates: [MailThread]
    ) -> [MailThread] {
        merge(page: page, candidates: candidates, areInListOrder: isInListOrder)
    }

    /// True when `a` should appear before `b` under lastDate DESC, id DESC.
    static func isInListOrder(_ a: MailThread, _ b: MailThread) -> Bool {
        if a.lastDate != b.lastDate { return a.lastDate > b.lastDate }
        return a.id > b.id
    }

    // MARK: - Private

    /// `isStarred OR (exact IMPORTANT token AND not in a hidden category)`.
    /// IMPORTANT membership mirrors `labels.contains("IMPORTANT")` (space-
    /// separated tokens), not a bare substring (avoids `UNIMPORTANT`).
    private static func applyStarredImportantFilter(
        _ query: QueryInterfaceRequest<MailThread>,
        hiddenCategories: Set<String>,
        categoryRowsOff: Set<String>
    ) -> QueryInterfaceRequest<MailThread> {
        // An account that has Promotions and Social off is never "in" them.
        let exempt = categoryRowsOff.isEmpty
            ? "" : " OR accountId IN (\(CategoryRows.sqlList(categoryRowsOff)))"
        let importantSQL = "(' ' || labelIds || ' ') LIKE '% IMPORTANT %'"
        var notHidden: [String] = []
        for cat in hiddenCategories {
            switch cat {
            case "CATEGORY_PROMOTIONS":
                notHidden.append("(inPromotions = 0\(exempt))")
            case "CATEGORY_SOCIAL":
                notHidden.append("(inSocial = 0\(exempt))")
            default:
                // Constant category ids (CATEGORY_UPDATES / FORUMS) — same as CategoryHide.
                notHidden.append("labelIds NOT LIKE '%\(cat)%'")
            }
        }
        if notHidden.isEmpty {
            return query.filter(sql: "isStarred = 1 OR (\(importantSQL))")
        }
        let visible = notHidden.joined(separator: " AND ")
        return query.filter(sql: """
            isStarred = 1 OR (
                (\(importantSQL)) AND (\(visible))
            )
            """)
    }
}
