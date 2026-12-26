# fix/send-now-checks-sent

## docs/piano-sviluppo.md: Stato

| — | `fix/send-now-checks-sent` | — | Unito (livello standard): un messaggio il cui primo invio ha avuto un esito incerto (timeout, errore 5xx, SMTP senza risposta) viene cercato in Gmail prima di ripartire, anche con "Send Now", "Edit in Compose", Undo e un nuovo Send dalla composizione; prima lo faceva solo l'invio automatico da Scheduled. Migrazione v109 (DEC-307). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-513** Nessun doppio invio dopo un esito incerto (branch `fix/send-now-checks-sent`, DEC-307), con un account di prova: serve un modo per tagliare la rete subito dopo l'invio (per esempio un proxy che scarta la risposta di `messages/send`). (1) Il messaggio resta in Scheduled; con "Send Now", tornata la rete, compare "This message was already sent", la riga e la bozza spariscono e in Inviati c'è una sola copia. (2) Lo stesso, ma con "Edit in Compose", testo cambiato e Send: il messaggio torna in composizione con "An earlier version of this message was already sent…" e non parte; un altro Send lo invia. (3) Senza rete, un messaggio mai partito in Scheduled: tornata la rete, "Send Now" lo invia una volta sola. (4) Un invio normale parte come prima, senza attese.

## CHANGELOG.md: Unreleased

- **No double send after an uncertain failure.** When a send fails without a
  clear answer, DreaMail now looks for the message in Gmail before any new
  try: "Send Now", "Edit in Compose", Undo and Send again included. If it had
  arrived, it is not sent twice. If you edited it meanwhile, your version
  comes back to compose and you choose whether to send it too.

## docs/registro-decisioni.md: Decisioni

| DEC-307 | **Un messaggio già tentato si cerca in Gmail prima di ogni nuovo invio** (precisa DEC-104 e DEC-270) | Dopo un esito incerto (timeout, 5xx, risposta illeggibile, SMTP senza risposta) Gmail può avere il messaggio. Solo l'invio automatico da Scheduled lo cercava per Message-ID; "Send Now", "Edit in Compose", Undo e un nuovo Send dopo "Send failed" no, e il messaggio poteva partire due volte. Ora il tentativo incerto (Message-ID e casella da cui è partito) viaggia con il messaggio e la ricerca sta nel percorso comune. Un messaggio mai tentato parte come prima, senza richieste in più. Una riga di Scheduled con l'ora passata conta come tentata, anche dopo un riavvio o un crash. **Trovato**: non si invia, si fa la stessa pulizia dell'invio automatico e compare "This message was already sent". **Non trovato**: si invia; dopo SMTP non prima di 60 s (DEC-104). **Nessuna risposta**: il messaggio va in Scheduled, che ripete la ricerca con la regola di prima (se Gmail la rifiuta, o non risponde per 15 minuti, il messaggio non modificato parte). **Modificato dopo il tentativo**: è un altro messaggio, con un Message-ID suo, ma si cerca il tentativo precedente. Se era arrivato, o se Gmail non può dirlo (ricerca rifiutata o senza risposta per 15 minuti), la versione modificata torna in composizione, o resta in Scheduled se la finestra è occupata, con un avviso; non parte da sola e il Send successivo è una scelta dell'utente. Gmail web non ha un caso uguale, perché l'invio avviene sul server. **Migrazione v109**: due colonne in `scheduledSend` (`attemptedMessageId`, `attemptedAccountId`), necessarie perché una versione modificata e rimessa in Scheduled non perda il tentativo precedente, che può essere di un'altra casella; si svuotano quando quell'account viene rimosso (DEC-013). Limiti: se la composizione viene chiusa e il messaggio diventa una bozza, il tentativo si dimentica; per un server SMTP esterno vale il limite di DEC-270 (in Inviati c'è solo la copia inserita da DreaMail). Idea da MishMail (aa6e63f, `ResendPolicy`), adattata. |

## docs/registro-decisioni.md: Versioni

| 2026-12-26 | **2.31** | Aggiunta DEC-307: un messaggio già tentato si cerca in Gmail prima di ogni nuovo invio. |
