import Foundation

/// When suggested replies may ask the model (#694, DEC-328): on the button's
/// press, or as the reply opens if the user chose so. Pure, so the cases are
/// tested without a window.
enum SuggestedReplies {
    /// Off by default. The older "composeSuggestReplies", on by default, is
    /// not read: its value was rarely a choice.
    static let automaticKey = "ai.suggestRepliesAutomatically"

    enum Step: Equatable { case nothing, wait, send }

    /// - asked: the user pressed the button (now, or before the lookup ended).
    /// - eligible: a reply in clear text to a message in clear text, with the AI compose tool visible.
    /// - lookupPending: the From key lookup may still turn Encrypt on (DEC-106).
    static func step(asked: Bool, automatic: Bool, eligible: Bool,
                     textIsEmpty: Bool, lookupPending: Bool) -> Step {
        guard asked || automatic, eligible, textIsEmpty else { return .nothing }
        return lookupPending ? .wait : .send
    }

    /// With the automatic start on there is no button: the strip comes alone.
    /// None while Help me write writes: a chosen reply would make it refuse its draft.
    static func offersButton(automatic: Bool, eligible: Bool, textIsEmpty: Bool,
                             stripShown: Bool, drafting: Bool) -> Bool {
        !automatic && eligible && textIsEmpty && !stripShown && !drafting
    }
}
