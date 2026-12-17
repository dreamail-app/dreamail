# fix/ui-test-flakes

## docs/piano-sviluppo.md: Stato

| — | `fix/ui-test-flakes` | — | Unito (livello basso rischio): test UI più affidabili su CI (rapporto Diagnostica con attesa di 30 s, tooltip con tre passate e movimento del puntatore, Programma invio con lingua fissata e confine del minuto, allegato con passo a puntatore fermo). Nell'app, il rapporto Diagnostica si costruisce fuori dal main actor. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-479** Impostazioni → Diagnostica (branch `fix/ui-test-flakes`): il rapporto compare subito, anche con il Mac sotto carico, e non contiene indirizzi.

## CHANGELOG.md: Unreleased

- **Diagnostics report builds off the main thread.** Settings → Diagnostics
  no longer waits for a busy main thread to redact the log.
