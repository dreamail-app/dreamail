import XCTest

final class PreSendChecksTests: XCTestCase {
    private func asks(_ text: String, files: Bool = false) -> Bool {
        PreSendCheck.checks(subject: "Hi", authoredText: text, hasFiles: files).contains(.attachment)
    }

    func testKeywordsEnglishAndItalian() {
        for text in ["Please see the attached report", "I attach the file", "Find the attachment below",
                     "Attachments are enclosed", "Ti mando il file in allegato", "Allego il contratto",
                     "Gli allegati sono qui", "ti ho allegato la foto"] {
            XCTAssertTrue(asks(text), text)
        }
        for text in ["Hello there", "Allegro ma non troppo", "See you at 5"] {
            XCTAssertFalse(asks(text), text)
        }
    }

    func testNegations() {
        for text in ["There is no attachment", "I have nothing to attach", "Without attachments",
                     "Senza allegato", "Non allego nulla", "I don't attach anything",
                     "Non è allegato niente"] {
            XCTAssertFalse(asks(text), text)
        }
        XCTAssertTrue(asks("No problem, see attached"), "a comma ends the negation")
        XCTAssertTrue(asks("Not now. See attached."), "so does a full stop")
    }

    func testQuotedLinesAndFilesAndDriveChip() {
        XCTAssertFalse(asks("Thanks\n> see attached\n"), "a quoted line is not written")
        XCTAssertFalse(asks("see attached", files: true))
        XCTAssertFalse(asks("see attached [Budget](https://docs.google.com/spreadsheets/d/abc123XYZ/edit)"),
                       "a Drive link counts as an attachment")
    }

    func testSubject() {
        XCTAssertEqual(PreSendCheck.checks(subject: "  ", authoredText: "Hello", hasFiles: false),
                       [.subject(bodyIsEmpty: false)])
        XCTAssertEqual(PreSendCheck.checks(subject: "", authoredText: "\n", hasFiles: false),
                       [.subject(bodyIsEmpty: true)])
        XCTAssertEqual(PreSendCheck.checks(subject: "", authoredText: "see attached", hasFiles: false),
                       [.subject(bodyIsEmpty: false), .attachment], "subject first")
        XCTAssertTrue(PreSendCheck.checks(subject: "Hi", authoredText: "Hello", hasFiles: false).isEmpty)
    }

    func testPlaceholders() {
        XCTAssertEqual(PreSendCheck.checks(subject: "Hi", authoredText: "Dear {first_name},", hasFiles: false),
                       [.placeholders(["{first_name}"])])
    }
}
