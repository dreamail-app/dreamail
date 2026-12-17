# fix/bench-smooth-noise

## docs/piano-sviluppo.md: Stato

| — | `fix/bench-smooth-noise` | — | Unito (livello basso rischio): `make bench-smooth-compare` ripete ogni albero 3 volte (`--runs N`), alternando riferimento e albero corrente, confronta le mediane e segnala una regressione solo se supera il 10%, la soglia fissa e le esecuzioni non si sovrappongono (anche la migliore dell'albero corrente è peggiore della peggiore del riferimento); stampa la tabella di ogni esecuzione e la dispersione; il log di un'esecuzione fallita del riferimento non viene più cancellato. Lo stesso codice confrontato con sé stesso non fallisce più per rumore. Strumento locale, non in CI. |

## docs/registro-decisioni.md: Decisioni

| DEC-279 | **Benchmark di fluidità: esecuzioni ripetute e alternate, mediane, regola della non sovrapposizione (modifica DEC-260)** | Modifica la regola di confronto di DEC-260; metriche, build e strumento restano. `compare` esegue ogni albero `--runs N` volte (3 per default), alternando riferimento e albero corrente (A B A B …; `--this-first` inizia dall'albero corrente), così un carico che cambia durante la sessione pesa su entrambi. Si confrontano le mediane di p99 e quota di intervalli persi: regressione solo se la mediana è più del 10% peggiore, peggiore di almeno la soglia fissa di DEC-260 (un intervallo di refresh; 0,5 punti) e le esecuzioni non si sovrappongono (la migliore dell'albero corrente è peggiore della peggiore del riferimento). Scartata una soglia derivata dalla dispersione (max − min): un solo valore anomalo in uno dei due alberi la alzava oltre la regressione e la nascondeva. Limite: un valore anomalo alto tra le esecuzioni del riferimento può ancora nascondere una regressione; `--runs 5` lo riduce. La tabella di ogni esecuzione è stampata appena finita e la dispersione sotto le mediane, per leggere quanto era rumorosa la sessione. Un confronto dura circa 20 minuti. Il vecchio consiglio di ripetere un fallimento su una macchina scarica resta valido per un caso dubbio. |

## docs/registro-decisioni.md: Versioni

| 2026-12-17 | **2.02** | Aggiunta DEC-279: benchmark di fluidità con esecuzioni ripetute e alternate, mediane e regola della non sovrapposizione (modifica DEC-260). |
