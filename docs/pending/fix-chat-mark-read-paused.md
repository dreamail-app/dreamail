# fix/chat-mark-read-paused

## docs/piano-sviluppo.md: Stato

| — | `fix/chat-mark-read-paused` | — | Unito (livello standard): una conversazione Chat letta mentre l'account è in pausa dopo un 429 si segnava letta solo qui, e sul telefono poteva restare non letta fino al messaggio seguente. Ora è letta qui subito e Google lo sa alla prima lettura dopo la pausa, fino all'ultimo messaggio caricato e mai più indietro di quanto letto altrove; lo stesso se il 429 arriva proprio al segno di lettura. Una conversazione aperta senza messaggi caricati (pausa, caricamento fallito) non si segna più letta da sola: chi ha scritto poteva vederla letta senza che qui fosse comparso nulla. Il segno automatico arriva al più all'ultimo messaggio caricato e non torna mai indietro; una conversazione davvero vuota (messaggi scaduti) si segna ancora aprendola; "Mark as read" del menu vale per tutto. In attesa sta solo in memoria: uscendo da DreaMail durante la pausa si perde, e scollegando o rimuovendo l'account si cancella. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-570** Letto durante una pausa di Google Chat (branch `fix/chat-mark-read-paused`), da fare quando compare "Google Chat is busy": aprire una conversazione non letta, che qui diventa letta dopo circa un secondo; entro un minuto dalla fine dell'avviso (con il pannello in vista) è letta anche sul telefono, e resta letta qui. Aprendo durante la pausa una conversazione che resta vuota, resta non letta qui e sul telefono finché i messaggi non compaiono. Con una conversazione aperta e DreaMail in primo piano, tre messaggi mandati uno dopo l'altro in pochi secondi: il pallino sparisce.

## CHANGELOG.md: Unreleased

- **Read in DreaMail, read on your phone.** A Google Chat conversation you
  read while Google asks DreaMail to slow down is now marked as read on your
  other devices too, as soon as the wait ends. A conversation whose messages
  could not be loaded is no longer marked as read just because you opened it.
