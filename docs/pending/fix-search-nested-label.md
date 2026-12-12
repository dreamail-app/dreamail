# fix/search-nested-label

## docs/piano-sviluppo.md: Prove

- ☐ **C-353** Ricerca `label:collab` con l'etichetta annidata "C/Collab" (branch `fix/search-nested-label`): trova le conversazioni come `label:C/Collab`; con due etichette annidate con la stessa foglia le trova entrambe; un'etichetta di primo livello con quel nome ha la precedenza. Da verificare in Gmail web se una foglia sola funziona anche lì.
- ☐ **C-354** Digitando `label:coll` si propone `label:c-collab`; accettandolo (Tab o clic) la ricerca trova la posta (branch `fix/search-nested-label`).

## CHANGELOG.md: Unreleased

- **Search by a sublabel's own name.** `label:collab` now finds mail labelled "C/Collab" when no top-level label is called "collab"; the full name and `label:c-collab` work as before.
