# perf/open-on-press

## docs/piano-sviluppo.md: Stato

| — | `perf/open-on-press` | — | Unito (livello standard): con il riquadro di lettura accanto alla lista, una conversazione si apre quando il mouse scende sulla riga, non al rilascio (DEC-341). Con il pulsante tenuto 80 ms il messaggio compare 63-76 ms prima. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-569** Apertura alla pressione (branch `perf/open-on-press`, DEC-341), nella inbox demo con il riquadro di lettura: (1) premi su una riga non selezionata e tieni premuto: il messaggio compare subito; al rilascio non cambia altro; (2) su una non letta premi, trascina fino a un'altra riga e rilascia: si apre la prima, poi al rilascio la seconda, come oggi; la prima resta non letta; un nuovo clic la segna come letta dopo il ritardo scelto; (3) ⌘, ⇧, ⌃ e ⌥ clic, clic destro, casella, stella, marcatore e azioni al passaggio del mouse funzionano come prima e, tenuti premuti, non aprono nulla; lo stesso con la lista larga su una riga, con quella stretta su tre e con testo grande; (4) una riga selezionata o spuntata si apre al rilascio; doppio clic come prima; (5) una bozza apre il suo editor solo al rilascio; (6) apri un messaggio lungo da caricare e premi subito su un altro: si vede il secondo; (7) tieni premuto mentre la lista scorre o arriva posta: al rilascio si apre la riga che ora sta sotto il puntatore, come oggi, e quella premuta resta non letta; (8) a finestra intera, con il riquadro nascosto e in una finestra stretta si apre al rilascio; (9) da un'altra app, il primo clic sulla finestra si comporta come prima; (10) scorri di lato una riga e clicca Archive: agisce e non apre nulla; (11) j/k, frecce, Invio e VoiceOver come prima; (12) tieni premuto, passa a un'altra app con ⌘⇥ e rilascia: nessun blocco, e al ritorno Invio o un clic sulla riga la segnano come letta. Con il riquadro accanto alla lista sostituisce i punti 1 e 2 di C-557 e, per il trascinamento, il punto 3 di C-561.

## CHANGELOG.md: Unreleased

- **A message opens when you press the mouse button.** With the reading pane
  beside the list, DreaMail no longer waits for the release. A press you drag
  away does not mark the message as read. Check boxes, stars, drafts and
  clicks with a modifier key work as before.

## docs/registro-decisioni.md: Decisioni

| DEC-341 | **Con il riquadro di lettura una conversazione si apre alla pressione del mouse** (cambia DEC-331; diverso da Gmail sul web) | Richiesta del proprietario: togliere dall'attesa il tempo in cui il pulsante resta premuto. Vale solo per una pressione semplice del tasto sinistro, nella finestra già in primo piano, su una riga non selezionata, non spuntata e senza bozze. In tutti gli altri casi (⌘, ⇧, ⌃, ⌥, tasto destro, prima pressione che attiva la finestra, azioni di scorrimento aperte) resta il comportamento di prima: apre il rilascio. Le colonne dei pulsanti della riga (casella, stella, marcatore, azioni al passaggio del mouse) sono escluse in base alla posizione, perché SwiftUI non dice quale pulsante sta sotto un punto: lì, anche a pulsanti nascosti, decide il rilascio. A finestra intera, con il riquadro nascosto o in una finestra stretta apre il rilascio: la conversazione prende il posto della lista e la riga sparirebbe da sotto il puntatore. L'attesa per segnare come letto parte dal rilascio sulla stessa riga, come prima; se la pressione finisce altrove la conversazione resta non letta finché non la si apre di nuovo, con un clic o con Invio; lo stesso se il rilascio non arriva mai all'app. Le righe non si possono trascinare: già prima, trascinando con il pulsante premuto, al rilascio la lista apriva la riga all'altezza del puntatore, anche fuori dalla lista o se le righe erano scorse. Resta così, ma ora prima si vede per un momento la conversazione premuta. Aprire carica il testo mancante e le immagini remote secondo le impostazioni, anche se poi si trascina via: la pressione non si annulla. Misurato dalla pressione al messaggio sullo schermo, mediane con il pulsante tenuto 80 ms: testo semplice da 207-210 a 134 ms, HTML già aperto da 216 a 143, HTML mai aperto da 250 a 187. Con un tocco rilasciato subito non cambia nulla. |

## docs/registro-decisioni.md: Versioni

| 2026-12-31 | **2.64** | Aggiunta DEC-341: con il riquadro di lettura una conversazione si apre alla pressione del mouse (cambia DEC-331). |
