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
        for text in ["Hello there", "Allegro ma non troppo", "See you at 5", "An allegation was made",
                     "see https://x.com/attachments/42", "www.example.com/attached.pdf"] {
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

    func testItalianElisions() {
        for text in ["ecco l'allegato che ti dovevo", "ecco l’allegato", "il testo dell'allegato",
                     "come nell'allegato", "vedi all'allegato", "un'allegata", "c'è l'allegato",
                     "Check the attachment's second page", "senz'altro ti mando l'allegato"] {
            XCTAssertTrue(asks(text), text)
        }
        for text in ["non ti mando l'allegato", "senza l'allegato", "non c'è l'allegato",
                     "senz'allegato", "nessun'allegata", "l'allegation"] {
            XCTAssertFalse(asks(text), text)
        }
        XCTAssertTrue(asks("I don't know, see attached"), "a comma ends the negation")
    }

    func testQuotedLinesAndFilesAndDriveChip() {
        XCTAssertFalse(asks("Thanks\n> see attached\n"), "a quoted line is not written")
        XCTAssertFalse(asks("see attached", files: true))
        XCTAssertFalse(asks("see attached [Budget](https://docs.google.com/spreadsheets/d/abc123XYZ/edit)"),
                       "a Drive link counts as an attachment")
    }

    func testSubject() {
        XCTAssertEqual(PreSendCheck.checks(subject: "  ", authoredText: "Hello", hasFiles: false),
                       [.subject])
        XCTAssertEqual(PreSendCheck.checks(subject: "", authoredText: "\n", hasFiles: false),
                       [.subject])
        XCTAssertEqual(PreSendCheck.checks(subject: "", authoredText: "see attached", hasFiles: false),
                       [.subject, .attachment], "subject first")
        XCTAssertTrue(PreSendCheck.checks(subject: "Hi", authoredText: "Hello", hasFiles: false).isEmpty)
    }

    func testPlaceholders() {
        XCTAssertEqual(PreSendCheck.checks(subject: "Hi", authoredText: "Dear {first_name},", hasFiles: false),
                       [.placeholders(["{first_name}"])])
        for text in ["https://api.example.com/{id}", "{1}", #"{"a": 1}"#, "{key_point_1}"] {
            XCTAssertTrue(PreSendCheck.checks(subject: "Hi", authoredText: text, hasFiles: false).isEmpty, text)
        }
    }
}
