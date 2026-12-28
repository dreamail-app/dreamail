# fix/esc-keeps-reading-pane

## docs/piano-sviluppo.md: Stato

| — | `fix/esc-keeps-reading-pane` | — | Unito (livello a basso rischio): Esc non nasconde più il pannello di lettura (DEC-320). Quando non restava altro da chiudere, anche al primo colpo, cambiava l'impostazione "Hide Reading Pane", che restava anche dopo il riavvio. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-542** Esc e pannello di lettura (branch `fix/esc-keeps-reading-pane`, DEC-320): con il pannello di lettura accanto all'elenco e una conversazione aperta, premere Esc cinque volte: il pannello e la conversazione restano. Con caselle spuntate, una ricerca o la conversazione a tutta finestra, ogni Esc chiude ancora una cosa sola. ⌥⌘0 e il pulsante nascondono e mostrano il pannello. Ripetere con la finestra a tutto schermo di macOS e annotare se un Esc in più ne esce. Sostituisce l'ultima frase di C-265.

## CHANGELOG.md: Unreleased

- **Esc no longer hides the reading pane.** With nothing else to close, it
  used to turn the pane off until you showed it again. Only its toolbar button and
  ⌥⌘0 do that now; Esc still closes everything else, one thing at a time.

## docs/registro-decisioni.md: Decisioni

| DEC-320 | **Esc non nasconde il pannello di lettura** | Richiesta del proprietario del 28/12/2026. Esc chiude una cosa per volta (campo di testo, selezioni, conversazione a tutta finestra, ricerca, conversazione nella finestra stretta) e poi non fa altro. Il pannello di lettura è un'impostazione che resta dopo il riavvio: la cambiano solo il suo pulsante e ⌥⌘0. La guida alle scorciatoie di Gmail non assegna a Esc la chiusura del pannello. |

## docs/registro-decisioni.md: Versioni

| 2026-12-28 | **2.43** | Aggiunta DEC-320: Esc non nasconde il pannello di lettura. |
