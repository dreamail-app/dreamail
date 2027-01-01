import AppKit

/// A link whose visible text is a web address or domain on one site while
/// its `href` goes to another (DEC-219): text `paypal.com/login`, href
/// `https://evil.example/`. Text that is not an address ("Click here") is
/// never deceptive. Pure: no network.
///
/// shortcut: sites are compared with `ListUnsubscribe.registrableDomain`
/// (last two labels, three under `co.uk`-style suffixes), not the Public
/// Suffix List: `a.github.io` and `b.github.io` count as one site. Upgrade
/// to a bundled PSL if that lets a real phish through.
enum DeceptiveLink {
    /// The host the visible text names, in ASCII form (punycode for an
    /// IDN); nil when the text is not one web address or bare domain.
    static func claimedHost(_ text: String) -> String? {
        let t = ListUnsubscribe.normalizedLinkText(text)
            .trimmingCharacters(in: CharacterSet(charactersIn: "()[]<>\"'“”‘’«‹,;.!?:"))
        guard !t.isEmpty, t.count <= 2048, !t.contains(where: \.isWhitespace) else { return nil }
        if t.hasPrefix("http://") || t.hasPrefix("https://") { return host(ofURL: t) }
        // A bare address is a domain, never an e-mail address or a file name.
        guard !t.contains("@"), let host = host(ofURL: "https://" + t) else { return nil }
        let bare = String(t.prefix { $0 != "/" && $0 != "?" && $0 != "#" })
        return t.hasPrefix("www.") || TextDirection.isPlausibleBareHost(bare) ? host : nil
    }

    /// The host of an `http`/`https` URL, lowercased and in ASCII form; nil
    /// for any other scheme or a host that cannot be one.
    static func host(ofURL raw: String) -> String? {
        // As the URL standard (and so WebKit's click): tabs and newlines go.
        let s = raw.filter { !"\t\n\r".contains($0) }
            .trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard let sep = s.range(of: "://"), ["http", "https"].contains(s[..<sep.lowerBound])
        else { return nil }
        var h = String(s[sep.upperBound...].prefix { !"/?#\\".contains($0) })
        if let at = h.lastIndex(of: "@") { h = String(h[h.index(after: at)...]) }
        if let colon = h.lastIndex(of: ":"), !h.hasSuffix("]"),
           h[h.index(after: colon)...].allSatisfy(\.isNumber) {
            h = String(h[..<colon])
        }
        h = h.removingPercentEncoding ?? h
        while h.hasSuffix(".") { h.removeLast() }
        return ChatLinkRule.asciiHost(h)
    }

    /// True when `text` names a site and `href` goes to another one.
    static func isDeceptive(text: String, href: String) -> Bool {
        guard let claimed = claimedHost(text), let real = host(ofURL: href) else { return false }
        return ListUnsubscribe.registrableDomain(claimed) != ListUnsubscribe.registrableDomain(real)
    }

    /// Real destination host → the host its link text claims, for every
    /// deceptive link of `html`. A schemeless `href` counts as `https`, as
    /// the click opens it (`ExternalLinkRecovery`).
    static func deceptiveHosts(inHTML html: String) -> [String: String] {
        var out: [String: String] = [:]
        for anchor in ListUnsubscribe.anchors(in: html) {
            guard let raw = ListUnsubscribe.hrefValue(anchor.attrs) else { continue }
            var href = MessageParser.decodeEntities(raw).trimmingCharacters(in: .whitespacesAndNewlines)
            if href.hasPrefix("//") {
                href = "https:" + href
            } else if !href.prefix(while: { $0 != "/" }).contains(":") {
                href = "https://" + href
            }
            guard isDeceptive(text: anchor.inner, href: href),
                  let real = host(ofURL: href), out[real] == nil,
                  let claimed = claimedHost(anchor.inner) else { continue }
            out[real] = claimed
        }
        return out
    }
}

/// The confirmation before a deceptive link opens, worded as Gmail's
/// warning page: the real destination in bold (punycode when its labels mix
/// scripts), "Go back" as the default.
enum DeceptiveLinkAlert {
    static func message(claimed: String) -> String {
        "The link text shows \(claimed), but the link goes to a different site. Only open it if you trust the sender."
    }

    @MainActor
    static func make(claimed: String, destination: String) -> NSAlert {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "This link looks suspicious"
        alert.informativeText = message(claimed: claimed)
        let host = LinkHoverLabel.displayHost(destination) ?? destination
        let field = NSTextField(labelWithAttributedString: NSAttributedString(
            string: host, attributes: [.font: NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)]))
        field.lineBreakMode = .byTruncatingHead
        field.setAccessibilityLabel("Goes to \(host)")
        field.setAccessibilityIdentifier("deceptiveLinkDestination")
        field.frame.size = NSSize(width: 300, height: field.intrinsicContentSize.height)
        alert.accessoryView = field
        alert.addButton(withTitle: "Go back").setAccessibilityIdentifier("deceptiveLinkGoBack")
        alert.addButton(withTitle: "Open anyway").setAccessibilityIdentifier("deceptiveLinkOpen")
        return alert
    }
}

/// Gmail's yellow "Be careful with this message" banner for a sender that
/// looks like it pretends to be someone else (DEC-219). Conservative: two
/// signals only, from headers already stored. No network.
///
/// A lookalike From domain (`paypa1.com` next to a contact's `paypal.com`)
/// is not checked: it needs a confusables table and an edit-distance rule
/// whose false alarms on sibling domains (`brand.com`, `brand-mail.com`)
/// would teach the user to dismiss the banner.
enum SenderImpersonation {
    enum Signal: Equatable {
        /// The display name holds this address, on another site than From.
        case nameHasOtherAddress(String)
        /// Replies go to this address, on another site than From, and the
        /// message failed Gmail's DMARC check.
        case replyToOtherDomain(String)
    }

    static let looksSafeKey = "impersonationLooksSafeSenders"

    /// The signal for one message, or nil. Never for the user's own
    /// addresses. An authenticated sender (DMARC pass) can still show (a):
    /// a real domain can carry a misleading name.
    static func signal(fromHeader: String, replyToHeader: String?, senderAuth: Bool?,
                       ownAddresses: Set<String>) -> Signal? {
        let fromHeader = AddressHeader.bounded(fromHeader)
        let from = MessageParser.emailAddress(fromHeader).lowercased()
        guard let fromDomain = domain(of: from), !ownAddresses.contains(from) else { return nil }
        let site = ListUnsubscribe.registrableDomain(fromDomain)
        // A From that is no single mailbox (`Boss <boss@trusted.com>
        // <attacker@evil.example>`) has no name to trust: all of it is read.
        let single = AddressHeader.mailbox(fromHeader) != nil
        let name = single ? MessageParser.displayName(fromHeader: fromHeader) : fromHeader
        let ns = name as NSString
        let matches = addressRegex.matches(in: name, range: NSRange(location: 0, length: ns.length))
        // No mailbox and an `@` the pattern cannot read: the real address
        // may be one it cannot see (`<"x y"@evil.example>`,
        // `<a@évil.example>`), so the site cannot be trusted either. Warn.
        // Every `@` readable (a repeated carrier address, one site's author
        // list): the site comparison below decides, as for any From.
        // A match counts only when it stands alone: one cut short at a
        // character the pattern cannot read (`<a@trusted.com.évil.example>`)
        // leaves its `@` unread.
        let edges = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "<>\",;()'"))
        let whole = matches.filter { match in
            let before = match.range.location == 0 ? nil : ns.character(at: match.range.location - 1)
            let end = match.range.location + match.range.length
            let after = end >= ns.length ? nil : ns.character(at: end)
            return [before, after].allSatisfy { unit in
                unit.map { Unicode.Scalar($0).map(edges.contains) ?? false } ?? true
            }
        }
        if !single, fromHeader.filter({ $0 == "@" }).count > whole.count {
            return .nameHasOtherAddress(matches.first.map { ns.substring(with: $0.range).lowercased() }
                ?? fromHeader.trimmingCharacters(in: .whitespaces))
        }
        for match in matches {
            let address = ns.substring(with: match.range).lowercased()
            if let d = domain(of: address), ListUnsubscribe.registrableDomain(d) != site {
                return .nameHasOtherAddress(address)
            }
        }
        // DMARC fails when neither SPF nor DKIM aligns with From: the bar
        // for "has no DKIM / fails alignment". Unknown (nil) is not a failure.
        guard senderAuth == false, let replyTo = replyToHeader else { return nil }
        for entry in AddressHeader.entries(replyTo) {
            guard let address = entry.mailbox?.address.lowercased(),
                  let d = domain(of: address) else { continue }
            if ListUnsubscribe.registrableDomain(d) != site { return .replyToOtherDomain(address) }
        }
        return nil
    }

    /// Gmail's wording, adapted to what DreaMail can see.
    static func detail(_ signal: Signal, fromHeader: String) -> String {
        let from = LinkHoverLabel.displayAddress(MessageParser.emailAddress(fromHeader))
        switch signal {
        case .nameHasOtherAddress(let address):
            return "The sender's name shows \(LinkHoverLabel.displayAddress(address)), but this message was sent from \(from). It may be pretending to be someone you trust. Don't reply with personal information or open links unless you trust the sender."
        case .replyToOtherDomain(let address):
            return "Gmail could not verify that this message came from \(domain(of: from.lowercased()) ?? from), and replies would go to \(LinkHoverLabel.displayAddress(address)). Don't reply with personal information or open links unless you trust the sender."
        }
    }

    /// Senders dismissed with "Looks safe", one lowercased address per line.
    static func isMarkedSafe(_ fromHeader: String, stored: String) -> Bool {
        let email = MessageParser.emailAddress(fromHeader).lowercased()
        return stored.split(separator: "\n").contains { $0 == email }
    }

    static func markingSafe(_ fromHeader: String, stored: String) -> String {
        let email = MessageParser.emailAddress(fromHeader).lowercased()
        guard !email.isEmpty, !isMarkedSafe(fromHeader, stored: stored) else { return stored }
        return stored.isEmpty ? email : stored + "\n" + email
    }

    private static func domain(of address: String) -> String? {
        guard let at = address.lastIndex(of: "@") else { return nil }
        let d = address[address.index(after: at)...].trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        return d.contains(".") ? d : nil
    }

    /// Starts only where a local part can start (or right after the last
    /// match), else one long word costs quadratic time. Not possessive
    /// (`++`): that overflows ICU's stack on a very long word, which then
    /// silently hides the addresses after it.
    private static let addressRegex = try! NSRegularExpression(
        pattern: #"(?:\G|(?<![a-z0-9._%+-]))[a-z0-9._%+-]+@[a-z0-9-]+(?:\.[a-z0-9-]+)+"#, options: .caseInsensitive)
}
