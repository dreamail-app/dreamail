# perf/keep-window-on-close

## docs/piano-sviluppo.md: Stato

| — | `perf/keep-window-on-close` | — | Unito (livello standard): chiudere l'ultima finestra principale (pulsante rosso, ⌘W, File > Close) la nasconde invece di distruggerla; l'icona nel Dock la mostra di nuovo com'era, con la conversazione aperta e la risposta in corso (DEC-344). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-576** Chiudere e riaprire la finestra (branch `perf/keep-window-on-close`, DEC-344), nella inbox demo: (1) apri una conversazione a metà lista, scorri lista e messaggio, scrivi qualche parola in una risposta, chiudi con il pulsante rosso e clicca l'icona nel Dock: la finestra torna subito, una sola, con conversazione, posizioni e risposta; lo stesso con ⌘W e con File > Close, senza suono di errore; (2) a finestra chiusa, ognuno di questi la riporta senza aprirne una seconda: ⌘N, menu dell'icona nel Dock (account, New Message), icona nella barra dei menu, una notifica, un link `mailto:`, "Undo" nella notch durante l'invio, Help > Keyboard Shortcuts; la voce File > New Window ha l'icona; (3) con due finestre, chiuderne una la chiude davvero e nell'altra Invio, `n` e `p` funzionano; lo stesso con due finestre unite in schede; (4) a tutto schermo il pulsante rosso esce prima da tutto schermo, poi la finestra sparisce e non resta uno spazio vuoto; (5) chiudi con una conversazione non letta aperta prima che scada l'attesa, e fai arrivare un messaggio in quella aperta: restano non letti finché la finestra non torna; lo stesso in Chat, con suono e notifica; (6) a finestra chiusa apri Settings e premi `e`, `#`, Invio, ⌘Z, ⌘A: la posta non cambia; le voci del menu Message sono disattivate; (7) con un evento di Calendar modificato, pulsante rosso, ⌘W e File > Close con il mouse chiedono "Discard unsaved changes?" nella finestra; dopo Discard la finestra sparisce; (8) a finestra chiusa archivia dal telefono e rimuovi un account da Settings: riaprendo, la lista è aggiornata e di quell'account non resta nulla; (9) a finestra chiusa, ⌘Q e poi riapri DreaMail: si apre una finestra, con la dimensione di prima, anche con "Close windows when quitting" disattivato in Impostazioni di Sistema; il riavvio dell'aggiornamento e Logout non si bloccano; (10) chiudi con un popover aperto e riapri: nessun resto sullo schermo.

## CHANGELOG.md: Unreleased

- **DreaMail comes back as you left it.** When you close the last window,
  DreaMail keeps it ready. Click the Dock icon and it returns with the same
  conversation, scroll position and reply in progress. Messages stay unread
  while the window is closed.

## docs/registro-decisioni.md: Decisioni

| DEC-344 | **L'ultima finestra principale, chiusa dall'utente, si nasconde e non si distrugge** | Richiesta del proprietario: riaprire DreaMail dal Dock dopo il pulsante rosso era lento, perché SwiftUI ricostruiva tutta la finestra. Come fanno altre app per Mac, pulsante rosso, ⌘W e File > Close tolgono la finestra dallo schermo e il Dock la mostra di nuovo com'era. Con più finestre, chiuderne una che non è l'ultima la chiude davvero; di nascosta ce n'è al massimo una. Ogni modo di aprire la finestra (Dock, ⌘N, notifica, notch, barra dei menu, `mailto:`) mostra quella nascosta. Finché è nascosta vale come chiusa: nessun tasto e nessuna voce del menu Message agisce, posta e Chat non si segnano lette, le notifiche arrivano. Una bozza in corso si salva subito e resta aperta. A tutto schermo la finestra esce prima da tutto schermo e torna a dimensione normale. Con un foglio o un avviso aperto si chiude come prima. La domanda di Calendar sulle modifiche non salvate resta prima di ogni chiusura, ora anche con File > Close scelto con il mouse. Il delegato della finestra è di SwiftUI: DreaMail ne mette uno davanti, che decide solo la chiusura e passa il resto. Costo: la memoria della finestra resta occupata anche a finestra chiusa. |

## docs/registro-decisioni.md: Versioni

| 2027-01-01 | **2.67** | Aggiunta DEC-344: l'ultima finestra principale chiusa si nasconde e non si distrugge. |
