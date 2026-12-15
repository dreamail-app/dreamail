# ui/select-all-checkbox

## docs/piano-sviluppo.md: Stato

| — | `ui/select-all-checkbox` | — | Unito (livello basso): casella "Seleziona tutto" a sinistra della barra filtri della lista, con menu (Tutti, Nessuno, Lette, Non lette, Con stella, Senza stella) come Gmail web; tre stati. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-439** Casella "Seleziona tutto" come Gmail (branch `ui/select-all-checkbox`): a sinistra dei filtri della lista, allineata ai cerchi delle righe, in tema chiaro e scuro e in ogni densità. Vuota, spuntata con tutte le righe caricate, con "−" se alcune. Clic: seleziona tutte le righe caricate, o deseleziona se già tutte. Il menu accanto offre All, None, Read, Unread, Starred, Unstarred. Vale anche nei risultati di ricerca.

## CHANGELOG.md: Unreleased

- **Select all, as in Gmail.** A select-all box sits at the left of the list's
  filter bar, with a menu to select All, None, Read, Unread, Starred or
  Unstarred conversations among the loaded ones.
