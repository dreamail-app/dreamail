# feat/notch-all-displays

## docs/piano-sviluppo.md: Prove

- ☐ **C-396** Notch su più schermi (branch `feat/notch-all-displays`, DEC-225; sostituisce C-377 per un Mac o uno schermo senza notch): con un MacBook e un monitor esterno, Settings ▸ General ▸ Notification style su Notch mostra "Show on". Con "Built-in display" (predefinito) la pillola esce solo dal notch dello schermo interno; con "All displays" esce anche sul monitor, al centro in alto sotto la barra dei menu, con le stesse dimensioni, azioni e tempi. Cambiando l'impostazione vale subito, senza riavviare. Archiviare o chiudere la pillola su uno schermo la chiude su tutti. Con il coperchio chiuso e solo il monitor esterno, "Built-in display" mostra la pillola sullo schermo principale, non una notifica di macOS.

## CHANGELOG.md: Unreleased

- **Notch notifications on more than one display.** With the Notch
  notification style, Settings ▸ General has a new "Show on" choice:
  "Built-in display" (default) or "All displays". On a display without a
  notch the pill drops from the top centre, below the menu bar, with the
  same actions and timing. With the lid closed, "Built-in display" uses
  the main display. One pill per display, all closed together when the
  message is handled on any of them.

## docs/registro-decisioni.md: Decisioni

| DEC-225 | **Notch: su quali schermi, e schermi senza notch (modifica DEC-218)** | Sotto lo stile Notch, Settings ▸ General ▸ Notification style ▸ "Show on" sceglie lo schermo interno (predefinito) o tutti gli schermi (#457). Su uno schermo senza notch la pillola scende dal centro in alto, sotto la barra dei menu, con le stesse dimensioni, azioni e tempi. Con il coperchio chiuso "Built-in display" usa lo schermo principale, non le notifiche di macOS. Una pillola per schermo, tutte chiuse insieme quando il messaggio è gestito su una qualsiasi. Modifica DEC-218: un Mac o uno schermo senza notch non ripiega più sulle notifiche di macOS; il ripiego resta solo quando non c'è nessuno schermo collegato. La parte della prova C-377 che descrive il vecchio ripiego (Mac senza notch) è sostituita da C-396. | Richiesta del proprietario (#457); come PostEmail ("ogni schermo o uno solo"); Gmail web non ha un equivalente. |

## docs/registro-decisioni.md: Versioni

| 2026-12-12 | **1.46** | Aggiunta DEC-225: Notch su più schermi e pillola anche sugli schermi senza notch (modifica DEC-218). |
