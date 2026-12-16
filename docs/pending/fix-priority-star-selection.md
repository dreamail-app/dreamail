# fix/priority-star-selection

## docs/piano-sviluppo.md: Stato

| — | `fix/priority-star-selection` | — | Unito (livello basso rischio): correzione di #555, che non funzionava nell'app reale. Mettere o togliere la stella con Priorità attiva lascia la conversazione selezionata, visibile e aperta nel pannello di lettura; `j`/`k` ripartono dalla nuova posizione. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-460** Sostituisce C-440. Con Priorità attiva: (1) seleziona una conversazione con stella nella sezione Priorità e premi `s` (o la stella della riga): passa a "Everything else", resta selezionata, la lista scorre per mostrarla alla nuova posizione e il pannello di lettura resta su di essa. (2) Seleziona una conversazione sotto "Everything else", premi `s`: sale in Priorità, resta selezionata e la lista scorre fino a mostrarla; `j`/`k` poi si muovono dalla nuova posizione (branch `fix/priority-star-selection`).

## CHANGELOG.md: Unreleased

- **Starring or unstarring in Priority really keeps the mail selected.** The
  list scroll in 0.13.0 could stop short, leaving the moved row under the
  Priority header or out of view (most clearly when the row's own star is
  clicked). The list now scrolls to the row again once it is laid out, so
  it stays selected and visible, and `j`/`k` go on from its new place.

## docs/registro-decisioni.md: Versioni

| 2026-12-16 | **1.86** | Nessuna nuova DEC: corretta la selezione dopo stella/rimozione stella con Priorità attiva (sostituisce C-440 con C-460). |
