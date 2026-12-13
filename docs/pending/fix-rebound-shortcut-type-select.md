# fix/rebound-shortcut-type-select

## docs/piano-sviluppo.md: Prove

- ☐ **C-406** Tasto riassegnato a una lettera (branch `fix/rebound-shortcut-type-select`): in Impostazioni ▸ Scorciatoie da tastiera assegna Elimina a `d`, chiudi, seleziona una conversazione in Posta in arrivo e premi `d`: va nel Cestino e la selezione non salta al primo mittente che inizia per D. Una lettera senza scorciatoia non fa nulla in lista e nella barra laterale (niente selezione per digitazione).

## CHANGELOG.md: Unreleased

- **No type-to-select in the lists.** Typing a letter that has no shortcut no
  longer jumps to the first conversation (or label) starting with it, as in
  Gmail.
