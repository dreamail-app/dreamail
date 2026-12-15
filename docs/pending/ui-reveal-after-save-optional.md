# ui/reveal-after-save-optional

## docs/piano-sviluppo.md: Stato

| — | `ui/reveal-after-save-optional` | — | Unito (livello basso): salvare un allegato (Salva con nome, Salva tutti) o scaricare un messaggio .eml non apre più Finder. Mostra l'avviso "Saved “nome”" ("Saved N attachments" per la cartella), come il download di Gmail nel browser. Nuova opzione Settings ▸ General ▸ Downloads "Show saved files in Finder", spenta di default, riporta la rivelazione in Finder. Inclusa nel backup delle impostazioni. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-437** Rivelare in Finder è opzionale (branch `ui/reveal-after-save-optional`, DEC-249): salvare un allegato con "Save As…", poi "Save all", poi scaricare un messaggio: Finder non si apre e compare l'avviso "Saved …". In Settings ▸ General ▸ Downloads attivare "Show saved files in Finder" e ripetere: Finder si apre con il file (o la cartella) selezionato e nessun avviso.

## CHANGELOG.md: Unreleased

- **Saved files no longer open Finder.** Saving an attachment or downloading a
  message shows a short "Saved …" notice, as Gmail does in the browser.
  Settings → General → "Show saved files in Finder" brings the Finder window
  back.

## docs/registro-decisioni.md: Decisioni

| DEC-249 | **Dopo il salvataggio, Finder solo su richiesta** | Come il download di Gmail nel browser, salvare un allegato o un messaggio non apre Finder: compare un avviso. L'opzione "Show saved files in Finder" (Settings ▸ General, spenta di default, chiave `showSavedFilesInFinder`) ripristina la rivelazione. Non riguarda l'aggiornamento dell'app. |

## docs/registro-decisioni.md: Versioni

| 2026-12-15 | **1.71** | Aggiunta DEC-249: Finder dopo il salvataggio solo su richiesta. |
