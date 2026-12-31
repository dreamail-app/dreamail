# ci/release-on-last-train

## docs/piano-sviluppo.md: Stato

| — | `ci/release-on-last-train` | — | Unito (livello standard: tocca la CI): l'ultimo treno prima di una release, `ci/train-N-release`, può portare anche la raccolta dei documenti e la versione, così la run di push su `main` non ripete i job macOS (DEC-334). `CLAUDE.md` corretto su rilanci, run manuali e ripresa della CI da parte di `make release`. |

## docs/registro-decisioni.md: Decisioni

| DEC-334 | **L'ultimo treno prima di una release porta anche la raccolta dei documenti** (usa la prova del tree di DEC-258; ne modifica la regola sul rilancio) | Richiesta del proprietario, dalla release dopo la 0.14.7. Finora la raccolta (`docs/collect-<data>`: documenti, sezione datata del changelog, `MARKETING_VERSION`) si univa dopo i treni e, poiché `project.yml` conta come codice, la run di push su `main` ripeteva tutti i job macOS su codice già provato. Ora la raccolta può essere l'ultimo ramo di un treno chiamato `ci/train-N-release`: solo con quel nome esatto `check-shared-docs.py` accetta le modifiche ai documenti condivisi; gli altri treni le rifiutano come prima, e ogni ramo si controlla da solo prima di salire sul treno. `delete-closed-train.yml` cancella anche questi rami. Il ramo della raccolta si taglia dal treno, con un solo commit, e dopo lo squash degli altri rami si ribasa su `main` (`git rebase --onto origin/main HEAD~1`). Senza il ribasamento il tree non sarebbe lo stesso: per git la raccolta non ha mai avuto i frammenti nati sul treno, quindi lo squash li lascerebbe su `main`. Prima di unire, il tree del ramo deve essere uguale a quello del treno; allora la run di push trova la prova e `make release` la accetta con i controlli che ha già. Se i tree sono diversi, o se il treno cambia `.github/`, la run di push ripete tutto come prima: nessun controllo si perde. Limite: i rami del treno non hanno ancora un numero di pull request, quindi le loro righe del piano restano con "—". Rilanci: un job che non ha mai avuto un runner non ha un risultato, quindi rilanciarlo non consuma l'unico rilancio concesso a un job fallito. DEC-258 diceva il contrario; `run-ci.sh` lo fa già da DEC-327, ora vale anche per i treni. |

## docs/registro-decisioni.md: Versioni

| 2026-12-30 | **2.57** | Aggiunta DEC-334: l'ultimo treno prima di una release porta anche la raccolta dei documenti; il rilancio di un job senza runner non conta (modifica DEC-258). |
