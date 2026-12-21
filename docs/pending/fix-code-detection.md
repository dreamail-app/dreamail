# fix/code-detection

## docs/piano-sviluppo.md: Stato

| — | `fix/code-detection` | — | Unito (livello standard): segnalazione del proprietario del 21/12/2026, il codice di una mail "New login" con il codice dopo una frase lunga ("… finish logging in. 482915") non era riconosciuto: ora sì, senza nuovi falsi positivi vicino alle parole di accesso (DEC-294). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-496** Codice di una mail di nuovo accesso nella pillola (branch `fix/code-detection`, DEC-294): con un account di prova e lo stile Notch, inviarsi da un altro account una mail con oggetto "New login attempt from Safari on macOS" e testo "Alex, we noticed a login attempt from a new device. Use the security code below to confirm it's you and finish logging in." seguito su una riga a sé da un codice di 6 cifre e poi da "This code expires after 20 minutes." La pillola mostra il codice con Copy code (o "Code copied" con la copia automatica), e il menu della barra dei menu lo offre. Una mail senza codice con "Order 48219371 shipped. Track it by logging in" non mostra nessun codice.

## CHANGELOG.md: Unreleased

- **Sign-in codes after a long sentence are found.** A code in a "new
  login" mail ("… confirm it's you and finish logging in. 482915") now
  shows in the notification, the notch pill and the menu bar, and is
  copied as it arrives; so does one after "accedi" or "accedere". Order,
  ticket and phone numbers, amounts, loyalty points and postal codes near
  the words "log in" or "sign in" are never taken for a code. "Delete code mails
  after copying" now moves only the mail that carries the code to Trash,
  not its conversation: earlier codes from the same sender, replies from
  others and your own messages stay.

## docs/registro-decisioni.md: Decisioni

| DEC-294 | **Codici di accesso: forme "logging in", "signing in" e "accedere", numeri con etichetta** (affina DEC-217 e DEC-248) | Segnalazione del proprietario del 21/12/2026: in una mail di nuovo accesso il codice segue "Use the security code below to confirm it's you and finish logging in.", con "code" a circa 50 caratteri (oltre i 40 di DEC-217) e "logging in" che non era una parola chiave; l'unica altra parola chiave vicina, "This code expires", sta dopo il codice e l'anteprima di Gmail (circa 200 caratteri, già decodificata dalle entità HTML quando viene salvata) può finire prima. Il riconoscimento resta su oggetto e anteprima (nessuna lettura del corpo né rete sul percorso della notifica; tutti i chiamanti, compresa la verifica di DEC-248, leggono lo stesso testo e quindi danno lo stesso codice) e la distanza resta 40. Cambia: (1) parole chiave anche "signing in" e "logging in" (con le varianti "signing-in", "loggingin") e le forme italiane "accedi", "accedere", "accedendo"; (2) un numero con un'etichetta che lo fa essere altro non è un codice: subito dopo order, ordine, ticket, invoice, fattura, booking, prenotazione, reference, ref, tracking, pratica, call, phone, tel, telefono, chiama, zip (code), postal (code), cap, anche con number, no, nr, n, numero, id e poi is, was, are, è, e in mezzo ("Your order number is 48219371"); dopo o prima di una valuta (€, $, £, EUR, USD, GBP, CHF, euro) o prima di un'unità di punti o miglia (punti, points, pts, miglia, miles: "i tuoi 1500 punti"); dopo un numero civico con virgola ("Via Roma 1, 00184"); 5 cifre dopo virgola e sigla di uno stato USA ("Springfield, IL 62704"). Account, customer e cliente non sono etichette: "Verify your account: 482915" è un codice. Così le parole chiave in più non portano falsi positivi: un codice sbagliato andrebbe negli appunti e, con DEC-248, la mail nel Cestino. (3) DEC-248: "Delete code mails after copying" sposta nel Cestino solo il messaggio del codice, non la conversazione: il più recente non inviato dall'utente e non già nel Cestino il cui oggetto e la cui anteprima danno con `VerificationCode` lo stesso codice, con `trashMessage` (stessa sincronizzazione, coda offline e Annulla dell'eliminazione di un messaggio); se nessun messaggio corrisponde non sposta nulla. I codici precedenti dello stesso mittente (Gmail raggruppa le mail di codice con lo stesso oggetto), le risposte di altri e i messaggi dell'utente restano; una conversazione di un solo messaggio va nel Cestino come prima (DEC-081). Limiti: un codice lontano più di 40 caratteri da ogni parola chiave, in un'anteprima che finisce prima della frase successiva, resta non riconosciuto; un codice subito dopo una di quelle etichette ("code for order: 482193") non è preso; altri formati di indirizzo vicino a una parola di accesso possono ancora dare un falso codice; quando il messaggio del codice è l'ultimo vivo della conversazione, Gmail riceve lo spostamento dell'intera conversazione (`threads.trash`, DEC-081), quindi un messaggio arrivato su Gmail ma non ancora sincronizzato andrebbe con lui. Il messaggio da spostare è ritrovato dal codice, non dall'id del messaggio che l'ha dato: se il codice è solo nell'oggetto della conversazione e qualcuno risponde con un oggetto che lo ripete ("Re: Your code 482915"), va nel Cestino quella risposta, non l'originale; portare l'id del messaggio dalla notifica, dalla pillola e dal menu fino al Cestino toccherebbe tutti quei percorsi. | Segnalazione del proprietario; il riconoscimento prudente di DEC-217; l'anteprima già salvata, senza nuove letture. |

## docs/registro-decisioni.md: Versioni

| 2026-12-21 | **2.16** | Aggiunta DEC-294: codici di accesso dopo "logging in" o "signing in", "accedere", numeri con etichetta esclusi, nel Cestino solo il messaggio del codice. |
