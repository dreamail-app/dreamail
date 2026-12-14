# fix/notch-test-notification

## docs/piano-sviluppo.md: Stato

| — | `fix/notch-test-notification` | — | Unito (livello basso rischio; review ponytail full): "Show on" dello stile Notch offre "Built-in display", "Main display" (lo schermo con la barra dei menu, nuovo predefinito) e "All displays" (DEC-235). Segnalazione del proprietario sulla 0.12.2: "Send test notification" non mostrava nulla perché "Built-in display" mandava la pillola allo schermo del MacBook, aperto ma non in uso, mentre lui lo intendeva come lo schermo con il Dock. Senza schermo integrato "Built-in display" non ha più schermi: la posta nuova usa le notifiche di macOS e Settings lo dice. Una sincronizzazione non chiude più la pillola di prova. Un pannello del notch mostrato di nuovo si misura dopo che SwiftUI ha disegnato la nuova pillola (`layoutSubtreeIfNeeded` prima di `fittingSize`): prima prendeva l'altezza del contenuto vuoto e cresceva verso l'alto, fuori dallo schermo. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-420** "Show on" del notch (branch `fix/notch-test-notification`, DEC-235): con lo stile Notch e un monitor esterno con la barra dei menu accanto al MacBook aperto, "Show on" offre "Built-in display", "Main display (default)" e "All displays"; "Send test notification" mostra la pillola di esempio solo sul MacBook, solo sul monitor con la barra dei menu, o su tutti. Spostata la barra dei menu sull'altro schermo (System Settings ▸ Displays), "Main display" segue. A coperchio chiuso con "Built-in display", sotto lo stile compare "No built-in display is on now, so new mail uses macOS notifications." e il pulsante mostra una notifica di macOS, visibile anche con DreaMail in primo piano. Chi aveva scelto "Built-in display" o "All displays" li ritrova; chi non aveva scelto nulla passa a "Main display".

## CHANGELOG.md: Unreleased

- **Notch pill: "Show on" adds "Main display", the new default.** It is the
  display with the menu bar, and follows it when you move the menu bar.
  "Built-in display" means the Mac's own screen, as before; with the lid
  closed it has no display, so new mail uses macOS notifications and
  Settings says so. A sync no longer closes the test pill, and a pill shown
  after an earlier one no longer opens above the top of the screen.

## docs/registro-decisioni.md: Decisioni

| DEC-235 | **Notch: "Show on" con Built-in, Main e All displays (modifica DEC-218)** | Richiesta del proprietario, dopo che "Send test notification" sembrava non funzionare: aveva scelto "Built-in display" pensando allo schermo con il Dock, ma è lo schermo del MacBook, che non usava. "Show on" offre ora "Built-in display" (lo schermo integrato del Mac), "Main display" (lo schermo principale di macOS, quello con la barra dei menu: `CGDisplayIsMain`, lo stesso di `NSScreen.screens.first`; segue la barra dei menu quando la si sposta) e "All displays". Predefinito "Main display": esiste sempre e ha la barra dei menu. Le scelte salvate (chiave `notchDisplays`) restano: `builtIn` resta Built-in, `all` resta All; nessun valore, o uno sconosciuto, vale Main. "Built-in display" non ricade più sullo schermo principale: senza schermo integrato (coperchio chiuso, Mac da scrivania) non ha schermi, la posta nuova usa le notifiche di macOS e Settings lo dice sotto lo stile. | Richiesta del proprietario. |

## docs/registro-decisioni.md: Versioni

| 2026-12-14 | **1.57** | Aggiunta DEC-235: "Show on" del notch con Built-in, Main e All displays (modifica DEC-218). |
