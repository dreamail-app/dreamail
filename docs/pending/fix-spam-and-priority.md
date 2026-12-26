# fix/spam-and-priority

## docs/piano-sviluppo.md: Stato

| — | `fix/spam-and-priority` | — | Unito (livello standard): lo spam non compare più nei suggerimenti di ricerca, in "attach a conversation" di Ask AI e nella ricerca MCP (DEC-312); la posta dei VIP non consuma più i posti di "Pin at most" nella sezione Priority; "Not spam" su un mittente bloccato vale come in Gmail: la conversazione resta in Inbox, il blocco resta e va in Spam solo la posta che arriva dopo; un avviso lo dice e offre "Unblock" (DEC-313). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-519** Niente spam nei suggerimenti (branch `fix/spam-and-priority`, DEC-312): con una conversazione solo in Spam, scrivi una parola del suo oggetto nella ricerca: non è tra i suggerimenti, mentre una conversazione viva con la stessa parola c'è. Lo stesso in Ask AI, allegando una conversazione. `in:spam` con quella parola, confermata con Invio, la trova.
- ☐ **C-520** VIP e "Pin at most" (branch `fix/spam-and-priority`): Priority su "Starred", "Also pin mail from VIP senders" acceso, "Pin at most" su un numero piccolo. Con più conversazioni VIP di quel numero, tutte più recenti di quelle con stella, la sezione Priority mostra i VIP e anche le conversazioni con stella, fino al limite. C'è una sola sezione Priority.
- ☐ **C-521** "Not spam" su un mittente bloccato (branch `fix/spam-and-priority`, DEC-313), con un account di prova: blocca un mittente, apri Spam e segna una sua conversazione "Not spam". In basso compaiono due avvisi: "… is still blocked: new mail goes to Spam", con "Unblock", e "Marked as not spam", con "Undo". (1) Non toccare nulla: la conversazione resta in Inbox dopo una sincronizzazione, dopo un riavvio e con un altro account selezionato. (2) Fatti scrivere di nuovo da quel mittente: il messaggio va in Spam, senza notifica, anche se risponde nella conversazione salvata, che resta al suo posto in Inbox. (3) Lo stesso con DreaMail chiuso all'arrivo, e con la rete staccata subito dopo la sincronizzazione: su Gmail web il messaggio è in Spam appena torna la rete. (4) Segna "Non spam" da Gmail web: la conversazione resta in Inbox anche qui. (5) "Undo" la rimanda in Spam e toglie l'avviso; "Unblock" lascia tutto dov'è, e la posta nuova arriva in Inbox. (6) Ripeti con più conversazioni selezionate e con "Select all conversations". (7) Posponi una conversazione salvata: alla scadenza torna in Inbox. (8) Nella conversazione salvata, dopo un nuovo messaggio del bloccato, fai rispondere un'altra persona: una notifica, un non letto in Inbox e sul Dock, la riga nella barra dei menu; "Reply" dalla notifica risponde a lei; la ricerca la trova; `!` la segnala come spam, mentre nella vista Spam fa "Not spam"; Ask AI non conosce il testo del bloccato. (9) Posponi quella stessa conversazione: alla scadenza controlla su Gmail web se il messaggio del bloccato è ancora in Spam (non sappiamo se Gmail toglie SPAM quando tutta la conversazione riceve INBOX). (10) "Block" su un mittente con posta in Inbox la sposta subito in Spam, comprese le conversazioni posposte. Con un mittente non bloccato c'è solo "Undo". (11) Archivia la conversazione salvata con il messaggio del bloccato e sincronizza: resta in All Mail, con le risposte degli altri fuori da Spam anche su Gmail web. (12) Nella stessa conversazione, "Not spam" e poi "Undo", e "Report spam" e poi "Undo", anche con più conversazioni selezionate: su Gmail web in Spam c'è solo il messaggio del bloccato. (13) Aprila: è espanso il messaggio dell'altra persona, e `r`, `a`, `f` e la barra rispondono a lei; il menu del messaggio del bloccato dice "Report not spam" e lì "Unsubscribe" non c'è. (14) Cancella il messaggio del bloccato e metti la stella a un altro: resta in Inbox. (15) Con la rete staccata posponi una conversazione archiviata e aspetta la scadenza: tornata la rete, è in Inbox anche su Gmail web.

## CHANGELOG.md: Unreleased

- **No spam in search suggestions.** Conversations marked as spam no longer
  appear while you type a search or attach a conversation in Ask AI, and MCP
  clients no longer get them from a search that does not ask for `in:spam`.
- **VIP mail no longer pushes starred mail out of Priority.** "Pin at most"
  now counts only the other conversations, however many VIPs are pinned.
- **"Not spam" now holds for a blocked sender.** The conversation stays in the
  Inbox, and only mail that arrives later from that sender goes to Spam, as in
  Gmail. DreaMail reminds you that the sender is still blocked and offers
  "Unblock".
- **Spam inside a live conversation stays out of the way.** Replies from the
  others count as unread, notify and show up in search as usual, and Ask AI and
  MCP clients no longer read the spam message. Reply and Forward,
  "Forward all" included, skip it, and archiving the conversation no longer sends it to Spam.
- **Undo of "Report spam" and "Not spam" is exact.** Only the messages that
  were in Spam go back there.
- **A snooze set and ended offline reaches Gmail.** An archived conversation
  snoozed without a network now comes back to the Inbox on Gmail too.
- **Priority settings apply at once.** Changing what pins to Priority, or how
  many, now also finds mail further down the Inbox.

## docs/registro-decisioni.md: Decisioni

| DEC-313 | **Il blocco di un mittente agisce una volta, all'arrivo della posta** | Come in Gmail: "Not spam" non sblocca il mittente, ma la conversazione salvata resta in Inbox e va in Spam solo la posta che arriva dopo. Prima ogni sincronizzazione rimandava in Spam tutta la posta del mittente in Inbox. Ora la decisione si prende quando un messaggio è salvato la prima volta (`BlockedArrivals`): lo spostamento in Spam sta nella stessa scrittura e nella coda delle modifiche, quindi offline o dopo un errore temporaneo si ritenta. Nessuno stato in più nel database. È nuovo ciò che la cronologia di Gmail dà come aggiunto e non tolto da Spam; senza cronologia, ciò che è datato dopo l'ultima sincronizzazione dell'account (alla prima, tutto). In una conversazione che resta in Inbox va in Spam solo il messaggio nuovo: non la fa salire, non la segna da leggere, non notifica. Una conversazione con dello spam dentro è viva se un altro suo messaggio è in Inbox o viene da qualcun altro, quindi anche archiviata o posposta: `inSpam` vale solo per quelle finite in Spam (tutto spam, o spam e solo risposte dell'utente, che gli elenchi di DEC-312 mostrano comunque). Le righe già salvate prendono la nuova regola con la migrazione v111; stato di lettura, anteprima e data si correggono alla prima sincronizzazione della conversazione. L'annullamento di "Not spam" e "Report spam" rimanda in Spam solo i messaggi che c'erano. Rispondi, Rispondi a tutti, Inoltra e la scheda aperta all'arrivo prendono l'ultimo messaggio che non è spam; "Forward all" e "Forward as attachment" sulla conversazione lo lasciano fuori; dalla scheda del bloccato si può ancora rispondere. Finché lo spostamento è in coda, una rilettura da Gmail non rimette il messaggio in Inbox. Precisa DEC-312: una conversazione in Inbox con dello spam dentro ora conta tra i non letti di Inbox, notifica, è nella ricerca predefinita e in quella MCP e offre "Report spam"; resta anche nella vista Spam (lì con "Not spam") e in `in:spam`, ma non alza il numero di Spam. Ask AI, MCP, riassunti e suggerimenti di risposta non leggono i messaggi di spam di una conversazione che ne ha altri. "Block" sposta in Spam, una volta, la posta del mittente già in Inbox e quella posposta (prima quest'ultima ci andava alla scadenza). L'avviso dopo "Not spam" dice che il mittente è ancora bloccato e offre "Unblock"; con più mittenti ne dà il numero. |

## docs/registro-decisioni.md: Versioni

| 2026-12-26 | **2.37** | Aggiunta DEC-313: il blocco di un mittente agisce una volta, all'arrivo della posta. |
