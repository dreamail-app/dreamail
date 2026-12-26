import Foundation

/// A try to send a message that may have reached Gmail: what to look up,
/// and in which mailbox, before sending again (DEC-307).
struct SendAttempt: Equatable {
    /// Nil: that account was removed since, so nothing can be looked up.
    let accountId: String?
    let messageId: String
}

/// What makes a message reopened in compose the same one or another
/// (DEC-307). Labels are not part of it: they never leave the mailbox, and
/// are put on the copy already sent.
struct SendContent: Equatable {
    var accountId: String
    var fromEmail: String
    var to: String
    var cc: String
    var bcc: String
    var subject: String
    var body: String
    var attachments: [MIMEBuilder.Attachment]
    var plainText: Bool
    var signed: Bool
    var encrypted: Bool
}

/// Why an edited message is back in compose instead of sent (DEC-307).
enum EarlierVersionError: LocalizedError {
    case sent, unknown

    var errorDescription: String? {
        switch self {
        case .sent:
            return "An earlier version of this message was already sent. "
                + "Your edited version was not: send it again only if you want both."
        case .unknown:
            return "An earlier version of this message may have been sent, and Gmail can’t confirm it. "
                + "Check Sent before you send your edited version."
        }
    }
}
