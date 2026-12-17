# feat/open-at-login

## docs/piano-sviluppo.md: Stato

| — | `feat/open-at-login` | — | Unito (livello basso rischio): Impostazioni → Generali, «Open DreaMail at login» con `SMAppService.mainApp`, spento di default, stato riletto dal sistema; se serve l'approvazione, riga e pulsante per Elementi login ed estensioni (#549). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-480** Apri DreaMail al login (branch `feat/open-at-login`, DEC-278): Impostazioni → Generali → «Open DreaMail at login» è spento; accendilo, DreaMail compare in Impostazioni di Sistema → Generali → Elementi login ed estensioni; rimuovilo da lì, riattiva DreaMail: l'interruttore è spento; riaccendilo e riavvia il Mac: DreaMail si apre.

## CHANGELOG.md: Unreleased

- **Open DreaMail at login.** Settings → General → "Open DreaMail at login"
  (off by default) starts the app when you sign in, so scheduled sends and
  notifications keep working. If macOS needs your approval, a button opens
  System Settings → General → Login Items & Extensions.

## docs/registro-decisioni.md: Decisioni

| DEC-278 | **Apri al login: spento di default, stato reale del sistema** | Interruttore in Impostazioni → Generali con `SMAppService.mainApp` (nessun helper). Spento di default, come vuole macOS. Mostra lo stato reale (riletto all'apparizione e all'attivazione dell'app); con `.requiresApproval` una riga e un pulsante aprono Elementi login ed estensioni. Errori: messaggio breve, interruttore allo stato reale. Gmail web non ha un equivalente. Sotto test UI c'è sempre un finto servizio. |

## docs/registro-decisioni.md: Versioni

| 2026-12-17 | **2.01** | Aggiunta DEC-278: apri al login. |
