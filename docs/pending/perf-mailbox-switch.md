# perf/mailbox-switch

## docs/piano-sviluppo.md: Stato

| — | `perf/mailbox-switch` | — | Unito (livello standard): cambio di cartella e di account più rapido con molta posta. La lista compare prima dei conteggi della barra laterale, "All Mail" non ordina più tutta la posta per una pagina, neanche per la pagina successiva, e il database non toglie più alle letture la loro memoria (DEC-308). Lo spam compare solo in Spam (DEC-312). Misura ripetibile con `make bench-switch`. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-514** Cambio di cartella e di account (branch `perf/mailbox-switch`, DEC-308), con molta posta: passa tra Inbox, Sent, All Mail e un'etichetta, poi tra due account; la lista nuova compare subito e i numeri della barra laterale seguono un attimo dopo, giusti per l'account scelto, come il badge nel Dock. Aggiungi e togli una stella, segna importante, posticipa: la riga cambia subito. Seleziona due conversazioni con il cerchio, clic destro su una, "Mark as read": cambiano tutte e due. Cambia la dimensione del testo (⌘+ e ⌘−) e il tema: tutte le righe seguono. Lascia l'app aperta oltre la mezzanotte: gli orari di ieri diventano date. Apri una conversazione non letta subito dopo un cambio di cartella: il numero scende e non risale.
- ☐ **C-518** Lo spam solo in Spam (branch `perf/mailbox-switch`, DEC-312): con una conversazione con stella e un'etichetta, "Report spam": sparisce da All Mail, Starred, dall'etichetta e da Inbox con "Show archived", e il numero di Starred scende; resta in Spam e con `in:spam`; "Undo" la riporta subito, e il numero di Starred risale con lei. Segnalane un'altra e, da Spam, mettile subito la stella: resta in Spam. "Not spam" la riporta in Inbox. Una conversazione viva con un solo messaggio in spam (segnalato da Gmail) resta in All Mail, Sent, Starred e nella sua etichetta, e compare anche in Spam; mettile e toglile la stella da All Mail: la riga resta.

## CHANGELOG.md: Unreleased

- **Faster switching between mailboxes and accounts.** With a lot of mail,
  the new list appears without waiting for the sidebar's unread counts, which
  follow a moment later. All Mail gains the most.
- **Spam stays in Spam.** All Mail, Starred, Sent, Drafts, Snoozed, labels,
  saved views and the Inbox with "Show archived" no longer list
  conversations marked as spam, and the sidebar counts leave them out. A
  conversation that also has messages outside spam stays where it was. A
  label no longer lists conversations in the Trash either.

## docs/registro-decisioni.md: Decisioni

| DEC-308 | **La lista prima dei conteggi** | Al cambio di cartella o di account la lista si pubblica appena letta; i conteggi della barra laterale, i badge degli account e quello del Dock arrivano con una seconda lettura, nella stessa operazione. Fino ad allora restano i numeri di prima, come in Gmail. Una ricarica superata da un'altra non pubblica né la lista né i conteggi; un conteggio iniziato prima di un'azione dell'utente è scartato, e la riconciliazione dell'azione conta di nuovo. Le connessioni al database condividono un solo limite di memoria per le pagine: quando chi scrive supera la sua quota (32 MB) la restituisce, altrimenti ogni lettura decifra di nuovo tutte le pagine. Una riga della lista si ridisegna solo se cambia il suo modello (`ThreadRowModel`): tutto ciò che la riga mostra deve starci dentro. Con 100 righe non è un guadagno misurabile (1–3%); conta solo con molte pagine caricate. Le lunghezze minime per proporre un riassunto si misurano in byte UTF-8. |
| DEC-312 | **Lo spam solo in Spam, come Gmail** | Come in Gmail, lo spam si vede solo in Spam e con `in:spam` o `in:anywhere`: le altre liste e i loro conteggi lo escludono (`ThreadListQuery.outsideSpamSQL`). Come per il Cestino (DEC-081) vale il messaggio: una conversazione con un messaggio in spam e almeno uno fuori da Spam e Cestino resta visibile, e compare anche in Spam. Appena segnalata, prima della sincronizzazione, una conversazione è già esclusa anche se i suoi messaggi salvati non hanno ancora SPAM. La ricerca predefinita, Promotions, Social e i conteggi dei non letti restano come prima: escludono ogni conversazione con un messaggio in spam. Reminders è un'eccezione: è una lista dell'app e tiene ogni conversazione con un promemoria. Una modifica a un messaggio di una conversazione appena segnalata porta SPAM anche sui suoi messaggi salvati, così non torna fuori da Spam; una conversazione solo in parte spam non cambia. |

## docs/registro-decisioni.md: Versioni

| 2026-12-26 | **2.32** | Aggiunta DEC-308: la lista prima dei conteggi. |
| 2026-12-26 | **2.36** | Aggiunta DEC-312: lo spam solo in Spam, come Gmail. |
