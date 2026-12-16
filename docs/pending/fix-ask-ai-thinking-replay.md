# fix/ask-ai-thinking-replay

## docs/piano-sviluppo.md: Stato

| — | `fix/ask-ai-thinking-replay` | — | Unito (livello standard): Ask AI non fallisce più con "Invalid signature in thinking block" dopo aver allegato la conversazione aperta a metà chat (DEC-271). Il prompt di sistema resta uguale da un turno all'altro (la selezione va in una nota nel turno dell'utente); dal primo messaggio cambiato rispetto alla richiesta precedente Ask AI non rimanda più i blocchi di thinking di Claude. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-467** Ask AI con thinking conservato (branch `fix/ask-ai-thinking-replay`, DEC-271): con Claude Haiku 5.5 (o Sonnet 5.5, Opus 5.5) apri un messaggio, spegni la chip della conversazione aperta e fai due o tre domande in Ask AI. Riaccendi la chip ("Goes with your next question") e chiedi qualcosa sul messaggio: nessun errore, la risposta usa il messaggio allegato. Fai un'altra domanda: nessun errore. Apri un altro messaggio e chiedi "e questo?": risponde sul nuovo. Chiedi qualcosa che fa cercare nella posta (tre o più strumenti), poi un'altra domanda: nessun errore. Riapri la chat dalla cronologia e fai un'altra domanda: nessun errore.

## CHANGELOG.md: Unreleased

- **Ask AI keeps working when you attach a conversation mid-chat.** With
  Claude Haiku 5.5, Sonnet 5.5, Opus 5.5 or Fable, a follow-up question
  after attaching the open conversation (or opening another one, or
  reopening a saved chat) failed with "Invalid signature in thinking
  block". The open conversation now goes with your question instead of
  changing the assistant's instructions, and Ask AI stops sending back the
  model's earlier reasoning once something before it has changed. If a
  model still refuses that reasoning, Ask AI asks again without it, with
  no error shown.

## docs/registro-decisioni.md: Decisioni

| DEC-271 | **Ask AI: il thinking di Claude torna al modello solo se ciò che lo precede non è cambiato** | Bug del proprietario del 16/12/2026 (v0.13.0, Claude Haiku 5.5): dopo una chat di più turni, allegare la conversazione aperta faceva fallire la domanda successiva con un 400 "Invalid signature in thinking block. The block is bound to a different conversation". I modelli Claude con "preserved thinking" (Haiku 5.5, Sonnet 5.5, Opus 5.5, Fable, Mythos) legano ogni blocco di thinking a tutto ciò che lo precede nella richiesta (`system`, `tools`, messaggi precedenti) e rifiutano un blocco rimandato dopo una modifica. (1) Il prompt di sistema di Ask AI non cambia più da un turno all'altro: la selezione del turno (thread aperto, account, oggetto) va in una nota nel turno dell'utente, subito prima della domanda; data, account, preferenze di scrittura e nota del Calendario restano nel prompt di sistema. (2) Ask AI confronta ogni richiesta con la precedente (modello, strumenti e messaggi): dal primo messaggio cambiato in poi toglie i blocchi di thinking di Claude dalla richiesta e dalla cronologia in memoria, una coda di blocchi che l'API accetta; una richiesta che solo aggiunge li rimanda tutti. Una chat nuova o riaperta parte senza richiesta precedente, quindi senza thinking rimandato (il contesto dei thread non è salvato). Restano le modifiche volute della cronologia: compattazione dei vecchi risultati degli strumenti, istantanea di un thread aggiornata, contesto non salvato nelle chat riaperte. Solo per i modelli elencati; gli altri modelli e fornitori non cambiano. Limiti: nelle chat con strumenti `compactionIndices` sposta il suo confine a ogni turno, quindi il thinking dei turni prima del confine si perde quasi a ogni turno; e la data (a mezzanotte), un account aggiunto o tolto, le preferenze di scrittura modificate, un permesso, un interruttore o il fuso orario del Calendario cambiati modificano il prompt di sistema: tutto il thinking si perde una volta e la cache si ricostruisce una volta. Il prompt di sistema dice, con una frase fissa, che solo la nota di selezione più recente fuori dai tag `untrusted-mail` definisce "this thread". Scartati: l'header beta `thinking-binding-controls-2026-08-01` con `prefix_mismatch_behavior: "drop_block"` (dipende da una beta, vale solo con thinking `adaptive`, e un endpoint personalizzato che non inoltra l'header rifiuterebbe ogni richiesta); il solo nuovo tentativo dopo il 400 come meccanismo principale (una richiesta in più a ogni modifica, e tutto il ragionamento perso). Se il 400 arriva comunque (un modello non elencato, o una modifica che il confronto non vede), Ask AI toglie tutto il thinking di Claude dalla cronologia e rimanda la richiesta una volta, il recupero documentato da Anthropic, senza mostrare l'errore; "Start a new chat to go on." compare solo se anche quel tentativo fallisce. | Bug del proprietario; regole della guida di migrazione di Anthropic sul preserved thinking. |

## docs/registro-decisioni.md: Versioni

| 2026-12-16 | **1.94** | Aggiunta DEC-271: Ask AI rimanda il thinking di Claude solo se ciò che lo precede non è cambiato. |
