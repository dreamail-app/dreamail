# fix/chat-stays-at-end

## docs/piano-sviluppo.md: Stato

| — | `fix/chat-stays-at-end` | — | Unito (livello standard): in una conversazione Chat la vista in fondo resta in fondo, qualunque cosa cresca (messaggi inviati o ricevuti, la scheda di un link che arriva dopo, il campo di scrittura). Due cause: dopo uno scorrimento a mano la vista tornava, a ogni cambiamento, al messaggio che aveva in cima (`scrollPosition(id:)` in lettura e scrittura); e "in fondo" si fermava all'ultima riga, 12 pt prima della fine, dove macOS non segue più il contenuto. I messaggi più vecchi che arrivano sopra (la cache ne mostra fino a 50, poi Google fino a 200) lasciano ferme le righe sullo schermo, e così i più vecchi che escono da una finestra piena di 200 quando ne arrivano di nuovi. Lo scorrimento sta in `ChatTranscriptScroll`, provato dai test unitari su una vista vera. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-563** Chat resta sull'ultimo messaggio (branch `fix/chat-stays-at-end`): in una conversazione lunga scorrere in alto e tornare in fondo a mano, poi inviare più messaggi di seguito, alcuni con un link: ognuno resta visibile per intero, anche quando compare la scheda del link; un messaggio in arrivo, o il campo di scrittura che cresce, lascia in vista la fine; a vista scorsa in alto un messaggio in arrivo non sposta nulla, e un messaggio tuo porta in fondo (anche con "Send now" su uno programmato; uno che parte alla sua ora invece non sposta chi legge più su); scorrendo in alto piano, a piccoli passi, la vista non torna in fondo; con la conversazione a schermo intero, un doppio clic sulla sua riga nell'elenco non sposta la vista; mentre si modifica un messaggio la vista non si muove, e chiusa la modifica, se era in fondo, torna in fondo; aprendo una conversazione lunga con messaggi non letti, i più vecchi che arrivano un attimo dopo non spostano la riga "Unread"; a vista scorsa in alto, i messaggi arrivati durante lo stop del Mac non spostano nulla; riduzione a barra e ripristino, e apertura sulla riga "Unread", come prima.

## CHANGELOG.md: Unreleased

- **Chat stays at the latest message.** In a conversation the view follows
  the messages you send and receive, also when a link's preview card loads
  a moment later or the compose box grows. If you scrolled up to read,
  nothing moves until you send a message, also when older messages load
  above.
