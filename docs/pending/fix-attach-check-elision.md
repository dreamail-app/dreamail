# fix/attach-check-elision

## docs/piano-sviluppo.md: Stato

| — | `fix/attach-check-elision` | — | Unito (livello a basso rischio): il controllo dell'allegato dimenticato riconosce le elisioni italiane ("l'allegato", "dell'allegato", "un'allegata"): il controllo usa la parte dopo l'ultimo apostrofo; le negazioni restano sul termine intero. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-459** Allegato dimenticato con elisione (branch `fix/attach-check-elision`): scrivi nel corpo "ecco l'allegato che ti dovevo" senza allegare file e premi Invia: compare "Did you mean to attach files?". Con "non ti mando l'allegato" o "senza l'allegato" non compare.

## CHANGELOG.md: Unreleased

- **Forgotten-attachment check understands Italian elisions.** "ecco
  l'allegato", "dell'allegato" or "un'allegata" with no file attached now
  asks "Did you mean to attach files?", as Gmail does. "senza l'allegato"
  still does not.
