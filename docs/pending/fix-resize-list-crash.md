# fix/resize-list-crash

## docs/piano-sviluppo.md: Stato

| — | `fix/resize-list-crash` | — | Unito (livello standard): ridimensionare la finestra oltre la soglia dei tre pannelli non chiude più l'app. Il cambio di layout, che toglie la barra laterale e la lista e le ricrea, si applica quando il ridimensionamento finisce (`LiveResizeHold`, DEC-340). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-566** Ridimensionare la finestra (branch `fix/resize-list-crash`, DEC-340), nella demo, con il riquadro di lettura: (1) trascina l'angolo fino alla misura minima e poi di nuovo in largo, dieci volte, senza lasciare e lasciando ogni volta: l'app resta aperta; (2) durante il trascinamento restano i tre pannelli, più stretti; al rilascio in stretto resta la lista, o la conversazione se era aperta, e in largo tornano i tre pannelli con le larghezze di prima, senza lampi; (3) dopo il rilascio ↓, ↩ ed Esc agiscono sulla lista visibile e la riga selezionata è la stessa; (4) lo stesso con la barra laterale ridotta e con il pannello Calendar aperto; (5) con Ask AI aperto la conversazione può sparire fino al rilascio del mouse, poi il layout è quello giusto; (6) una volta ciascuno: schermo intero (entrata e uscita), zoom con doppio clic sulla barra del titolo e affiancamento a metà schermo, in largo e in stretto: l'app resta aperta e il layout corrisponde alla larghezza.

## CHANGELOG.md: Unreleased

- **Resizing the window no longer quits the app.** Dragging the window's edge
  past the width where the reading pane goes away, or comes back, could end
  DreaMail. The panes now stay while you drag, and the layout changes when you
  let go.

## docs/registro-decisioni.md: Decisioni

| DEC-340 | **Il layout della finestra cambia alla fine del ridimensionamento** | Il passaggio tra tre pannelli e finestra stretta (soglia di 1080 pt, invariata) toglie barra laterale e lista e le ricrea. Durante il trascinamento del bordo AppKit chiude il ridimensionamento di ogni lista mentre la toglie, ne costruisce tutte le righe e SwiftUI può interrompere l'app (SIGABRT in AttributeGraph). Il layout sullo schermo resta quindi fino al rilascio, e i pannelli intanto si stringono; al rilascio si applica quello della nuova larghezza. Stessa regola del pannello Calendar, che passa sopra la colonna solo a mouse rilasciato. Scartato: tenere montati tutti i layout e nasconderli, perché raddoppia liste e barre degli strumenti e lascia elementi nascosti a VoiceOver e al tasto Tab. |

## docs/registro-decisioni.md: Versioni

| 2026-12-31 | **2.63** | Aggiunta DEC-340: il layout della finestra cambia alla fine del ridimensionamento. |
