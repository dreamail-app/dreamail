# fix/chat-two-windows

## docs/piano-sviluppo.md: Stato

| — | `fix/chat-two-windows` | — | Unito (livello standard): con Chat in due finestre principali, le finestre dividevano un solo stato. Chiusa una, nell'altra i tasti singoli premuti in Chat potevano agire sulla posta e un messaggio della conversazione in vista suonava; una finestra in fondo alla conversazione faceva segnare letto un messaggio che nell'altra, davanti, era sotto la parte visibile. Ora ogni finestra ha la sua scheda: il fuoco è della scheda in cui si scrive, e un messaggio nuovo si segna letto quando la fine è in vista nella finestra davanti, anche appena ci si passa. "Reply" e la modifica di un messaggio danno il fuoco solo alla finestra in cui si è, e un campo di Chat che sparisce mentre ci si scrive (account rifiutato, spazio lasciato) lascia il fuoco alla scheda: prima le lettere seguenti diventavano tasti della posta. Salvata o annullata una modifica, il fuoco va al campo di scrittura; una modifica rifiutata si riapre con il suo testo e prende il fuoco solo se si è ancora in Chat e non si sta già scrivendo il messaggio dopo. Una piccola vista della posta dietro la scheda non conta più come Chat. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-573** Chat in due finestre (branch `fix/chat-two-windows`): aprire due finestre principali con Chat e la stessa conversazione, poi chiuderne una. Nell'altra, con il fuoco nell'elenco o nella conversazione di Chat, premere tasti singoli della posta (ad esempio `e` e `#`): la posta non cambia; Esc nel campo di scrittura lascia il campo, un secondo Esc chiude Chat. Farsi mandare un messaggio nella conversazione in vista: nessun suono. Con due finestre aperte, scorrere verso l'alto in quella davanti e lasciare l'altra in fondo, poi farsi mandare un messaggio: resta non letto, anche sul telefono; passando all'altra finestra, dopo circa un secondo è letto. Con il fuoco nell'elenco di Chat di una finestra, i tasti singoli nella posta dell'altra funzionano. Con due finestre aperte, scegliere "Reply" e poi "Edit" su un messaggio in una, passare all'altra con un clic sulla barra del titolo e premere un tasto della posta: agisce sulla posta e non finisce nella bozza di Chat. Chiudere la seconda mentre si scrive in Chat nella prima: ⌘V di un'immagine la allega ancora. Con una finestra sola, salvare una modifica con Invio e scrivere subito: il testo va nel campo di scrittura di Chat e la posta non cambia; lo stesso con "Cancel" ed Esc. Senza rete, salvare una modifica e fare subito clic su una mail: la modifica si riapre con il testo e l'avviso, e i tasti restano della posta; ripetere scrivendo subito il messaggio dopo: il cursore resta nel campo di scrittura.

## CHANGELOG.md: Unreleased

- **Google Chat in two windows.** After you close one of two windows showing
  Chat, keys pressed in the other one's Chat no longer act on your mail, and
  the conversation in front of you no longer makes a sound. A new message is
  marked as read when the window in front shows the end of the conversation.
- **Google Chat: after an edit, type the next message.** Saving or cancelling
  an edit puts the cursor back in the message box. If Google refuses the edit,
  it opens again with your text, without taking you away from your mail or from
  a message you are typing.
