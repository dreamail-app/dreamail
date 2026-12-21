# fix/greeting-last-first

## docs/piano-sviluppo.md: Stato

| — | `fix/greeting-last-first` | — | Unito (livello basso rischio): il saluto di una risposta a un mittente "Cognome, Nome" usa il nome ("Ciao Mario,"), non "Rossi,,". |

## docs/piano-sviluppo.md: Prove

- ☐ **C-498** Saluto con "Cognome, Nome" (branch `fix/greeting-last-first`, DEC-296): rispondi a un messaggio il cui mittente è `"Rossi, Mario" <mario.rossi@example.com>`; il fantasma (Tab) dice "Hello Mario," con una sola virgola, e in italiano formale "Gentile Mario Rossi,".

## CHANGELOG.md: Unreleased

- **Reply greeting for a "Last, First" sender.** A display name written
  "Rossi, Mario" now greets "Hello Mario," (it read "Hello Rossi,,"), and
  the formal Italian opener uses "Mario Rossi". A suffix after the comma
  ("Mario Rossi, PhD") or a company form ("Acme, Inc.") is dropped.
  Snippets and BCC placeholders use the same name.

## docs/registro-decisioni.md: Decisioni

| DEC-296 | **Saluto: nome "Cognome, Nome" e suffissi, come Gmail** | Un nome visualizzato con una sola virgola, entrambe le parti piene e senza `@`, si legge "Cognome, Nome" e diventa "Nome Cognome" prima di scegliere il nome del saluto ("Rossi, Mario Luigi" dà "Mario Luigi Rossi", saluto "Mario"). Se la parte dopo la virgola è fatta solo di suffissi o titoli (PhD, Jr, Sr, MD, MBA, Dr, Prof, Dott, Dott.ssa, Ing, Avv, Arch, Rag, Geom, Esq, CPA, II–IV, e forme societarie: Inc, LLC, Ltd, Corp, Co, GmbH, AG, Srl, SpA, SAS, SNC; con o senza punti) si scarta; le parti finali solo di suffissi cadono prima della regola della virgola singola ("Rossi, Mario, PhD" dà "Mario Rossi"; "Acme, Inc." dà "Acme"): "Mario Rossi, PhD" dà "Mario Rossi", "Rossi, Dott." dà "Rossi". Due o più virgole senza suffissi: nome invariato. Le stesse regole valgono per `{name}`, `{first_name}` e `{last_name}` degli snippet e del BCC (`GreetingAutocomplete.person`). Il primo nome non porta mai `,` `;` `:` finali. Precisa DEC-208 e DEC-293. |

## docs/registro-decisioni.md: Versioni

| 2026-12-21 | **2.18** | Aggiunta DEC-296: saluto con nome "Cognome, Nome" e suffissi. |
