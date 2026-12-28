# fix/archive-keeps-unseen-reply

## docs/piano-sviluppo.md: Stato

| — | `fix/archive-keeps-unseen-reply` | — | Unito (livello standard): archiviare, rinviare e segnare come letto non toccano più una risposta arrivata su Gmail dopo l'ultima sincronizzazione (DEC-321). Prima la modifica valeva per tutta la conversazione su Gmail e la risposta spariva dalla Posta in arrivo senza essere vista. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-543** Risposta non ancora vista (branch `fix/archive-keeps-unseen-reply`, DEC-321): con un account di prova e una conversazione recente nella Posta in arrivo, togliere la rete al Mac e archiviare la conversazione. Da un altro account rispondere a quella conversazione, poi ridare la rete. Dopo la sincronizzazione la conversazione torna nella Posta in arrivo, non letta, con la notifica; su Gmail web solo la risposta nuova ha l'etichetta Posta in arrivo. Ripetere con "segna come letto" (la conversazione torna non letta) e con un rinvio (il rinvio finisce). Archiviare poi una conversazione di più messaggi senza risposte nuove: esce dalla Posta in arrivo anche su Gmail web.

## CHANGELOG.md: Unreleased

- **A reply you have not seen yet stays in the Inbox.** Archiving, snoozing or
  marking a conversation as read also changed a reply that had reached Gmail
  but not yet this Mac, so it was never shown. It now stays in the Inbox,
  unread, and brings the conversation back at the next sync, also when the
  change was made offline.

## docs/registro-decisioni.md: Decisioni

| DEC-321 | **Archiviare, rinviare e segnare come letto valgono per i messaggi presenti sul Mac** | `threads.modify` cambia ogni messaggio che Gmail ha nella conversazione, anche una risposta arrivata dopo l'ultima sincronizzazione. Le modifiche che tolgono INBOX o UNREAD nominano ora i messaggi conservati sul Mac al momento dell'azione (`OptimisticThreadWrite.namingKnownMessages`), anche se attendono in coda offline. Solo quando nessun messaggio più vecchio può mancare: prima sincronizzazione completata, finestra elencata fino in fondo e, se non è "Everything", primo messaggio della conversazione presente e dentro la finestra; nessun messaggio della conversazione non scaricato. Altrimenti resta la modifica a tutta la conversazione: un messaggio vecchio lasciato fuori la terrebbe nella Posta in arrivo di Gmail. Restano per tutta la conversazione, di proposito: Cestino, Spam, silenziamento, conversazioni con una bozza (il suo id cambia a ogni salvataggio) e le conversazioni non caricate di "Select all N conversations" e dei filtri. Quota: un messaggio alla volta fino a 9 (5 unità l'uno), poi un `batchModify` (50), contro le 10 di `threads.modify`. |

## docs/registro-decisioni.md: Versioni

| 2026-12-28 | **2.44** | Aggiunta DEC-321: archiviare, rinviare e segnare come letto valgono per i messaggi presenti sul Mac. |
