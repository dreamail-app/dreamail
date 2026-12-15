# fix/meeting-title

## docs/piano-sviluppo.md: Prove

- ☐ **C-442** Titolo di Help me schedule (branch `fix/meeting-title`, DEC-252): nell'inbox demo, con Calendar acceso, il proprietario risponde a una mail e apre "⋮" → Help me schedule; il titolo della finestra è un campo modificabile che propone "Meeting <Cognome>" del destinatario (con più destinatari i cognomi separati da virgole, al massimo tre e poi "+N"; senza destinatari l'oggetto senza "Re:", altrimenti "Meeting"). Scrive un altro titolo, propone gli orari, salva la bozza e la riapre: il titolo resta; un orario della scheda apre Google Calendar con quel titolo. Svuotato il campo, la proposta usa di nuovo il titolo predefinito.

## CHANGELOG.md: Unreleased

- **Help me schedule: the event title can be edited, and its default names
  the recipients.** The window's heading is an "Add title" field; it starts
  as "Meeting <Surname>" of the To recipients (or the subject, or
  "Meeting"), never the sender's own name, and the title goes into each
  time's Google Calendar link and stays with the draft.

## docs/registro-decisioni.md: Decisioni

| DEC-252 | **Help me schedule: titolo modificabile, predefinito dai destinatari** | Modifica il titolo "Meeting with <mittente>" di DEC-188 e DEC-189 (segnalazione del proprietario: nel suo calendario l'evento era una riunione con sé stesso, senza informazioni). L'intestazione della finestra è un campo "Add title" come in Google Calendar; il predefinito è "Meeting <Cognome>" dei destinatari in A (ultima parola del nome visualizzato, altrimenti la parte locale dell'indirizzo; al massimo tre cognomi, poi "+N"; mai l'organizzatore), senza destinatari l'oggetto senza "Re:"/"Fwd:", altrimenti "Meeting". Un titolo vuoto torna al predefinito. Il titolo va nel link di Google Calendar e nel blocco della bozza (riga `title`, senza a capo né caratteri di controllo); un blocco scritto prima, senza titolo, resta valido e usa ancora "Meeting with <mittente>". Motivo: il titolo di Gmail descrive il mittente, utile solo a chi riceve; chi invia salva lo stesso evento e deve capire con chi è. |

## docs/registro-decisioni.md: Versioni

| 2026-12-15 | **1.74** | Aggiunta DEC-252: titolo modificabile in Help me schedule, predefinito dai destinatari (modifica DEC-188, DEC-189). |
