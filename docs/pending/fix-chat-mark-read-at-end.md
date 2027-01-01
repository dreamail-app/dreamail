# fix/chat-mark-read-at-end

## docs/piano-sviluppo.md: Stato

| — | `fix/chat-mark-read-at-end` | — | Unito (livello standard): in una conversazione Chat aperta e scorsa verso l'alto, un messaggio nuovo arrivava sotto la parte visibile e dopo un secondo si segnava letto: chi l'aveva scritto poteva vederlo letto senza che qui fosse comparso. Ora un messaggio nuovo si segna letto solo quando la fine della conversazione è in vista, subito o quando ci si arriva (scorrendo o inviando). Aprire una conversazione la segna letta tutta dopo un secondo, come prima. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-572** Messaggio nuovo sotto la parte visibile in Google Chat (branch `fix/chat-mark-read-at-end`): aprire una conversazione lunga, scorrere verso l'alto e farsi mandare un messaggio: la vista non si muove, il pallino resta e sul telefono la conversazione è non letta. Scorrere fino in fondo: dopo circa un secondo il pallino sparisce, anche sul telefono. Ripetere riducendo il pannello alla barra, con un solo messaggio nuovo: riaperto, il messaggio è in vista e il pallino sparisce senza scorrere.

## CHANGELOG.md: Unreleased

- **Read only when you can see it.** In an open Google Chat conversation
  scrolled up, a new message below the view is no longer marked as read
  after a second: it is when you get to the end of the conversation.
