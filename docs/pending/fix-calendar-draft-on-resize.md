# fix/calendar-draft-on-resize

## docs/piano-sviluppo.md: Stato

| — | `fix/calendar-draft-on-resize` | — | Unito (livello standard): l'evento che si sta scrivendo nel pannello Calendar non si perde più quando cambia il layout della finestra. Il testo sta nella finestra principale (`CalendarPanelSession`) e non più nel pannello, che ogni layout ricrea. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-568** Evento in scrittura e cambio di layout (branch `fix/calendar-draft-on-resize`), nella demo, con il pannello Calendar aperto, "+" e un titolo, un luogo e un ospite scritto a metà. Dopo ogni passo il testo è ancora nel pannello e non compare nessuna domanda: (1) finestra stretta sotto i tre pannelli e poi larga; (2) riquadro di lettura nascosto e mostrato (⌥⌘0); (3) conversazione a tutta finestra (⌘↩) ed Esc fuori dal pannello; (4) scrittura affiancata aperta e chiusa; (5) schermo intero, entrata e uscita; (6) cambio di account. Poi: (7) con l'editor grande (↗) aperto, ridimensiona la finestra: il testo torna nell'editor del pannello; (8) apri Ask AI: chiede "Discard unsaved changes?", Cancel lascia il testo e Ask AI chiuso, Discard chiude il pannello, che riaperto mostra oggi senza editor; (9) dopo un cambio di layout, un solo clic sul pulsante rosso della finestra: fa la stessa domanda, e Cancel lascia finestra e testo; dopo Discard la finestra sparisce e, riaperta dal Dock, torna senza l'evento e si chiude al primo clic senza domanda; lo stesso con ⌘W e con File > Close scelto con il mouse; a tutto schermo, pulsante rosso e Discard: la finestra esce da tutto schermo e poi sparisce; con due finestre (File > New Window) e un evento in scrittura in ognuna, il pulsante rosso di una fa la domanda solo lì, e dopo Discard l'evento dell'altra c'è ancora e chiudendola la domanda torna; (10) clic su un messaggio, cambio di layout, poi "j": si muove l'elenco e la "j" non finisce nel titolo; con il cursore nel titolo, negli ospiti, nel luogo o nella descrizione, dopo il cambio si continua a scrivere lì, anche su un evento già esistente; (11) dopo il cambio di account la riga Calendar mostra ancora il calendario dell'evento; (12) con l'evento aperto, scollega il calendario del suo account o rimuovi l'account: l'evento sparisce dal pannello; (13) con un evento modificato, ⌘W nelle Impostazioni chiude le Impostazioni senza domanda; (14) ⌥⌘0 quattro volte di seguito, con Calendar chiuso e poi aperto: il riquadro di lettura si nasconde e torna ogni volta; la stessa voce, "Reading Pane", è nel menu View con icona e segno di spunta, grigia con gli altri due stili di apertura; (15) con una finestra di dialogo aperta (nuova etichetta, modifica etichetta, filtro, ricorrenza personalizzata, fuso orario) e del testo scritto, ⌥⌘0 non fa nulla e il testo resta; chiusa la finestra di dialogo, funziona; (16) riquadro nascosto, apri una conversazione, Esc, poi "j" o ↓: ⌥⌘0 mostra il riquadro vuoto; senza spostarsi mostra la conversazione appena letta.

## CHANGELOG.md: Unreleased

- **An event being written stays when the window's layout changes.** Resizing
  the window, hiding the reading pane or opening side-by-side compose rebuilt
  the Calendar panel and dropped the event in its editor without asking. What
  you typed now stays in the panel, and so does the day it shows. An event of
  an account you remove or disconnect goes with it.
- **⌥⌘0 shows the reading pane again.** After it hid the pane, the same keys
  could do nothing. They now belong to View ▸ Reading Pane, a new menu item,
  and do nothing while a dialog is open. With the pane hidden, a conversation you
  only moved to with j/k or the arrows no longer opens when the pane is shown.
