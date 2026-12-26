import Foundation
import AppKit
import UserNotifications

/// Native notifications for new mail and due reminders, plus the dock badge.
enum Notifier {
    /// The notification center's delegate. Without one, macOS drops every
    /// notification the app posts while it is frontmost: nothing reaches the
    /// screen or Notification Center, so mail that arrived while DreaMail
    /// was in use was never announced. Set at launch, before any post.
    @MainActor static let presenter = NotificationPresenter()

    @MainActor
    static func installPresenter() {
        let center = UNUserNotificationCenter.current()
        center.delegate = presenter
        center.setNotificationCategories(NotificationActions.categories)
    }

    /// `resolved` runs once the user has answered (or had answered before).
    static func requestPermission(resolved: @escaping @Sendable () -> Void = {}) {
        UNUserNotificationCenter.current().requestAuthorization(
            options: [.alert, .badge, .sound]
        ) { _, _ in resolved() }
    }

    /// Posts what `NotificationContent` decided; callers never build the
    /// text themselves, so the privacy default cannot be bypassed.
    /// `done` gets the system's error code, nil when it took the request.
    static func notify(_ request: NotificationContent.Request,
                       done: (@Sendable (Int?) -> Void)? = nil) {
        let content = content(for: request)
        let request = UNNotificationRequest(identifier: request.id, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request) { error in
            done?((error as NSError?)?.code)
        }
    }

    static func content(for request: NotificationContent.Request) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = request.title
        content.body = request.body
        if let category = request.category { content.categoryIdentifier = category.rawValue }
        if request.sound { content.sound = .default }
        if let message = request.message { content.userInfo = ["message": message] }
        return content
    }

    /// The notch presentation, told of every withdrawal so its pills
    /// follow the same rules as Notification Center (DEC-019, DEC-218).
    /// Gets a test on the notification identifier.
    @MainActor static var onWithdraw: ((@escaping (String) -> Bool) -> Void)?

    private static func withdrawFromNotch(_ match: @escaping @Sendable (String) -> Bool) {
        Task { @MainActor in onWithdraw?(match) }
    }

    /// Withdraws the delivered and pending notifications of a removed
    /// account, plus any from earlier builds whose identifiers name no
    /// account (see `NotificationContent.belongs`).
    /// `kinds`: only those (e.g. new mail when its notifications go off);
    /// nil, every kind.
    static func removeNotifications(forAccount accountId: String,
                                    kinds: Set<NotificationContent.Kind>? = nil) {
        withdrawFromNotch { NotificationContent.belongs($0, toAccount: accountId, kinds: kinds) }
        let center = UNUserNotificationCenter.current()
        center.getDeliveredNotifications { delivered in
            let ids = delivered.map(\.request.identifier)
                .filter { NotificationContent.belongs($0, toAccount: accountId, kinds: kinds) }
            if !ids.isEmpty { center.removeDeliveredNotifications(withIdentifiers: ids) }
        }
        center.getPendingNotificationRequests { pending in
            let ids = pending.map(\.identifier)
                .filter { NotificationContent.belongs($0, toAccount: accountId, kinds: kinds) }
            if !ids.isEmpty { center.removePendingNotificationRequests(withIdentifiers: ids) }
        }
    }

    /// Withdraws the notifications of threads whose mail was deleted.
    static func removeNotifications(withIdentifiers ids: [String]) {
        guard !ids.isEmpty else { return }
        let set = Set(ids)
        withdrawFromNotch { set.contains($0) }
        let center = UNUserNotificationCenter.current()
        center.removeDeliveredNotifications(withIdentifiers: ids)
        center.removePendingNotificationRequests(withIdentifiers: ids)
    }

    /// Newest `setBadge` call; an older call's late callback must not
    /// repaint over it.
    @MainActor private static var badgeRequest = 0

    /// Error code of the last notification-center badge call; nil when it
    /// succeeded. Shown in Settings (`DockBadge.summary`), never logged.
    @MainActor private(set) static var lastBadgeErrorCode: Int?

    /// Paints `count` on the Dock. Call through `MailStore`, which owns the
    /// count (`DockBadge.Counter`).
    @MainActor
    static func setBadge(_ count: Int) {
        badgeRequest += 1
        let request = badgeRequest
        let label = DockBadge.label(for: count)
        // Classic Dock badge, the documented AppKit API. Whether macOS
        // shows it when the app's notification badges are off in System
        // Settings is not established here; Settings reports that state.
        NSApplication.shared.dockTile.badgeLabel = label
        // Notification-center badge, which other system UI may read. It
        // needs the .badge grant and takes a number. In case it repaints
        // the tile itself (as "999", or cleared when not allowed), the
        // label goes back on once it is done, unless a newer count has been
        // painted meanwhile.
        UNUserNotificationCenter.current().setBadgeCount(
            DockBadge.systemCount(for: count)
        ) { error in
            let code = (error as NSError?)?.code
            Task { @MainActor in
                lastBadgeErrorCode = code
                guard request == badgeRequest else { return }
                NSApplication.shared.dockTile.badgeLabel = label
            }
        }
    }

    /// Removes the badge at quit: the label (gone with the process anyway)
    /// and the notification-center count, which the system keeps after the
    /// process exits. Waits for the system, but never longer than
    /// `timeout`, so quitting cannot hang on it. Delivered notifications
    /// stay.
    @MainActor
    static func clearBadge(timeout: Duration = .seconds(1)) async {
        badgeRequest += 1 // a late `setBadge` callback must not repaint
        NSApplication.shared.dockTile.badgeLabel = ""
        await BoundedWait.run(timeout: timeout) { done in
            UNUserNotificationCenter.current().setBadgeCount(0) { _ in done() }
        }
    }

    /// Reads what the notification settings allow for the badge.
    @MainActor
    static func readBadgeStatus(
        _ done: @escaping @MainActor @Sendable (DockBadge.SystemStatus) -> Void
    ) {
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            let authorization: DockBadge.Authorization
            switch settings.authorizationStatus {
            case .notDetermined: authorization = .notDetermined
            case .denied: authorization = .denied
            default: authorization = .allowed
            }
            let badgeEnabled = settings.badgeSetting == .enabled
            Task { @MainActor in
                done(DockBadge.status(authorization: authorization,
                                      badgeEnabled: badgeEnabled,
                                      lastErrorCode: lastBadgeErrorCode))
            }
        }
    }

    /// What the system settings allow now, for the diagnostic line in
    /// Settings ▸ Accounts. Never logged.
    static func authorization() async -> NotificationAuthorization {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        return NotificationAuthorization(status: settings.authorizationStatus,
                                         alertSetting: settings.alertSetting)
    }

    /// Whether an alert can show what it is about (DEC-285): alerts allowed
    /// and macOS previews not Never. Gates the notch pill, which shows a
    /// sign-in code for every account, and auto-copy, whose alert says
    /// "Code copied" (DEC-222).
    static func alertsShowContent(_ authorization: NotificationAuthorization,
                                  showPreviews: UNShowPreviewsSetting) -> Bool {
        authorization == .allowed(alerts: true) && showPreviews != .never
    }

    static func alertsShowContent() async -> Bool {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        return alertsShowContent(NotificationAuthorization(status: settings.authorizationStatus,
                                                           alertSetting: settings.alertSetting),
                                 showPreviews: settings.showPreviewsSetting)
    }

    static func previewsNever() async -> Bool {
        await UNUserNotificationCenter.current().notificationSettings().showPreviewsSetting == .never
    }

    /// System Settings ▸ Notifications.
    static func openNotificationSettings() {
        guard let url = URL(string:
            "x-apple.systempreferences:com.apple.Notifications-Settings.extension")
        else { return }
        NSWorkspace.shared.open(url)
    }
}

/// Shows a notification posted while DreaMail is frontmost as a banner and
/// in Notification Center, as when it is in the background (DEC-122): the
/// user's System Settings still decide what appears.
final class NotificationPresenter: NSObject, UNUserNotificationCenterDelegate {
    static let foregroundOptions: UNNotificationPresentationOptions = [.banner, .list, .sound]

    /// Runs a picked action (`MailStore.handleNotification`). Set once the
    /// store exists; an answer that arrives before (an action that launched
    /// DreaMail) waits in `waiting`.
    @MainActor var handler: ((NotificationActions.Action, String) -> Void)? {
        didSet {
            guard let handler else { return }
            let queued = waiting
            waiting = []
            for (action, id) in queued { handler(action, id) }
        }
    }
    @MainActor private var waiting: [(NotificationActions.Action, String)] = []

    func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        Self.foregroundOptions
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse) async {
        let id = response.notification.request.identifier
        let text = (response as? UNTextInputNotificationResponse)?.userText
        guard let action = NotificationActions.action(
            identifier: response.actionIdentifier, text: text,
            message: response.notification.request.content.userInfo["message"] as? String)
        else { return }
        await MainActor.run {
            if let handler { handler(action, id) } else { waiting.append((action, id)) }
        }
    }
}

/// macOS's answer for DreaMail's notifications, as Settings shows it.
enum NotificationAuthorization: Equatable {
    case notDetermined, denied
    /// Allowed; `alerts` false when banners and alerts are off in System
    /// Settings, so nothing appears on the desktop.
    case allowed(alerts: Bool)

    init(status: UNAuthorizationStatus, alertSetting: UNNotificationSetting) {
        switch status {
        case .notDetermined: self = .notDetermined
        case .denied: self = .denied
        default: self = .allowed(alerts: alertSetting == .enabled)
        }
    }

    var label: String {
        switch self {
        case .notDetermined: "not requested yet"
        case .denied: "not allowed in System Settings"
        case .allowed(alerts: true): "allowed"
        case .allowed(alerts: false): "allowed, but alerts are off in System Settings"
        }
    }
}

/// The pill's sound (DEC-254): the system alert sound, only when the user
/// allows sounds for DreaMail in System Settings, as for a notification.
enum NotchSound {
    static func play(
        soundSetting: () async -> UNNotificationSetting = {
            await UNUserNotificationCenter.current().notificationSettings().soundSetting
        },
        beep: () -> Void = { NSSound.beep() }
    ) async {
        if await soundSetting() == .enabled { beep() }
    }
}
