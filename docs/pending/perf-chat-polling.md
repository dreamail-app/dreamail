# perf/chat-polling

## docs/piano-sviluppo.md: Stato

| — | `perf/chat-polling` | — | Unito (livello standard): il polling di Google Chat non sveglia più l'app ogni secondo. Dorme fino alla prossima scadenza (elenco, conversazione aperta, pulizia oraria) e si sveglia subito all'apertura di Chat o di una conversazione, al ritorno in primo piano, al risveglio del Mac, al ritorno online, a una finestra mostrata o coperta e alla connessione di un account; senza account Chat connesso si sveglia solo per la pulizia oraria. Intervalli invariati (DEC-119, DEC-152). Meno lavoro per giro: si riscrivono solo gli spazi cambiati, l'elenco si rilegge una volta per giro (due solo con attività nuova), il giro di 3 s della conversazione aperta rilegge l'elenco solo se la conversazione è cambiata, le foto da aggiornare si scelgono senza leggere le immagini, e la pulizia oraria rilegge la cache solo se ha tolto qualcosa, senza decodificare di nuovo tutte le foto. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-428** Polling di Chat senza tick al secondo (branch `perf/chat-polling`): con un account Chat connesso, pannello aperto su una conversazione e app in primo piano, un messaggio inviato da un altro dispositivo compare entro pochi secondi come prima; nascondendo il pannello e riaprendolo, o tornando all'app da un'altra, l'elenco si aggiorna subito; spegnendo e riaccendendo lo schermo con la conversazione aperta, i messaggi nuovi riprendono ad arrivare entro pochi secondi; staccando la rete per qualche minuto, l'elenco si aggiorna appena si torna online; in Monitoraggio Attività, a riposo, i risvegli al secondo di DreaMail non salgono di uno al secondo per Chat.

## CHANGELOG.md: Unreleased

- **Google Chat: lighter polling.** Chat no longer wakes DreaMail every
  second. It sleeps until the list or the open conversation is due, and
  wakes at once when you open Chat or a conversation, come back to the app,
  wake the Mac or get back online; without a connected Chat account it does
  not poll at all. Each poll does less work too: unchanged conversations are
  not written again, and the open conversation's 3-second read rereads the
  list only when something changed. Polling intervals are unchanged.
