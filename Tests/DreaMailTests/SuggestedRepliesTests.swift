import XCTest

/// Suggested replies on request, automatic only by choice (#694, DEC-328).
final class SuggestedRepliesTests: XCTestCase {
    private func step(asked: Bool = false, automatic: Bool = false, eligible: Bool = true,
                      textIsEmpty: Bool = true, lookupPending: Bool = false) -> SuggestedReplies.Step {
        SuggestedReplies.step(asked: asked, automatic: automatic, eligible: eligible,
                              textIsEmpty: textIsEmpty, lookupPending: lookupPending)
    }

    func testOffSendsNothingUntilTheButtonIsPressed() {
        XCTAssertEqual(step(), .nothing)
        XCTAssertEqual(step(lookupPending: true), .nothing)
        XCTAssertEqual(step(asked: true), .send)
    }

    func testOnStartsByItself() {
        XCTAssertEqual(step(automatic: true), .send)
        XCTAssertEqual(step(automatic: true, textIsEmpty: false), .nothing)
    }

    func testAnEncryptedReplyIsNeverSent() {
        for asked in [false, true] {
            for automatic in [false, true] {
                for pending in [false, true] {
                    XCTAssertEqual(step(asked: asked, automatic: automatic, eligible: false,
                                        lookupPending: pending), .nothing)
                }
            }
        }
        XCTAssertFalse(offersButton(eligible: false))
    }

    func testAPendingLookupHoldsThePressAndTheAutomaticStart() {
        XCTAssertEqual(step(asked: true, lookupPending: true), .wait)
        XCTAssertEqual(step(automatic: true, lookupPending: true), .wait)
        // Text typed while it waited: the press is dropped.
        XCTAssertEqual(step(asked: true, textIsEmpty: false), .nothing)
    }

    private func offersButton(automatic: Bool = false, eligible: Bool = true,
                              textIsEmpty: Bool = true, stripShown: Bool = false,
                              drafting: Bool = false) -> Bool {
        SuggestedReplies.offersButton(automatic: automatic, eligible: eligible,
                                      textIsEmpty: textIsEmpty, stripShown: stripShown, drafting: drafting)
    }

    func testTheButtonShowsOverEmptyTextOnlyWithTheSettingOff() {
        XCTAssertTrue(offersButton())
        XCTAssertFalse(offersButton(automatic: true))
        XCTAssertFalse(offersButton(textIsEmpty: false))
        XCTAssertFalse(offersButton(stripShown: true))
        XCTAssertFalse(offersButton(drafting: true), "Help me write is writing")
    }

    /// Off by default, on its own key: the older one was on by default.
    func testTheSettingIsOffByDefaultOnANewKey() throws {
        XCTAssertEqual(SuggestedReplies.automaticKey, "ai.suggestRepliesAutomatically")
        for file in ["ComposeView", "SettingsView"] {
            let source = try ForkIdentityTests.repoFile("Sources/DreaMail/UI/\(file).swift")
            XCTAssertTrue(source.contains(
                "@AppStorage(SuggestedReplies.automaticKey) private var suggestAutomatically = false"), file)
            XCTAssertFalse(source.contains("composeSuggestReplies"), file)
        }
    }
}
