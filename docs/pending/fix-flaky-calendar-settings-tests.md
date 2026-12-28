# fix/flaky-calendar-settings-tests

## docs/piano-sviluppo.md: Stato

| — | `fix/flaky-calendar-settings-tests` | — | Unito (livello a basso rischio): la × che toglie una notifica nell'editor di un evento a volte non rispondeva (#712). Era larga 10,5 punti e il modulo può spostarsi di 7 fra pressione e rilascio, quindi il rilascio cadeva fuori: sul Mac 3 clic persi su 30, tutti con lo spostamento. Ora l'area è 24 × 24. Non si sa ancora che cosa sposta il modulo. Solo test: il doppio clic su un evento appena salvato e Esc sul pannello di importazione delle impostazioni si ripetono una sola volta se dopo 5 s non hanno avuto effetto (`UITestWait.input`), e il log lo dice. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-541** Togliere una notifica (branch `fix/flaky-calendar-settings-tests`, #712), nell'editor di un evento nel pannello Calendar: "Add notification", poi la × della riga nuova, dieci volte di fila. Ogni clic toglie la riga al primo colpo, anche vicino al bordo della ×; la × resta allineata con la riga e la riga non cambia altezza.

## CHANGELOG.md: Unreleased

- **Removing an event's notification takes one click.** In the Calendar
  editor the × next to a notification sometimes ignored the click (#712).
