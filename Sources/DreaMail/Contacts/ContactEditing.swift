import Foundation

// Editing Google contacts (DEC-281, an extension of DEC-145): the name and
// the email addresses of a saved contact, "Add to contacts" for an other
// contact, and deleting a saved contact. `people:updateContact` replaces
// each list it is given whole, and the cache keeps only part of a person,
// so a save reads the person fresh, checks its etag, and changes only what
// the form changed; everything else of the person goes back as Google
// sent it. Nothing here logs a name or an address.

/// "Edit contact": what the form shows and the user changes.
struct ContactDraft: Equatable, Sendable {
    struct Email: Identifiable, Equatable, Sendable {
        let id: UUID
        /// The address as Google had it; nil for a row the user added.
        let original: String?
        var value: String

        init(original: String?, value: String) {
            id = UUID()
            self.original = original
            self.value = value
        }
    }

    var givenName = ""
    var familyName = ""
    var emails: [Email] = []

    static let maxNameLength = 200
    static let maxEmails = 50

    /// Why the form cannot be saved, in plain words; nil when it can.
    /// Empty address rows are left out, as Gmail does.
    var problem: String? {
        let parts = [givenName, familyName].map { $0.trimmingCharacters(in: .whitespaces) }
        if parts.contains(where: { $0.count > Self.maxNameLength }) {
            return "A name can have at most \(Self.maxNameLength) characters."
        }
        if parts.contains(where: { $0.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) } }) {
            return "A name cannot contain line breaks or control characters."
        }
        let addresses = addressValues
        if addresses.count > Self.maxEmails {
            return "A contact can have at most \(Self.maxEmails) email addresses."
        }
        // Only rows the user added or changed: an address Google already
        // keeps stays savable even where DreaMail's rule is stricter.
        let edited = emails.filter { $0.original == nil || $0.value != $0.original }
            .map { $0.value.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        if let bad = edited.first(where: { !AddressHeader.isValidAddress($0) }) {
            return "\u{201C}\(bad.prefix(80))\u{201D} is not a valid email address."
        }
        if parts.allSatisfy(\.isEmpty) && addresses.isEmpty { return "Add a name or an email address." }
        return nil
    }

    var addressValues: [String] {
        emails.map { $0.value.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }
}

/// A saved contact as `people.get` returned it, its CONTACT source only.
struct ContactEditBase: Equatable, Sendable {
    let resourceName: String
    /// The CONTACT source's etag, the one `updateContact` checks.
    let etag: String
    /// The whole person, so nothing the form does not show is lost.
    let json: Data
    /// The form as the person fills it.
    let draft: ContactDraft
}

enum ContactEditing {
    /// What the form reads; the read asks for the CONTACT source only, so
    /// profile and domain data never reach an update.
    static let readFields = "names,emailAddresses,metadata"
    static let updateFields = "names,emailAddresses"
    /// What "Add to contacts" copies (the API's whole copy mask).
    static let copyFields = "names,emailAddresses,phoneNumbers"

    // MARK: - Pure

    /// Field entries of the CONTACT source. An entry without a source is
    /// kept: the read asked for that source only.
    static func contactEntries(_ person: [String: Any], _ key: String) -> [[String: Any]] {
        (person[key] as? [[String: Any]] ?? []).filter {
            let type = (($0["metadata"] as? [String: Any])?["source"] as? [String: Any])?["type"] as? String
            return type == nil || type == "CONTACT"
        }
    }

    private static func object(_ data: Data) throws -> [String: Any] {
        guard let person = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ContactsError.badResponse
        }
        return person
    }

    /// The form for a person `people.get` returned.
    static func base(from data: Data) throws -> ContactEditBase {
        let person = try object(data)
        guard let resourceName = person["resourceName"] as? String,
              PeopleClient.isResourceName(resourceName, source: .saved) else { throw ContactsError.badResponse }
        let sources = (person["metadata"] as? [String: Any])?["sources"] as? [[String: Any]] ?? []
        let contactSource = sources.first { $0["type"] as? String == "CONTACT" }
        guard let etag = (contactSource?["etag"] as? String) ?? (person["etag"] as? String),
              !etag.isEmpty else { throw ContactsError.badResponse }
        let name = contactEntries(person, "names").first ?? [:]
        var draft = ContactDraft(givenName: name["givenName"] as? String ?? "",
                                 familyName: name["familyName"] as? String ?? "")
        if draft.givenName.isEmpty, draft.familyName.isEmpty,
           let whole = (name["unstructuredName"] ?? name["displayName"]) as? String {
            draft.givenName = whole
        }
        draft.emails = contactEntries(person, "emailAddresses").compactMap {
            ($0["value"] as? String).map { ContactDraft.Email(original: $0, value: $0) }
        }
        return ContactEditBase(resourceName: resourceName, etag: etag, json: data, draft: draft)
    }

    /// The `updateContact` body: `base`'s person with the form's changes.
    /// An untouched name or address goes back exactly as read (labels,
    /// middle name, prefixes, phonetic names, metadata); a changed address
    /// keeps its label; a changed name keeps every other part but drops the
    /// free-form name, which would contradict it. Only CONTACT entries go.
    static func updateBody(base: ContactEditBase, draft: ContactDraft) throws -> Data {
        let person = try object(base.json)
        var body: [String: Any] = ["resourceName": base.resourceName]
        if let etag = person["etag"] { body["etag"] = etag }
        let sources = (person["metadata"] as? [String: Any])?["sources"] as? [[String: Any]] ?? []
        body["metadata"] = ["sources": sources.filter { $0["type"] as? String == "CONTACT" }]

        // Names: a singleton for contacts.
        var name = contactEntries(person, "names").first ?? [:]
        let given = draft.givenName.trimmingCharacters(in: .whitespaces)
        let family = draft.familyName.trimmingCharacters(in: .whitespaces)
        if given != base.draft.givenName.trimmingCharacters(in: .whitespaces)
            || family != base.draft.familyName.trimmingCharacters(in: .whitespaces) {
            name["givenName"] = given.isEmpty ? nil : given
            name["familyName"] = family.isEmpty ? nil : family
            for key in ["unstructuredName", "displayName", "displayNameLastFirst"] { name[key] = nil }
        }
        let outputOnly: Set = ["metadata", "displayName", "displayNameLastFirst"]
        body["names"] = name.keys.contains { !outputOnly.contains($0) } ? [name] : []

        // Addresses: each row back to the entry it came from.
        let entries = contactEntries(person, "emailAddresses")
        var used = Set<Int>()
        var emails: [[String: Any]] = []
        for row in draft.emails {
            let value = row.value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !value.isEmpty else { continue }
            if let original = row.original,
               let i = entries.indices.first(where: { !used.contains($0) && entries[$0]["value"] as? String == original }) {
                used.insert(i)
                var entry = entries[i]
                if value != original.trimmingCharacters(in: .whitespacesAndNewlines) { entry["value"] = value }
                emails.append(entry)
            } else {
                emails.append(["value": value])
            }
        }
        body["emailAddresses"] = emails
        return try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
    }

    /// True for the reasons `updateContact` gives when the etag no longer
    /// matches ("failedPrecondition", status FAILED_PRECONDITION).
    static func isEtagMismatch(_ error: Error) -> Bool {
        guard case .http(400, let reason?) = error as? ContactsError else { return false }
        return reason.lowercased() == "failedprecondition" || reason == "FAILED_PRECONDITION"
    }

    // MARK: - Calls

    typealias Token = @Sendable () async throws -> String

    static func read(_ resourceName: String, accessToken: Token,
                     send: PeopleClient.Send) async throws -> ContactEditBase {
        let request = try PeopleClient.contactRequest("GET", resourceName, source: .saved,
                                                      query: [("personFields", readFields),
                                                              ("sources", "READ_SOURCE_TYPE_CONTACT")],
                                                      accessToken: try await accessToken())
        let base = try base(from: try await PeopleClient.perform(request, send: send))
        guard base.resourceName == resourceName else { throw ContactsError.badResponse }
        return base
    }

    /// The saved person, as the cache keeps it. An etag mismatch throws
    /// `.changedElsewhere`.
    static func update(_ base: ContactEditBase, draft: ContactDraft, accessToken: Token,
                       send: PeopleClient.Send) async throws -> PeopleClient.Parsed {
        var request = try PeopleClient.contactRequest(
            "PATCH", base.resourceName, source: .saved, action: "updateContact",
            query: [("updatePersonFields", updateFields), ("personFields", PeopleClient.fields(.saved))],
            accessToken: try await accessToken())
        request.httpBody = try updateBody(base: base, draft: draft)
        do {
            return try parsed(try await PeopleClient.perform(request, send: send), expecting: base.resourceName)
        } catch where isEtagMismatch(error) {
            throw ContactsError.changedElsewhere
        }
    }

    /// "Add to contacts": the new saved person.
    static func copy(_ resourceName: String, accessToken: Token,
                     send: PeopleClient.Send) async throws -> PeopleClient.Parsed {
        var request = try PeopleClient.contactRequest("POST", resourceName, source: .other,
                                                      action: "copyOtherContactToMyContactsGroup", query: [],
                                                      accessToken: try await accessToken())
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "copyMask": copyFields, "readMask": PeopleClient.fields(.saved)], options: [.sortedKeys])
        return try parsed(try await PeopleClient.perform(request, send: send), expecting: nil)
    }

    /// One already gone at Google (404) counts as deleted.
    static func delete(_ resourceName: String, accessToken: Token, send: PeopleClient.Send) async throws {
        let request = try PeopleClient.contactRequest("DELETE", resourceName, source: .saved,
                                                      action: "deleteContact", query: [],
                                                      accessToken: try await accessToken())
        do {
            _ = try await PeopleClient.perform(request, send: send)
        } catch ContactsError.http(404, _) {}
    }

    private static func parsed(_ data: Data, expecting resourceName: String?) throws -> PeopleClient.Parsed {
        let person: GPerson
        do {
            person = try JSONDecoder().decode(GPerson.self, from: data)
        } catch {
            DiagnosticLog.contactsSyncFailure(account: nil, source: "decode", error: error)
            throw ContactsError.badResponse
        }
        let result = PeopleClient.entry(person, source: .saved)
        switch result {
        case .keep(let entry) where resourceName == nil || entry.resourceName == resourceName: return result
        case .remove(let name) where resourceName == nil || name == resourceName: return result
        default: throw ContactsError.badResponse
        }
    }
}

extension PeopleClient {
    /// `people/{id}` or `otherContacts/{id}` as Google writes them: nothing
    /// that could add a path segment or a `:method` to a request.
    static func isResourceName(_ name: String, source: ContactSource) -> Bool {
        let prefix = source == .saved ? "people/" : "otherContacts/"
        guard name.hasPrefix(prefix), name.count <= 200 else { return false }
        let id = name.dropFirst(prefix.count)
        return !id.isEmpty && id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") }
    }

    /// One contact's request: `GET people/{id}` or `{verb} {name}:{action}`.
    static func contactRequest(_ method: String, _ resourceName: String, source: ContactSource,
                               action: String? = nil, query: [(String, String)],
                               accessToken: String) throws -> URLRequest {
        guard isResourceName(resourceName, source: source),
              var components = URLComponents(string: base + resourceName + (action.map { ":" + $0 } ?? ""))
        else { throw ContactsError.badResponse }
        if !query.isEmpty { components.setGoogleQueryItems(query.map { URLQueryItem(name: $0.0, value: $0.1) }) }
        guard let url = components.url else { throw ContactsError.badResponse }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        if method == "PATCH" || method == "POST" {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return request
    }

    /// The body of a 2xx answer; anything else classified, never echoed.
    static func perform(_ request: URLRequest, send: Send) async throws -> Data {
        let (data, response) = try await send(request)
        let http = response as? HTTPURLResponse
        let status = http?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            throw ContactsError.classify(status: status, body: data,
                                         retryAfterHeader: http?.value(forHTTPHeaderField: "Retry-After"))
        }
        return data
    }
}
