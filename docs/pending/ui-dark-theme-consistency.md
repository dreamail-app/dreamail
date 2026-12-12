# ui/dark-theme-consistency

## docs/piano-sviluppo.md: Prove

- ☐ **C-362** Tema scuro, righe lette (branch `ui/dark-theme-consistency`, DEC-214): con `-appTheme dark` le conversazioni lette nell'elenco sono un poco più scure di quelle non lette, mai più chiare; con il tema chiaro l'elenco è identico a prima (lette su un grigio chiarissimo, non lette su bianco). Lo stesso con un accento personalizzato (`-accentColor '#E8710A'`): righe selezionate e spuntate invariate.
- ☐ **C-363** Tema scuro, Help me schedule (branch `ui/dark-theme-consistency`): da Compose → ⋮ → Help me schedule, la settimana non è più un riquadro bianco: sfondo scuro come l'elenco, intestazioni dei giorni, eventi e righe delle ore leggibili; con il tema chiaro invariata.

## CHANGELOG.md: Unreleased

- **Dark theme fixes.** Read conversations in the message list are now a
  shade darker than unread ones in the dark theme, as in the light theme,
  instead of lighter; and the week grid of "Help me schedule" follows the
  dark theme instead of showing a white panel with unreadable text.

## docs/registro-decisioni.md: Decisioni

| DEC-214 | **Righe lette nel tema scuro: un gradino più scure delle non lette** (#438) | Nel tema chiaro le righe lette stanno su un velo nero al 5% (come Gmail web, invariato). Nel tema scuro il velo era `primary` al 5%, cioè bianco: le righe lette risultavano più chiare delle non lette, il contrario dell'intento. Ora anche nel tema scuro le righe lette sono più scure: velo nero al 30% (#121212 su #191919, circa lo stesso passo di luminosità del tema chiaro). Il riferimento di Gmail web in tema scuro non è ancora verificato: la scelta sta in un solo punto (`LabelPillStyle.readRowWash`), che regola anche il controllo dei bordi dei chip e dei colori d'accento, e si allinea a Gmail cambiando una riga. |

## docs/registro-decisioni.md: Versioni

| 2026-12-12 | **1.35** | Aggiunta DEC-214 (righe lette nel tema scuro più scure delle non lette, #438). |
