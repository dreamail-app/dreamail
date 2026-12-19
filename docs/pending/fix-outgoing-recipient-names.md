# fix/outgoing-recipient-names

## docs/piano-sviluppo.md: Prove

- ☐ **C-492** Destinatario con virgolette o commento non chiusi (branch `fix/outgoing-recipient-names`): in un nuovo messaggio incollare `<a@example.com> (()` nel campo To, poi aggiungere `b@example.com (b)`. Il primo chip è rosso, il secondo no; Send rifiuta il messaggio con il messaggio di Gmail sull'indirizzo `<a@example.com> (()`. Lo stesso per `"Anna <a@example.com>` (virgolette non chiuse). Tolti i chip rossi, il messaggio parte e arriva a `b@example.com`. Salvando la bozza con il chip rosso `"Anna` accanto a un contatto salvato come "Cognome, Nome", la bozza riaperta ha ancora il contatto come chip valido.
- ☐ **C-493** Nomi dei destinatari nelle intestazioni in uscita (branch `fix/outgoing-recipient-names`, DEC-290): con un account di prova, inviare un messaggio a tre contatti Google salvati: uno con nome semplice, uno con nome accentato (ad esempio "José Pérez") e uno salvato come "Cognome, Nome", più un indirizzo senza nome noto in Cc. Nella posta ricevuta (Gmail web, "Mostra originale") To mostra `Nome Cognome <indirizzo>`, il nome accentato codificato (RFC 2047) e mostrato correttamente, `"Cognome, Nome" <indirizzo>`; il Cc mostra l'indirizzo semplice. Tutti ricevono il messaggio. Lo stesso con una bozza salvata (riaperta: stessi chip di prima), un invio programmato, un invio annullato e rimandato, e l'invio da un indirizzo esterno con il suo server SMTP. Un chip incollato come `Altro Nome <indirizzo>` mantiene il suo nome.

## CHANGELOG.md: Unreleased

- **A recipient with an unclosed quote or bracket is refused.** A pasted
  recipient such as `<a@example.com> (()` now shows as a red chip and Send
  refuses it, as Gmail does. Before, it was accepted and could hide the
  recipient after it, who then did not get the message.
- **A sender address hidden in a quoted name or a comment is ignored.** A
  malformed From such as `"x" (<boss@example.com>)` no longer reads as
  `boss@example.com` for blocking, VIP, remote images or OpenPGP sender
  checks: an address inside quotes or a comment is never the sender, and a
  From with several angle addresses names none of them (a reply to it is
  not addressed to any of them, so an added mailbox gets no copy).
- **Sent mail carries the recipients' names.** As in Gmail, To, Cc and Bcc
  now read `First Last <address>` with the name the chip shows (the saved
  Google contact's, else the one the person gave themselves or you wrote in
  earlier mail; never one a stranger wrote, or one from mail that failed
  Gmail's sender check), quoted or encoded as needed. Drafts keep the names
  too. A name that cannot be written safely is left out.

## docs/registro-decisioni.md: Decisioni

| DEC-290 | **Nomi dei destinatari nelle intestazioni To, Cc e Bcc in uscita, come Gmail** Ogni destinatario senza un nome proprio va nell'intestazione con il nome che mostra il suo chip (DEC-287): quello del contatto Google salvato (prima quello dell'account del campo), poi quello ricavato dalle intestazioni della posta, solo se è il nome che l'indirizzo dà a sé stesso nel suo From o quello scritto dall'utente (posta inviata), mai quello che un estraneo scrive nel suo To o Cc né quello di un From il cui controllo DMARC di Gmail non è superato (`senderAuth` falso, From falsificabile); un From senza verdetto (messaggi precedenti alla v29) vale come prima; i nomi esclusi restano suggerimenti di completamento; nessun nome noto, l'indirizzo semplice. Il chip mostra lo stesso nome. Un chip che ha già un nome (incollato come `Nome <indirizzo>` o `indirizzo (Nome)`) lo mantiene. Il nome è cercato quando il messaggio è costruito (invio, invio programmato al momento dell'invio, invio annullato, bozze Gmail e Outbox, invio firmato o cifrato, invio da un indirizzo esterno via SMTP); va solo nel testo dell'intestazione. La busta SMTP rilegge gli indirizzi da quel testo con `AddressHeader.entries`, lo stesso parser con cui ogni nome è verificato prima di essere scritto: i due devono restare lo stesso. Le ricerche per indirizzo (chiavi PGP, destinatari esterni, mittenti bloccati, `DraftRecipients`) leggono i chip, senza nomi. Una lista con virgolette o commenti non chiusi (il chip rosso di una bozza) resta senza nomi. Scrittura: RFC 5322 con virgolette quando il nome ha caratteri speciali, RFC 2047 quando non è ASCII; un nome ASCII che contiene `=?` va tra virgolette, perché un lettore non lo decodifichi come parola codificata. Un nome è lasciato fuori (indirizzo semplice) quando ha caratteri di controllo o di formato (CR, LF, NUL, marcatori bidi), supera i 200 byte (un nome tra virgolette non va a capo: la riga resta sotto i 998 byte) o quando il destinatario che ne risulta, riletto come scritto e come inviato, non è esattamente quell'indirizzo. Sostituisce l'ultima frase di DEC-287 ("Le intestazioni To e Cc in uscita restano con il solo indirizzo"). | Richiesta del proprietario del 2026-12-19: Gmail scrive nelle intestazioni il nome che mostra nel chip, DreaMail il solo indirizzo. I nomi vengono anche dalla posta in arrivo, scritta da chiunque: le regole su quali nomi rifiutare non le detta Gmail. |

## docs/registro-decisioni.md: Versioni

| 2026-12-19 | **2.12** | Aggiunta DEC-290: i destinatari vanno nelle intestazioni To, Cc e Bcc con il nome che mostra il loro chip; nomi non scrivibili in sicurezza lasciati fuori. |
