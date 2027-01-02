# perf/footer-after-rows

## docs/piano-sviluppo.md: Stato

| — | `perf/footer-after-rows` | — | Unito (livello standard): all'avvio la lista costruisce solo le righe che si vedono. Il piè di lista "Load older conversations" entrava nella tabella prima delle righe, e AppKit misurava ogni riga inserita sopra di esso; ora entra dopo. Per questo all'avvio, con la finestra piena, non si carica più subito la seconda pagina: arriva scorrendo verso il fondo, o da sola se la lista è più corta della finestra. In una lista vuota il piè di lista resta com'era. Prove: C-579 |

## docs/piano-sviluppo.md: Prove

- ☐ **C-579** Piè di lista dopo le righe (branch `perf/footer-after-rows`), con più di 50 conversazioni nella Posta in arrivo. (1) Avviare l'app: la lista si vede piena, senza salti né righe vuote. (2) Subito dopo l'avvio, senza scorrere, fare clic sulla casella di selezione: "All N conversations on this page are selected" conta solo la prima pagina (raggruppata per data: 50, più quelle in Priority più vecchie della pagina). (3) Scorrere fino in fondo: le altre compaiono da sole, pagina dopo pagina. (4) Aprire una vista più corta della finestra con posta più vecchia su Gmail (un'etichetta con poche conversazioni): le più vecchie arrivano senza clic. (5) Aprire un'etichetta senza nulla in locale: compare "Loading older messages…" e poi la posta. Filtrare per non lette dove non ce ne sono: "No conversations match these filters", e con "Clear filters" la lista torna piena. (6) Passare da una vista vuota alla Posta in arrivo e tornare: nessun salto. (7) `j`, `k` e le frecce dall'alto; ⇧↓ e ⇧J estendono la selezione, ⇧ clic sulle caselle prende l'intervallo. (8) Con VoiceOver scorrere la lista dall'alto al fondo: righe, intestazioni, azioni e piè di lista si leggono come prima. (9) Scorrere molto in basso, aprire una conversazione a tutta finestra e tornare alla lista: la posizione è quella di prima; chiudere e riaprire l'app con una conversazione aperta lontana dall'alto: la lista la mostra.

## CHANGELOG.md: Unreleased

- **Less work when DreaMail opens.** At launch the conversation list builds
  only the rows you can see, so a large mailbox shows sooner. Older
  conversations load when you scroll towards the end, or by themselves when
  the list is shorter than the window.
