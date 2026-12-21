# fix/snooze-wake

## docs/piano-sviluppo.md: Prove

- ☐ **C-494** Rinvio che si sveglia in orario, non letto, in cima (branch `fix/snooze-wake`, DEC-292), con un account di prova: rinviare due conversazioni lette e vecchie di qualche giorno fino a 2 minuti da ora e lasciare l'app in secondo piano. All'ora scelta, entro un minuto e senza cambiare account, sono in cima alla Posta in arrivo, non lette, con l'ora del risveglio nella riga; "Snoozed" conta 0, il contatore della Posta in arrivo e il badge del Dock salgono di 2. Aprendole, i messaggi hanno ancora la loro data. Poi lo stesso con il Mac in stop (o l'app chiusa) oltre l'ora: si svegliano subito dopo il risveglio del Mac (o all'avvio), messe all'ora del rinvio, sotto la posta arrivata dopo. Una conversazione silenziata e rinviata, alla sua ora, torna anche lei in cima, non letta, e non è più silenziata. Cercando `after:` con una data successiva ai loro messaggi, le conversazioni svegliate non compaiono. Poi lo stesso con il Wi-Fi spento all'ora del risveglio: si svegliano lo stesso in locale e restano nella Posta in arrivo; riacceso il Wi-Fi, Gmail web le mostra nella Posta in arrivo, non lette. Una risposta arrivata dopo il risveglio le riporta alla data della risposta. Infine, con una conversazione rinviata di pochi minuti, revocare l'accesso di DreaMail all'account di prova (myaccount.google.com → Sicurezza → App di terze parti): all'ora si sveglia lo stesso in locale e compare la richiesta di rifare l'accesso; dopo il nuovo accesso Gmail web la mostra nella Posta in arrivo, non letta.

## CHANGELOG.md: Unreleased

- **Snoozed conversations come back on time, unread, at the top of the
  Inbox.** As in Gmail web, a snooze now ends at its time while the app
  runs, and at once after the Mac wakes from sleep or the app starts. The
  conversation returns unread to the top of the Inbox, placed at the
  snooze's time, where the Snoozed count, the Inbox count and the Dock
  badge show it straight away, and it notifies as new mail does. A muted
  conversation comes back too and is no longer muted, as after Move to
  inbox; a blocked sender's goes to Spam. Before,
  it could wait for the next sync and came back read, at its old date, so
  it looked lost. Offline, it still wakes and Gmail gets the change once
  the network is back; its messages keep their dates.
- **Changes are kept when the sign-in has expired.** An action on a
  conversation (archive, star, a snooze that wakes, …) made while the
  account's Google sign-in has expired is no longer undone: it waits until
  you sign in again, then reaches Gmail. A move to Trash or Spam waiting
  for more than a day is dropped at sign-in instead, so it cannot reach
  mail that arrived since.

## docs/registro-decisioni.md: Decisioni

| DEC-292 | **Fine del rinvio come Gmail: in orario, non letta, in cima alla Posta in arrivo** | Un rinvio si sveglia alla sua ora: un timer unico sul primo rinvio in scadenza (riarmato a ogni rinvio), una passata al risveglio del Mac e all'avvio, il giro di sincronizzazione come rete di sicurezza. Svegliata dopo (Mac in stop, app chiusa), la conversazione va comunque all'ora del rinvio, come fa Gmail sul server. La conversazione torna nella Posta in arrivo (INBOX su Gmail) e il suo messaggio più recente torna non letto (UNREAD su Gmail con `messages.modify` su quel solo messaggio, bozze e cestino esclusi; senza un messaggio così, solo INBOX), con lo stesso percorso ottimistico e la stessa coda offline delle altre azioni, in un'unica modifica per tutte quelle in scadenza. Una conversazione silenziata (DEC-098) torna come le altre e il silenzio finisce, come con "Move to inbox": il rinvio che l'utente ha chiesto non si perde. Una di un mittente bloccato va invece in Spam, con una sola modifica su Gmail, come farebbe il blocco una volta in arrivo. Una modifica fatta con un accesso a Gmail scaduto o revocato (spesso proprio il risveglio, la prima chiamata dopo l'avvio o lo stop del Mac) non è più annullata: resta in coda, l'account chiede di rifare l'accesso e Gmail la riceve dopo; intanto le modifiche di quell'account vanno in coda e la coda non si riprova, senza chiamare Google. Al nuovo accesso le modifiche in coda da più di un giorno che cestinano o mettono in spam (anche lo spostamento in Spam di un mittente bloccato) sono tolte e la conversazione torna come la tiene Gmail: inviate tardi raggiungerebbero risposte arrivate dopo o annullerebbero un ripristino fatto altrove, e Gmail svuota Cestino e Spam dopo 30 giorni. Tutte le altre restano, prima di tutte il risveglio di un rinvio. Va in cima: la riga ordina e mostra l'ora del risveglio, salvata in locale (`wokeAt`); `lastDate` non scende mai sotto di essa, così la sincronizzazione la conserva e la posta più recente la supera. Una data a parte, e non le date dei messaggi né `lastInboundDate`, perché i messaggi restano quelli di Gmail e `lastInboundDate` regge i promemoria "se nessuno risponde" e le regole del rinvio. Resta `lastDate` la chiave di ogni lista (DEC-124), quindi stessi indici e stesso ordine in Posta in arrivo, Priorità, categorie e Tutte le caselle. Chi cerca la data dei messaggi non legge più `lastDate`: la ricerca per data (`after:`, `before:`, `newer_than:`, `older_than:` e il filtro di data) guarda le date dei messaggi, come Gmail, e una conversazione risponde quando uno dei suoi messaggi risponde; il sigillo OpenPGP della lista e il "riassunto superato" dell'MCP usano la data del messaggio più recente. Una modifica ancora in coda per Gmail vale anche quando la sincronizzazione ricalcola la conversazione prima di inviarla: prima una conversazione svegliata offline poteva tornare né rinviata né in arrivo. INBOX però non va mai su un messaggio in spam o nel cestino. La notifica segue le regole della posta nuova (DEC-122), senza nuove impostazioni: il risveglio conta come una risposta, una volta sola, e un "segna come non letto" resta muto. Un codice di accesso di una conversazione svegliata non è copiato né offerto, perché è vecchio. | Gmail web: alla fine del rinvio la conversazione torna in cima alla Posta in arrivo, non letta. Segnalazione del proprietario del 21/12/2026: due conversazioni rinviate a lunedì alle 8:00 non sono comparse, poi erano lette e in fondo alla Posta in arrivo. |

## docs/registro-decisioni.md: Versioni

| 2026-12-21 | **2.14** | Aggiunta DEC-292: la fine del rinvio come Gmail, in orario, non letta e in cima alla Posta in arrivo. |
