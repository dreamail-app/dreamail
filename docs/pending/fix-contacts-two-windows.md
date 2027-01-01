# fix/contacts-two-windows

## docs/piano-sviluppo.md: Stato

| — | `fix/contacts-two-windows` | — | Unito (livello standard): con i contatti aperti in due finestre principali, il pannello ricordava una sola finestra e un solo fuoco. Chiusa una, nell'elenco dei contatti dell'altra i tasti singoli (ad esempio `#`) potevano agire sulla posta selezionata ed Esc non funzionava più. Ora ogni finestra ha la sua scheda, come Chat. Aperto il pannello, la ricerca prende il fuoco solo nella finestra in cui si è; chiusa una modifica, lo riprende solo nella finestra in cui la si scriveva. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-574** Contatti in due finestre (branch `fix/contacts-two-windows`): con due finestre principali aperte, aprire i contatti dalla prima: il cursore è nella sua ricerca, e nella seconda un tasto singolo della posta agisce sulla posta. Chiudere la seconda; nella prima fare clic su un contatto dell'elenco e premere `e` e `#`: la posta non cambia. Esc chiude il pannello. Con due finestre aperte, scrivere in "Edit contact" nella prima, passare alla seconda con un clic sulla barra del titolo e premere Esc: la modifica resta aperta con il testo scritto. Tornare alla prima e premere Esc: la modifica si chiude e il cursore è nella ricerca. Con una finestra sola: aprire il pannello con ⌥⌘P dà il fuoco alla ricerca, Esc la svuota e poi chiude il pannello.

## CHANGELOG.md: Unreleased

- **Contacts in two windows.** After you close one of two windows showing the
  Contacts panel, keys pressed in the other one's contact list no longer act
  on your mail, and Esc works there again. Esc pressed in one window no longer
  closes a contact you are editing in the other.
