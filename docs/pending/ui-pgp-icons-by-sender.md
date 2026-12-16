# ui/pgp-icons-by-sender

## docs/piano-sviluppo.md: Stato

| — | `ui/pgp-icons-by-sender` | — | Unito (livello basso rischio): nell'elenco il lucchetto e il sigillo OpenPGP stanno subito dopo il nome del mittente (e il conteggio), non più prima della data; graffetta e campanella restano a destra. Nessuna DEC esistente fissa la posizione, nessuna decisione modificata. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-457** Icone OpenPGP accanto al mittente (branch `ui/pgp-icons-by-sender`): con la build PGP, in una conversazione cifrata il lucchetto e in una firmata verificata il sigillo compaiono subito dopo il nome ("me, Alex 3 🔒"), nelle due disposizioni (elenco largo e stretto), in righe lette e non lette; un nome lungo si tronca solo a ridosso dell'icona, senza spazio vuoto dopo, e l'icona resta visibile; graffetta e campanella restano prima della data; mai sigillo insieme al lucchetto; tooltip e VoiceOver invariati; anche sulla riga selezionata il tooltip dell'icona compare e un clic accanto all'icona apre ancora la conversazione.

## CHANGELOG.md: Unreleased

- **OpenPGP icons next to the sender.** In the message list the padlock
  (encrypted) and the seal (verified signature) now sit right after the
  sender name instead of floating before the date. The paperclip and the reminder bell stay on the right.
