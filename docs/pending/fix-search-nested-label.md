# fix/search-nested-label

## docs/piano-sviluppo.md: Prove

- ☐ **C-353** Suggerimento di ricerca per un'etichetta annidata (branch `fix/search-nested-label`): digitando `label:coll` o `label:colla` con l'etichetta "C/Collab" compare la riga `label:C/Collab` (nome vero, maiuscole e barra, come Gmail web) con la parte digitata in grassetto; accettarla trova le conversazioni.
- ☐ **C-354** Un'etichetta con spazi, virgolette, parentesi o graffe si suggerisce con la grafia a trattini (`label:my-stuff`); `label:C/Collab` e `label:c-collab` trovano entrambe la posta, `label:collab` da sola no (come Gmail).

## CHANGELOG.md: Unreleased

- **Label suggestions use the label's own name.** Typing `label:coll` in the search field now suggests `label:C/Collab` for a nested label "C/Collab", as Gmail web does, instead of `label:c-collab`.
