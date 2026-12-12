import Foundation

/// The sign-in or verification code a new mail carries, for the "Copy code"
/// action of its notification (DEC-217). Conservative on purpose: a code is
/// 4–8 digits, or 6–8 capital letters and digits with at least one of each,
/// standing alone within a short distance of a keyword (code, OTP,
/// verification, sign-in, login, codice, accesso…). A number glued to `#`,
/// `-`, `/`, a currency sign or a decimal part (order numbers, phone
/// numbers, dates, prices), a 4-digit year and a group of a longer digit
/// run are never taken.
enum VerificationCode {
    /// How far, in characters, a keyword may sit from the code.
    static let reach = 40

    private static let keyword = try! NSRegularExpression(
        pattern: #"\b(codes?|otp|passcode|pin|verification|verify|sign[- ]?in|log[- ]?in|2fa|one[- ]time|codice|codici|accesso|verifica)\b"#,
        options: [.caseInsensitive])
    private static let candidate = try! NSRegularExpression(
        pattern: #"(?<![\p{L}\p{N}])([0-9]{4,8}|[A-Z0-9]{6,8})(?![\p{L}\p{N}])"#)

    /// Characters that may stand right before a code, besides whitespace.
    private static let openers = Set(":([\"'*“«")
    /// Characters that may stand right after a code, besides whitespace.
    private static let closers = Set(".,;:!?)]\"'*”»")

    /// The code in `text` (subject and preview), or nil.
    static func find(in text: String) -> String? {
        let text = String(text.prefix(2_000)) // a preview; bounds the scan
        let ns = text as NSString
        let whole = NSRange(location: 0, length: ns.length)
        let keywords = keyword.matches(in: text, range: whole).map(\.range)
        guard !keywords.isEmpty else { return nil }
        for match in candidate.matches(in: text, range: whole) {
            let range = match.range
            let token = ns.substring(with: range)
            guard isCodeShaped(token), standsAlone(range, in: ns),
                  keywords.contains(where: { near($0, range) }) else { continue }
            return token
        }
        return nil
    }

    private static func isCodeShaped(_ token: String) -> Bool {
        let digits = token.filter(\.isNumber).count
        if digits == token.count {
            // A year ("login on 5 December 2026") is not a code.
            if token.count == 4, let year = Int(token), (1900...2099).contains(year) { return false }
            return true
        }
        return token.count >= 6 && digits > 0
    }

    private static func standsAlone(_ range: NSRange, in ns: NSString) -> Bool {
        let before = range.location > 0
            ? ns.substring(with: NSRange(location: range.location - 1, length: 1)) : nil
        let afterIndex = range.location + range.length
        let after = afterIndex < ns.length
            ? ns.substring(with: NSRange(location: afterIndex, length: 1)) : nil
        if let before, let c = before.first, !c.isWhitespace, !openers.contains(c) { return false }
        if let after, let c = after.first, !c.isWhitespace {
            guard closers.contains(c) else { return false }
            // "1234.56", "1250,00": a decimal part, a price or an amount.
            if ".,:".contains(c), afterIndex + 1 < ns.length,
               ns.substring(with: NSRange(location: afterIndex + 1, length: 1)).first?.isNumber == true {
                return false
            }
        }
        // A group of a longer digit run ("333 1234567", "482 193"): a phone
        // number or an amount, not a code.
        if range.location >= 2, before?.first?.isWhitespace == true,
           ns.substring(with: NSRange(location: range.location - 2, length: 1)).first?.isNumber == true {
            return false
        }
        if afterIndex + 1 < ns.length, after?.first?.isWhitespace == true,
           ns.substring(with: NSRange(location: afterIndex + 1, length: 1)).first?.isNumber == true {
            return false
        }
        return true
    }

    private static func near(_ keyword: NSRange, _ code: NSRange) -> Bool {
        if NSIntersectionRange(keyword, code).length > 0 { return false }
        let gap = keyword.location >= code.location + code.length
            ? keyword.location - (code.location + code.length)
            : code.location - (keyword.location + keyword.length)
        return gap <= reach
    }
}
