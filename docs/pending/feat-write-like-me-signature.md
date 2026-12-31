# feat/write-like-me-signature

## docs/piano-sviluppo.md: Stato

| — | `feat/write-like-me-signature` | — | Unito (livello standard): la descrizione delle abitudini per un modello ospitato dice anche come l'utente si firma, con il solo nome "Send as" dell'account (#697, DEC-333). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-560** Nome sotto la chiusura (branch `feat/write-like-me-signature`, #697, DEC-333), con un nome in "Send as" e un modello ospitato per Drafts: (1) Settings → AI → "See what is sent…", con l'indirizzo di una persona a cui hai scritto almeno due volte firmando nello stesso modo, mostra "Name under the closing" con il tuo nome o il tuo nome completo, scritto come in "Send as"; "none" se di solito non ti firmi, o se la firma predefinita dell'account contiene già il nome; nessuna riga se ti firmi con un soprannome o se "Send as" è vuoto; (2) Help me write alla stessa persona si firma così, e con la firma di DreaMail nella bozza il nome non compare due volte.

## CHANGELOG.md: Unreleased

- **AI signs as you do.** The description of your habits for a hosted model now
  also says which name you put under the closing: first name, full name or
  none. It goes with Help me write and with writing suggestions. The name is the account's "Send as" name, never text from your mail; a
  nickname, a title or a company is not sent. "See what is sent…" shows the
  line (#697).

## docs/registro-decisioni.md: Decisioni

| DEC-333 | **La descrizione delle abitudini dice anche come l'utente si firma, con il nome dell'account** (modifica DEC-330) | Decisione del proprietario (30 dicembre 2026, #697): accetta che un modello ospitato riceva il nome mittente dell'account ("Send as"), perché senza la riga il modello prendeva il nome dall'indirizzo. La riga vale per Help me write e per i suggerimenti di scrittura. **Riga**: "Name under the closing" con il nome, i nomi se sono più di uno, il nome completo, oppure "none". Il testo viene solo dal nome mittente, ripulito (una riga, al massimo 100 caratteri, senza caratteri di controllo, bidirezionali o invisibili, e senza ", < e >). I messaggi precedenti decidono solo quale forma: servono almeno due messaggi e la maggioranza di quelli in cui la firma si riconosce; per "none" la maggioranza di tutti i messaggi, perché un soprannome non si riconosce ma non vuol dire "nessuna firma". Se il nome non è scritto a mano conta quello della firma con delimitatore, anche sotto una citazione con ">"; mai quella di una citazione senza segni, di un inoltro o di un messaggio allegato. Una firma che non dice il nome da solo ("Dott.ssa …", solo l'azienda) è sconosciuta: nel dubbio nessuna riga, non "none". Soprannome, iniziale, solo cognome, titolo, azienda e telefono non contano e non si inviano. Nome mittente vuoto o voti insufficienti: nessuna riga. **Cognome prima**: "Rossi, Mario" vale "Mario Rossi"; "Rossi Mario" si riconosce dai nomi italiani più comuni, e l'ordine è quello con cui l'utente si firma; con più virgole ("Rossi, Mario, Azienda") nessuna riga. **Firma di DreaMail**: resta sotto il testo come prima; se contiene già il nome (o il nome completo, quando la forma è sconosciuta), la riga dice "none". **Alias**: scrivendo da un indirizzo diverso da quello dell'account la riga manca, perché un alias può avere un altro nome. I modelli su questo Mac non cambiano. **Limiti**: un secondo nome fuori dall'elenco dei nomi comuni non si riconosce; una firma senza delimitatore nei messaggi precedenti vale come nome scritto a mano; di un messaggio solo HTML non si legge la firma sotto la citazione; una citazione costruita apposta può ancora passare per la firma dell'utente subito sotto una citazione con ">", ma può solo scegliere una forma del nome dell'utente. "See what is sent…" mostra un messaggio nuovo: una risposta può avere un'altra firma predefinita, e la finestra lo dice. | Copiare la firma dai messaggi è stato scartato: può contenere soprannomi, titoli, aziende e telefoni. |

## docs/registro-decisioni.md: Versioni

| 2026-12-30 | **2.56** | Aggiunta DEC-333 (modifica DEC-330): la descrizione delle abitudini dice anche come l'utente si firma, con il nome dell'account. |
