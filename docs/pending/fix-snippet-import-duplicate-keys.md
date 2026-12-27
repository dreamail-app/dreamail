# fix/snippet-import-duplicate-keys

## docs/piano-sviluppo.md: Stato

| — | `fix/snippet-import-duplicate-keys` | — | Unito (livello a basso rischio): importare un file di snippet con la stessa chiave scritta in due modi ("Name" e "name") non chiude più l'app; i pulsanti della sezione MCP usano nel tema scuro il colore d'accento leggibile (DEC-318). Prove: C-540. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-540** Pulsanti MCP nel tema scuro (branch `fix/snippet-import-duplicate-keys`): in Settings ▸ AI ▸ MCP e nelle finestre "Add agent…" e "Agent activity…" i titoli dei pulsanti si leggono come quelli delle altre finestre.

## CHANGELOG.md: Unreleased

- **Importing snippets no longer crashes on a repeated key.** A file with both
  "Name" and "name" in one snippet closed the app; the lowercase one is used.
