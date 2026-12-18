import XCTest

/// The Contacts panel's sections (K3): scope, order, filter, and the
/// consent offer. Pure; no network.
final class ContactsPanelTests: XCTestCase {
    private let saved = ContactsPanelTests.sorted([
        PeopleContact(name: "Robin", email: "robin@example.com", source: .saved, starred: false, accountId: "a@example.com"),
        PeopleContact(name: "Zoe", email: "zoe@example.com", source: .saved, starred: true, accountId: "a@example.com"),
        PeopleContact(name: "Émile", email: "emile@example.com", source: .saved, starred: false, accountId: "a@example.com"),
        PeopleContact(name: "", email: "noname@example.com", source: .saved, starred: false, accountId: "a@example.com"),
        PeopleContact(name: "Other Account", email: "oa@example.com", source: .saved, starred: false, accountId: "b@example.com"),
    ])
    private let other = ContactsPanelTests.sorted([
        PeopleContact(name: "Olive", email: "olive@example.com", source: .other, starred: false, accountId: "a@example.com"),
        PeopleContact(name: "Robin Again", email: "robin@example.com", source: .other, starred: false, accountId: "a@example.com"),
    ])

    private static func sorted(_ list: [PeopleContact]) -> [PeopleContact] {
        list.sorted(by: ContactsPanelModel.order)
    }

    func testStarredFirstThenNameThenUnnamedLast() {
        let s = ContactsPanelModel.sections(saved: saved, other: other, accounts: ["a@example.com"], matching: "")
        XCTAssertEqual(s.saved.map(\.email),
                       ["zoe@example.com", "emile@example.com", "robin@example.com", "noname@example.com"])
        XCTAssertEqual(s.saved.first?.starred, true)
        XCTAssertEqual(s.saved.last?.title, "noname@example.com", "no name: the address is the title")
    }

    func testScopeAndDuplicateAddresses() {
        let one = ContactsPanelModel.sections(saved: saved, other: other, accounts: ["a@example.com"], matching: "")
        XCTAssertFalse(one.saved.contains { $0.accountId == "b@example.com" })
        XCTAssertEqual(one.other.map(\.email), ["olive@example.com"], "a saved address is not repeated")
        let all = ContactsPanelModel.sections(saved: saved, other: other,
                                              accounts: ["a@example.com", "b@example.com"], matching: "")
        XCTAssertEqual(all.saved.count, 5)
        XCTAssertTrue(ContactsPanelModel.sections(saved: saved, other: other, accounts: [], matching: "").isEmpty)
    }

    func testFilterIgnoresCaseAndDiacriticsOnNameAndAddress() {
        let accounts: Set = ["a@example.com"]
        XCTAssertEqual(ContactsPanelModel.sections(saved: saved, other: other, accounts: accounts, matching: "EMILE")
            .saved.map(\.email), ["emile@example.com"])
        XCTAssertEqual(ContactsPanelModel.sections(saved: saved, other: other, accounts: accounts, matching: "émile")
            .saved.map(\.email), ["emile@example.com"])
        XCTAssertEqual(ContactsPanelModel.sections(saved: saved, other: other, accounts: accounts, matching: " olive@exa ")
            .other.map(\.email), ["olive@example.com"])
        XCTAssertTrue(ContactsPanelModel.sections(saved: saved, other: other, accounts: accounts, matching: "nobody").isEmpty)
    }

    func testTwoSavedContactsSharingAnAddressAreTwoRowsWithUniqueIdentifiers() {
        let a = [PeopleContact(name: "A", email: "x@example.com", source: .saved, starred: false, accountId: "a",
                               resourceName: "people/1"),
                 PeopleContact(name: "B", email: "X@example.com", source: .saved, starred: false, accountId: "a",
                               resourceName: "people/2")]
        let rows = ContactsPanelModel.sections(saved: a, other: [], accounts: ["a"], matching: "").saved
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(Set(rows.map(\.identifier)).count, 2)
        XCTAssertEqual(Set(rows.map(\.id)).count, 2)
    }

    private func two(_ name: String, _ account: String, _ resource: String, _ source: ContactSource,
                     _ emails: [String]) -> [PeopleContact] {
        emails.enumerated().map {
            PeopleContact(name: name, email: $0.element, source: source, starred: false, accountId: account,
                          resourceName: resource, position: $0.offset)
        }
    }

    func testOneRowPerContactWithAllAddressesInGoogleOrder() {
        // The cache lists them sorted by address: position keeps Google's order.
        let saved = ContactsPanelTests.sorted(two("Max", "a", "people/1", .saved, ["z@example.com", "b@example.com"]))
        let other = two("Olga", "a", "otherContacts/1", .other, ["o2@example.com", "o1@example.com"])
        let s = ContactsPanelModel.sections(saved: saved, other: other, accounts: ["a"], matching: "")
        XCTAssertEqual(s.saved.map(\.email), ["z@example.com"])
        XCTAssertEqual(s.saved.first?.emails, ["z@example.com", "b@example.com"])
        XCTAssertEqual(s.other.first?.emails, ["o2@example.com", "o1@example.com"])
        XCTAssertEqual(s.other.count, 1)
        // A match on the second address alone still shows the contact, whole.
        let q = ContactsPanelModel.sections(saved: saved, other: other, accounts: ["a"], matching: "B@EXA")
        XCTAssertEqual(q.saved.first?.emails, ["z@example.com", "b@example.com"])
        XCTAssertTrue(q.other.isEmpty)
    }

    func testSavedContactHidesAnOtherContactSharingAnyAddress() {
        let saved = two("Max", "a", "people/1", .saved, ["m1@example.com", "m2@example.com"])
        let other = two("Max O", "a", "otherContacts/1", .other, ["x@example.com", "m2@example.com"])
            + two("Kim", "a", "otherContacts/2", .other, ["k@example.com"])
        let s = ContactsPanelModel.sections(saved: saved, other: other, accounts: ["a"], matching: "")
        XCTAssertEqual(s.other.map(\.email), ["k@example.com"])
    }

    func testContactSharingAnAddressStillShowsAllItsAddresses() {
        let a = two("Ann", "a", "people/1", .saved, ["x@example.com"])
        let b = two("Bob", "a", "people/2", .saved, ["x@example.com", "y@example.com"])
        let s = ContactsPanelModel.sections(saved: a + b, other: [], accounts: ["a"], matching: "")
        XCTAssertEqual(s.saved.map(\.title), ["Ann", "Bob"])
        XCTAssertEqual(s.saved[1].emails, ["x@example.com", "y@example.com"])
        XCTAssertEqual(s.saved[1].email, "x@example.com")
        XCTAssertEqual(s.saved[1].resourceName, "people/2")
        XCTAssertNotEqual(s.saved[0].identifier, s.saved[1].identifier)
        XCTAssertEqual(ContactsPanelModel.sections(saved: a + b, other: [], accounts: ["a"], matching: "y@")
            .saved.map(\.title), ["Bob"])
    }

    func testSameResourceNameInTwoAccountsStaysSeparate() {
        let all = two("Max", "a", "people/1", .saved, ["m@example.com"]) + two("Max", "b", "people/1", .saved, ["n@example.com"])
        let s = ContactsPanelModel.sections(saved: all, other: [], accounts: ["a", "b"], matching: "")
        XCTAssertEqual(s.saved.count, 2)
        XCTAssertEqual(s.saved.map(\.accountId), ["a", "b"], "one row per account, in input order")
    }

    func testConnectTargetOnlyWithoutAConnectedAccount() {
        let status: [String: ContactsAccountStatus] = ["a": .connected, "b": .notConnected, "c": .needsConsent]
        func target(_ ids: [String]) -> String? {
            ContactsPanelModel.connectTarget(accounts: ids) { status[$0] ?? .notConnected }
        }
        XCTAssertNil(target(["a", "b"]), "one connected account in scope is enough")
        XCTAssertEqual(target(["b"]), "b")
        XCTAssertEqual(target(["c", "b"]), "b")
        XCTAssertNil(target(["c"]), "a reconnect is Settings' (cached contacts still show)")
        XCTAssertNil(target([]))
    }
}
