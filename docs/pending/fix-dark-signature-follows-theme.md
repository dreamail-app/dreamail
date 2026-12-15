# fix/dark-signature-follows-theme

## docs/piano-sviluppo.md: Stato

| — | `fix/dark-signature-follows-theme` | — | Unito (livello basso rischio; review ponytail full): nel tema scuro una firma Gmail (`div.gmail_signature` / `data-smartmail="gmail_signature"`) con riempimenti chiari lasciati dal copia-incolla segue il riquadro scuro: niente blocco bianco, testo chiaro, link azzurri (DEC-238). Le schede bianche progettate fuori dalla firma (newsletter, ricevute, mail transazionali bianche, benvenuto di Google) restano come prima. L'anteprima della firma in composizione e in Settings usa la stessa regola. Segnalazione del proprietario, 2026-12-14. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-424** Firma Gmail nel tema scuro (branch `fix/dark-signature-follows-theme`, DEC-238): con macOS in aspetto scuro, aprire un messaggio inviato da Gmail con una firma incollata con sfondo bianco (nome, ruolo, università, link, una riga orizzontale, "Co-founder & CEO …"): la firma ha lo sfondo del riquadro, testo chiaro e link azzurri leggibili, come il resto del messaggio; le immagini della firma restano com'erano. Una newsletter o una ricevuta con schede bianche le mantiene bianche con testo scuro. In aspetto chiaro nulla cambia. Composizione e Settings ▸ Signature mostrano l'anteprima della stessa firma senza blocco bianco nel tema scuro.

## CHANGELOG.md: Unreleased

- **Dark theme: Gmail signatures follow the theme.** A signature pasted
  with a white background no longer shows as a white block with black text
  in the dark reading pane: its text turns light and its links light blue,
  like the rest of the message. Designed white cards outside a signature
  (newsletters, receipts) keep their fill.

## docs/registro-decisioni.md: Decisioni

| DEC-238 | **Tema scuro: la firma Gmail segue il tema, senza riempimenti chiari** | Richiesta del proprietario (2026-12-14): nel tema scuro la sua firma Gmail, incollata con sfondo bianco, appariva come un blocco bianco a tutta larghezza con testo nero. Dentro `.gmail_signature` / `[data-smartmail="gmail_signature"]` ogni riempimento chiaro (luminanza sopra la soglia di `HTMLBodyDarkMode`, blocco o in linea) è trattato come trasparente, come gli evidenziatori in linea: testo chiaro e link azzurri del riquadro scuro. Fuori dalla firma le superfici chiare restano schede progettate con testo scuro. Differenza voluta da Gmail web: secondo Litmus il tema scuro di Gmail web non cambia i colori del messaggio, quindi lì il blocco bianco resta; si segue invece l'app Gmail (Android: inversione parziale; iOS: inversione completa), limitata alla firma. Le firme semplici dopo "-- " senza il contenitore di Gmail non sono riconosciute. | Richiesta del proprietario. |

## docs/registro-decisioni.md: Versioni

| 2026-12-14 | **1.60** | Aggiunta DEC-238: nel tema scuro la firma Gmail segue il tema, senza riempimenti chiari. |
