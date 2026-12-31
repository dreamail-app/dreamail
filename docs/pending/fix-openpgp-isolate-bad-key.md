# fix/openpgp-isolate-bad-key

## docs/piano-sviluppo.md: Stato

| — | `fix/openpgp-isolate-bad-key` | — | Unito (livello standard): una chiave OpenPGP salvata che la libreria non sa leggere riguarda solo quella chiave; le altre continuano a verificare, decifrare e ricevere posta cifrata (DEC-338). Prepara il passaggio alla libreria 0.4.2, che rifiuta per intero un gruppo di chiavi se una ha una sottochiave di un'altra versione. Il pin non cambia qui. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-564** Chiavi OpenPGP dopo il passaggio alla libreria 0.4.2 (branch `fix/openpgp-isolate-bad-key`, DEC-338): (1) Settings → OpenPGP keys elenca le stesse chiavi di prima, con lo stesso stato; una chiave che la nuova libreria non legge compare con il nome del proprietario e "Unsupported", non sparisce; (2) un messaggio firmato e uno cifrato già letti prima si aprono con lo stesso esito; (3) un messaggio cifrato a un destinatario con chiave valida parte; se c'è anche un destinatario con chiave "Unsupported", la finestra lo nomina e non invia nulla.

## CHANGELOG.md: Unreleased

- **One unreadable OpenPGP key no longer affects the others.** If the OpenPGP
  library can't read one of the stored keys, the other keys still check
  signatures, decrypt and take encrypted mail. Settings → OpenPGP keys lists
  that key as "Unsupported", and a message to its owner is not sent.

## docs/registro-decisioni.md: Decisioni

| DEC-338 | **Una chiave OpenPGP illeggibile riguarda solo se stessa** (precisa DEC-064) | La libreria riceve più chiavi in una sola chiamata e, dalla 0.4.2, le rifiuta tutte se una ha una sottochiave di un'altra versione. DreaMail allora le legge una per una e ripete la chiamata senza quelle illeggibili. **Verifica e decifratura** vanno avanti con le altre; una firma fatta con la chiave illeggibile risulta "unknown key". **Elenco**: la chiave resta, "Unsupported", con i nomi letti dai suoi pacchetti; quei nomi servono solo a dire di chi è. **Invio**: il proprietario di quella chiave risulta senza chiave utilizzabile e il messaggio non parte per nessuno, mai in chiaro e mai lasciando fuori qualcuno. **Importazione**: una copia nuova non sostituisce quella illeggibile, che potrebbe essere revocata; prima si elimina la vecchia, come per una chiave revocata o scaduta (DEC-064). Un file da importare che contiene una chiave illeggibile resta invece rifiutato per intero. |

## docs/registro-decisioni.md: Versioni

| 2026-12-31 | **2.61** | Aggiunta DEC-338 (precisa DEC-064): una chiave OpenPGP illeggibile riguarda solo se stessa. |
