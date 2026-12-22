# fix/notch-hold-after-hide

## docs/piano-sviluppo.md: Stato

| — | `fix/notch-hold-after-hide` | — | Unito (livello a basso rischio): la pillola nel notch non resta trattenuta quando il suo pannello viene nascosto (schermo spento o scollegato) mentre il puntatore è sopra. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-501** Pillola nel notch e schermo che si spegne (branch `fix/notch-hold-after-hide`): con il puntatore sulla pillola spegnere lo schermo, o scollegare il display che la mostra; riacceso lo schermo e spostato il puntatore, la pillola esce in circa 6 s.

## CHANGELOG.md: Unreleased

- **The notch pill leaves after the display wakes.** A pill under the pointer
  when its display slept or was unplugged could stay on screen for good.

## docs/registro-decisioni.md: Versioni

| 2026-12-22 | **2.21** | Nessuna nuova DEC: la pillola nel notch si sblocca anche se il suo pannello è stato nascosto mentre era trattenuta. |
