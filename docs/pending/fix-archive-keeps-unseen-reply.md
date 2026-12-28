# fix/archive-keeps-unseen-reply

## docs/piano-sviluppo.md: Stato

| — | `fix/archive-keeps-unseen-reply` | — | Unito (livello standard): archiviare, rinviare e segnare come letto non toccano più una risposta arrivata su Gmail dopo l'ultima sincronizzazione (DEC-321). Prima la modifica valeva per tutta la conversazione su Gmail e la risposta spariva dalla Posta in arrivo senza essere vista. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-543** Risposta non ancora vista (branch `fix/archive-keeps-unseen-reply`, DEC-321): con un account di prova e una conversazione recente nella Posta in arrivo, togliere la rete al Mac e archiviare la conversazione. Da un altro account rispondere a quella conversazione, poi ridare la rete. Dopo la sincronizzazione la conversazione torna nella Posta in arrivo, non letta, con la notifica; su Gmail web solo la risposta nuova ha l'etichetta Posta in arrivo. Ripetere con "segna come letto" (la conversazione torna non letta) e con un rinvio (il rinvio finisce). Ripetere l'archiviazione con una conversazione iniziata da te (scritta come bozza e poi inviata), con la risposta che arriva poco prima dell'archiviazione, e annotare se la risposta resta nella Posta in arrivo. Archiviare poi una conversazione di più messaggi senza risposte nuove: esce dalla Posta in arrivo anche su Gmail web.

## CHANGELOG.md: Unreleased

- **A reply you have not seen yet stays in the Inbox.** Archiving, snoozing or
  marking a conversation as read also changed a reply that had reached Gmail
  but not yet this Mac, so it was never shown. It now stays in the Inbox,
  unread, and brings the conversation back at the next sync, also when the
  change was made offline. Conversations that began before the mail kept on
  this Mac, and those with a draft, still change as a whole.

## docs/registro-decisioni.md: Decisioni

| DEC-321 | **Archiviare, rinviare e segnare come letto valgono per i messaggi presenti sul Mac** | `threads.modify` cambia ogni messaggio che Gmail ha nella conversazione, anche una risposta arrivata dopo l'ultima sincronizzazione. Le modifiche che tolgono INBOX o UNREAD nominano ora i messaggi conservati sul Mac al momento dell'azione (`OptimisticThreadWrite.namingKnownMessages`), anche se attendono in coda offline. Solo quando nessun messaggio più vecchio può mancare: prima sincronizzazione completata, finestra elencata fino in fondo e, se non è "Everything", primo messaggio della conversazione presente e dentro la finestra; nessun messaggio della conversazione non scaricato. Altrimenti resta la modifica a tutta la conversazione: un messaggio vecchio lasciato fuori la terrebbe nella Posta in arrivo di Gmail. Restano per tutta la conversazione, di proposito: Cestino, Spam, silenziamento, conversazioni con una bozza (il suo id cambia a ogni salvataggio) e le conversazioni non caricate di "Select all N conversations" e dei filtri. Un'azione è una sola richiesta, così una sincronizzazione o un annullamento non cadono a metà: `messages.modify` per un messaggio (5 unità), `batchModify` per più messaggi (50), contro le 10 di `threads.modify`. In una selezione multipla le conversazioni dello stesso account con la stessa modifica condividono un `batchModify`, fino a 1.000 messaggi: 100 conversazioni da 3 messaggi costano 50 unità invece di 1.000, 500 ne costano 100 invece di 5.000, anche quando partono dalla coda offline. Se la richiesta comune non arriva (rete, quota, accesso), le sue conversazioni vanno in coda. Limiti noti: se Gmail rifiuta la richiesta comune, per esempio per un messaggio che non ha più (non verificato), si torna a una richiesta per conversazione, più lenta ma con lo stesso risultato; una risposta già scaricata ma non ancora mostrata quando si agisce è compresa nella modifica; con archiviazione, spam e annullamento dello spam fatti tutti offline, l'ultimo passo vale per tutta la conversazione, risposta nuova compresa; una conversazione nata da una bozza di Gmail può avere un id diverso da quello del suo primo messaggio (non verificato), e allora, se la finestra non è "Everything", resta la modifica a tutta la conversazione. |

## docs/registro-decisioni.md: Versioni

| 2026-12-28 | **2.44** | Aggiunta DEC-321: archiviare, rinviare e segnare come letto valgono per i messaggi presenti sul Mac. |
