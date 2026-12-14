# perf/sync-idle

## docs/piano-sviluppo.md: Stato

| — | `perf/sync-idle` | — | Unito (livello standard: sync e database; review ponytail full e audit di sicurezza): un passaggio di sync che non trova nulla di nuovo non scrive più nel database (prima: `historyId` riscritto uguale e `lastSyncAt` a ogni passaggio, 2 righe al minuto per account, quindi il log WAL mai vuoto e checkpoint con `incremental_vacuum` ogni 5 minuti); `lastSyncAt` si salva quando il passaggio cambia la posta o ogni 10 minuti, e l'ora mostrata viene dalla memoria. L'elenco delle etichette si legge ogni 10 minuti, a ogni sync chiesto dall'utente, o subito se la history nomina un'etichetta sconosciuta (anche su un messaggio nuovo); `applyLabels` legge le righe una volta sola. Le patch di etichette della history leggono le righe a blocchi e non scrivono una riga rimasta uguale. Il ricaricamento dell'elenco ricava il conteggio Inbox e il badge dai conteggi per account (1-2 query in meno su 11-12). Il badge del Dock si ridipinge solo quando il numero cambia (riprova all'attivazione dell'app). Il menu della barra dei menu ordina solo gli id e riusa i conteggi per account. Il calcolo dei contatti dall'intestazione dei messaggi all'avvio parte dopo 20 secondi o alla prima richiesta di suggerimenti. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-429** Sync a riposo senza scritture (branch `perf/sync-idle`), con un account reale e la posta ferma: (1) lasciare DreaMail aperta 10 minuti senza toccarla: in Application Support il file `mail.sqlite-wal` resta a 0 byte (o non cresce) tra un passaggio e l'altro, salvo una scrittura ogni 10 minuti; (2) la barra in basso dice "Updated just now" / "1 minute ago" dopo ogni passaggio, come prima; (3) creare un'etichetta in Gmail web e applicarla a un messaggio, oppure creare un filtro che la applica alla posta nuova e farsi mandare un messaggio: l'etichetta compare in DreaMail entro un minuto; rinominarne una senza applicarla: il nome nuovo compare entro 10 minuti, o subito con Sync dalla barra; (4) segnare letto e non letto da Gmail web: conteggi della barra laterale, badge degli account, badge del Dock e notifiche come prima; (5) appena aperta l'app, premere `c` e scrivere l'inizio di un indirizzo usato: i suggerimenti compaiono subito; rispondere subito a un messaggio: il chip del destinatario ha il nome; `/` con campo vuoto mostra i mittenti principali; (6) con "Show in menu bar" acceso, il menu elenca le stesse conversazioni non lette e gli stessi conteggi del Dock.

## CHANGELOG.md: Unreleased

- **Lighter when idle.** A sync pass that finds no new mail no longer
  writes to the database, so the cache's log stays empty and no periodic
  cleanup runs for nothing; the label list is read every 10 minutes, on a
  sync you start, and at once when mail names a label not seen yet. List reloads run fewer
  count queries, the Dock badge is repainted only when its number changes,
  and the contact suggestions are built 20 seconds after launch or when
  first needed.
