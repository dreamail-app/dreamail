import Foundation
import GRDB
import Security

/// Fictional Google contacts for the demo inbox (`DREAMAIL_DEMO=1`), served
/// by a fake transport behind the real `ContactsIntegration`, `PeopleClient`
/// and cache, in an in-memory database of its own: the demo never touches
/// the app's database, the Keychain or the network. `example.com` names
/// only.
enum ContactsDemo {
    static let saved: [(id: String, name: String, email: String, starred: Bool)] = [
        ("c1", "Sam Saved", "sam.saved@example.com", true),
        ("c2", "Robin Contact", "robin.contact@example.com", false),
        ("c3", "Sam Taylor", "sam@example.com", false),
        ("c4", "Dee Example", "dee@example.com", false),
        ("c5", "Max Twomail", "max.first@example.com", false),
    ]
    /// More addresses of a saved contact, in Google's order after its first.
    static let moreAddresses = ["c5": ["max.second@example.com"]]
    /// Who has a photo (DEC-161), by id, drawn here and served by
    /// `photoTransport`; Robin and the others show initials. Dee's Google
    /// profile is Chat's `users/demoDee`, who has no Chat photo: hers comes
    /// from Contacts.
    static let photos: [String: (CGFloat, CGFloat, CGFloat)] = [
        "c1": (0.20, 0.60, 0.30), "c3": (0.80, 0.45, 0.10), "c4": (0.55, 0.35, 0.20), "o1": (0.30, 0.45, 0.80),
    ]
    static let profiles = ["c4": "demoDee"]
    static let photoHost = "https://lh3.googleusercontent.com/demo-contact-"

    /// The demo's photo host, in memory: never the network.
    static let photoTransport = AccountPhotoTransport { request, _ in
        guard let url = request.url, url.absoluteString.hasPrefix(photoHost),
              let color = photos[String(url.absoluteString.dropFirst(photoHost.count))],
              let png = ChatDemo.portrait(color) else {
            return (Data(), HTTPURLResponse(url: request.url!, statusCode: 404, httpVersion: nil, headerFields: nil)!)
        }
        return (png, HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil,
                                     headerFields: ["Content-Type": "image/png"])!)
    }
    static let other: [(id: String, name: String, email: String)] = [
        ("o1", "Olive Other", "olive.other@example.com"),
        ("o2", "", "noreply.other@example.com"),
    ]

    @MainActor static let integration: ContactsIntegration = makeIntegration()

    @MainActor static func makeIntegration() -> ContactsIntegration {
        // Should the in-memory database fail, the demo has no contacts: the
        // app's (demo) database has no connected account, so nothing syncs.
        let queue = try? demoDatabase()
        // Each integration its own Google side: edits stay in this memory.
        let book = Book()
        return ContactsIntegration(dependencies: .init(
            database: {
                if let queue { return queue }
                return AppDatabase.shared.dbPool
            },
            steps: .init(authorize: { _, _ in throw ContactsError.notGranted },
                         signedInEmail: { _ in throw ContactsError.notGranted },
                         saveRefreshToken: { _, _ in throw ContactsError.notGranted }),
            send: { try book.reply($0) },
            readRefreshToken: { _ in .value("demo") },
            refresh: { _ in ("demo", 3_600) },
            deleteRefreshToken: { _ in errSecSuccess },
            photoTransport: photoTransport))
    }

    /// The schema in memory, with the demo account connected.
    private static func demoDatabase() throws -> DatabaseQueue {
        let queue = try DatabaseQueue()
        try AppDatabase.migrator.migrate(queue)
        try queue.write { db in
            try Account(id: DemoSeed.account, displayName: DemoSeed.account, historyId: nil,
                        lastSyncAt: nil, senderName: "").insert(db)
            try ContactsStore.connect(db, accountId: DemoSeed.account,
                                      grant: ContactsGrant(scopes: Set(ContactsScope.consent)))
        }
        return queue
    }

    /// The demo's Google Contacts, in memory: one page per source with a
    /// sync token, and the edit, "Add to contacts" and delete calls
    /// (DEC-281); anything else is a 404. `DREAMAIL_DEMO_CONTACTS_ERROR=1`
    /// answers as a project without the People API, for the failure's UI
    /// test and screenshots.
    final class Book: @unchecked Sendable {
        private let lock = NSLock()
        /// Resource name to person, as the People API writes one.
        private var people: [String: [String: Any]] = [:]
        private var order: [String] = []
        private var serial = 0

        init() {
            for p in ContactsDemo.saved {
                add(person(id: p.id, resource: "people/\(p.id)", name: p.name, email: p.email, starred: p.starred))
            }
            for p in ContactsDemo.other {
                add(person(id: p.id, resource: "otherContacts/\(p.id)", name: p.name, email: p.email, starred: false))
            }
        }

        private func add(_ person: [String: Any]) {
            let name = person["resourceName"] as! String
            if people[name] == nil { order.append(name) }
            people[name] = person
        }

        func reply(_ request: URLRequest) throws -> (Data, URLResponse) {
            guard let url = request.url else { throw ContactsError.badResponse }
            func answer(_ status: Int, _ object: Any?) throws -> (Data, URLResponse) {
                let body = try object.map { try JSONSerialization.data(withJSONObject: $0) } ?? Data("{}".utf8)
                return (body, HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!)
            }
            if ProcessInfo.processInfo.environment["DREAMAIL_DEMO_CONTACTS_ERROR"] == "1" {
                return try answer(403, ["error": ["code": 403, "status": "PERMISSION_DENIED",
                                                  "details": [["reason": "SERVICE_DISABLED"]]]])
            }
            lock.lock()
            defer { lock.unlock() }
            let path = String(url.path.dropFirst("/v1/".count))
            let parts = path.split(separator: ":", maxSplits: 1).map(String.init)
            let resource = parts.first ?? ""
            let action = parts.count > 1 ? parts[1] : nil
            switch (request.httpMethod ?? "GET", action) {
            case ("GET", nil) where resource == "people/me/connections" || resource == "otherContacts":
                let saved = resource == "people/me/connections"
                let list = order.filter { $0.hasPrefix(saved ? "people/" : "otherContacts/") }.compactMap { people[$0] }
                return try answer(200, [saved ? "connections" : "otherContacts": list, "nextSyncToken": "demo"])
            case ("GET", nil):
                return try people[resource].map { try answer(200, $0) } ?? answer(404, nil)
            case ("PATCH", "updateContact"):
                guard var person = people[resource] else { return try answer(404, nil) }
                let body = (try? JSONSerialization.jsonObject(with: request.httpBody ?? Data())) as? [String: Any] ?? [:]
                let sources = (body["metadata"] as? [String: Any])?["sources"] as? [[String: Any]]
                guard sources?.first?["etag"] as? String == Self.etag(person) else {
                    return try answer(400, ["error": ["code": 400, "status": "FAILED_PRECONDITION"]])
                }
                var names = body["names"] as? [[String: Any]] ?? []
                if var name = names.first {
                    let whole = [name["givenName"], name["familyName"]].compactMap { $0 as? String }
                        .joined(separator: " ")
                    name["displayName"] = whole
                    names = [name]
                }
                person["names"] = names
                person["emailAddresses"] = body["emailAddresses"] ?? []
                serial += 1
                Self.setEtag(&person, "demo-\(serial)")
                people[resource] = person
                return try answer(200, person)
            case ("POST", "copyOtherContactToMyContactsGroup"):
                guard let other = people[resource] else { return try answer(404, nil) }
                serial += 1
                let id = "copy\(serial)"
                var copy = other
                copy["resourceName"] = "people/\(id)"
                copy["photos"] = nil
                Self.setEtag(&copy, "demo-\(serial)")
                add(copy)
                return try answer(200, copy)
            case ("DELETE", "deleteContact"):
                guard people.removeValue(forKey: resource) != nil else { return try answer(404, nil) }
                order.removeAll { $0 == resource }
                return try answer(200, nil)
            default:
                return try answer(404, nil)
            }
        }

        private static func etag(_ person: [String: Any]) -> String? {
            (((person["metadata"] as? [String: Any])?["sources"] as? [[String: Any]])?.first)?["etag"] as? String
        }

        private static func setEtag(_ person: inout [String: Any], _ etag: String) {
            var metadata = person["metadata"] as? [String: Any] ?? [:]
            var sources = metadata["sources"] as? [[String: Any]] ?? []
            if sources.isEmpty { sources = [["type": "CONTACT"]] }
            sources[0]["etag"] = etag
            metadata["sources"] = sources
            person["metadata"] = metadata
        }
    }

    private static func person(id: String, resource: String, name: String, email: String,
                               starred: Bool) -> [String: Any] {
        let contact = ["source": ["type": "CONTACT", "id": id]]
        let addresses = [email] + (moreAddresses[id] ?? [])
        var person: [String: Any] = ["resourceName": resource,
                                     "emailAddresses": addresses.map { ["value": $0, "metadata": contact] }]
        var sources: [[String: Any]] = [["type": "CONTACT", "id": id, "etag": "demo-0"]]
        if photos[id] != nil { person["photos"] = [["url": photoHost + id]] }
        if let profile = profiles[id] { sources.append(["type": "PROFILE", "id": profile]) }
        person["metadata"] = ["sources": sources]
        if !name.isEmpty {
            let parts = name.split(separator: " ", maxSplits: 1).map(String.init)
            var entry: [String: Any] = ["displayName": name, "givenName": parts[0], "metadata": contact]
            if parts.count > 1 { entry["familyName"] = parts[1] }
            person["names"] = [entry]
        }
        if starred {
            person["memberships"] = [["contactGroupMembership": ["contactGroupResourceName": "contactGroups/starred"]]]
        }
        return person
    }
}
