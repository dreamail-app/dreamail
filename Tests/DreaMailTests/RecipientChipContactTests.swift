import AppKit
import XCTest

/// DEC-287: a compose chip shows the saved Google contact's name and offers
/// the contact's other addresses and a copy of its own.
final class RecipientChipContactTests: XCTestCase {
    private func contact(_ name: String, _ email: String, _ source: ContactSource = .saved,
                         account: String = "a@example.com", resource: String = "people/1",
                         position: Int = 0) -> PeopleContact {
        PeopleContact(name: name, email: email, source: source, starred: false, accountId: account,
                      resourceName: resource, position: position)
    }

    // MARK: - name

    func testSavedContactNameBeatsTheMinedOne() {
        let saved = [contact("Max Twomail", "Max@example.com")]
        XCTAssertEqual(RecipientChipContact.name(for: "max@example.com", accountId: "a@example.com",
                                                 saved: saved, mined: "Twomail, Max"), "Max Twomail")
    }

    func testTheFieldsAccountWinsWhenSavedInSeveral() {
        let saved = [contact("Max (B)", "max@example.com", account: "b@example.com"),
                     contact("Max (A)", "max@example.com")]
        XCTAssertEqual(RecipientChipContact.name(for: "max@example.com", accountId: "a@example.com",
                                                 saved: saved, mined: nil), "Max (A)")
        XCTAssertEqual(RecipientChipContact.name(for: "max@example.com", accountId: "c@example.com",
                                                 saved: saved, mined: nil), "Max (B)", "else the first")
    }

    func testMinedNameThenNothing() {
        let saved = [contact("", "max@example.com"), contact("Other", "other@example.com")]
        XCTAssertEqual(RecipientChipContact.name(for: "max@example.com", accountId: nil,
                                                 saved: saved, mined: "Twomail, Max"), "Twomail, Max")
        XCTAssertNil(RecipientChipContact.name(for: "max@example.com", accountId: nil, saved: saved, mined: ""))
    }

    // MARK: - other addresses

    func testOtherAddressesOfTheSameContactInGooglesOrder() {
        let saved = [contact("Max", "max.third@example.com", position: 2),
                     contact("Max", "max.first@example.com", position: 0),
                     contact("Max", "max.second@example.com", position: 1),
                     contact("Robin", "robin@example.com", resource: "people/2"),
                     contact("Max", "max.b@example.com", account: "b@example.com")]
        XCTAssertEqual(RecipientChipContact.otherAddresses(of: "MAX.second@example.com", accountId: "a@example.com",
                                                           saved: saved, other: []),
                       ["max.first@example.com", "max.third@example.com"])
    }

    func testOtherContactsGroupToo() {
        let other = [contact("", "x1@example.com", .other, resource: "otherContacts/9"),
                     contact("", "x2@example.com", .other, resource: "otherContacts/9", position: 1)]
        XCTAssertEqual(RecipientChipContact.otherAddresses(of: "X <x2@example.com>", accountId: nil,
                                                           saved: [], other: other), ["x1@example.com"])
    }

    func testNoContactOrNoResourceMeansNoOtherAddress() {
        let saved = [contact("", "a@example.com", resource: ""), contact("", "b@example.com", resource: "")]
        XCTAssertEqual(RecipientChipContact.otherAddresses(of: "a@example.com", accountId: nil,
                                                           saved: saved, other: []), [])
        XCTAssertEqual(RecipientChipContact.otherAddresses(of: "nobody@example.com", accountId: nil,
                                                           saved: saved, other: []), [])
    }

    // MARK: - copy

    func testCopyWritesThePlainAddressToTheGivenBoard() {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.setString("old", forType: .string)
        RecipientChipContact.copy("\"Twomail, Max\" <max.first@example.com>", to: board)
        XCTAssertEqual(board.string(forType: .string), "max.first@example.com")
    }

    // MARK: - switch in place

    func testReplaceKeepsThePosition() {
        XCTAssertEqual(TokenAddressEditing.replace(tokens: ["a@x.com", "b@x.com", "c@x.com"],
                                                   token: "b@x.com", with: "b2@x.com"),
                       ["a@x.com", "b2@x.com", "c@x.com"])
    }

    func testReplaceWithAnAddressAlreadyThereDropsTheChip() {
        XCTAssertEqual(TokenAddressEditing.replace(tokens: ["a@x.com", "B2@x.com", "b@x.com"],
                                                   token: "b@x.com", with: "b2@x.com"),
                       ["a@x.com", "B2@x.com"])
        XCTAssertEqual(TokenAddressEditing.replace(tokens: ["a@x.com"], token: "z@x.com", with: "y@x.com"),
                       ["a@x.com"], "an unknown chip changes nothing")
    }
}
