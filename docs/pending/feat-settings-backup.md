# feat/settings-backup

## docs/piano-sviluppo.md: Stato

| — | `feat/settings-backup` | — | Unito (livello standard): Settings ▸ General ▸ "Export settings…" e "Import settings…" (#499): un file `.dreamail-settings` (JSON) con le preferenze di DreaMail su una lista consentita, i frammenti, le viste salvate e le firme; nessun segreto, account o posta. L'importazione controlla tutto il file, mostra cosa cambia e chiede conferma; un file non valido non cambia nulla. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-430** File delle impostazioni (branch `feat/settings-backup`, DEC-243): nell'inbox demo il proprietario cambia tema, dimensione del testo e una scorciatoia, aggiunge un frammento, una vista salvata e una firma, poi Settings ▸ General ▸ "Export settings…" e salva il file; apre il file in un editor di testo e verifica che contenga quelle impostazioni e nessun token, chiave o indirizzo oltre a quelli dell'account nelle firme, nei frammenti e nelle viste; rimette tema, testo e scorciatoia come prima, poi "Import settings…" sceglie il file e verifica che la conferma elenchi cosa cambia, che "Cancel" non cambi nulla e che "Import" riporti tema, testo, scorciatoia e (senza doppioni) frammento, vista e firma; infine importa un file modificato a mano (versione 2, o testo non JSON) e verifica che compaia l'errore e che nulla cambi.

## CHANGELOG.md: Unreleased

- **Back up and restore settings in one file.** Settings ▸ General ▸
  "Export settings…" saves a `.dreamail-settings` file with your
  preferences (appearance, notifications, shortcuts, compose, AI
  preferences, layout), snippets, saved views and signatures. "Import
  settings…" checks the whole file, shows what it will change and asks
  first. Accounts, passwords, AI keys and OpenPGP keys are never in the
  file: sign in to each account again after an import.

## docs/registro-decisioni.md: Decisioni

| DEC-243 | **File delle impostazioni: lista consentita, niente segreti, conferma prima di scrivere** | Gmail web non ha un file del genere: le sue impostazioni stanno nell'account Google e seguono l'utente ovunque. DreaMail ne tiene molte solo sul Mac, quindi Settings ▸ General offre "Export settings…" e "Import settings…" con un file `.dreamail-settings` (JSON, `format` e `version` 1). Dentro: solo le preferenze di un elenco esplicito di chiavi (`SettingsBackup.preferences`, ognuna con tipo e limiti) e, dal database, frammenti, viste salvate e firme con i loro predefiniti. Fuori, sempre: token OAuth, segreto client Google, chiavi e indirizzi dei fornitori di AI e di Ollama, MCP, chiavi OpenPGP, posta, cache, le altre tabelle, le preferenze per account e i mittenti "looks safe". L'importazione legge e controlla tutto il file prima di scrivere: un'altra versione o un file danneggiato non cambia nulla e mostra un errore; chiavi sconosciute e valori di tipo o misura sbagliati si saltano e si contano. Righe esistenti con lo stesso nome restano (nessun doppione); le firme di account non presenti sul Mac si saltano e la conferma dice di accedere e importare di nuovo. Le righe si scrivono in una transazione, poi le preferenze (#499). |

## docs/registro-decisioni.md: Versioni

| 2026-12-14 | **1.65** | Aggiunta DEC-243: file delle impostazioni, lista consentita, niente segreti. |
