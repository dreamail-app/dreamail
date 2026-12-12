# ui/importance-marker-position

## docs/piano-sviluppo.md: Prove

- ☐ **C-372** Marcatore di importanza a sinistra, come Gmail (branch `ui/importance-marker-position`, DEC-216): nella lista stretta il marcatore sta sulla riga del mittente, dopo la casella di selezione e prima del mittente; oggetto e anteprima restano allineati al mittente con e senza marcatore; il cerchio di selezione è sempre visibile, non solo al passaggio del mouse; nessuna sovrapposizione con il pallino dei non letti e il cerchio di selezione al passaggio del mouse (densità compatta e comoda, riga selezionata).

## CHANGELOG.md: Unreleased

- **Importance marker before the sender.** In the narrow message list the
  marker (» ›, or the tag) now sits at the left of the sender line, as in
  Gmail, instead of at the right of the snippet line. The selection circle is
  now always visible at the left of each row, not only on hover.

## docs/registro-decisioni.md: Decisioni

| DEC-216 | **Precisa DEC-170: marcatore prima del mittente nella lista stretta** | Nella lista a tre righe (stretta) il marcatore sta sulla riga del mittente, dopo la casella e prima del pallino e del mittente; la stella resta a destra, come Gmail web. Una colonna di larghezza fissa tiene allineati mittente, oggetto e anteprima anche senza marcatore. Nella lista larga a una riga l'ordine resta casella, stella, marcatore, mittente. Il cerchio di selezione è sempre visibile (come Gmail), con il pallino dei non letti accanto. Dimensioni, colori, tooltip, clic e accessibilità invariati. |

## docs/registro-decisioni.md: Versioni

| 2026-12-12 | **1.37** | Aggiunta DEC-216: marcatore di importanza prima del mittente nella lista stretta (precisa DEC-170). |
