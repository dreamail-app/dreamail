import ServiceManagement
import XCTest

@MainActor
final class LoginItemTests: XCTestCase {
    private struct Boom: Error {}

    func testStatusMapping() {
        XCTAssertEqual(LoginItemState(.enabled), .enabled)
        XCTAssertEqual(LoginItemState(.notRegistered), .disabled)
        XCTAssertEqual(LoginItemState(.notFound), .disabled)
        XCTAssertEqual(LoginItemState(.requiresApproval), .requiresApproval)
    }

    func testTurnOnAndOff() {
        let model = LoginItemModel(service: FakeLoginItem())
        XCTAssertFalse(model.isOn)
        model.set(true)
        XCTAssertTrue(model.isOn)
        model.set(false)
        XCTAssertFalse(model.isOn)
        XCTAssertNil(model.errorMessage)
    }

    func testRegisterErrorGoesBackToRealStateWithPlainMessage() {
        let fake = FakeLoginItem()
        fake.registerError = Boom()
        let model = LoginItemModel(service: fake)
        model.set(true)
        XCTAssertFalse(model.isOn)
        XCTAssertEqual(model.errorMessage, "Couldn’t turn on opening at login.")
    }

    func testApprovalAndRefreshAfterSystemChange() {
        let fake = FakeLoginItem(needsApproval: true)
        let model = LoginItemModel(service: fake)
        model.set(true)
        XCTAssertEqual(model.state, .requiresApproval)
        XCTAssertTrue(model.isOn)
        XCTAssertNil(model.errorMessage)
        fake.state = .disabled  // removed in System Settings
        model.refresh()
        XCTAssertFalse(model.isOn)
        XCTAssertNil(model.errorMessage)
        model.openLoginItemsSettings()
        XCTAssertTrue(fake.openedSettings)
    }

    func testStaleErrorClearsOnceTheStateMatches() {
        let fake = FakeLoginItem(needsApproval: true)
        let model = LoginItemModel(service: fake)
        model.set(true)  // refused earlier: the system throws, state requiresApproval
        fake.state = .enabled  // the user allowed it in System Settings
        model.refresh()
        XCTAssertNil(model.errorMessage)
    }

    func testUITestEnvironmentAlwaysGetsTheFake() {
        XCTAssertTrue(LoginItemModel.defaultService(environment: ["DREAMAIL_UI_TEST": "1"]) is FakeLoginItem)
        XCTAssertTrue(LoginItemModel.defaultService(environment: [:]) is SystemLoginItem)
    }
}
