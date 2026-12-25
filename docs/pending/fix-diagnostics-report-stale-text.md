# fix/diagnostics-report-stale-text

## docs/piano-sviluppo.md: Stato

| — | `fix/diagnostics-report-stale-text` | — | Unito (livello a basso rischio): `SettingsWindowUITests.testDiagnosticsShowsARedactedReport` falliva a volte in CI con "Building the report…" dopo 30 s. Nel giro 51826306284 i pulsanti Copy, Save… e Send… erano attivi, quindi il report era pronto e solo il testo letto dall'accessibilità era vecchio. Ora ogni report è un elemento nuovo; se il test fallisce ancora, allega l'immagine della finestra. Non riprodotto in locale. |
