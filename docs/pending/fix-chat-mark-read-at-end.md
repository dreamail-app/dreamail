# fix/chat-mark-read-at-end

## docs/piano-sviluppo.md: Stato

| — | `fix/chat-mark-read-at-end` | — | Unito (livello standard): in una conversazione Chat aperta e scorsa verso l'alto, un messaggio nuovo arrivava sotto la parte visibile e dopo un secondo si segnava letto: chi l'aveva scritto poteva vederlo letto senza che qui fosse comparso. Ora un messaggio nuovo si segna letto solo quando la fine della conversazione è in vista, subito o quando ci si arriva (scorrendo, inviando o chiudendo una modifica); la regola è la fine della conversazione, non che ogni messaggio sia passato sullo schermo. Lo stesso per una conversazione rimessa a posto da un cambio di account o aperta di nuovo mentre è già aperta. Con il pannello ridotto alla barra del titolo perché manca lo spazio accanto a una bozza, non si segna nulla. Aprire una conversazione segna letto tutto quello che c'era, dopo un secondo, come prima. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-572** Messaggio nuovo sotto la parte visibile in Google Chat (branch `fix/chat-mark-read-at-end`): aprire una conversazione lunga, scorrere verso l'alto e farsi mandare un messaggio: la vista non si muove, il pallino resta e sul telefono la conversazione è non letta. Scorrere fino in fondo: dopo circa un secondo il pallino sparisce, anche sul telefono. Ripetere riducendo il pannello alla barra, con un solo messaggio nuovo: riaperto, il messaggio è in vista e il pallino sparisce senza scorrere. In fondo a una conversazione, aprire la modifica dell'ultimo messaggio e farsi mandare un messaggio di molte righe: resta non letto, anche sul telefono, finché la modifica non si chiude; poi è in vista e letto. Con una conversazione aperta, aprire una bozza in una finestra stretta, così Chat si riduce alla barra del titolo; farsi mandare un messaggio, passare a un'altra app e tornare: resta non letto; riaperta la Chat e raggiunta la fine, è letto. Con una conversazione aperta, aprire e chiudere una seconda finestra principale con la Chat: nella prima un messaggio nuovo in fondo si segna ancora letto.

## CHANGELOG.md: Unreleased

- **New Chat messages are read at the end of the conversation.** In an open
  Google Chat conversation scrolled up, a new message is no longer marked as
  read after a second: it is when you get to the end. Opening a conversation
  still marks everything that was there as read.
