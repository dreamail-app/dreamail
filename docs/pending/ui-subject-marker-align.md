# ui/subject-marker-align

## docs/piano-sviluppo.md: Stato

| — | `ui/subject-marker-align` | — | Unito (livello a basso rischio): il segno di importanza accanto all'oggetto nel pannello di lettura è centrato sulla prima riga dell'oggetto, come in Gmail (prima stava appoggiato alla linea di base e sembrava alzato), a ogni dimensione del testo. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-458** Segno di importanza allineato all'oggetto (branch `ui/subject-marker-align`): apri "Re: Design review Monday" e una conversazione non importante: il segno (pieno blu o contorno grigio) è centrato in verticale sulla prima riga dell'oggetto, non più alto. Prova con Impostazioni → Aspetto → Dimensione del testo al minimo e al massimo, in chiaro e in scuro, e con un oggetto lungo su più righe: il segno resta sulla prima riga. Clic e tooltip invariati.

## CHANGELOG.md: Unreleased

- **Importance marker aligned with the subject.** In the reading pane the
  marker next to the subject sat above the text; it is now centred on the
  first line of the subject, at every text size, as in Gmail.
