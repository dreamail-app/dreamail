# ci/base-counts-manual-runs

## docs/piano-sviluppo.md: Stato

| — | `ci/base-counts-manual-runs` | — | Unito (livello standard): il push su `main` si confronta con l'ultima run CI verde su `main`, automatica o manuale (DEC-298) |

## docs/registro-decisioni.md: Decisioni

| DEC-298 | **Il push su main si confronta con l'ultima run verde su main, anche manuale** (modifica la base usata da DEC-258) | Il job "Changed files" cercava solo l'ultima run di *push* verde. La 0.14.1 era diventata verde con una run manuale (`workflow_dispatch`), che non contava: la base restava un commit più vecchio e un push di sole schermate ripeteva tutti i job macOS. Ora conta la più recente fra le run di push e quelle manuali verdi su `main`. Una run manuale non ha una base e quindi esegue sempre tutto: vale come prova quanto una di push. Le run di pull request e di release restano escluse (una pull request da un fork può avere un ramo di nome `main`). Senza un risultato si costruisce tutto, come prima. |

## docs/registro-decisioni.md: Versioni

| 2026-12-23 | **2.22** | Aggiunta DEC-298: il push su main si confronta con l'ultima run verde su main, anche manuale. |
