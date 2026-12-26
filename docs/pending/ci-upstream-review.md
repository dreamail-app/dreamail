# ci/upstream-review

## docs/piano-sviluppo.md: Stato

| — | `ci/upstream-review` | — | Unito (livello standard: aggiunge un workflow e un secret): ogni mese una GitHub Action confronta con la Claude API i nuovi commit di MishMail con il codice di DreaMail e apre una issue con fix e funzioni da applicare (DEC-311). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-517** Revisione mensile di MishMail (branch `ci/upstream-review`, DEC-311), una volta su `main`: aggiungi il secret `ANTHROPIC_API_KEY` (Settings → Secrets and variables → Actions), poi Actions → "MishMail upstream review" → Run workflow con `since` = `1100f7c` e `dry_run` acceso. Il riepilogo del run mostra il testo della issue con i commit divisi in gruppi e nessuna issue viene aperta. Lanciato di nuovo senza `since`, se MishMail non ha commit dopo `0da2991` dice "Nothing to review".

## docs/registro-decisioni.md: Decisioni

| DEC-311 | **Revisione mensile di MishMail con una GitHub Action (precisa DEC-197)** | Il fork resta staccato: nessuna fusione automatica. Richiesta del proprietario: il 26 di ogni mese `upstream-review.yml` legge i commit di MishMail successivi all'ultima revisione, li confronta con DreaMail tramite la Claude API e apre una issue con i bug presenti anche qui, quelli probabili, le funzioni utili e ciò che non serve. Senza commit nuovi non apre nulla. Segnala soltanto: niente codice, branch o pull request. Il punto di ripartenza è scritto nella issue e vale solo se l'ha aperta il workflow. Il passo che usa il modello non ha il token GitHub e il modello può solo leggere i file committati dei due repository pubblici; una modifica di sicurezza compare solo nell'elenco dei commit da confrontare a mano. Costo: consumo della chiave API (secret `ANTHROPIC_API_KEY`), con un arresto a circa 10 dollari per run. |

## docs/registro-decisioni.md: Versioni

| 2026-12-26 | **2.35** | Aggiunta DEC-311: revisione mensile di MishMail con una GitHub Action. |
