# fix/flaky-calendar-settings-tests

## docs/piano-sviluppo.md: Stato

| — | `fix/flaky-calendar-settings-tests` | — | Unito (livello a basso rischio): la × che toglie una notifica nell'editor di un evento a volte non rispondeva (#712). Era larga 10,5 punti e il modulo può spostarsi di 7 fra pressione e rilascio, quindi il rilascio cadeva fuori: sul Mac 3 clic persi su 30, tutti con lo spostamento. Ora l'area è 24 × 24, anche per la × di Google Meet nello stesso modulo. Lo spostamento resta, e non si sa ancora che cosa lo causa: un clic sul bordo può ancora perdersi. Solo test: il doppio clic su un evento appena salvato e Esc sul pannello di importazione delle impostazioni si ripetono una sola volta se dopo 5 s non hanno avuto effetto (`UITestWait.input`), e il log lo dice. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-541** Togliere una notifica (branch `fix/flaky-calendar-settings-tests`, #712), nell'editor di un evento nel pannello Calendar: "Add notification", poi la × della riga nuova, dieci volte di fila. Ogni clic al centro della × toglie la riga al primo colpo; la × resta al suo posto, la riga non cambia altezza e con "before, by email" il testo si legge intero anche nel pannello più stretto. Lo stesso clic sulla × di Google Meet lo toglie.

## CHANGELOG.md: Unreleased

- **The × of an event's notification is easier to click.** In the Calendar
  editor it was tiny and sometimes ignored the click. The × of Google Meet has
  the larger area too (#712).
