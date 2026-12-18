# ui/appearance-defaults

## docs/piano-sviluppo.md: Stato

| — | `ui/appearance-defaults` | — | Unito (livello basso rischio, per scelta del proprietario): nuovi valori predefiniti. Colore d'accento: "Default" è il celeste di Gmail web `#d3e3fd`, passato per la stessa regola di contrasto di ogni colore scelto (DEC-283, modifica DEC-035 e DEC-077); rimossi il blu fisso con testo bianco, il colore di selezione del sistema e la famiglia `…OrSystem`. Densità dell'elenco e della barra laterale: Compact (DEC-284, modifica DEC-076). Dimensione del testo: la scala scorre di un gradino, predefinita 0,9 (nuova scala 0,7 / 0,8 / 0,9 Default / 1,0 / 1,15 / 1,3 / 1,45). Ordine predefinito della barra di scrittura: Help me write, Signature, Attach, Link, Drive, grassetto … Heading, Bullet, Quote, Snippets, Math. Le scelte già salvate restano. |

## CHANGELOG.md: Unreleased

- **New defaults.** The default accent colour is Gmail's light blue (#d3e3fd),
  drawn like any picked colour, including the selected row and sidebar item;
  list and sidebar density are Compact; text size starts one step smaller
  (the ladder is now 0.7 to 1.45, and "Default" is 0.9); the compose toolbar
  starts in the order Help me write, Signature, Attach, Link, Insert files
  using Drive, then the format tools with Snippets before Math. Choices you
  already made are kept (a stored text size of 1.0, which older versions
  also wrote just by opening Settings, stays "Large"; ⌘0 or Reset Text Size
  gives the new default). Highlights drawn as a wash of the accent use its
  readable shade, so they show on a pale accent too.

## docs/registro-decisioni.md: Decisioni

| DEC-283 | **Colore d'accento predefinito: il celeste di Gmail** (modifica DEC-035 e DEC-077) | "Default" in Settings → Appearance → Accent color è `#d3e3fd`, il celeste di Gmail web, passato per la stessa regola di ogni colore scelto (riempimento, inchiostro, glifo, testo, controllo, bordo di selezione, in chiaro e in scuro). La riga o la voce di barra laterale selezionata si dipinge nell'accento anche con "Default": il colore di selezione del sistema non si usa più. Un valore salvato uguale a `#d3e3fd` (maiuscole comprese) conta come "Default". Restano blu di sistema solo i punti che non dipendono dall'accento. Chi non ha un valore salvato (o ha "") riceve il nuovo predefinito; ogni altra scelta resta. |
| DEC-284 | **Altri valori predefiniti: densità Compact, testo più piccolo, ordine della barra di scrittura** (modifica DEC-076) | Per scelta del proprietario: "List density" e "Sidebar density" partono da Compact (DEC-076 dava Comfortable). Dimensione del testo: la scala diventa 0,7 Smallest, 0,8 Small, 0,9 Default, 1,0 Large, 1,15 Extra Large, 1,3 Huge, 1,45 Largest (1,6 cade, un valore salvato si porta al gradino più vicino); il predefinito è 0,9 e "Reset Text Size" vi torna. Barra di scrittura: ordine predefinito Help me write, Signature, Attach, Link, Insert files using Drive, Bold, Italic, Strikethrough, Code, Heading, Bullet list, Quote, Snippets, Math. Chi ha già salvato un valore o un ordine lo mantiene (un 1,0 salvato conta come scelta e resta "Large", anche se le versioni precedenti lo scrivevano aprendo semplicemente Settings → Appearance; da ora Settings scrive solo se il valore è fuori scala; ⌘0 / "Reset Text Size" dà il nuovo predefinito); "Reset toolbar order" dà il nuovo ordine. |

## docs/registro-decisioni.md: Versioni

| 2026-12-18 | **2.06** | Aggiunte DEC-283 (celeste di Gmail come accento predefinito, modifica DEC-035 e DEC-077) e DEC-284 (densità Compact, scala del testo con predefinito 0,9, nuovo ordine della barra di scrittura; modifica DEC-076). |
