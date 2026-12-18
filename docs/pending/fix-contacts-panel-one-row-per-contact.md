# fix/contacts-panel-one-row-per-contact

## docs/piano-sviluppo.md: Stato

| — | `fix/contacts-panel-one-row-per-contact` | — | Unito (livello standard): pannello Contatti, una riga per contatto con tutti i suoi indirizzi, come Google Contacts. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-484** Pannello Contatti: un contatto con due indirizzi è una sola riga con entrambi gli indirizzi; un clic seleziona; doppio clic su un indirizzo scrive a quello, sulla riga al primo, come Invio; il menu contestuale ha un "New email" per indirizzo e Edit/Delete contact o Add to contacts; chiudere il pannello con la lista a fuoco (clic su una riga, Esc), riaprire il pannello, cliccare una conversazione e premere `e`: archivia (le scorciatoie della casella funzionano) con due account connessi, in "All accounts", un contatto salvato in entrambi sono due righe, ciascuna con il suo account, e Edit mostra l'account (branch `fix/contacts-panel-one-row-per-contact`).

## CHANGELOG.md: Unreleased

- **Contacts panel: one row per contact.** A contact with several addresses
  is one row, as in Google Contacts: the name, then each address below it.
  A click selects it; a double click on an address, or on the row, starts a
  new message to that address or to the first one (Google's order), and so
  does Return. The right-click menu has "New email" (to each address when
  there are several), then Edit contact and Delete contact… (saved) or Add to contacts
  (other). Search matches the name or any
  address. With several accounts, each row and the Edit form name the
  contact's account.
