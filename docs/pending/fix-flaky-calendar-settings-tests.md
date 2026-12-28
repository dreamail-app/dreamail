# fix/flaky-calendar-settings-tests

## docs/piano-sviluppo.md: Stato

| — | `fix/flaky-calendar-settings-tests` | — | Unito (livello a basso rischio), solo test: tre test UI fallivano ogni tanto su CI perché un clic o un tasto andava perso (doppio clic su un evento appena salvato e "Remove" di una notifica in `CalendarEventSettingsUITests`, Esc sul pannello di importazione in `SettingsWindowUITests`). `UITestWait.input` ripete l'input una sola volta, se dopo 5 s non ha avuto effetto, e lo scrive nel log del test; una seconda perdita fa fallire il test. Causa non trovata (per "Remove" resta aperta #712): sul Mac i due test di Calendar sono passati 20 volte su 20 sotto carico. |
