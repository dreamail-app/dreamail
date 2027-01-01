# perf/warm-on-hover

## docs/piano-sviluppo.md: Stato

| — | `perf/warm-on-hover` | — | Unito (livello standard): il testo di una conversazione si carica dal disco quando il puntatore si ferma sulla riga, così un clic veloce lo trova già in memoria (DEC-335). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-561** Testo pronto quando il puntatore si ferma (branch `perf/warm-on-hover`, DEC-335), nella inbox demo: (1) fermati su una conversazione non letta senza cliccare: nulla cambia, né selezione, né riquadro, né stato non letto; (2) fermati e clicca subito: si apre senza trattenere la conversazione di prima; (3) scorri la lista con il puntatore fermo e trascina una riga: scorrimento fluido e nulla si apre; (4) passa il puntatore su molte righe, poi torna sulle ultime due o tre conversazioni aperte: compaiono subito; (5) menu, scheda di composizione sopra la lista e vista Labels con una sezione chiusa funzionano come prima. Con un account vero: (6) fermati su un messaggio cifrato: nessuna richiesta di passphrase, e resta da aprire come prima; (7) senza rete fermati su più righe: nessun errore.

## CHANGELOG.md: Unreleased

- **A quick click finds the text ready.** When the pointer rests on a
  conversation, DreaMail reads its text from this Mac. Nothing is selected or
  marked as read, and no server is contacted.

## docs/registro-decisioni.md: Decisioni

| DEC-335 | **Il testo si carica anche quando il puntatore si ferma su una riga** (affianca DEC-331) | Richiesta del proprietario. Con un clic veloce la lettura avviata alla pressione può non essere finita al rilascio. Dopo 80 ms di puntatore fermo su una riga parte la stessa lettura locale: nessuna richiesta di rete, nessuna immagine, nessun allegato, nulla di decifrato, segnato come letto o mostrato. Se il testo non è su questo Mac il riquadro non riceve nulla: restano in memoria solo le intestazioni, nell'unico posto in più. Ogni movimento fa ripartire l'attesa, quindi scorrere con il puntatore tutta la lista non carica una riga dopo l'altra. Non parte con un pulsante premuto, né se le righe si sono mosse sotto il puntatore fermo: serve un nuovo movimento. Una lettura per volta, vale l'ultima riga. La conversazione caricata così sta accanto alle 10 in memoria, una sola, entro gli stessi 32 MB, ed è la prima a uscire: non toglie mai quella aperta, le vicine o le ultime aperte; aprirla la rende una conversazione come le altre. Un'unica area di tracciamento per tutta la lista, non una per riga. |

## docs/registro-decisioni.md: Versioni

| 2026-12-31 | **2.58** | Aggiunta DEC-335: il testo si carica anche quando il puntatore si ferma su una riga. |
