import AppKit
import XCTest

/// The Contacts panel (K3): the rail button above the gear, the panel with
/// its two sections over the demo's fictional contacts (example.com), the
/// search, and a row opening a new message to the address. Demo inbox.
final class ContactsPanelUITests: XCTestCase {
    private func launch(contactsError: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["DREAMAIL_DEMO"] = "1"
        if contactsError { app.launchEnvironment["DREAMAIL_DEMO_CONTACTS_ERROR"] = "1" }
        app.launchEnvironment["DREAMAIL_UI_TEST"] = "1"
        app.launchEnvironment["DREAMAIL_DEMO_LABELS"] = "small"
        app.launchEnvironment["DREAMAIL_THREE_PANE_MIN_WIDTH"] = "900"
        app.launchArguments += ["-ApplePersistenceIgnoreState", "YES",
                                "-NSQuitAlwaysKeepsWindows", "NO",
                                "-threadOpenStyle", "readingPane",
                                "-readingPaneHidden", "NO",
                                "-sidebarHidden", "NO"]
        app.terminate()
        app.launch()
        addTeardownBlock { app.terminate() }
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 10))
        app.activate()
        return app
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func attachScreenshot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testButtonSitsAboveTheGear() {
        let app = launch()
        let contacts = app.buttons.matching(identifier: "accountRail.contacts").firstMatch
        let gear = app.buttons.matching(identifier: "accountRail.settings").firstMatch
        XCTAssertTrue(contacts.waitForExistence(timeout: 10))
        XCTAssertLessThanOrEqual(contacts.frame.maxY, gear.frame.minY + 1, "above the gear")
        XCTAssertEqual(contacts.frame.midX, gear.frame.midX, accuracy: 2)
        // With Chat's button present (the Chat job's build) Contacts is above it.
        let chat = app.buttons.matching(identifier: "accountRail.chat").firstMatch
        if chat.exists { XCTAssertLessThanOrEqual(contacts.frame.maxY, chat.frame.minY + 1, "above Chat") }
    }

    func testPanelSectionsSearchAndRowOpensCompose() {
        let app = launch()
        let button = app.buttons.matching(identifier: "accountRail.contacts").firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        button.click()
        XCTAssertTrue(element(app, "contactsPanel").waitForExistence(timeout: 5), "the panel opened")
        let sam = element(app, "contactsPanel.row.sam.saved@example.com")
        XCTAssertTrue(sam.waitForExistence(timeout: 10), "a saved contact is listed")
        XCTAssertTrue(element(app, "contactsPanel.section.Contacts").exists)
        XCTAssertTrue(element(app, "contactsPanel.section.Other contacts").exists)
        let olive = element(app, "contactsPanel.row.olive.other@example.com")
        XCTAssertTrue(olive.exists, "an other contact is listed")
        XCTAssertLessThan(sam.frame.minY, olive.frame.minY, "saved before other")
        attachScreenshot(app, "contacts-panel")

        let search = app.textFields.matching(identifier: "contactsPanel.search").firstMatch
        XCTAssertTrue(search.exists)
        search.click()
        search.typeText("ROBIN")
        XCTAssertTrue(element(app, "contactsPanel.row.robin.contact@example.com").waitForExistence(timeout: 5))
        XCTAssertTrue(UITestWait.until { !sam.exists && !olive.exists }, "search filters the rows")
        attachScreenshot(app, "contacts-panel-search")

        element(app, "contactsPanel.row.robin.contact@example.com").doubleClick()
        let chip = element(app, "addressChip.To.robin.contact@example.com")
        XCTAssertTrue(chip.waitForExistence(timeout: 5), "compose opened with the address in To")
        attachScreenshot(app, "contacts-panel-compose")
    }

    /// One row per contact, with all its addresses; a second address writes to it.
    func testContactWithTwoAddressesIsOneRowAndAnAddressWritesToIt() {
        let app = launch()
        let button = app.buttons.matching(identifier: "accountRail.contacts").firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        button.click()
        XCTAssertTrue(element(app, "contactsPanel.row.max.first@example.com").waitForExistence(timeout: 10))
        XCTAssertFalse(element(app, "contactsPanel.row.max.second@example.com").exists, "no row of its own")
        XCTAssertTrue(element(app, "contactsPanel.row.max.first@example.com.address.max.first@example.com").exists)
        let second = element(app, "contactsPanel.row.max.first@example.com.address.max.second@example.com")
        XCTAssertTrue(second.exists, "the second address is on the row")
        let search = app.textFields.matching(identifier: "contactsPanel.search").firstMatch
        search.click()
        search.typeText("max.second")
        XCTAssertTrue(second.waitForExistence(timeout: 5), "found by its second address")
        second.click()
        XCTAssertFalse(element(app, "addressChip.To.max.second@example.com").waitForExistence(timeout: 1),
                       "a single click only selects")
        second.doubleClick()
        XCTAssertTrue(element(app, "addressChip.To.max.second@example.com").waitForExistence(timeout: 5),
                      "a double click opened compose to the second address")
    }

    func testContextMenuHasOneNewEmailPerAddressWithIcons() {
        let app = launch()
        let button = app.buttons.matching(identifier: "accountRail.contacts").firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        button.click()
        let row = element(app, "contactsPanel.row.max.first@example.com")
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.rightClick()
        let send = app.menuItems["New email to max.second@example.com"]
        XCTAssertTrue(send.waitForExistence(timeout: 5), "one item per address")
        XCTAssertTrue(app.menuItems["Edit contact"].exists)
        XCTAssertTrue(app.menuItems["Delete contact…"].exists)
        // An icon on every item, titles in one column (as ToolbarMoreMenuUITests).
        let titles = ["New email to max.first@example.com", "New email to max.second@example.com",
                      "Edit contact", "Delete contact…"]
        let measured = titles.map { title -> (label: String, runs: [ClosedRange<CGFloat>]) in
            let item = app.menuItems[title]
            guard let cg = item.screenshot().image.cgImage(forProposedRect: nil, context: nil, hints: nil),
                  cg.width > 0 else { return (title, []) }
            return (title, MenuInk.runs(cg, scale: CGFloat(cg.width) / max(item.frame.width, 1)))
        }
        XCTAssertEqual(MenuInk.problems(measured, minRows: titles.count), [], "an icon on every item")
        send.click()
        XCTAssertTrue(element(app, "addressChip.To.max.second@example.com").waitForExistence(timeout: 5))
    }

    /// The menu acts on the right-clicked contact, not the selected one; an
    /// other contact's "Add to contacts" has its icon.
    func testContextMenuDeletesTheRightClickedContactAndAddHasItsIcon() {
        let app = launch()
        let button = app.buttons.matching(identifier: "accountRail.contacts").firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        button.click()
        let maxRow = element(app, "contactsPanel.row.max.first@example.com")
        XCTAssertTrue(maxRow.waitForExistence(timeout: 10))
        maxRow.click()
        let dee = element(app, "contactsPanel.row.dee@example.com")
        XCTAssertTrue(dee.exists)
        dee.rightClick()
        let delete = app.menuItems["Delete contact…"]
        XCTAssertTrue(delete.waitForExistence(timeout: 5))
        delete.click()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(
            format: "label CONTAINS 'Dee Example (dee@example.com) is deleted' OR value CONTAINS 'Dee Example (dee@example.com) is deleted'"))
            .firstMatch.waitForExistence(timeout: 5), "the alert names the right-clicked contact")
        app.buttons.matching(NSPredicate(format: "identifier == 'contactsPanel.deleteCancel' OR title == 'Cancel'"))
            .firstMatch.click()
        XCTAssertFalse(UITestWait.until(2) { !dee.exists }, "Cancel kept the contact")

        element(app, "contactsPanel.row.olive.other@example.com").rightClick()
        let add = app.menuItems["Add to contacts"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        XCTAssertFalse(app.menuItems["Delete contact…"].exists, "Google cannot delete an other contact")
        // An icon on both items, titles in one column.
        let measured = ["New email", "Add to contacts"].map { title -> (label: String, runs: [ClosedRange<CGFloat>]) in
            let item = app.menuItems[title]
            guard let cg = item.screenshot().image.cgImage(forProposedRect: nil, context: nil, hints: nil),
                  cg.width > 0 else { return (title, []) }
            return (title, MenuInk.runs(cg, scale: CGFloat(cg.width) / max(item.frame.width, 1)))
        }
        XCTAssertEqual(MenuInk.problems(measured, minRows: 2), [], "an icon on each item")
        app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])
    }

    /// With the list's keys taken, closing the panel gives the mailbox its
    /// keys back: `e` archives the open conversation's row afterwards.
    func testMailboxKeysWorkAfterThePanelClosedWithTheListFocused() {
        let app = launch()
        app.buttons.matching(identifier: "accountRail.contacts").firstMatch.click()
        let max = element(app, "contactsPanel.row.max.first@example.com")
        XCTAssertTrue(max.waitForExistence(timeout: 10))
        max.click()
        app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])
        XCTAssertTrue(UITestWait.until { !self.element(app, "contactsPanel").exists }, "Esc closed the panel")
        // A stale "the list has the keys" would show once the panel is open again.
        app.buttons.matching(identifier: "accountRail.contacts").firstMatch.click()
        XCTAssertTrue(element(app, "contactsPanel").waitForExistence(timeout: 5), "the panel opened again")
        // The top row: on screen at any window size, so no scroll-to-visible.
        let row = element(app, "threadRow.you@example.com:t1")
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        XCTAssertTrue(UITestWait.until { row.isHittable }, "the row is on screen")
        row.click()
        app.typeKey("e", modifierFlags: [])
        XCTAssertTrue(UITestWait.until { !row.exists }, "e archived the conversation: the mailbox has its keys")
    }

    func testReturnOnTheSelectedRowWritesToItsFirstAddress() {
        let app = launch()
        let button = app.buttons.matching(identifier: "accountRail.contacts").firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        button.click()
        let row = element(app, "contactsPanel.row.max.first@example.com")
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.click()
        XCTAssertTrue(UITestWait.until { row.isSelected }, "the click selected the row")
        app.typeKey(XCUIKeyboardKey.downArrow.rawValue, modifierFlags: [])
        XCTAssertTrue(UITestWait.until { !row.isSelected }, "the down arrow moved the selection")
        app.typeKey(XCUIKeyboardKey.upArrow.rawValue, modifierFlags: [])
        XCTAssertTrue(UITestWait.until { row.isSelected }, "the up arrow moved it back")
        app.typeKey(XCUIKeyboardKey.return.rawValue, modifierFlags: [])
        XCTAssertTrue(element(app, "addressChip.To.max.first@example.com").waitForExistence(timeout: 5))
    }

    /// The avatar acts like the name line: a double click on it, after a click on the second address,
    /// writes to the first address (the click on the name line forgets the remembered one).
    func testDoubleClickOnTheAvatarWritesToTheFirstAddress() {
        let app = launch()
        app.buttons.matching(identifier: "accountRail.contacts").firstMatch.click()
        let name = element(app, "contactsPanel.row.max.first@example.com")
        let second = element(app, "contactsPanel.row.max.first@example.com.address.max.second@example.com")
        XCTAssertTrue(second.waitForExistence(timeout: 10))
        XCTAssertTrue(name.exists)
        second.click()
        let window = app.windows.firstMatch
        let avatar = window.coordinate(withNormalizedOffset: .zero).withOffset(
            CGVector(dx: name.frame.minX - 19 - window.frame.minX, dy: name.frame.minY + 14 - window.frame.minY))
        avatar.doubleClick()
        XCTAssertTrue(element(app, "addressChip.To.max.first@example.com").waitForExistence(timeout: 5),
                      "compose went to the first address")
        XCTAssertFalse(element(app, "addressChip.To.max.second@example.com").exists)
    }

    /// DEC-161: contacts' Google photos in the panel and beside their mail
    /// in the conversation (Sam Saved and Sam Taylor have one in
    /// `ContactsDemo`), initials for the others.
    func testContactPhotosInThePanelAndTheConversation() {
        let app = launch()
        app.buttons.matching(identifier: "accountRail.contacts").firstMatch.click()
        let sam = element(app, "contactsPanel.row.sam.saved@example.com")
        XCTAssertTrue(sam.waitForExistence(timeout: 10))
        // The avatar is decorative (not an element): crop the window to where it sits, left of the name line.
        XCTAssertTrue(UITestWait.until { self.headPixels(app, avatarOf: sam) > 20 }, "Sam Saved's photo in the panel")
        attachScreenshot(app, "contacts-panel-photos")
        element(app, "contactsPanel.close").click()
        XCTAssertTrue(UITestWait.until { !self.element(app, "contactsPanel").exists }, "the panel closed")

        let row = app.descendants(matching: .any).matching(identifier: "threadRow.you@example.com:t11").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.click()
        XCTAssertTrue(app.staticTexts.matching(identifier: "threadSubject").firstMatch.waitForExistence(timeout: 5))
        let message = element(app, "messageRowFrame")
        XCTAssertTrue(message.waitForExistence(timeout: 5))
        XCTAssertTrue(UITestWait.until { self.headPixels(message) > 20 },
                      "Sam Taylor's photo beside his messages")
        attachScreenshot(app, "conversation-contact-photo")
    }

    /// Pixels of the demo portraits' head (`ChatDemo.portrait`): a pale,
    /// warm, barely saturated color no initial disc has.
    private func headPixels(_ element: XCUIElement) -> Int {
        headPixels(NSBitmapImageRep(data: element.screenshot().pngRepresentation))
    }

    /// The same, over the 28 pt avatar beside a row's name line.
    private func headPixels(_ app: XCUIApplication, avatarOf line: XCUIElement) -> Int {
        let window = app.windows.firstMatch
        let shot = window.screenshot()
        guard let rep = NSBitmapImageRep(data: shot.pngRepresentation), window.frame.width > 0 else { return -1 }
        let scale = CGFloat(rep.pixelsWide) / window.frame.width
        let area = CGRect(x: (line.frame.minX - 38 - window.frame.minX) * scale,
                          y: (line.frame.minY - window.frame.minY) * scale, width: 38 * scale, height: 28 * scale)
        guard let cg = rep.cgImage?.cropping(to: area) else { return -1 }
        return headPixels(NSBitmapImageRep(cgImage: cg))
    }

    private func headPixels(_ rep: NSBitmapImageRep?) -> Int {
        guard let rep else { return -1 }
        var count = 0
        for x in stride(from: 0, to: rep.pixelsWide, by: 1) {
            for y in 0..<rep.pixelsHigh {
                guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                if (0.04...0.14).contains(c.hueComponent), (0.08...0.22).contains(c.saturationComponent),
                   c.brightnessComponent > 0.9 { count += 1 }
            }
        }
        return count
    }

    /// A sync that stores nothing says why in the panel (the demo has no
    /// Settings row for Contacts): here Google answers as a project without
    /// the People API.
    func testASyncFailureIsSaidInThePanel() {
        let app = launch(contactsError: true)
        app.buttons.matching(identifier: "accountRail.contacts").firstMatch.click()
        let notice = element(app, "contactsPanel.notice")
        XCTAssertTrue(notice.waitForExistence(timeout: 10), "the empty panel says why")
        let text = (notice.value as? String ?? "") + notice.label
        XCTAssertTrue(text.contains("People API is not enabled"), text)
        XCTAssertFalse(element(app, "contactsPanel.noMatches").exists)
        attachScreenshot(app, "contacts-panel-sync-error")
    }

    func testEscClearsTheSearchThenClosesThePanel() {
        let app = launch()
        let button = app.buttons.matching(identifier: "accountRail.contacts").firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        button.click()
        let search = app.textFields.matching(identifier: "contactsPanel.search").firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.click()
        search.typeText("sam")
        // Esc acts only while the app has the search's focus (`hasFocus`,
        // mirrored by an onChange): press it once the app took the text and
        // the field is the key view (CI, December 2026: both Esc presses
        // were lost on a busy runner).
        XCTAssertTrue(UITestWait.until {
            (search.value as? String) == "sam" && (search.value(forKey: "hasKeyboardFocus") as? Bool) == true
        }, "the search has the text and the focus")
        app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])
        XCTAssertTrue(UITestWait.until { (search.value as? String ?? "").isEmpty }, "first Esc clears the search")
        XCTAssertTrue(element(app, "contactsPanel").exists)
        app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])
        XCTAssertTrue(UITestWait.until { !self.element(app, "contactsPanel").exists }, "second Esc closes it")
    }

    /// DEC-281: the pencil edits a saved contact's name and address, in the
    /// demo's in-memory Google; ⋮ → Delete asks first; an other contact's
    /// "Add to contacts" moves it under Contacts.
    func testEditDeleteAndAddToContacts() {
        let app = launch()
        app.buttons.matching(identifier: "accountRail.contacts").firstMatch.click()
        let edit = element(app, "contactsPanel.row.robin.contact@example.com.edit")
        XCTAssertTrue(edit.waitForExistence(timeout: 10), "a saved contact has the pencil")
        edit.click()
        let family = app.textFields.matching(identifier: "contactsPanel.edit.familyName").firstMatch
        XCTAssertTrue(family.waitForExistence(timeout: 5), "the form opened")
        XCTAssertTrue(UITestWait.until { (family.value as? String) == "Contact" }, "the form shows Google's name")
        replace(family, with: "Edited")
        // Esc with the focus elsewhere in the window (the mail search, in
        // the toolbar: on screen at any window size, never under the
        // panel; a list row can sit below CI's 640-point window) is not the
        // form's: it stays open.
        let mailSearch = app.windows.firstMatch.textFields
            .matching(NSPredicate(format: "placeholderValue == %@", "Search")).firstMatch
        XCTAssertTrue(mailSearch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.windows.firstMatch.frame.contains(CGPoint(x: mailSearch.frame.midX, y: mailSearch.frame.midY)))
        mailSearch.click()
        XCTAssertTrue(UITestWait.until { (mailSearch.value(forKey: "hasKeyboardFocus") as? Bool) == true },
                      "the focus left the form")
        app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])
        XCTAssertFalse(UITestWait.until(2) { !family.exists }, "Esc elsewhere left the form open")
        // Esc in a field of the form asks before the change goes, then
        // closes it without saving.
        family.click()
        XCTAssertTrue(UITestWait.until { (family.value(forKey: "hasKeyboardFocus") as? Bool) == true })
        app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])
        let discard = app.buttons.matching(NSPredicate(format: "identifier == %@ OR title == %@",
                                                       "contactsPanel.discardConfirm", "Discard")).firstMatch
        XCTAssertTrue(discard.waitForExistence(timeout: 5), "Discard unsaved changes? asks first")
        discard.click()
        XCTAssertTrue(UITestWait.until { !family.exists }, "Esc closed the form")
        XCTAssertTrue(element(app, "contactsPanel.row.robin.contact@example.com").exists, "nothing saved")
        // The panel has the focus again: a second Esc closes it.
        let search = app.textFields.matching(identifier: "contactsPanel.search").firstMatch
        XCTAssertTrue(UITestWait.until { (search.value(forKey: "hasKeyboardFocus") as? Bool) == true },
                      "the search has the focus back")
        app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])
        XCTAssertTrue(UITestWait.until { !self.element(app, "contactsPanel").exists }, "second Esc closed the panel")
        app.buttons.matching(identifier: "accountRail.contacts").firstMatch.click()
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        edit.click()
        XCTAssertTrue(family.waitForExistence(timeout: 5))
        XCTAssertTrue(UITestWait.until { (family.value as? String) == "Contact" })
        replace(family, with: "Edited")
        replace(app.textFields.matching(identifier: "contactsPanel.edit.email.0").firstMatch,
                with: "robin.edited@example.com")
        attachScreenshot(app, "contacts-edit-form")
        element(app, "contactsPanel.edit.save").click()
        let edited = element(app, "contactsPanel.row.robin.edited@example.com")
        XCTAssertTrue(edited.waitForExistence(timeout: 5), "the new address is listed")
        XCTAssertTrue(edited.label.contains("Robin Edited"), edited.label)
        XCTAssertFalse(element(app, "contactsPanel.row.robin.contact@example.com").exists)
        attachScreenshot(app, "contacts-edited")

        let more = element(app, "contactsPanel.row.dee@example.com.more")
        more.click()
        // The row's menu, not the menu bar's Edit → Delete.
        let delete = more.menuItems["Delete"].firstMatch
        XCTAssertTrue(delete.waitForExistence(timeout: 5))
        delete.click()
        let confirm = app.buttons.matching(NSPredicate(format: "identifier == %@ OR title == %@",
                                                       "contactsPanel.deleteConfirm", "Delete")).firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "Delete this contact? asks first")
        XCTAssertTrue(app.staticTexts["Delete this contact?"].exists)
        // A stray Return deletes nothing (as Gmail's confirmations): the
        // alert has no default button and stays.
        app.typeKey(XCUIKeyboardKey.return.rawValue, modifierFlags: [])
        XCTAssertFalse(UITestWait.until(2) { !confirm.exists }, "Return left the confirmation open")
        XCTAssertTrue(element(app, "contactsPanel.row.dee@example.com").exists, "Return did not delete")
        attachScreenshot(app, "contacts-delete-confirm")
        confirm.click()
        XCTAssertTrue(UITestWait.until { !self.element(app, "contactsPanel.row.dee@example.com").exists },
                      "the deleted contact went")

        let add = element(app, "contactsPanel.row.olive.other@example.com.addToContacts")
        XCTAssertTrue(add.exists)
        add.click()
        XCTAssertTrue(element(app, "contactsPanel.row.olive.other@example.com.edit").waitForExistence(timeout: 5),
                      "Olive is a saved contact now")
        let olive = element(app, "contactsPanel.row.olive.other@example.com")
        XCTAssertLessThan(olive.frame.minY, element(app, "contactsPanel.section.Other contacts").frame.minY,
                          "listed under Contacts")
        attachScreenshot(app, "contacts-added")
    }

    private func replace(_ field: XCUIElement, with text: String) {
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.click()
        field.typeKey("a", modifierFlags: .command)
        field.typeText(text)
        XCTAssertTrue(UITestWait.until { (field.value as? String) == text }, "typed \(text)")
    }
}
