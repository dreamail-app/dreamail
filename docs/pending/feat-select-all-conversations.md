# feat/select-all-conversations

## docs/piano-sviluppo.md: Stato

| — | `feat/select-all-conversations` | — | Unito (livello standard): banner "Select all N conversations" come Gmail web (DEC-262). La casella seleziona le righe caricate; il banner offre tutte le conversazioni della vista o della ricerca; un'azione di massa su tutte chiede conferma ("Confirm bulk action") e va a Gmail conversazione per conversazione, con avanzamento, Cancel ed errori parziali contati. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-446** "Select all N conversations" (branch `feat/select-all-conversations`, DEC-262): su un account reale di prova con molte conversazioni, aprire una label con più di 100 conversazioni, cliccare la casella "Select all"; il banner dice "All 100 conversations on this page are selected. Select all N conversations in <label>" con N uguale al numero di Gmail web. Cliccare il link: "All N conversations in <label> are selected. Clear selection". Archive → "Confirm bulk action" con "This action will affect all N conversations in <label>…"; Cancel non cambia nulla; di nuovo Archive → OK: le righe caricate spariscono, il banner mostra l'avanzamento con Cancel, poi l'avviso "Archived N conversations."; in Gmail web la label non ha più conversazioni in Posta in arrivo. Ripetere la selezione e verificare che "Clear selection", togliere la spunta a una riga e cambiare vista tolgano il banner. Con una ricerca il link dice "about N … in this search".

## CHANGELOG.md: Unreleased

- **Select all conversations, as in Gmail.** With every row of the list
  checked, a banner offers "Select all N conversations in Inbox" (or in the
  label, or "about N" in a search). Archive, Delete, Mark as read or unread,
  Spam, Important, Label as and Move to then act on every conversation of the
  view, after a "Confirm bulk action" prompt, including those not downloaded
  to this Mac. A progress line with Cancel shows long runs; conversations that
  could not be changed are counted. There is no Undo for these, as in Gmail;
  Delete moves to the Trash, never a permanent delete.

## docs/registro-decisioni.md: Decisioni

| DEC-262 | **"Select all N conversations", come Gmail web** | La "pagina" di Gmail sono le righe che la lista ha caricato (`selectionOrder`: 100 alla volta dalla cache, più le pagine scaricate scorrendo, DEC-124); la casella di selezione e ⌘A spuntano solo quelle, come prima. Quando sono tutte spuntate e la vista ne ha di più, sopra la lista compare il banner "All 100 conversations on this page are selected. Select all N conversations in Inbox"; il link porta a "All N conversations in Inbox are selected. Clear selection". Il banner sparisce con Clear selection, con ogni spunta tolta o messa a mano, con un'azione, cambiando vista, ricerca o account. Offerto nelle viste con un elenco Gmail (Inbox, account, Promotions, Social, Important, Starred, Sent, All Mail, Labels, una label) e nelle ricerche; non in Drafts, Spam, Trash (una riga del Cestino può essere parte di una conversazione viva, DEC-081), nelle liste locali né con filtri (chip) attivi, come DEC-124. N viene da Gmail: il `threadsTotal` della label per le viste con una sola label (esatto), altrimenti la stima `resultSizeEstimate` di `threads.list`, scritta "about N"; sommato sugli account della vista. Non si usa il conteggio locale per gli account reali: la cache tiene solo la finestra di sincronizzazione. Nella posta fittizia N è il conteggio locale (tutta la casella è sul Mac); lì la ricerca non offre il banner. Archive, Delete, Mark as read/unread, Spam/Not spam, Important/Not important, Move to inbox, Label as e Move to su "tutte" chiedono prima "Confirm bulk action" / "This action will affect all N conversations in Inbox. Are you sure you want to continue?" (OK / Cancel). Poi gli id di Gmail vengono elencati per intero (`threads.list`, 500 a pagina) prima di cambiare qualcosa, così le modifiche non spostano le pagine; le righe caricate passano dal percorso ordinario della lista (ottimistico, coda offline, ripristino su rifiuto) e le altre vanno a Gmail una conversazione alla volta con `threads.modify` (Delete con `threads.trash`, mai un'eliminazione definitiva, DEC-019 e DEC-095), con lo stesso motore di DEC-213: 4 alla volta al ritmo del contatore di quota, attesa crescente su 429 e 5xx, 404 non è un errore, senza rete o con 401/403 si ferma. Non `messages.batchModify`: lavora sui messaggi che corrispondono, non sulle conversazioni intere (un archivio da una label lascerebbe in Inbox gli altri messaggi). Il banner mostra l'avanzamento con Cancel; ciò che è già stato inviato resta; l'esito va in un avviso, un errore parziale nel banner d'errore con il numero di conversazioni non cambiate; poi la sincronizzazione porta le modifiche sul Mac. Label as e Move to valgono solo per l'account della label. Stella, Snooze, Mute, Forward as attachment e Add to Reminders restano sulle righe caricate e sono spenti (o avvisano) con "tutte" selezionate. Nessun Annulla, come Gmail: lo stato precedente delle conversazioni mai scaricate non è noto; la conferma è la protezione. | Il comportamento di Gmail web; il percorso per conversazione di DEC-213 dà il risultato di Gmail sulle conversazioni intere e raggiunge anche quelle non sincronizzate. |

## docs/registro-decisioni.md: Versioni

| 2026-12-15 | **1.84** | Aggiunta DEC-262: "Select all N conversations" come Gmail web, con conferma, avanzamento e Cancel; nessun Annulla. |
