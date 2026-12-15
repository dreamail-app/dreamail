# feat/html-fidelity-harness

## docs/piano-sviluppo.md: Stato

| — | `feat/html-fidelity-harness` | — | Unito (livello standard): banco di prova della resa HTML (#542). `make fidelity` scarica i modelli pubblici elencati in `scripts/fidelity-corpus.txt` (https, solo raw.githubusercontent.com, file fissati a un commit, sha256 verificato, limite di 2 MB e 30 s) in `build/fidelity/corpus/`, mai nel repository, e li rende con i messaggi HTML della casella demo attraverso la pipeline del pannello di lettura (`HTMLFidelityTests`, attivo solo con `DREAMAIL_FIDELITY_OUT`): 700 px, chiaro e scuro, immagini remote caricate e bloccate. `make fidelity-compare REF=…` rende REF in un worktree temporaneo, confronta i pixel e scrive un rapporto HTML ordinato dal peggiore. Strumento manuale, non un controllo di CI (DEC-259). |

## docs/registro-decisioni.md: Decisioni

| DEC-259 | **Banco di prova della resa HTML: strumento manuale, corpus mai nel repository** | Le prove unitarie dell'HTML (`HTMLBody*Tests`) controllano il codice, non la resa: un cambio a CSP, modo scuro, larghezze o rimozione dei pixel di tracciamento può rovinare l'aspetto delle newsletter senza che una prova fallisca (#542). Si scelgono: un elenco di modelli pubblici (`scripts/fidelity-corpus.txt`: nome, sha256, licenza, URL) scritto per DreaMail dai progetti originali (Cerberus e il modello di Lee Munroe, MIT; sendwithus, Apache-2.0; Mailchimp Email Blueprints, CC BY-SA 3.0), non copiato da Hyperbox (GPL-3.0, solo idee); i modelli si scaricano al momento in `build/` (ignorato da git) e non si committano mai, perché ognuno resta sotto la sua licenza e CC BY-SA obbliga a condividere allo stesso modo; il download accetta solo https, solo raw.githubusercontent.com, solo file fissati a un commit, al più 2 MB in 30 s, e rifiuta un file il cui sha256 non è quello dell'elenco. La resa usa la pipeline reale in un test (`HTMLFidelityTests`, che senza `DREAMAIL_FIDELITY_OUT` termina subito), non una modalità nascosta dell'app. È uno strumento manuale e non un controllo di CI: WebKit cambia leggermente tra versioni di macOS e le immagini remote arrivano dalla rete; si usa sui cambi alla pipeline HTML, confrontando rese fatte sullo stesso Mac. |

## docs/registro-decisioni.md: Versioni

| 2026-12-15 | **1.81** | Aggiunta DEC-259: banco di prova della resa HTML, strumento manuale con corpus scaricato e mai committato. |
