# fix/menu-icon-highlight

## docs/piano-sviluppo.md: Stato

| — | `fix/menu-icon-highlight` | — | Unito (basso rischio): nei menu l'icona ha il colore del testo della voce, anche quando la voce è evidenziata; prima restava blu sul blu dell'evidenziazione. I pallini colorati di etichette e account non cambiano (DEC-021). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-559** Icone dei menu (branch `fix/menu-icon-highlight`, DEC-021), nella inbox demo, in chiaro e in scuro, con accento "Default" e con uno scelto: apri il menu ⋮ di un messaggio, il clic destro su una riga con un sottomenu, un menu della barra di selezione, il menu More, un menu di Compose e passa sulle voci. Atteso: icona del colore del testo, bianca come il testo sulla voce evidenziata; i pallini colorati di etichette, account e calendari restano del loro colore.

## CHANGELOG.md: Unreleased

- **Menu icons stay visible on the highlighted item.** The icon now has the
  colour of the item's text, as in other Mac menus; it used to stay blue on the
  blue highlight. The coloured dots of labels and accounts are unchanged.
