import Foundation

/// Finds the values a hosted model must not see (DEC-300): sign-in codes
/// (`VerificationCode`), passwords next to a word that names them, payment
/// card numbers, sign-in and password-reset links. Pure; every pass is linear
/// in the text, and what is checked around one match has a fixed size.
enum SensitiveValues {
    enum Kind: String, CaseIterable {
        case code, password, card, link
        /// Real text that only looks like a placeholder (`SensitiveMask`).
        case text
    }

    struct Match {
        var range: NSRange
        var kind: Kind
    }

    static func find(in text: String) -> [Match] {
        let ns = text as NSString
        return links(text, ns) + cards(text, ns) + passwords(text, ns)
            + VerificationCode.ranges(in: text).map { Match(range: $0, kind: .code) } + splitCodes(text, ns)
    }

    static func regex(_ pattern: String) -> NSRegularExpression {
        try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }

    private static func hit(_ re: NSRegularExpression, _ s: String) -> Bool {
        re.firstMatch(in: s, range: NSRange(location: 0, length: (s as NSString).length)) != nil
    }

    private static func matches(_ re: NSRegularExpression, _ text: String, _ ns: NSString) -> [NSTextCheckingResult] {
        re.matches(in: text, range: NSRange(location: 0, length: ns.length))
    }

    // MARK: - Codes in groups

    /// "G-482915", and "482 915" or "482-915" next to a word for a code.
    /// Only hidden from models: "Copy code" (DEC-217) does not take them.
    private static let prefixedCode = regex(#"(?<![\w-])G-[0-9]{6}(?!\w)"#)
    private static let codeWord = #"\b(?<!zip )(?<!postal )(?:code|otp|passcode|pin|codice)\b"#
    private static let groups = #"([0-9]{3}[ \u00A0-][0-9]{3})"#
    private static let groupedCode = regex(
        codeWord + #"[^\n0-9]{0,40}?(?<![0-9+])"# + groups + #"(?![ \u00A0-]?[0-9])"#)
    private static let groupedCodeFirst = regex(
        #"(?<![0-9+])(?<![0-9][ \u00A0-])"# + groups + #"(?=\s(?:is|è)\b[^\n0-9]{0,40}?"# + codeWord + ")")

    private static func splitCodes(_ text: String, _ ns: NSString) -> [Match] {
        matches(prefixedCode, text, ns).map { Match(range: $0.range, kind: .code) }
            + (matches(groupedCode, text, ns) + matches(groupedCodeFirst, text, ns)).map { $0.range(at: 1) }
            .filter { !VerificationCode.isLabelled(ns.substring(with: $0), $0, in: ns) }
            .map { Match(range: $0, kind: .code) }
    }

    // MARK: - Links

    private static let url = regex(#"(?:https?://|\bwww\.)[^\s<>"“”«»]+"#)
    /// "auth" but not "author" or "authority"; "otp" and "accesso" not inside
    /// "footprint" and "accessori".
    private static let signInURL = regex(#"reset|forgot|passw|pwd|sign[-_]?in|log[-_]?[io]n|magic|verif|auth(?!or(?!i[sz]))|(?<![a-z])otp(?![a-z])|accedi|accesso(?![a-z])|recuper|reimposta"#)
    private static let tokenParameter = regex(#"[?&#;](?:[\w-]*(?:token|code|key|otp|ticket|sig|hash|secret|auth|pwd|password)|t|k|c)=[^&#]{4}"#)
    private static let signInWords = regex(#"\bpasswords?\b|\bsign(?:ing)?[- ]?in\b|\blog(?:ging)?[- ]?in\b|\bmagic link\b|\bacced(?:i|ere)\b|\baccesso\b"#)
    private static let run = regex("[A-Z0-9_]{7}[A-Z0-9_]+")

    /// Every web address, without the punctuation of the sentence around it.
    static func addresses(in text: String) -> [NSRange] {
        let ns = text as NSString
        return matches(url, text, ns).map { trimmedEnd($0.range, ns) }
    }

    static func trimmedEnd(_ range: NSRange, _ ns: NSString) -> NSRange {
        var range = range
        while range.length > 0, ".,;:!?)]}'*".utf16.contains(ns.character(at: NSMaxRange(range) - 1)) {
            range.length -= 1
        }
        return range
    }

    /// A link that carries a token, and says in its address or just around it
    /// that it signs in or resets a password. A plain login page has no token.
    private static func links(_ text: String, _ ns: NSString) -> [Match] {
        addresses(in: text).compactMap { range in
            let link = ns.substring(with: range)
            let runs = matches(run, link, link as NSString).map { (link as NSString).substring(with: $0.range) }
                .filter { $0.contains(where: \.isNumber) }
            if hit(signInURL, link) {
                guard hit(tokenParameter, link) || runs.contains(where: { $0.contains(where: \.isLetter) })
                else { return nil }
            } else {
                let start = max(0, range.location - 80), end = min(ns.length, NSMaxRange(range) + 40)
                let around = ns.substring(with: NSRange(location: start, length: range.location - start)) + "\n"
                    + ns.substring(with: NSRange(location: NSMaxRange(range), length: end - NSMaxRange(range)))
                guard runs.contains(where: { $0.count >= 16 }), hit(signInWords, around) else { return nil }
            }
            return Match(range: range, kind: .link)
        }
    }

    // MARK: - Cards

    /// A long number the text calls something else.
    private static let orderLabel = regex(#"\b(?:order|ordine|ticket|invoice|fattura|booking|prenotazione|tracking|spedizione|pratica)\b\W*(?:(?:number|no|nr|n|numero|id)\b\W*)?(?:(?:is|è)\b\W*)?$"#)
    /// 13 digits or more, with at most one space or hyphen between two; then,
    /// as far as they go, more digits, spaces and hyphens (`cards` stops at two
    /// of these in a row). A repeated group, `(?:[ -]?[0-9]){12,}`, runs out of
    /// stack on a very long run, and then no card in the text is found.
    private static let digitRun = regex(#"(?<![\p{L}\p{N}#+/=])(?=[0-9](?:[ \u00A0-]?[0-9]){12})[0-9 \u00A0-]*[0-9](?!\p{L})"#)

    /// Whole groups of a digit run that make a card number, so an expiry date
    /// or a CVV written next to it does not hide it.
    private static func cards(_ text: String, _ ns: NSString) -> [Match] {
        matches(digitRun, text, ns).flatMap { match -> [Match] in
            var groups: [NSRange] = []
            for index in match.range.location..<NSMaxRange(match.range) {
                guard (0x30...0x39).contains(ns.character(at: index)) else { continue }
                if let last = groups.last, NSMaxRange(last) == index { groups[groups.count - 1].length += 1 }
                else { groups.append(NSRange(location: index, length: 1)) }
            }
            var found: [Match] = []
            var first = 0
            while first < groups.count {
                var digits = "", next = first + 1
                for last in first..<groups.count {
                    guard digits.count + groups[last].length <= 19,
                          last == first || groups[last].location - NSMaxRange(groups[last - 1]) == 1 else { break }
                    digits += ns.substring(with: groups[last])
                    guard isCardNumber(digits) else { continue }
                    let range = NSUnionRange(groups[first], groups[last])
                    let start = max(0, range.location - 40)
                    let before = NSRange(location: start, length: range.location - start)
                    if !hit(orderLabel, ns.substring(with: before)) {
                        found.append(Match(range: range, kind: .card))
                        next = last + 1
                    }
                    break
                }
                first = next
            }
            return found
        }
    }

    /// A known network's prefix and length, and the Luhn check digit: a long
    /// order or tracking number passes Luhn alone one time in ten.
    static func isCardNumber(_ digits: String) -> Bool {
        let values = digits.compactMap(\.wholeNumberValue)
        guard (13...19).contains(values.count) else { return false }
        let lengths: Set<Int>
        switch values.prefix(4).reduce(0, { $0 * 10 + $1 }) {
        case 4000...4999: lengths = [13, 16, 19]
        case 5100...5599, 2221...2720, 3528...3589: lengths = [16]
        case 3400...3499, 3700...3799: lengths = [15]
        case 3000...3059, 3600...3699, 3800...3999: lengths = [14]
        case 6011, 6440...6599, 6200...6299: lengths = [16, 17, 18, 19]
        default: return false
        }
        guard lengths.contains(values.count) else { return false }
        let sum = values.reversed().enumerated().reduce(0) { sum, item in
            let doubled = item.element * (item.offset % 2 == 0 ? 1 : 2)
            return sum + (doubled > 9 ? doubled - 9 : doubled)
        }
        return sum % 10 == 0
    }

    // MARK: - Passwords

    private static let word = #"(?<![\p{L}\p{N}])(?:passwords?|passwd|pwd|psw|passphrase|passcode|parola d['’]ordine|chiave di accesso)(?![\p{L}\p{N}])"#
    private static let value = #"[*_`'“«(<\[]*([^\s"“”«»]{3}[^\s"“”«»]+)"#
    /// "Password: x", "password temporanea = x", "password for the portal: x".
    private static let labelled = regex(word + #"([^\n:=.,;!?"]{0,40}?)[:=]\s{0,6}["]?"# + value)
    /// "Your password is x", "la password del portale è x".
    private static let stated = regex(word + #"[^\n:=.,;!?"]{0,40}?\s(?:is|was|è|e['’])\s{1,6}["]?"# + value)
    /// "password x".
    private static let adjacent = regex(word + #"[ \t]{1,3}["]?"# + value)
    private static let plainGap = regex(#"^[\s*_()]*(?:is|è|temporary|temporanea|provvisoria|iniziale)?[\s*_()]*$"#)
    private static let dateOrTime = regex(#"^[0-9]{1,4}[-/.:][0-9]{1,2}(?:[-/.:][0-9]{1,4})?$"#)

    static let email = regex(#"^[^\s@]+@[\p{L}\p{N}.-]+\.\p{L}{2,}$"#)

    private static func passwords(_ text: String, _ ns: NSString) -> [Match] {
        /// The value without the punctuation of the sentence around it.
        func trimmed(_ range: NSRange) -> NSRange {
            var range = range
            while range.length > 0, ".,;:)]>'’*_`".utf16.contains(ns.character(at: NSMaxRange(range) - 1)) {
                range.length -= 1
            }
            return range
        }
        func add(_ range: NSRange, where accepts: (String) -> Bool) -> Match? {
            let range = trimmed(range)
            let value = ns.substring(with: range)
            guard range.length >= 4, value.contains(where: { $0.isLetter || $0.isNumber }),
                  !value.lowercased().hasPrefix("http"), !hit(email, value), accepts(value) else { return nil }
            return Match(range: range, kind: .password)
        }
        return matches(labelled, text, ns).compactMap { match in
            // Words before the colon can be about a password, not state one
            // ("password changed from: Safari").
            let plain = hit(plainGap, ns.substring(with: match.range(at: 1)))
            return add(match.range(at: 2)) { plain || (isDistinct($0) && !hit(dateOrTime, $0)) }
        } + matches(stated, text, ns).compactMap { match in
            add(match.range(at: 1)) { isDistinct($0) && !hit(dateOrTime, $0) }
        } + matches(adjacent, text, ns).compactMap { match in
            add(match.range(at: 1)) {
                $0.count >= 6 && $0.contains(where: \.isNumber) && $0.contains(where: \.isLetter)
            }
        }
    }

    /// A digit or a symbol inside: not a word of the sentence ("expired",
    /// "case-sensitive").
    static func isDistinct(_ value: String) -> Bool {
        value.trimmingCharacters(in: CharacterSet(charactersIn: "!?")).contains {
            !$0.isLetter && !"-'’/.@".contains($0)
        }
    }
}
