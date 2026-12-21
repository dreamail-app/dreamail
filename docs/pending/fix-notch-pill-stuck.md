# fix/notch-pill-stuck

## docs/piano-sviluppo.md: Stato

| — | `fix/notch-pill-stuck` | — | Unito (livello a basso rischio): la pillola nel notch non resta più per sempre; ogni 250 ms, finché è trattenuta, hover e digitazione si confrontano con il puntatore e la finestra attiva reali. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-499** La pillola nel notch esce sempre circa 6 s dopo che il puntatore la lascia (branch `fix/notch-pill-stuck`): passarci sopra e andare via più volte, anche con due display; con un abbozzo nel campo di risposta resta, svuotato esce.

## CHANGELOG.md: Unreleased

- **The notch pill no longer stays on screen for good.** A missed "pointer left"
  or focus event could hold a new-mail pill (showing "+2" and an empty reply
  field) for minutes. The pill now checks the real pointer and focus, and
  leaves about 6 seconds after you let go.

## docs/registro-decisioni.md: Versioni

| 2026-12-21 | **2.19** | Nessuna nuova DEC: la pillola nel notch confronta hover e digitazione con lo stato reale (puntatore e finestra attiva), così non resta trattenuta per sempre. |
