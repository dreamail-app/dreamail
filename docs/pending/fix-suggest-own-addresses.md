# fix/suggest-own-addresses

## docs/piano-sviluppo.md: Prove

- ☐ **C-391** Suggerimenti dei destinatari come Gmail (branch `fix/suggest-own-addresses`): con due account, nel campo A di un nuovo messaggio scrivere l'inizio dell'indirizzo dell'altro account, di un suo alias e dell'account da cui si scrive: ognuno compare tra i suggerimenti; Rispondi a tutti continua a non includere il proprio indirizzo.

## CHANGELOG.md: Unreleased

- **Your own addresses are suggested when you address a message.** As in
  Gmail, the address field now offers your other accounts, your aliases and
  the address you are sending from, ranked by how often you write to them.
  Reply all still leaves your own address out.
