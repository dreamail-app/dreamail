# ci/release-gate-adds-runs

## docs/piano-sviluppo.md: Stato

| — | `ci/release-gate-adds-runs` | — | Unito (livello standard): `run-ci.sh --reuse`, il controllo di `make release`, somma i job di più run di push e manuali dello stesso commit (DEC-319). La sera del 27 dicembre 2026 mancavano le macchine macOS e nessuna run aveva avuto tutti e sette i job, anche se quasi ogni job era passato in una di esse. |

## docs/registro-decisioni.md: Decisioni

| DEC-319 | **Il controllo di pubblicazione somma i job di più run dello stesso commit** (estende DEC-258) | Richiesta del proprietario. Prima serviva una run verde e completa; con pochi runner macOS una run perde spesso qualche job, e ripeterla da capo ricomincia da zero. Ora, se nessuna run basta da sola, `run-ci.sh --reuse` legge tutte le run di push e manuali su quel commit, anche in corso, con tutti i loro tentativi, e per ogni job prende il risultato più recente: deve essere un successo. Un fallimento più recente non è mai coperto da un successo più vecchio, anche se il suo rilancio è in corso o non ha avuto un runner. Un job senza runner (nessun passo, nessun runner, come in DEC-258) non ha un risultato; un job mai passato ferma il controllo, quindi non può mancare uno shard. Contano anche i job che non sono test ("Shared docs", "Workflow hardening", "Changed files"); "CI result" e "Stop the run after a unit failure" seguono gli altri e non contano. Una sola run verde e completa basta ancora da sola, come prima, anche se una run successiva è fallita. Restano fuori le run di pull request, che provano un merge con `main` e non il commit. Se una run non si legge, la somma non vale e parte una run manuale, come prima. Il log dice da quale run viene ogni job. Vale anche per la prova di partenza su `main` di "Integrate dreamail-openpgp", che usa lo stesso script. |

## docs/registro-decisioni.md: Versioni

| 2026-12-28 | **2.42** | Aggiunta DEC-319: il controllo di pubblicazione somma i job di più run dello stesso commit. |
