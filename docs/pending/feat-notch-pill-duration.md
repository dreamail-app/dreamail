# feat/notch-pill-duration

## docs/piano-sviluppo.md: Stato

| — | `feat/notch-pill-duration` | — | Unito (livello standard): durata della pillola di nuova mail nel notch, a scelta (DEC-301). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-506** Durata della pillola (branch `feat/notch-pill-duration`, DEC-301): Settings → General → "Keep on screen" compare solo con lo stile Notch; con 4, 6 e 12 secondi "Send test notification" resta per quel tempo; con "Until I close it" resta finché non la si chiude con X, due mail mostrano "+1" e la seconda compare chiudendo la prima; "Sending…" e "Sent" hanno i tempi di sempre. Con la pillola senza limite: passando a 6 secondi se ne va dopo 6 s; passando a "macOS notifications" sparisce subito; condividendo lo schermo con una presentazione o in mirroring si nasconde entro pochi secondi e torna alla fine; scollegando e ricollegando il display si ripresenta.

## CHANGELOG.md: Unreleased

- **Choose how long the notch pill stays.** Settings → General → "Keep on
  screen": 4, 6 (default) or 12 seconds, or until you close it. It applies to
  new mail only.

## docs/registro-decisioni.md: Decisioni

| DEC-301 | **Durata della pillola di nuova mail nel notch** | Scelta in Settings → General, sotto "Show on" e solo con lo stile Notch: 4, 6 (predefinito, come prima) o 12 secondi, oppure finché non la si chiude. Vale solo per le pillole di nuova mail (anche quella di prova); "Sending…" e "Sent" tengono i loro tempi; i banner di macOS li decide il sistema. Con "Until I close it" le mail successive aspettano in coda, dalla più vecchia, contate da "+N"; si passa alla successiva chiudendo con X (o Esc nel campo risposta), con un'azione, o leggendo, archiviando o eliminando la mail altrove. Un cambio di impostazione vale anche per la pillola già a schermo; lasciando lo stile Notch le pillole di mail spariscono. Una pillola senza limite si nasconde (non si elimina) mentre si presenta (DEC-236), controllo ogni 3 secondi. La scelta viaggia con l'esportazione delle impostazioni. |

## docs/registro-decisioni.md: Versioni

| 2026-12-25 | **2.25** | Aggiunta DEC-301: durata della pillola di nuova mail nel notch. |
