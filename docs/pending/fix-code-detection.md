# fix/code-detection

## docs/piano-sviluppo.md: Stato

| — | `fix/code-detection` | — | Unito (livello standard): segnalazione del proprietario del 21/12/2026, il codice di una mail "New login" con il codice dopo una frase lunga ("… finish logging in. 482915") non era riconosciuto: ora sì, senza nuovi falsi positivi vicino alle parole di accesso (DEC-294). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-496** Codice di una mail di nuovo accesso nella pillola (branch `fix/code-detection`, DEC-294): con un account di prova e lo stile Notch, inviarsi da un altro account una mail con oggetto "New login attempt from Safari on macOS" e testo "Alex, we noticed a login attempt from a new device. Use the security code below to confirm it's you and finish logging in." seguito su una riga a sé da un codice di 6 cifre e poi da "This code expires after 20 minutes." La pillola mostra il codice con Copy code (o "Code copied" con la copia automatica), e il menu della barra dei menu lo offre. Una mail senza codice con "Order 48219371 shipped. Track it by logging in" non mostra nessun codice.

## CHANGELOG.md: Unreleased

- **Sign-in codes after a long sentence are found.** A code in a "new
  login" mail ("… confirm it's you and finish logging in. 482915") now
  shows in the notification, the notch pill and the menu bar, and is
  copied as it arrives. Order, ticket and phone numbers, amounts and
  postal codes near the words "log in" or "sign in" are still never taken
  for a code.

## docs/registro-decisioni.md: Decisioni

| DEC-294 | **Codici di accesso: forme "logging in" e "signing in", entità HTML, numeri con etichetta** (affina DEC-217) | Segnalazione del proprietario del 21/12/2026: in una mail di nuovo accesso il codice segue "Use the security code below to confirm it's you and finish logging in.", con "code" a circa 50 caratteri (oltre i 40 di DEC-217) e "logging in" che non era una parola chiave; l'unica altra parola chiave vicina, "This code expires", sta dopo il codice e l'anteprima di Gmail (circa 200 caratteri) può finire prima. Il riconoscimento resta su oggetto e anteprima (nessuna lettura del corpo né rete sul percorso della notifica; tutti i chiamanti, compresa la verifica di DEC-248, leggono lo stesso testo e quindi danno lo stesso codice) e la distanza resta 40. Cambia: (1) parole chiave anche "signing in" e "logging in" (con le varianti "signing-in", "loggingin"); (2) l'anteprima è decodificata dalle entità HTML prima della ricerca, come la lista la mostra (`it&#39;s` conta 4 caratteri, non 8); (3) un numero con un'etichetta che lo fa essere altro non è un codice: subito dopo order, ordine, ticket, invoice, fattura, booking, prenotazione, reference, ref, tracking, call, phone, tel, telefono, chiama, zip, postal, cap (anche con number, no, nr, n, numero, code, id in mezzo), dopo o prima di una valuta (€, $, £, EUR, USD, GBP, CHF, euro), dopo un numero civico con virgola ("Via Roma 1, 00184"), e 5 cifre dopo la sigla di uno stato USA ("IL 62704"). Così le parole chiave in più non portano falsi positivi: un codice sbagliato andrebbe negli appunti e, con DEC-248, la mail nel Cestino. Limiti: un codice lontano più di 40 caratteri da ogni parola chiave, in un'anteprima che finisce prima della frase successiva, resta non riconosciuto; un codice preceduto da una di quelle etichette ("code for order: 482193") non è preso. | Segnalazione del proprietario; il riconoscimento prudente di DEC-217; l'anteprima già salvata, senza nuove letture. |

## docs/registro-decisioni.md: Versioni

| 2026-12-21 | **2.16** | Aggiunta DEC-294: codici di accesso dopo "logging in" o "signing in", anteprima decodificata, numeri con etichetta esclusi. |
