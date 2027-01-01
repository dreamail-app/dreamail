# fix/chat-two-windows

## docs/piano-sviluppo.md: Stato

| — | `fix/chat-two-windows` | — | Unito (livello standard): con Chat in due finestre principali, le finestre dividevano un solo stato. Chiusa una, nell'altra i tasti singoli premuti in Chat potevano agire sulla posta e un messaggio della conversazione in vista suonava; una finestra in fondo alla conversazione faceva segnare letto un messaggio che nell'altra, davanti, era sotto la parte visibile. Ora ogni finestra ha la sua scheda: il fuoco è della scheda in cui si scrive, e un messaggio nuovo si segna letto quando la fine è in vista nella finestra davanti, anche appena ci si passa. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-573** Chat in due finestre (branch `fix/chat-two-windows`): aprire due finestre principali con Chat e la stessa conversazione, poi chiuderne una. Nell'altra, con il fuoco nell'elenco o nella conversazione di Chat, premere tasti singoli della posta (ad esempio `e` e `#`): la posta non cambia; Esc nel campo di scrittura lascia il campo, un secondo Esc chiude Chat. Farsi mandare un messaggio nella conversazione in vista: nessun suono. Con due finestre aperte, scorrere verso l'alto in quella davanti e lasciare l'altra in fondo, poi farsi mandare un messaggio: resta non letto, anche sul telefono; passando all'altra finestra, dopo circa un secondo è letto. Con il fuoco nell'elenco di Chat di una finestra, i tasti singoli nella posta dell'altra funzionano.

## CHANGELOG.md: Unreleased

- **Google Chat in two windows.** After you close one of two windows showing
  Chat, keys pressed in the other one's Chat no longer act on your mail, and
  the conversation in front of you no longer makes a sound. A new message is
  marked as read when the window in front shows the end of the conversation.
