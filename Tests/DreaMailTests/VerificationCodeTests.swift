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

    // A "new login" mail whose code sits after a long sentence: the
    // keyword "code" is ~50 characters away, so the code is found through
    // "logging in" right before it, whatever the preview leaves out.
    func testFindsTheCodeOfANewLoginMail() {
        let subject = "New login attempt from Safari on macOS"
        let lead = "ExampleNet New login to ExampleNet Alex, we noticed a login attempt from a new"
            + " device. Use the security code below to confirm it's you and finish logging in. 482915"
        let previews = [
            lead + " This code expires after 20 minutes and can only be used once. Device: Safari"
                + " on macOS. ExampleNet Inc., 100 Market Street, Springfield, IL 62704",
            lead,                                        // cut right after the code
            lead + " This co",                           // cut inside "This code"
        ]
        for preview in previews {
            XCTAssertEqual(VerificationCode.find(in: subject + "\n" + preview), "482915", preview)
        }
        let more: [(String, String)] = [
            ("Signing in? Enter 7731 to continue", "7731"),
            ("We will never ask for it by phone. Code: 482915", "482915"),
            ("Per accedere, inserisci 482915", "482915"),
            ("SIGN IN 48291", "48291"),
            ("Verify your account: 482915", "482915"),   // "account" is no label
        ]
        for (text, code) in more {
            XCTAssertEqual(VerificationCode.find(in: text), code, text)
        }
    }

    func testIgnoresNumbersNearLoginWordsThatAreNotCodes() {
        let cases = [
            "Order 48219371 shipped. Track it by logging in",                 // order number
            "Your order number is 48219371. Track it by logging in",
            "Your order number is 48219371. Log in to track it",
            "Pratica 48219371: accedi per vederla",                           // case number
            "Ticket no. 482193: we answered, log in to read it",              // ticket number
            "Not you? Call 5550123 before logging in again",                  // phone number
            "Your balance is 1500 EUR, log in to see it",                     // amount
            "Log in to pay € 2400 before Friday",                             // amount
            "Accedi per usare i tuoi 1500 punti",                             // points
            "Log in to redeem your 2500 miles",                               // miles
            "Log in to see your 2500 points",                                 // points
            "Accedi per usare 3000 miglia",                                   // miglia
            "Logging in at 10:42 on 05.12.2026",                              // time, date
            "Signing in from a new device in December 2026",                  // year
            "Questions about logging in? ExampleNet, Springfield, IL 62704",  // US postal code
            "Problemi di accesso? ExampleNet, Via Roma 1, 00184 Roma",        // CAP
            "Login help: zip code 62704",                                     // postal code
        ]
        for text in cases {
            XCTAssertNil(VerificationCode.find(in: text), text)
        }
    }
}
