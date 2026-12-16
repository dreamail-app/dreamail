# feat/ask-ai-new-chat-per-email

## docs/piano-sviluppo.md: Stato

| — | `feat/ask-ai-new-chat-per-email` | — | Unito (livello basso rischio): in Ask AI, aprire un'altra e-mail avvia una chat nuova e vuota, come il pannello Gemini di Gmail (DEC-274). La chat precedente resta in "Recent" e si riapre come prima. Restano la chat vuota, la stessa e-mail, l'elenco senza selezione, la chat generale (senza e-mail o con la chip tolta) e la chat con una risposta in corso o una card di conferma. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-471** Una chat nuova per ogni e-mail in Ask AI (branch `feat/ask-ai-new-chat-per-email`, DEC-274): (1) apri un'e-mail A, apri Ask AI e fai una domanda; apri un'e-mail B: il pannello mostra una chat vuota con la chip di B; in "Recent" c'è la chat su A, che si riapre con domande e risposte. (2) Riapri da "Recent" la chat su A e apri l'e-mail C: la chat resta (una chat riaperta è generale); fai una domanda su C e apri l'e-mail D: chat nuova, e la chat riaperta è ancora in "Recent". (3) Fai una domanda su A, chiudi Ask AI, apri B e riapri Ask AI: chat nuova; fai una domanda su A, chiudi Ask AI, apri B, torna su A e riapri Ask AI: la chat resta. (4) Con una chat vuota apri altre e-mail: nessuna chat nuova in "Recent". (5) Fai una domanda su A e fai di nuovo clic su A nell'elenco: la chat resta. (6) Fai una domanda su A e torna all'elenco senza selezione (per esempio passando a una cartella vuota): la chat resta. (7) Senza e-mail aperta fai una domanda, poi apri un'e-mail: la chat resta. (8) Su A togli la chip della conversazione aperta, fai una domanda e apri B: la chat resta. (9) Fai su A una domanda lunga e apri B mentre la risposta arriva: la risposta finisce nella stessa chat; apri C: chat nuova. (10) Chiedi su A di archiviarla o di inviare una bozza e, con la card di conferma visibile, apri B: la card e la chat restano. (11) Allega con "Attach" un'altra conversazione, fai una domanda su A e apri B: chat nuova, senza allegati.

## CHANGELOG.md: Unreleased

- **Ask AI starts a new chat for each e-mail.** As in Gmail, opening
  another e-mail while a chat is about the one you had open starts a new,
  empty chat about the new e-mail, so questions about different e-mails
  no longer mix. The earlier chat stays in the chat menu under Recent. A
  chat stays when it is empty, when you come back to the same e-mail or to
  the list, when it is a general chat (started with no e-mail open, or
  with the e-mail's chip removed), and while an answer or a confirmation
  is still pending.

## docs/registro-decisioni.md: Decisioni

| DEC-274 | **Ask AI: una chat nuova per ogni e-mail, come Gmail** | Richiesta del proprietario del 16/12/2026. In Gmail web, passare da una conversazione all'altra chiude la chat del pannello Gemini e le chat precedenti restano nella cronologia; DreaMail teneva la stessa chat e spostava solo la chip del contesto, quindi domande su e-mail diverse finivano in una sola chat. Regole: (1) una chat "riguarda un'e-mail" quando ha almeno un messaggio e la sua ultima domanda è partita con quell'e-mail selezionata e la chip della conversazione aperta accesa; Riprova non cambia l'e-mail della chat. (2) Quando l'e-mail selezionata diventa un'altra, Ask AI avvia una chat nuova e vuota sulla nuova e-mail: subito se il pannello è aperto, altrimenti alla successiva apertura del pannello, se l'e-mail selezionata è ancora diversa. (3) La chat precedente resta salvata ed elencata in "Recent", come con "New chat". (4) Restano la chat: vuota; con la stessa e-mail; con nessuna e-mail selezionata (ritorno all'elenco); generale (iniziata senza e-mail aperta, o con la chip tolta, anche dopo l'ultima domanda); con una risposta in corso o una card di conferma in attesa, senza interromperle: il controllo vale al cambio successivo o alla successiva apertura del pannello. (5) Le conversazioni allegate a mano non impediscono la chat nuova (Gmail non le ha) e non passano alla nuova chat. (6) L'e-mail di una chat è tenuta solo in memoria, senza modifiche al database: una chat riaperta dalla cronologia è generale finché una nuova domanda non parte con un'e-mail selezionata, poi segue le stesse regole. | Richiesta del proprietario; comportamento del pannello Gemini di Gmail web. |

## docs/registro-decisioni.md: Versioni

| 2026-12-16 | **1.97** | Aggiunta DEC-274: Ask AI avvia una chat nuova per ogni e-mail, come Gmail. |
