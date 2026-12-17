import Foundation
import Observation
import ServiceManagement

/// The system's answer for "open at login", reduced to what the UI shows.
enum LoginItemState: Equatable {
    case enabled, disabled, requiresApproval

    init(_ status: SMAppService.Status) {
        switch status {
        case .enabled: self = .enabled
        case .requiresApproval: self = .requiresApproval
        // notRegistered and notFound (the system lost the item): off.
        default: self = .disabled
        }
    }
}

/// The only door to the system call, so tests never register a real login item.
protocol LoginItemService {
    var state: LoginItemState { get }
    func register() throws
    func unregister() throws
    func openLoginItemsSettings()
}

struct SystemLoginItem: LoginItemService {
    var state: LoginItemState { LoginItemState(SMAppService.mainApp.status) }
    func register() throws { try SMAppService.mainApp.register() }
    func unregister() throws { try SMAppService.mainApp.unregister() }
    func openLoginItemsSettings() { SMAppService.openSystemSettingsLoginItems() }
}

/// In memory. `DREAMAIL_FAKE_LOGIN_ITEM=approval` starts as requiresApproval
/// (a register then stays there, as when the user must approve it).
final class FakeLoginItem: LoginItemService {
    var state: LoginItemState
    var registerError: Error?
    private(set) var openedSettings = false
    private let needsApproval: Bool

    init(state: LoginItemState = .disabled, needsApproval: Bool = false) {
        self.state = state
        self.needsApproval = needsApproval
    }

    struct NeedsApproval: Error {}

    /// As the system: not yet approved by the user throws and leaves requiresApproval.
    func register() throws {
        if let registerError { throw registerError }
        if needsApproval { state = .requiresApproval; throw NeedsApproval() }
        state = .enabled
    }
    func unregister() throws { state = .disabled }
    func openLoginItemsSettings() { openedSettings = true }
}

@MainActor @Observable
final class LoginItemModel {
    // Read from the system by `refresh()` when Settings appears, not on every construction.
    private(set) var state: LoginItemState = .disabled
    /// What the user asked for when the last change failed.
    private var failedWanted: Bool?
    private let service: LoginItemService

    /// Under the UI test the fake is the only service ever built.
    nonisolated static func defaultService(environment env: [String: String] = ProcessInfo.processInfo.environment)
        -> LoginItemService {
        guard env["DREAMAIL_UI_TEST"] == "1" else { return SystemLoginItem() }
        return FakeLoginItem(state: env["DREAMAIL_FAKE_LOGIN_ITEM"] == "approval" ? .requiresApproval : .disabled,
                             needsApproval: env["DREAMAIL_FAKE_LOGIN_ITEM"] == "approval")
    }

    init(service: LoginItemService = LoginItemModel.defaultService()) {
        self.service = service
    }

    /// Shown only while the real state is not what the user asked for; `refresh()`
    /// drops the failure once the state matches it.
    var errorMessage: String? {
        guard let wanted = failedWanted, isOn != wanted else { return nil }
        return wanted ? "Couldn’t turn on opening at login." : "Couldn’t turn off opening at login."
    }

    /// On if the item is registered, approved or not: the toggle is the
    /// user's request, the approval line says what is still missing.
    var isOn: Bool { state != .disabled }

    func refresh() {
        state = service.state
        // The request was met (or moved on): forget the failure for good.
        if failedWanted == isOn { failedWanted = nil }
    }

    func set(_ on: Bool) {
        failedWanted = nil
        do {
            if on { try service.register() } else { try service.unregister() }
        } catch {
            failedWanted = on
            NSLog("DreaMail: login item %@ failed: %@", on ? "register" : "unregister",
                  DiagnosticLog.describe(error))
        }
        refresh()
    }

    func openLoginItemsSettings() { service.openLoginItemsSettings() }
}
