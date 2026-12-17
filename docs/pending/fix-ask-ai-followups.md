# fix/ask-ai-followups

## docs/piano-sviluppo.md: Stato

| — | `fix/ask-ai-followups` | — | Unito (livello standard): seguiti di Ask AI (DEC-275). I vecchi risultati degli strumenti si compattano a blocchi di sei invece di uno in più a ogni turno, così quasi ogni turno solo aggiunge alla richiesta (cache e thinking di Claude restano); il contesto di un'e-mail allegata elenca i nomi dei suoi allegati, dentro il blocco `untrusted-mail`; un turno dell'assistente torna al modello con i blocchi nell'ordine in cui sono arrivati; la scheda di conferma dei riassunti AI nomina la conversazione per oggetto invece che per id. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-472** Ask AI e gli allegati (branch `fix/ask-ai-followups`, DEC-275): apri un'e-mail con un PDF allegato (per esempio "Q3 budget.pdf") e chiedi in Ask AI qualcosa che si trova solo nel PDF (una data, un importo): la risposta nomina il file e lo legge con lo strumento degli allegati, senza che tu dica che c'è un allegato. Con Claude Haiku 5.5 (o Sonnet 5.5, Opus 5.5) continua la stessa chat con domande che fanno cercare nella posta finché gli strumenti usati in tutto sono più di otto: nessun errore, le risposte restano coerenti.
- ☐ **C-473** Scheda di conferma dei riassunti AI (branch `fix/ask-ai-followups`, DEC-275): apri un'e-mail, chiedi in Ask AI "salva un riassunto AI di questa conversazione": la scheda dice "Save an AI summary on the conversation “<oggetto>”" con l'oggetto dell'e-mail, non un id. Rifiuta, poi chiedi di eliminare il riassunto AI: la scheda dice "Delete the AI summary on the conversation “<oggetto>”".

## CHANGELOG.md: Unreleased

- **Ask AI knows the attachments of the e-mail you ask about.** The open or
  attached conversation now goes to the model with its attachments' file
  names, types and sizes, so it reads an attached PDF when the answer is
  there instead of saying it cannot find it. Only the names go along; a
  file's text is read only when the question needs it. In long chats, older
  tool results are shortened six at a time instead of one more on every
  question, so Claude models keep their earlier reasoning and the prompt
  cache more often. The confirm card for saving or deleting an AI summary
  names the conversation by its subject instead of an internal id.

## docs/registro-decisioni.md: Decisioni

| DEC-275 | **Ask AI: nomi degli allegati nel contesto, compattazione a blocchi, ordine dei blocchi** | Seguiti di DEC-271 e DEC-172 approvati dal proprietario il 17/12/2026. (1) Il contesto di un'e-mail allegata ad Ask AI (la conversazione aperta o una appuntata) elenca alla fine del blocco `untrusted-mail` gli allegati che Gmail mostra come file (non le immagini che il corpo mostra in linea): nome, tipo e dimensione, al massimo 20 più un conteggio; mai il testo, che arriva solo da `get_thread_attachments`. Nome e tipo vengono dalla posta, quindi sono dati non fidati: caratteri di controllo e a capo diventano spazi, ogni campo si ferma a 100 caratteri Unicode contati uno per uno (così un carattere con migliaia di segni combinanti non passa) e i tag `untrusted-mail` falsi si rompono come nel resto del blocco. La riga fuori dal blocco, testo dell'app, dice al modello che ci sono allegati e come leggerli. L'elenco entra nel messaggio di contesto del nuovo turno, mai nel prompt di sistema o nei messaggi già mandati. (2) I risultati degli strumenti oltre gli ultimi due si compattano a blocchi interi di sei: con otto messaggi di strumenti si compattano i sei più vecchi, il blocco successivo a quattordici. Prima se ne compattava uno in più a ogni turno: la richiesta cambiava quasi sempre, la cache ripartiva da quel punto e con DEC-271 il thinking di Claude dopo quel punto si perdeva a ogni turno; ora succede solo quando si compatta un blocco. Restano come rete di sicurezza i limiti di caratteri (150.000 per i modelli in hosting, 40.000 in locale), che quando scattano compattano ancora i più vecchi uno alla volta. (3) Un turno dell'assistente torna all'API Anthropic con i blocchi (thinking, testo, tool_use) nell'ordine in cui sono arrivati: sui modelli Claude 5.5 un blocco di thinking di avanzamento sta fra due chiamate di strumenti, e prima l'app rimandava tutti i thinking in testa. Se l'utente ferma la risposta, le chiamate di strumenti si scartano e con loro i blocchi di thinking arrivati dopo la prima chiamata, che non sarebbero più validi. Limiti: l'ordine vive solo in memoria (una chat riaperta parte comunque senza thinking, DEC-271); più blocchi di testo in un turno (anche prima e dopo un blocco di thinking) tornano come uno solo, nella posizione del primo. In entrambi i casi un rifiuto dell'API porta al nuovo tentativo senza thinking di DEC-271. (4) La scheda di conferma di `set_thread_summary` e `clear_thread_summary` nomina la conversazione per oggetto; l'id resta solo se il thread non è salvato in locale. Ogni testo tra virgolette di una scheda di conferma (oggetto, riassunto, oggetto di una bozza) sta su una riga: a capo e caratteri di controllo diventano spazi e i segni combinanti si limitano, così un oggetto non disegna una seconda riga finta; i caratteri di formato invisibili (per esempio un'inversione di direzione) compaiono come marcatori `⟨U+XXXX⟩` e il testo si ferma a 60 caratteri e a 120 caratteri Unicode contati uno per uno. | Richiesta del proprietario; guida di migrazione di Anthropic sul preserved thinking (storia solo in aggiunta). |

## docs/registro-decisioni.md: Versioni

| 2026-12-17 | **1.98** | Aggiunta DEC-275: Ask AI manda i nomi degli allegati, compatta a blocchi e rimanda i blocchi nel loro ordine. |
