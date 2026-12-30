# perf/faster-message-open

## docs/piano-sviluppo.md: Stato

| — | `perf/faster-message-open` | — | Unito (livello standard): il testo di una conversazione si carica dal disco quando il mouse scende sulla riga, non al rilascio, così al clic il riquadro non trattiene la conversazione di prima mentre lo legge (DEC-331). La memoria del riquadro passa da 4 a 10 conversazioni, con lo stesso limite di byte. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-557** Apertura più rapida al clic (branch `perf/faster-message-open`, DEC-331), nella inbox demo: (1) clicca una dopo l'altra conversazioni mai aperte: si aprono al rilascio, più in fretta di prima, senza salti né riquadro vuoto; (2) tieni premuto su una riga non letta senza rilasciare: selezione, riquadro, stato non letto e contatori non cambiano; trascina fuori e rilascia: non si apre e non cambia nulla; (3) clic destro, ⌘ clic, ⇧ clic, casella, stella, marcatore e azioni al passaggio del mouse funzionano come prima e non aprono nulla; (4) doppio clic e clic sulla riga già evidenziata aprono la conversazione; (5) lo stesso con la lista stretta (righe su tre linee), nella vista Labels con una sezione chiusa e con testo grande; (6) j/k, frecce, apertura da ricerca e da notifica come prima; (7) torna su una delle ultime due o tre conversazioni aperte: compare subito. Con un account vero: (8) una riga nel Cestino di una conversazione ancora viva mostra solo i messaggi eliminati.

## CHANGELOG.md: Unreleased

- **A click opens a message sooner.** DreaMail reads the text from this Mac
  when you press the mouse button, so it is ready when you release it. Going
  back to a conversation you just left is faster too. A press alone still
  selects nothing, marks nothing as read and contacts no server.

## docs/registro-decisioni.md: Decisioni

| DEC-331 | **Il testo si carica alla pressione del mouse; l'apertura resta al rilascio** (affianca DEC-314) | Richiesta del proprietario: vedere prima il messaggio cliccato. Dei 163 ms misurati dalla pressione allo schermo, circa 60 sono un primo disegno con la conversazione di prima ancora trattenuta mentre il testo si legge dal disco. Alla pressione su una riga parte la stessa lettura locale dell'apertura (`warmPressedThread`), e basta: nessuna selezione, nessun segno di lettura, nessuna richiesta di rete, nessuna immagine segnata come usata. Il precaricamento della conversazione precedente e successiva resta com'è. Non carica nulla con ⌘, ⇧ o ⌃, né col tasto destro. Sui pulsanti della riga (casella, stella, Archivia) legge un testo locale e non cambia altro: escluderli toglierebbe la funzione a un terzo della riga stretta. La pressione la vede un monitor di eventi che non li trattiene: un gesto sulle righe toglierebbe i clic alla lista. La riga si ricava dall'ordine delle sezioni; se fosse sbagliata si caricherebbe un'altra conversazione, senza mai aprirla. La copia in memoria per il riquadro tiene 10 conversazioni invece di 4 (circa le ultime tre aperte, ciascuna con le due vicine), come l'archivio da cui copia, con lo stesso limite di 32 MB di prima; i testi sono condivisi con l'archivio, non duplicati, e ciò che la svuota non cambia. |

## docs/registro-decisioni.md: Versioni

| 2026-12-30 | **2.54** | Aggiunta DEC-331: il testo si carica alla pressione del mouse, l'apertura resta al rilascio. |
