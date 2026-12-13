# fix/compose-chip-separators

## docs/piano-sviluppo.md: Prove

- ☐ **C-390** Destinatari come Gmail (branch `fix/compose-chip-separators`): in Nuovo messaggio digita `a@example.com` + spazio, `b@example.com` + virgola, `c@example.com` + Tab, e incolla `a@x.com, b@y.com; c@z.com`: ognuno diventa un chip. `Mario ` + spazio resta testo; con i suggerimenti aperti spazio e virgola non scelgono il suggerimento.

## CHANGELOG.md: Unreleased

- **Recipients become chips on a space.** In To, Cc and Bcc, a space after
  a complete email address turns it into a chip, as in Gmail. A name such as
  "Mario Rossi" can still be typed to search contacts.
