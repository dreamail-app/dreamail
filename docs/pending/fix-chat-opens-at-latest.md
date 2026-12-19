# fix/chat-opens-at-latest

## docs/piano-sviluppo.md: Prove

- ☐ **C-490** Chat si apre sull'ultimo messaggio (branch `fix/chat-opens-at-latest`): aprire dalla lista una conversazione lunga senza messaggi non letti mostra in fondo l'ultimo messaggio, intero; scorrere in alto, tornare alla lista e riaprirla porta di nuovo in fondo; con messaggi non letti si apre alla riga "Unread"; con la scheda ridotta a barra e ripristinata, o a schermo intero e ritorno, resta la posizione di prima; un messaggio in arrivo con la vista in fondo la tiene in fondo, e a vista scorsa in alto non la sposta; un messaggio tuo la porta in fondo; a schermo intero con due colonne, cambiando conversazione dalla lista si arriva all'ultimo messaggio (da verificare a mano, nessun test); in una conversazione corta, ora in fondo alla scheda, passando il mouse su un messaggio compare la barra delle reazioni e si può cliccare.

## CHANGELOG.md: Unreleased

- **Chat opens at the latest message.** Opening a conversation shows its last message in full, or the "Unread" line when there are unread messages, as in Google Chat. New messages keep you at the bottom, and leave you where you are if you scrolled up to read.
