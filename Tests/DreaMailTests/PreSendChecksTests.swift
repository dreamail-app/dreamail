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

    private func asks(subject: String, _ text: String, files: Bool = false) -> Bool {
        PreSendCheck.checks(subject: subject, authoredText: text, hasFiles: files).contains(.attachment)
    }

    /// The reported case (DEC-272): the subject names the documents, the
    /// body only says how to sign them; the signature does not count.
    func testDocumentsToSignInTheSubject() {
        let head = "Ciao Marco,\nAggiungi date e firma (basta immagine olografa)\nManda appena puoi\nGrazie"
            + "\n\n-- \nAnna Bianchi\nUfficio acquisti\nwww.example.com"
        let written = ComposeSignature.authoredText(ofHead: head)
        XCTAssertFalse(written.contains("Anna"), "the signature is cut")
        XCTAssertTrue(asks(subject: "Documenti da firmare", written))
        XCTAssertFalse(asks(subject: "Documenti da firmare", written, files: true))
        XCTAssertFalse(asks(subject: "Firme", written), "the body alone names no document")
    }

    func testSubjectAlone() {
        for subject in ["Contratto", "Moduli per l'iscrizione", "Scansione passaporto", "Da firmare entro venerdì",
                        "PDF del preventivo", "Signed contract", "Documents for Anna", "Fattura in allegato",
                        "See attached", "Ti mando il file"] {
            XCTAssertTrue(asks(subject: subject, "Ciao"), subject)
        }
        for subject in ["Re: Documenti da firmare", "RE: Contract", "Fwd: Contratto", "Fw: PDF",
                        "Quale contratto?", "Nessun documento", "File server down", "Contact form",
                        "Pranzo", "Firma qui sotto"] {
            XCTAssertFalse(asks(subject: subject, "Ciao"), subject)
        }
    }

    func testDocumentSentInTheBody() {
        for text in ["Ciao Marco, ti mando il file", "Ecco la scansione del modulo", "Vi invio copia del contratto",
                     "Trovi qui il modulo compilato", "In calce il documento", "Ti invio firmato il contratto",
                     "Here is the signed form", "Here's the PDF", "Please find the contract below",
                     "Sending you the scan"] {
            XCTAssertTrue(asks(text), text)
        }
        for text in ["Ti ho mandato il file ieri, l'hai ricevuto?", "Firma qui sotto per conferma",
                     "Il documento è pronto, te lo mando domani", "Ti mando il documento domani",
                     "Non ti mando il file", "Metti la firma in calce al modulo", "Il contratto va bene",
                     "Ti mando un saluto e un abbraccio dal mare, il file lo vediamo", "Please sign the form",
                     "Here is what I think about the contract", "I'm sending you the file tomorrow",
                     "Ecco il motivo per cui il file non si apre"] {
            XCTAssertFalse(asks(text), text)
        }
    }

    /// A reply: the quote carried the file, the subject is the original's.
    func testReplyQuoteAndSubjectDoNotCount() {
        let text = "Ti ho mandato il file ieri, l'hai ricevuto?\n\n> Ti mando il file in allegato\n> Anna"
        XCTAssertFalse(asks(subject: "Re: Contratto da firmare", text))
        let signature = "Grazie\n\n-- \nMarco Rossi\nEcco il pdf del catalogo: www.example.com/catalogo"
        XCTAssertTrue(asks(signature), "the signature would ask if it counted")
        XCTAssertFalse(asks(ComposeSignature.authoredText(ofHead: signature)))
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
