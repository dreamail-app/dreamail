import Foundation

/// The files of one message (a reopened draft, a forwarded original) that
/// belong to a compose card but did not load (DEC-310). While one is left
/// the draft stays on this Mac, its Gmail draft is not touched and Send
/// refuses, until the files load or the user removes them. Pure, tested.
/// shortcut: a message's files load all together or not at all, so Remove
/// drops them all; go per file if one unreadable file is ever reported.
struct MissingAttachment: Codable, Hashable {
    /// `Message.id` of the message that has the files.
    var messageId: String
    /// The file names, as the row in compose shows them.
    var name: String
    /// Forward as attachment: the message itself, as an .eml.
    var asMessage = false

    /// The message has no files here any more, or is gone: never "loaded".
    struct Gone: LocalizedError {
        var errorDescription: String? { "The original message is no longer available." }
    }

    /// Decrypted files never reach a save to Gmail (DEC-097).
    struct NeedsEncrypt: LocalizedError {
        var errorDescription: String? { "These files are encrypted: turn on Encrypt first." }
    }

    struct Load {
        var loaded: [(source: MissingAttachment, files: [MIMEBuilder.Attachment])] = []
        var missing: [MissingAttachment] = []
        var error: String?
        var files: [MIMEBuilder.Attachment] { loaded.flatMap(\.files) }

        /// Encrypt is off: a source with decrypted files gives none, and is
        /// still missing unless it left `wanted` meanwhile (removed by the
        /// user, or when Encrypt was turned off on purpose).
        mutating func withholdDecrypted(wanted: [MissingAttachment]) {
            let withheld = loaded.filter { $0.files.contains { $0.fromEncryptedOriginal == true } }.map(\.source)
            loaded.removeAll { withheld.contains($0.source) }
            let kept = withheld.filter(wanted.contains)
            guard !kept.isEmpty else { return }
            missing += kept
            error = NeedsEncrypt().localizedDescription
        }
    }

    /// Loads each of `sources`; one that fails gives no file and stays
    /// missing, so loading `missing` again never repeats a file.
    @MainActor
    static func load(_ sources: [MissingAttachment],
                     fetch: (MissingAttachment) async throws -> [MIMEBuilder.Attachment]) async -> Load {
        var load = Load()
        for source in sources {
            do {
                load.loaded.append((source, try await fetch(source)))
            } catch {
                load.missing.append(source)
                load.error = error.localizedDescription
            }
        }
        return load
    }

    /// Why Send refuses; nil when it may go.
    static func sendRefusal(_ missing: [MissingAttachment]) -> String? {
        missing.isEmpty ? nil : "Some attachments aren’t loaded. Retry or remove them, then send."
    }

    static func loadFailure(_ reason: String) -> String {
        LLMTaskRunner.withFullStop("Couldn’t load the attachments: \(reason)") + " Retry, or remove them."
    }

    /// Encrypt is on, and the draft Gmail had before has the missing files.
    static let gmailDraftKept = "Some attachments didn’t load. The draft in Gmail, without this encryption, "
        + "stays there until you retry or remove them."
    static let keptNotice = "Attachments not loaded — draft kept in the Outbox"
    static let keptExplanation = "Some attachments didn’t load, so this draft is saved on this Mac only. "
        + "Open it to retry or remove them. A draft already in Gmail is unchanged."
}
