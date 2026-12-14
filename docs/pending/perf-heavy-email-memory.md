# perf/heavy-email-memory

## docs/piano-sviluppo.md: Stato

| — | `perf/heavy-email-memory` | — | Unito (livello standard; review ponytail full e audit di sicurezza): una newsletter lunga aperta nel pannello di lettura non tiene più in memoria la grafica dell'intero corpo, solo della parte a schermo; il processo WebContent passa da circa 150 MB a circa 30 MB su una newsletter di prova di 66 KB (DEC-233). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-418** Memoria delle newsletter lunghe (branch `perf/heavy-email-memory`, DEC-233): il proprietario apre una newsletter lunga e la scorre veloce fino in fondo e di nuovo in cima, con il trackpad e con la barra, in tema chiaro e scuro, poi da in fondo passa con j/k a un'altra newsletter lunga, e verifica che non compaiano zone vuote; che il passaggio del mouse su un link mostri la destinazione; che Modifica ▸ Trova (⌘F) trovi una parola in fondo al corpo e la porti a schermo; che Stampa e l'ingrandimento del testo funzionino come prima; in Monitoraggio Attività "DreaMail Web Content" resta sotto i 60 MB circa con la newsletter a schermo.

## CHANGELOG.md: Unreleased

- **Less memory for long emails.** A long newsletter on screen kept its
  whole length as graphics in memory, about 150 MB for a typical one; now
  only the part on screen and near it is kept, about 30 MB. Scrolling,
  link hover, Find and printing work as before.

## docs/registro-decisioni.md: Decisioni

| DEC-233 | **Corpo HTML: grafica solo per la parte visibile** | Il `WKWebView` del corpo è alto quanto il messaggio e scorre dentro la conversazione (resta così: card, altezza misurata, stampa e ricerca non cambiano), quindi WebKit teneva in memoria le piastrelle grafiche (IOSurface) dell'intero corpo: circa 130 MB su una newsletter lunga, a schermo finché il messaggio resta aperto. Ora ogni web view del pool ha `_clipsToVisibleRect` (SPI di WebKit, impostata via KVC come `drawsBackground` e solo se il metodo esiste), così WebKit disegna solo la parte visibile e un margine attorno. Scartate: limitare l'altezza della web view con scorrimento interno, o farla scorrere da sé all'altezza del pannello, che cambiavano layout, misura dell'altezza e scorrimento della conversazione per lo stesso risultato. Se una versione futura di WebKit togliesse la SPI, un test unitario fallisce e il comportamento torna quello di prima (più memoria, nessun errore). |

## docs/registro-decisioni.md: Versioni

| 2026-12-14 | **1.54** | Aggiunta DEC-233: corpo HTML, grafica solo per la parte visibile. |
