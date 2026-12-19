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
        XCTAssertEqual(RecipientChipContact(saved: saved).name(for: "max@example.com", accountId: "a@example.com", mined: "Twomail, Max"), "Max Twomail")
    }

    func testTheFieldsAccountWinsWhenSavedInSeveral() {
        let saved = [contact("Max (B)", "max@example.com", account: "b@example.com"),
                     contact("Max (A)", "max@example.com")]
        XCTAssertEqual(RecipientChipContact(saved: saved).name(for: "max@example.com", accountId: "a@example.com", mined: nil), "Max (A)")
        XCTAssertEqual(RecipientChipContact(saved: saved).name(for: "max@example.com", accountId: "c@example.com", mined: nil), "Max (B)", "else the first")
    }

    func testMinedNameThenNothing() {
        let saved = [contact("", "max@example.com"), contact("Other", "other@example.com")]
        XCTAssertEqual(RecipientChipContact(saved: saved).name(for: "max@example.com", accountId: nil, mined: "Twomail, Max"), "Twomail, Max")
        XCTAssertNil(RecipientChipContact(saved: saved).name(for: "max@example.com", accountId: nil, mined: ""))
    }

    // MARK: - other addresses

    func testOtherAddressesOfTheSameContactInGooglesOrder() {
        let saved = [contact("Max", "max.third@example.com", position: 2),
                     contact("Max", "max.first@example.com", position: 0),
                     contact("Max", "max.second@example.com", position: 1),
                     contact("Robin", "robin@example.com", resource: "people/2"),
                     contact("Max", "max.b@example.com", account: "b@example.com")]
        XCTAssertEqual(RecipientChipContact(saved: saved, other: []).otherAddresses(of: "MAX.second@example.com", accountId: "a@example.com"),
                       ["max.first@example.com", "max.third@example.com"])
    }

    func testOtherContactsGroupToo() {
        let other = [contact("", "x1@example.com", .other, resource: "otherContacts/9"),
                     contact("", "x2@example.com", .other, resource: "otherContacts/9", position: 1)]
        XCTAssertEqual(RecipientChipContact(saved: [], other: other).otherAddresses(of: "X <x2@example.com>", accountId: nil), ["x1@example.com"])
    }

    func testNoContactOrNoResourceMeansNoOtherAddress() {
        let saved = [contact("", "a@example.com", resource: ""), contact("", "b@example.com", resource: "")]
        XCTAssertEqual(RecipientChipContact(saved: saved, other: []).otherAddresses(of: "a@example.com", accountId: nil), [])
        XCTAssertEqual(RecipientChipContact(saved: saved, other: []).otherAddresses(of: "nobody@example.com", accountId: nil), [])
    }

    // MARK: - copy

    func testCopyWritesThePlainAddressToTheGivenBoard() {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.setString("old", forType: .string)
        RecipientChipContact.copy("\"Twomail, Max\" <max.first@example.com>", to: board)
        XCTAssertEqual(board.string(forType: .string), "max.first@example.com")
    }

    /// The chip follows the address the mail goes to (`AddressHeader`), not
    /// another reading of the same text: a quote inside a comment made
    /// `MessageParser` read Jane's address while send went to the attacker.
    /// Read as RFC 5322 (a quote inside a comment is text) the chip holds
    /// two angle addresses: it is no mailbox, so Send refuses it, and it
    /// names nobody.
    func testAChipNamesTheAddressSendUses() {
        let chip = "<attacker@evil.example> (\") <jane@corp.example> (\")"
        XCTAssertNil(AddressHeader.mailbox(chip), "what send uses: nothing")
        XCTAssertNotNil(RecipientCheck.firstInvalid(chips: [chip], cc: [], bcc: []))
        let contacts = RecipientChipContact(saved: [contact("Jane Doe", "jane@corp.example")])
        XCTAssertNil(contacts.name(for: chip, accountId: "a@example.com", mined: nil))
        XCTAssertEqual(contacts.otherAddresses(of: chip, accountId: "a@example.com"), [])
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        RecipientChipContact.copy(chip, to: board)
        XCTAssertEqual(board.string(forType: .string), chip)
    }

    /// Dedup reads the chip as send does: the crafted chip is not Jane's
    /// address, so Jane is a new recipient and her chip survives a move.
    func testDedupUsesTheAddressSendUses() {
        let chip = "<attacker@evil.example> (\") <jane@corp.example> (\")"
        XCTAssertEqual(TokenAddressEditing.commit(tokens: [chip], draft: "jane@corp.example").tokens,
                       [chip, "jane@corp.example"])
        XCTAssertEqual(TokenAddressEditing.move(token: "jane@corp.example", from: ["jane@corp.example"], to: [chip]).to,
                       [chip, "jane@corp.example"])
        XCTAssertEqual(TokenAddressEditing.replace(tokens: [chip, "x@example.com"], token: "x@example.com",
                                                   with: "jane@corp.example"),
                       [chip, "jane@corp.example"])
    }

    func testOtherAddressesStayInTheFieldsAccount() {
        let saved = [contact("Max", "max@example.com", account: "b@example.com"),
                     contact("Max", "max.two@example.com", account: "b@example.com", position: 1)]
        let contacts = RecipientChipContact(saved: saved)
        XCTAssertEqual(contacts.otherAddresses(of: "max@example.com", accountId: "a@example.com"), [],
                       "another account's contact is not offered")
        XCTAssertEqual(contacts.otherAddresses(of: "max@example.com", accountId: "b@example.com"),
                       ["max.two@example.com"])
    }

    // MARK: - ⌘C on chips

    func testClipboardDoesNotNestAMailboxChip() {
        let text = TokenAddressEditing.clipboardText(
            emails: ["Max Twomail <max.first@example.com>", "ada@example.com"],
            nameForEmail: { _ in nil })
        XCTAssertEqual(text, "Max Twomail <max.first@example.com>, ada@example.com")
        XCTAssertEqual(TokenAddressEditing.clipboardText(
            emails: ["Twomail, Max <max.first@example.com>"], nameForEmail: { _ in "Max Twomail" }),
            "Max Twomail <max.first@example.com>", "the looked-up name wins")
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
