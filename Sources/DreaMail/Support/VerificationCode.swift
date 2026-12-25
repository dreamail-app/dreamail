import Foundation

/// The sign-in or verification code a new mail carries, for the "Copy code"
/// action of its notification (DEC-217). Conservative on purpose: a code is
/// 4–8 digits, or 6–8 capital letters and digits with at least one of each,
/// standing alone within a short distance of a keyword (code, OTP,
/// verification, sign-in, signing in, login, logging in, codice, accesso…).
/// A number glued to `#`, `-`, `/`, a currency sign or a decimal part (order
/// numbers, phone numbers, dates, prices), a 4-digit year, a group of a
/// longer digit run and a number labelled as something else (an order,
/// ticket or phone number, an amount, a postal code) are never taken
/// (DEC-294).
enum VerificationCode {
    /// How far, in characters, a keyword may sit from the code.
    static let reach = 40

    private static let keyword = try! NSRegularExpression(
        pattern: #"\b(codes?|otp|passcode|pin|verification|verify|sign(?:ing)?[- ]?in|log(?:ging)?[- ]?in|2fa|one[- ]time|codice|codici|accesso|acced(?:i|ere|endo)|verifica)\b"#,
        options: [.caseInsensitive])
    private static let candidate = try! NSRegularExpression(
        pattern: #"(?<![\p{L}\p{N}])([0-9]{4,8}|[A-Z0-9]{6,8})(?![\p{L}\p{N}])"#)

    /// Words just before a number that make it something else: an order,
    /// ticket or phone number ("Ticket no. 482193", "call 5550123"), an
    /// amount ("EUR 1500", "€ 2400") or a postal code ("zip code 62704",
    /// "Via Roma 1, 00184", "Springfield, IL 62704").
    private static let labelBefore = try! NSRegularExpression(
        pattern: #"(?:\b(?:order|ordine|ticket|invoice|fattura|booking|prenotazione|reference|ref|tracking|pratica|call|phone|tel|telefono|chiama|zip(?: code)?|postal(?: code)?|cap)\b[^\p{L}\p{N}]*(?:\b(?:number|no|nr|n|numero|id)\b[^\p{L}\p{N}]*)?(?:\b(?:is|was|are|è|e)\b[^\p{L}\p{N}]*)?|(?:[€$£]|\b(?:eur|usd|gbp|chf)\b)\s*|\b\p{N}{1,4}\p{L}?,\s*)$"#,
        options: [.caseInsensitive])
    private static let stateBefore = try! NSRegularExpression(
        pattern: #",\s*(?:AL|AK|AZ|AR|CA|CO|CT|DC|DE|FL|GA|HI|ID|IL|IN|IA|KS|KY|LA|ME|MD|MA|MI|MN|MS|MO|MT|NE|NV|NH|NJ|NM|NY|NC|ND|OH|OK|OR|PA|RI|SC|SD|TN|TX|UT|VT|VA|WA|WV|WI|WY) $"#)
    /// An amount: a currency or a unit right after the number ("1500 EUR",
    /// "1500 punti").
    private static let currencyAfter = try! NSRegularExpression(
        pattern: #"^\s*(?:[€$£]|(?:eur|euro|usd|gbp|chf|punti|points|pts|miglia|miles)\b)"#, options: [.caseInsensitive])

    /// Characters that may stand right before a code, besides whitespace.
    private static let openers = Set(":([\"'*“«")
    /// Characters that may stand right after a code, besides whitespace.
    private static let closers = Set(".,;:!?)]\"'*”»")

    /// The code in `text` (subject and preview), or nil.
    static func find(in text: String) -> String? {
        let text = String(text.prefix(2_000)) // a preview; bounds the scan
        return ranges(in: text).first.map { (text as NSString).substring(with: $0) }
    }

    /// Every code in `text`, in order (UTF-16 ranges). Both lists are sorted,
    /// so a long text is scanned once.
    static func ranges(in text: String) -> [NSRange] {
        let ns = text as NSString
        let whole = NSRange(location: 0, length: ns.length)
        let keywords = keyword.matches(in: text, range: whole).map(\.range)
        guard !keywords.isEmpty else { return [] }
        var first = 0 // the first keyword that can still be near
        return candidate.matches(in: text, range: whole).map(\.range).filter { range in
            while first < keywords.count, NSMaxRange(keywords[first]) + reach < range.location { first += 1 }
            let close = keywords[first...].prefix { $0.location <= NSMaxRange(range) + reach }
            guard close.contains(where: { near($0, range) }) else { return false }
            let token = ns.substring(with: range)
            return isCodeShaped(token) && standsAlone(range, in: ns) && !isLabelled(token, range, in: ns)
        }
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

    private static func isLabelled(_ token: String, _ range: NSRange, in ns: NSString) -> Bool {
        let start = max(0, range.location - 30)
        let before = ns.substring(with: NSRange(location: start, length: range.location - start))
        let afterIndex = range.location + range.length
        let after = ns.substring(with: NSRange(location: afterIndex, length: min(12, ns.length - afterIndex)))
        func hit(_ re: NSRegularExpression, _ s: String) -> Bool {
            re.firstMatch(in: s, range: NSRange(location: 0, length: (s as NSString).length)) != nil
        }
        // A US ZIP code is 5 digits after ", " and the state.
        let zip = token.count == 5 && token.allSatisfy(\.isNumber) && hit(stateBefore, before)
        return zip || hit(labelBefore, before) || hit(currencyAfter, after)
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
