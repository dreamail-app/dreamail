# perf/ui-invalidation

## docs/piano-sviluppo.md: Stato

| — | `perf/ui-invalidation` | — | Unito (livello basso rischio): meno ridisegni della finestra. Le cache del pannello di lettura non sono più osservate dal corpo radice; `historyId` esce dagli account pubblicati (come `lastSyncAt`), quindi una sincronizzazione non ridisegna più lista, barra degli account, barra laterale e menu; i menu dell'app leggono fatti piccoli che cambiano solo quando scattano; il timer della pillola nel notch non pubblica più ogni 250 ms; i tasti nel campo di ricerca non rieseguono il corpo radice; gli indirizzi propri sono memorizzati; il pre-render dei vicini riusa la scansione delle citazioni già fatta fuori dal main thread. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-427** Finestra più leggera (branch `perf/ui-invalidation`): con la casella demo, tenere premuto ↓ su 20 conversazioni; il pannello di lettura segue senza scatti, i menu Message (Reply, Archive/Move to Inbox, Next Message) sono attivi e disattivi come prima; con una ricerca attiva, svuotare il campo riporta alla casella; con un account appena aggiunto, la rotella della prima sincronizzazione appare ancora.

## CHANGELOG.md: Unreleased

- **A lighter window.** Opening a conversation, a sync, typing in the
  search field and an idle notch pill no longer redraw the whole window,
  the account rail, the sidebar or the menu bar; the neighbour pre-render
  no longer scans quotes on the main thread.
