# Accessibility

What works in DreaMail with the keyboard alone and with VoiceOver, what does
not yet, and how to report a problem.

## How this was checked

- **Keyboard.** `Tests/DreaMailUITests/KeyboardAccessibilityUITests.swift`
  drives the demo inbox with the keyboard only and runs in CI on every pull
  request. It also checks that keyboard focus is visible (see below).
- **VoiceOver.** No one has run VoiceOver interactively for this document
  yet. The VoiceOver notes below come from the accessibility tree that
  VoiceOver reads (element roles, labels, values and actions, as XCUITest
  sees them in the demo inbox) and from the code. An accessibility tree
  that looks right does not prove that VoiceOver reads it well. A real
  VoiceOver pass is manual check C-367 in `docs/piano-sviluppo.md`.

Last checked: December 2026, DreaMail 0.11, macOS 27.

## Keyboard

DreaMail uses Gmail's single-key shortcuts. They are on by default: unlike
Gmail on the web, there is no "Keyboard shortcuts on" setting. Press `?` for
the full list. You can change the keys in Settings → Keyboard shortcuts.
A key does nothing while you type in a text field. As in Gmail, the
shortcut is the character you type: where it needs ⌥ on your keyboard
layout (`#` is ⌥à on the Italian one), the ⌥ chord works.

| Task | Keys | Tested |
|---|---|---|
| Next / previous conversation | `j` / `k`, ↓ / ↑ | yes |
| Open the conversation | `o`, Return, Space | `o`, Return |
| Back to the list | `u`, Esc | `u` |
| Archive | `e` | yes |
| Delete | `#` | yes |
| Reply / reply all / forward | `r` / `a` / `f` | yes |
| New message | `c`, ⌘N | `c` |
| Send | ⌘Return | yes |
| Search | `/` | yes |
| Go to Inbox, Starred, Sent, Drafts… | `g` then `i`, `s`, `t`, `d`… | `g i`, `g s` |
| Next / previous message in a conversation | `n` / `p` | yes (`ConversationKeysUITests`) |
| Any command or mailbox by name | ⌘K | no |
| Undo | `z`, ⌘Z | ⌘Z (`TrashUndoUITests`) |

### Tab

Without the macOS setting "Keyboard navigation" (System Settings →
Keyboard), Tab moves between text fields and lists only:

- Main window: the conversation list, the sidebar (when it is shown) and
  the search field. Tab and ⇧Tab cycle through them.
- New message: From, To, Subject and the message body. Tab in the body
  types a tab character. ⇧Tab goes back to Subject, as in Gmail.

With "Keyboard navigation" on, Tab also reaches most buttons. The tests do
not cover this, because a test cannot turn that system setting on (manual
check C-368).

### Visible focus

A control with keyboard focus must look different. XCUITest cannot see a
focus ring, so the test compares pixels. It takes the window's pixels
around a control while the focus is elsewhere, then again while the
control has the keyboard focus (`hasKeyboardFocus`). The two must clearly
differ. The caret is held steady (no blink) so that the screenshots are
stable. The test checks these controls:

| Control | What shows the focus |
|---|---|
| Search field | A border in the accent colour, and the box grows |
| From | A border in the accent colour |
| To, Subject, message body | The text caret only (no ring, as in Gmail) |
| Conversation list, sidebar | Nothing: see "Known gaps" |

We chose a pixel comparison over a focus flag that the app reports to the
tests. A flag shows only that the app thinks it draws a ring. Pixels show
that something on the screen changed.

## VoiceOver

These parts expose usable roles and labels:

- **Account rail.** Each account is a button named "Name, address", with
  its unread count as the value. Contacts, Chat, Settings and "Add Google
  Account" are named buttons.
- **Sidebar.** Mailboxes and labels are named rows, with the unread count
  as the value. In the narrow layout, the icon strip has the same names.
- **Conversation list.** Each row is one element that VoiceOver reads as
  read or unread, the sender, the subject, the message count, then
  attachment, starred, important and reminder, and the date. The hover
  buttons are actions on the row (VO-⌘-Space): Archive (or Move to Inbox),
  Delete, Star, Mark as important, Snooze, Mark as read or unread.
- **Reading pane.** A collapsed message is a button named "Open message
  from Name". The header buttons are named: Star this message, Add
  reaction, Reply, More. So are the label chips ("Search label Research",
  "Remove label Research"). Reply and Forward under the message are named
  buttons. A plain-text body is static text. An HTML body is a web area
  that VoiceOver can read.
- **Compose.** To, Cc and Bcc are text fields. A recipient is a chip with
  its address, and the chips can be removed. From is a button whose value
  is the sending address. Subject and the body are named "Subject" and
  "Message body".
- **Toolbar.** The buttons are named after their action (Show Sidebar,
  Hide Reading Pane, Focus Conversation, Previous, Next, Ask AI, Calendar).

## Known gaps

- **The list and the sidebar do not show which one has the focus.** Their
  selected row keeps the accent colour whether or not it has the keyboard
  focus (decisions DEC-077 and DEC-082 in `docs/registro-decisioni.md`:
  the accent means "open", and the focus bar was removed). When both show
  a selected row, nothing on screen tells where the arrow keys and Tab are.
  The test checks only that Tab reaches them. Changing this means
  revisiting those decisions.
- **Toolbar and reading-pane buttons need "Keyboard navigation".** Without
  that macOS setting, Tab does not reach them. Each one has a key or a menu
  command (see the table above, `?` and ⌘K). Previous, Next, "Back to
  inbox" and "Exit Focus" never take the focus. Their keys are `k`, `j`
  and Esc.
- **No list focus at launch.** When the window opens, no control has the
  keyboard focus. The single keys work anyway, but VoiceOver and the
  arrow keys of a focused list start only after the first Tab or click.
- **Arrow keys always drive the conversation list.** ↑ / ↓ move in the
  list and ← / → hide or show the sidebar, even when the sidebar has the
  focus. To change mailbox from the keyboard, use `g` and a letter, ⌘1…⌘9
  (accounts) or ⌘K.
- **Tab in the message body types a tab.** Gmail moves the focus to Send
  instead. Here ⌘Return sends and Esc closes the message.
- **Rows that only respond to a click.** These rows react to a click or a
  double click but are not buttons, so VoiceOver cannot activate them:
  the rows of the Outbox and of the encrypted drafts (open with a double
  click), the files of the Drive pickers, and the events of the calendar
  grid. The label picker's rows work from the keyboard (↑ / ↓, Return),
  but VoiceOver does not read them as buttons.
- **Not yet reviewed with the tree or the code:** Settings, the Calendar,
  Chat, Contacts and Ask AI panels, and the onboarding window.

## Report a problem

Open an issue at <https://github.com/dreamail-app/dreamail/issues> with the
`accessibility` label. Please include:

- your macOS version and the DreaMail version (DreaMail → About);
- whether you use VoiceOver, "Keyboard navigation", Full Keyboard Access
  or another assistive tool, and your keyboard layout;
- the steps, what you expected and what happened. With VoiceOver, also
  give what it said.

The demo inbox (`make demo`) shows the problem without your own mail. Use
it for screenshots.
