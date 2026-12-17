# ci/tree-proof-merge-github

## docs/piano-sviluppo.md: Stato

| — | `ci/tree-proof-merge-github` | — | Unito (livello standard): la prova del tree (DEC-258) vale anche per un ramo tagliato prima di una modifica a `.github/` su main; `tree-proof.py` controlla che il ramo non abbia toccato `.github/` rispetto alla sua merge base con main, invece di confrontare il `.github/` della head con quello del push (DEC-277). |

## docs/registro-decisioni.md: Decisioni

| DEC-277 | **Prova del tree: conta il `.github/` del merge commit testato, non quello della head del ramo** | Modifica DEC-258. Una run di pull request esegue il workflow del merge commit che testa (`refs/pull/N/merge`), non quello della head del ramo; il record `ci-tree-<tree>` era già il tree di quel merge commit, `.github/` compreso. DEC-258 però accettava la run solo se la head del ramo aveva lo stesso tree di `.github/` del push: un ramo tagliato prima di una modifica a `.github/` su main non provava mai, anche con la run verde e completa (visto su #579, il cui push è ripartito per intero). Ora `tree-proof.py` accetta la run se il suo ramo non ha cambiato `.github/`: il tree di `.github/` della head è uguale a quello della merge base fra la head e il commit del push (API compare), e la merge base sta sulla linea first-parent di main (`git rev-list --first-parent`). Allora il merge commit testato ha preso il `.github/` di main, la run ha eseguito il workflow di main e il record è il tree che ha testato davvero; se è uguale al tree del push, anche il `.github/` testato è quello del push. Una merge base fuori dalla linea first-parent (un commit di ramo entrato in main con un merge commit) potrebbe non essere quella con cui la run ha fatto il merge: niente prova. Restano come prima: run CI (`ci.yml`) su pull request, verde, completa, dello stesso repository; mai se `.github/` è cambiato dall'ultimo push verde; mai se una ricerca fallisce. Limite già presente con DEC-258 e non allargato: il record è un artifact che la run stessa carica, quindi una run di pull request verso un altro ramo (che esegue il workflow di quel ramo; l'API non dice la base di una run) o il codice di un ramo eseguito nella run potrebbe caricarne uno falso; serve il permesso di scrittura sul repository e il tree esatto di un push futuro. |

## docs/registro-decisioni.md: Versioni

| 2026-12-17 | **2.00** | Aggiunta DEC-277: la prova del tree conta il `.github/` del merge commit testato (modifica DEC-258). |
