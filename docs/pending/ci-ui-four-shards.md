# ci/ui-four-shards

## docs/piano-sviluppo.md: Stato

| — | `ci/ui-four-shards` | — | Unito (livello standard: tocca la CI): i test UI smoke passano da 3 a 4 shard. Con 3 shard ognuno aveva circa 21 minuti di test misurati, ma su runner carichi ne durava 25-30 e in due giorni quattro run sono andate oltre il limite (passo a 32 minuti, job a 38) senza alcun test fallito. Con 4 shard la stima è di 16 minuti ciascuno; limiti invariati. |

## CHANGELOG.md: Unreleased

- **CI: UI smoke tests run in four shards.** Three shards had about 21
  minutes of tests each and ran 25-30 on loaded runners; four of them timed
  out in two days with no failing test. Four shards have about 16 minutes
  each.

## docs/registro-decisioni.md: Versioni

| 2026-12-14 | **1.55** | CI: test UI smoke in 4 shard (nessuna nuova decisione). |
