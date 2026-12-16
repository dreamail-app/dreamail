# feat/row-menu-spam-block

## docs/piano-sviluppo.md: Stato

| — | `feat/row-menu-spam-block` | — | Unito (livello standard): il menu del clic destro sulla riga offre "Report spam" (o "Not spam") e "Block", deviazione voluta da Gmail web (DEC-267). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-454** Clic destro su una riga della Inbox: dopo "Filter messages like this" un gruppo con "Block “<mittente>”" e "Report spam"; "Report spam" toglie la conversazione dalla Inbox e offre Undo; "Block" chiede conferma come il menu del messaggio; su un mittente già bloccato compare "Unblock"; nello Spam compare "Not spam"; su più righe spuntate solo "Report spam", sull'insieme; nel Cestino le voci sono spente; una bozza sola non le ha; il menu ⋯ della conversazione offre lo stesso "Block “<mittente>”" anche quando l'ultimo messaggio è dell'utente (branch `feat/row-menu-spam-block`, DEC-267).

## CHANGELOG.md: Unreleased

- **Report spam and Block in the row menu.** Right-clicking a conversation
  offers Report spam (Not spam in Spam) for the row or the checked set, with
  Undo, and Block or Unblock for the newest sender who is not you. Gmail's
  row menu has neither; DreaMail adds them on purpose. The conversation ⋯
  menu now names the same sender, even when you replied last.

## docs/registro-decisioni.md: Decisioni

| DEC-267 | **Report spam e Block nel menu del clic destro sulla riga** (modifica DEC-088) | Deviazione voluta da Gmail web, richiesta del proprietario (2026-12-16): il menu della riga, che Gmail non fornisce di queste voci, offre "Report spam" (o "Not spam" quando tutte le conversazioni bersaglio sono nello Spam) e "Block “<mittente>”" (o "Unblock" se già bloccato). Stanno in un gruppo proprio dopo quelli di Gmail, prima di stella, promemoria e VIP; parole e icone sono quelle della barra di selezione (spam) e del menu del messaggio (blocco). Report spam agisce sulla riga o sull'insieme spuntato con le stesse strade della barra del thread e della barra di selezione (DEC-091), con Undo. Block vale per una sola riga, con la stessa conferma del menu del messaggio; il mittente è quello del messaggio più recente che non è dell'account della conversazione né di un suo alias (un altro account dell'utente si può bloccare); se non c'è, nessuna voce. Il menu ⋯ della conversazione usa la stessa scelta e le stesse parole (prima prendeva il mittente più recente di qualunque tipo, anche l'utente stesso). Un indirizzo proprio dell'account, anche con spazi dentro `< >`, non è mai bloccato. Spente nel Cestino e sulle copie cestinate di conversazioni vive (DEC-081); assenti per una bozza sola. |

## docs/registro-decisioni.md: Versioni

| 2026-12-16 | **1.89** | Aggiunta DEC-267: Report spam e Block nel menu del clic destro sulla riga, deviazione voluta da Gmail web (modifica DEC-088). |
