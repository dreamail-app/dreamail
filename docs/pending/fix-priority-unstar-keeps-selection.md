# fix/priority-unstar-keeps-selection

## docs/piano-sviluppo.md: Stato

| — | `fix/priority-unstar-keeps-selection` | — | Unito (livello basso rischio): togliere la stella da una conversazione della sezione Priorità la lascia selezionata, invece di spostare la selezione sul vicino. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-440** Con Priorità attiva, seleziona una conversazione con stella nella sezione Starred e premi `s` (o la stella della riga): la conversazione passa a "Everything else" e resta selezionata e visibile, con il pannello di lettura sulla stessa conversazione (branch `fix/priority-unstar-keeps-selection`).

## CHANGELOG.md: Unreleased

- **Unstarring in Priority keeps the mail selected.** Removing the star from
  a conversation in the Priority section no longer moves the selection to
  the next Priority row: the conversation stays selected and the list shows
  it at its new position.

## docs/registro-decisioni.md: Versioni

| 2026-12-15 | **1.72** | Nessuna nuova DEC: togliere la stella in Priorità non sposta più la selezione sul vicino (il comportamento precedente di `advanceForPriorityUnstar` resta solo per `-` Importante). |
