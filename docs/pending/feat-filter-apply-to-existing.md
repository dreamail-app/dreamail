# feat/filter-apply-to-existing

## docs/piano-sviluppo.md: Stato

| — | `feat/filter-apply-to-existing` | — | Unito (livello standard): casella "Also apply filter to N matching conversations" nel dialogo dei filtri, come Gmail web; applica le azioni del filtro alle conversazioni già presenti su Gmail (DEC-213). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-355** Conteggio sul server (branch `feat/filter-apply-to-existing`, DEC-213): in "New filter" con un account Gmail vero, scrivendo un mittente la casella accanto a Create filter, non spuntata, dice "Also apply filter to N matching conversations." con lo stesso N della ricerca `from:(…)` in Gmail web (fino a 5.000, poi "5,000+").
- ☐ **C-356** Applica alle conversazioni esistenti (branch `feat/filter-apply-to-existing`): con Skip the Inbox, Apply the label e Star it e la casella spuntata, Create filter crea il filtro e le conversazioni trovate escono dalla Posta in arrivo con etichetta e stella, anche in Gmail web; un avviso mostra l'avanzamento e poi "Filter applied to N conversations.".
- ☐ **C-357** Delete it e Never send to Spam (branch `feat/filter-apply-to-existing`): con Delete it le conversazioni trovate vanno nel Cestino (si recuperano da lì), mai eliminate per sempre; un filtro con solo Never send it to Spam ha la casella disattivata.
- ☐ **C-358** Errore parziale (branch `feat/filter-apply-to-existing`): togliendo la rete a metà di un'applicazione grande, il banner dice "Filter applied to X of N conversations; Y couldn't be changed (…)."; il filtro resta creato.

## CHANGELOG.md: Unreleased

- **Apply a new filter to existing mail, as in Gmail.** The filter dialog
  has Gmail's "Also apply filter to N matching conversations" checkbox
  next to Create filter (and Save), off by default. N is counted on Gmail
  with the filter's search. Ticked, the filter's actions also reach every
  matching conversation now: "Delete it" moves to Trash, "Never send it to
  Spam" is for new mail only. Progress and the outcome show in a notice; a
  partial failure says how many conversations were not changed.

## docs/registro-decisioni.md: Decisioni

| DEC-213 | **"Also apply filter to N matching conversations", come Gmail web** | Nel dialogo dei filtri (nuovo e modifica, come Gmail) una casella accanto a Create filter/Save, non spuntata. N viene da Gmail: i criteri diventano la ricerca di Gmail web (`from:(…) to:(…) subject:(…) parole -{parole} has:attachment larger:N`, spam e cestino esclusi) e `threads.list` conta le conversazioni fino a 5.000 (10 pagine), oltre scrive "5,000+" (assunzione: Gmail web mostra "many" per i conteggi grandi). Con la casella spuntata, dopo che Gmail ha salvato il filtro, la ricerca viene ripresa per intero e le azioni vanno a ogni conversazione con `threads.modify` (Delete it con `threads.trash`, mai un'eliminazione definitiva), 4 alla volta e al ritmo del contatore di quota del client, con attesa crescente (1, 2, 4 s) su 429 e 5xx; per conversazione, come le azioni di massa, perché Gmail web agisce sulle conversazioni intere e la chiamata per conversazione raggiunge anche i messaggi non ancora sincronizzati. "Never send it to Spam" vale solo per la posta nuova; "Categorize as" sposta la conversazione fuori dalle altre schede; Importance aggiunge o toglie IMPORTANT. Una conversazione sparita (404) non conta come errore; senza rete o con un 401/403 l'applicazione si ferma. L'avanzamento e l'esito vanno in un avviso, un errore parziale nel banner con il numero di conversazioni non cambiate; poi la sincronizzazione porta le modifiche sul Mac. Nessun Annulla: lo stato precedente di conversazioni mai scaricate non è noto (Gmail web non lo offre). Nella posta fittizia i filtri restano in memoria e le azioni vanno sulle righe locali che corrispondono. | Il comportamento di Gmail web; le chiamate per conversazione costano più quota di `messages.batchModify` ma danno lo stesso risultato di Gmail sulle conversazioni intere. |

## docs/registro-decisioni.md: Versioni

| 2026-12-12 | **1.34** | Aggiunta DEC-213: "Also apply filter to N matching conversations", come Gmail web. |
