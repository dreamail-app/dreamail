# fix/priority-unstar-keeps-selection

## docs/piano-sviluppo.md: Stato

| — | `fix/priority-unstar-keeps-selection` | — | Unito (livello basso rischio): mettere o togliere la stella a una conversazione con Priorità attiva la lascia selezionata e la lista scorre alla sua nuova posizione (niente più salto al vicino né blocco della vista). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-440** Con Priorità attiva: (1) seleziona una conversazione con stella nella sezione Starred e premi `s` (o la stella della riga): passa a "Everything else", resta selezionata, la lista scorre per mostrarla alla nuova posizione e il pannello di lettura resta su di essa. (2) Seleziona una conversazione sotto Priorità, premi `s`: sale in Priorità, resta selezionata e la lista scorre fino a mostrarla; `j`/`k` poi si muovono dalla nuova posizione (branch `fix/priority-unstar-keeps-selection`).

## CHANGELOG.md: Unreleased

- **Starring or unstarring in Priority keeps the mail selected.** The
  conversation stays selected when it moves between the Priority section and
  the rest of the list, and the list scrolls to show it at its new place.

## docs/registro-decisioni.md: Versioni

| 2026-12-15 | **1.72** | Nessuna nuova DEC: mettere o togliere la stella con Priorità attiva mantiene la selezione e scorre alla nuova posizione; rimossi `StarNavAnchor` e il blocco della vista (`advanceForPriorityUnstar` resta solo per `-` Importante). |
