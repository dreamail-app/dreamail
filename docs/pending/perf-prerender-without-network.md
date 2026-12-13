# perf/prerender-without-network

## docs/piano-sviluppo.md: Stato

| — | `perf/prerender-without-network` | — | Unito (livello standard; review ponytail full e audit di sicurezza): con "Load remote images" su "Always" la conversazione precedente e la successiva vengono preparate in anticipo anche così, senza rete; ↓/↑ e j/k mostrano subito il corpo e le immagini arrivano all'apertura. I `<link>` del messaggio non arrivano più a WebKit (DEC-232). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-417** Apertura rapida con le immagini su "Always" (branch `perf/prerender-without-network`, DEC-232): con "Load remote images" su "Always" (il predefinito), il proprietario scorre l'elenco con ↓/↑ e con j/k su newsletter con immagini e verifica che il corpo compaia subito, senza riquadro vuoto né salto, e che poi arrivino le immagini; che un mittente fidato, "Load images" su un messaggio e l'impostazione "Ask each time" si comportino come prima; che il passaggio del mouse su un link mostri ancora la destinazione e che Modifica ▸ Trova (⌘F) trovi il testo nel corpo appena aperto.

## CHANGELOG.md: Unreleased

- **Faster ↓/↑ with remote images set to Always.** The previous and next
  conversations are now prepared ahead with this setting too, with their
  images blocked, so moving through the list shows the email at once; its
  images then load in place, as before, and only once you open it. No
  request of any kind goes out for a message you have not opened: `<link>`
  tags in a message are dropped too, since WebKit opened a connection for a
  `preconnect` link even with images blocked, and DNS prefetching of links
  is turned off.

## docs/registro-decisioni.md: Decisioni

| DEC-232 | **Anteprima dei vicini anche con le immagini su "Always", senza rete** (precisa DEC-033) | La conversazione precedente e la successiva si preparano in anticipo anche quando la loro apertura carica le immagini remote: sempre con le immagini bloccate (CSP e regola di contenuto), con quelle già nella cache cifrata. All'apertura il corpo preparato compare subito e la versione con le immagini si carica dietro, in un secondo `WKWebView`; quella preparata resta a schermo finché la nuova non ha un'altezza, poi una dissolvenza di 0,08 s; se il messaggio ha già un'altezza salvata (aperto prima con le immagini), la versione preparata non la cambia, così la scheda non si accorcia per poi riallungarsi. La raccolta delle immagini in background aspetta il caricamento della versione con le immagini, come prima. Motivo: con "Always", il predefinito, l'anteprima non partiva mai e ogni ↓ era un'apertura a freddo (misure nel PR). Inoltre i `<link>` del messaggio (anche non chiusi) vengono tolti prima di WebKit, in entrambe le varianti, e la ricerca DNS anticipata dei link è spenta nell'intestazione fidata (`x-dns-prefetch-control`, che il messaggio non può riaccendere): WebKit apriva una connessione per `rel=preconnect` nonostante CSP e regole, cioè il mittente sapeva di un messaggio mostrato con le immagini bloccate o preparato senza essere aperto. Gmail toglie i `<link>` allo stesso modo; nessun altro uso ne risente, perché la CSP ne rifiutava già fogli di stile, icone e preload. Restano invariati: nessuna richiesta prima dell'apertura (DEC-033), mittenti fidati, "Load images", "Ask each time", capienza del pool (3). |

## docs/registro-decisioni.md: Versioni

| 2026-12-13 | **1.53** | Aggiunta DEC-232: anteprima dei vicini anche con le immagini su "Always", senza rete; `<link>` tolti dal messaggio. |
