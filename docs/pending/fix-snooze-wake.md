# fix/snooze-wake

## docs/piano-sviluppo.md: Prove

- ☐ **C-494** Rinvio che si sveglia in orario, non letto, in cima (branch `fix/snooze-wake`, DEC-292), con un account di prova: rinviare due conversazioni lette e vecchie di qualche giorno fino a 2 minuti da ora e lasciare l'app in secondo piano. All'ora scelta, entro un minuto e senza cambiare account, sono in cima alla Posta in arrivo, non lette, con l'ora del risveglio nella riga; "Snoozed" conta 0, il contatore della Posta in arrivo e il badge del Dock salgono di 2. Aprendole, i messaggi hanno ancora la loro data. Poi lo stesso con il Mac in stop (o l'app chiusa) oltre l'ora: si svegliano subito dopo il risveglio del Mac (o all'avvio). Poi lo stesso con il Wi-Fi spento all'ora del risveglio: si svegliano lo stesso in locale e restano nella Posta in arrivo; riacceso il Wi-Fi, Gmail web le mostra nella Posta in arrivo, non lette. Una risposta arrivata dopo il risveglio le riporta alla data della risposta.

## CHANGELOG.md: Unreleased

- **Snoozed conversations come back on time, unread, at the top of the
  Inbox.** As in Gmail web, a snooze now ends at its time while the app
  runs, at once after the Mac wakes from sleep or the app starts, and the
  conversation returns unread to the top of the Inbox, where the Snoozed
  count, the Inbox count and the Dock badge show it straight away. Before,
  it could wait for the next sync and came back read, at its old date, so
  it looked lost. Offline, it still wakes and Gmail gets the change once
  the network is back; its messages keep their dates.

## docs/registro-decisioni.md: Decisioni

| DEC-292 | **Fine del rinvio come Gmail: in orario, non letta, in cima alla Posta in arrivo** | Un rinvio si sveglia alla sua ora: un timer unico sul primo rinvio in scadenza (riarmato a ogni rinvio), una passata al risveglio del Mac e all'avvio, il giro di sincronizzazione come rete di sicurezza. La conversazione torna nella Posta in arrivo (INBOX su Gmail) e il suo messaggio più recente torna non letto (UNREAD su Gmail, bozze e cestino esclusi), con lo stesso percorso ottimistico e la stessa coda offline delle altre azioni. Va in cima: la riga ordina e mostra l'ora del risveglio, salvata in locale (`wokeAt`); `lastDate` non scende mai sotto di essa, così la sincronizzazione la conserva e la posta più recente la supera. Una data a parte, e non le date dei messaggi né `lastInboundDate`, perché i messaggi restano quelli di Gmail e `lastInboundDate` regge i promemoria "se nessuno risponde" e le regole del rinvio. Resta `lastDate` la chiave di ogni lista (DEC-124), quindi stessi indici e stesso ordine in Posta in arrivo, Priorità, categorie e Tutte le caselle. Una modifica ancora in coda per Gmail vale anche quando la sincronizzazione ricalcola la conversazione prima di inviarla: prima una conversazione svegliata offline poteva tornare né rinviata né in arrivo. La notifica segue le regole della posta nuova (DEC-122), senza nuove impostazioni; un codice di accesso di una conversazione svegliata non è copiato né offerto, perché è vecchio. | Gmail web: alla fine del rinvio la conversazione torna in cima alla Posta in arrivo, non letta. Segnalazione del proprietario del 21/12/2026: due conversazioni rinviate a lunedì alle 8:00 non sono comparse, poi erano lette e in fondo alla Posta in arrivo. |

## docs/registro-decisioni.md: Versioni

| 2026-12-21 | **2.14** | Aggiunta DEC-292: la fine del rinvio come Gmail, in orario, non letta e in cima alla Posta in arrivo. |
