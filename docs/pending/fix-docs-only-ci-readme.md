# fix/docs-only-ci-readme

## docs/piano-sviluppo.md: Stato

| — | `fix/docs-only-ci-readme` | — | Unito (livello standard): una modifica solo a README.md, CONTRIBUTING.md o SECURITY.md non avvia più i job macOS (DEC-253). La ricerca del prodotto rimosso in quei tre file passa dal test Swift a `scripts/precheck.py`, che il job Linux "Shared docs" esegue su ogni pull request e push; `needs-build.py` li aggiunge ai file saltati. |

## docs/registro-decisioni.md: Decisioni

| DEC-253 | **Le modifiche solo alla documentazione, README, CONTRIBUTING e SECURITY compresi, non avviano i job macOS** | Decisione del proprietario (2026-12-15, opzione A), dopo che #562 e #563, modifiche al solo README, hanno avviato due giri macOS completi. Estende il salto dei job macOS per le modifiche solo alla documentazione introdotto in #53 (`.github/scripts/needs-build.py`, nessuna DEC finora): README.md, CONTRIBUTING.md e SECURITY.md entrano nei file saltati. L'unico test che li leggeva, `RemovedProductReferenceTests`, non li legge più; la stessa ricerca, con gli stessi tre pattern, gira su Linux in `scripts/precheck.py`, che il job "Shared docs" esegue su ogni pull request e push, anche quando i job macOS sono saltati. Makefile e project.yml restano nel test Swift (sono codice). Nessun `paths-ignore` in `ci.yml`: "CI result" deve continuare a riportare l'esito su ogni pull request. |

## docs/registro-decisioni.md: Versioni

| 2026-12-15 | **1.75** | Aggiunta DEC-253: le modifiche solo a README, CONTRIBUTING e SECURITY non avviano i job macOS; la ricerca del prodotto rimosso in quei file gira su Linux. |
