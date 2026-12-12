import XCTest

/// DEC-217: "Copy code" is offered only when the mail plainly holds a
/// sign-in or verification code; order numbers, phone numbers, dates and
/// prices never count.
final class VerificationCodeTests: XCTestCase {
    func testFindsCodesInEnglishAndItalian() {
        let cases: [(String, String)] = [
            ("Your verification code is 482193", "482193"),
            ("codice di verifica: 7731", "7731"),
            ("Il tuo codice di accesso è 553201.", "553201"),
            ("123456 is your login code", "123456"),
            ("Use OTP 90817265 to continue", "90817265"),
            ("Your sign-in code: AB12CD", "AB12CD"),
            ("Sign in to Example\nYour one-time code is “4821”", "4821"),
        ]
        for (text, code) in cases {
            XCTAssertEqual(VerificationCode.find(in: text), code, text)
        }
    }

    func testIgnoresNumbersThatAreNotCodes() {
        let cases = [
            "Your order number is 48219371",               // no keyword
            "Order #482193 confirmed: login to track it",  // glued to #
            "Verification line: call 555-123-4567",        // phone
            "Per accesso chiama il 333 1234567",           // phone, in groups
            "New login on 12/05/2026",                     // date
            "Login from a new device on 5 December 2026",  // year
            "Accesso del 2026-12-05 alle 10:42",           // ISO date, time
            "Codice sconto valido su ordini da 1250,00 €", // price
            "Your login receipt: $1234.56",                // price
            "Welcome to Example, see you soon",            // nothing
        ]
        for text in cases {
            XCTAssertNil(VerificationCode.find(in: text), text)
        }
    }

    func testAKeywordMustBeNear() {
        let far = "Your verification is complete. "
            + String(repeating: "Lorem ipsum dolor. ", count: 4) + "Ticket 48219371"
        XCTAssertNil(VerificationCode.find(in: far))
    }

    func testWordsAreNotCodes() {
        XCTAssertNil(VerificationCode.find(in: "Your login: welcome back"))
        XCTAssertNil(VerificationCode.find(in: "Verification CODEWORD pending"), "no digit")
    }
}
