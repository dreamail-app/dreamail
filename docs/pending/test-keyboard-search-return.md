# test/keyboard-search-return

## docs/piano-sviluppo.md: Prove

- ☐ **C-389** Invio nella ricerca come Gmail (branch `test/keyboard-search-return`): tenere il puntatore fermo sopra il pannello dei risultati, premere `/`, scrivere una parola e Invio: parte la ricerca, non si apre un messaggio; con le frecce o muovendo il mouse sulla riga, Invio esegue la riga evidenziata.

## CHANGELOG.md: Unreleased

- **Search: Return searches what you typed.** A resting mouse pointer over
  the search suggestions no longer highlights a message as you type, so
  Return runs the search as in Gmail instead of opening that message. The
  arrow keys and a moving pointer still choose a row.
