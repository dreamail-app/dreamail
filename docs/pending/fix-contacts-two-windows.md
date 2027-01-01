# fix/contacts-two-windows

## docs/piano-sviluppo.md: Stato

| — | `fix/contacts-two-windows` | — | Unito (livello standard): nell'elenco dei contatti i tasti scritti con ⌥ erano della posta: con il layout italiano `#` (⌥à) spostava nel Cestino la conversazione selezionata, anche con una finestra sola. Ora restano all'elenco. Con i contatti aperti in due finestre principali, il pannello ricordava una sola finestra e un solo fuoco. Chiusa una, nell'elenco dei contatti dell'altra i tasti singoli (ad esempio `#`) potevano agire sulla posta selezionata ed Esc non funzionava più. Ora ogni finestra ha la sua scheda, come Chat. Aperto il pannello, la ricerca prende il fuoco solo nella finestra in cui si è; chiusa una modifica, lo riprende solo nella finestra in cui la si scriveva. "Edit contact" dà il fuoco al suo primo campo solo nella finestra in cui la si è scelta e solo se, mentre Google risponde, il fuoco non è stato spostato; intanto i tasti non sono della posta. Se la lettura non riesce, la modifica si chiude, l'errore è sopra l'elenco e il cursore torna nella ricerca. Una seconda risposta di Google non cancella più ciò che si è scritto; Invio in un campo della posta non salva il contatto aperto; togliere l'indirizzo in cui si scrive porta al primo campo; chiudere il pannello, aprire Chat, Esc e "Cancel" con una modifica non salvata chiedono conferma, come Calendar, e la domanda sparisce con la sua modifica (ad esempio cambiando account); Chat si apre solo dopo la risposta; la modifica e la conferma di cancellazione di un account scollegato o rimosso si chiudono. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-574** Contatti: tasti, modifica e due finestre (branch `fix/contacts-two-windows`). Con il layout italiano e una conversazione selezionata, fare clic su un contatto dell'elenco e premere `#` (⌥à) e `[` (⌥è): la posta non cambia; ⌥⌘P chiude il pannello. Con una rete lenta, scegliere "Edit contact" e premere subito `#`: la posta non cambia, e quando il contatto arriva il cursore è in "First name"; ripetere facendo clic nella ricerca della posta mentre carica: il cursore resta lì. Senza rete, scegliere "Edit contact" e poi premere `#`: la modifica si chiude, l'errore è sopra l'elenco, `#` finisce nella ricerca dei contatti e la posta non cambia. Con una modifica aperta, scrivere un indirizzo in "To" di un nuovo messaggio e premere Invio: il contatto non si salva; Invio in un campo della modifica la salva. Togliere con il meno l'indirizzo in cui si scrive: il cursore va in "First name". Cambiare un campo e premere ⌥⌘P, poi ripetere aprendo Chat: viene chiesto "Discard unsaved changes?"; "Cancel" lascia la modifica com'era, e Chat si apre solo dopo "Discard". Lo stesso con Esc e con "Cancel" nella modifica: chiedono solo se qualcosa è cambiato, e dopo "Discard" il cursore è nella ricerca. Con due account, lasciare la domanda aperta e cambiare account dal menu del Dock (o da una notifica): la domanda sparisce, e tornando al primo account la modifica è come prima. In "All accounts", con la modifica di un contatto aperta, scollegare i contatti di quell'account: la modifica si chiude. Con due finestre principali aperte, aprire i contatti dalla prima: il cursore è nella sua ricerca, e nella seconda un tasto singolo della posta agisce sulla posta. Chiudere la seconda; nella prima fare clic su un contatto dell'elenco e premere `e` e `#`: la posta non cambia. Esc chiude il pannello. Con due finestre aperte, scrivere in "Edit contact" nella prima, passare alla seconda con un clic sulla barra del titolo e premere Esc: la modifica resta aperta con il testo scritto. Tornare alla prima, premere Esc e scegliere "Discard": la modifica si chiude e il cursore è nella ricerca. Con una finestra sola: aprire il pannello con ⌥⌘P dà il fuoco alla ricerca, Esc la svuota e poi chiude il pannello.

## CHANGELOG.md: Unreleased

- **Contacts: `#` no longer moves your mail to Trash.** On keyboards where `#`
  or `[` needs Option, such as the Italian one, typing it in the contact list
  acted on the selected conversation.
- **Edit contact keeps to itself.** A contact that Google is slow to send no
  longer takes the cursor from where you went on, and keys typed meanwhile do
  not act on your mail. If Google cannot be reached, the error shows above the
  list. Return in a mail field no longer saves the open
  contact. Esc, Cancel, closing the panel and opening Chat ask before they
  discard your changes. The form closes when its account is disconnected or removed.
- **Contacts in two windows.** After you close one of two windows showing the
  Contacts panel, keys pressed in the other one's contact list no longer act
  on your mail, and Esc works there again. Esc pressed in one window no longer
  closes a contact you are editing in the other.
