# feat/notch-all-displays

## docs/piano-sviluppo.md: Prove

- ☐ **C-396** Notch su più schermi (branch `feat/notch-all-displays`): con un MacBook e un monitor esterno, Settings ▸ General ▸ Notification style su Notch mostra "Show on". Con "Built-in display" (predefinito) la pillola esce solo dal notch dello schermo interno; con "All displays" esce anche sul monitor, al centro in alto sotto la barra dei menu, con le stesse dimensioni, azioni e tempi. Cambiando l'impostazione vale subito, senza riavviare. Archiviare o chiudere la pillola su uno schermo la chiude su tutti. Con il coperchio chiuso e solo il monitor esterno, "Built-in display" mostra la pillola sullo schermo principale, non una notifica di macOS.

## CHANGELOG.md: Unreleased

- **Notch notifications on more than one display.** With the Notch
  notification style, Settings ▸ General has a new "Show on" choice:
  "Built-in display" (default) or "All displays". On a display without a
  notch the pill drops from the top centre, below the menu bar, with the
  same actions and timing. With the lid closed, "Built-in display" uses
  the main display. One pill per display, all closed together when the
  message is handled on any of them.
