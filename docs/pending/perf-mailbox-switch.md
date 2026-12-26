# perf/mailbox-switch

## docs/piano-sviluppo.md: Stato

| — | `perf/mailbox-switch` | — | Unito (livello standard): cambio di cartella e di account più rapido con molta posta. La lista compare prima dei conteggi della barra laterale, "All Mail" non ordina più tutta la posta per una pagina, il database non toglie più alle letture la loro memoria, e con molte righe caricate si ridisegnano solo quelle cambiate (DEC-308). Misura ripetibile con `make bench-switch`. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-514** Cambio di cartella e di account (branch `perf/mailbox-switch`, DEC-308), con molta posta: passa tra Inbox, Sent, All Mail e un'etichetta, poi tra due account; la lista nuova compare subito e i numeri della barra laterale seguono un attimo dopo, giusti per l'account scelto, come il badge nel Dock. Aggiungi e togli una stella, segna importante, posticipa: la riga cambia subito. Seleziona due conversazioni con il cerchio, clic destro su una, "Mark as read": cambiano tutte e due. Cambia la dimensione del testo (⌘+ e ⌘−) e il tema: tutte le righe seguono. Lascia l'app aperta oltre la mezzanotte: gli orari di ieri diventano date.

## CHANGELOG.md: Unreleased

- **Faster switching between mailboxes and accounts.** With a lot of mail,
  the new list appears without waiting for the sidebar's unread counts, which
  follow a moment later. All Mail gains the most.

## docs/registro-decisioni.md: Decisioni

| DEC-308 | **La lista prima dei conteggi** | Al cambio di cartella o di account la lista si pubblica appena letta; i conteggi della barra laterale, i badge degli account e quello del Dock arrivano con una seconda lettura, nella stessa operazione. Fino ad allora restano i numeri di prima, come in Gmail. Una ricarica superata da un'altra non pubblica né la lista né i conteggi. Le connessioni al database condividono un solo limite di memoria per le pagine: quando chi scrive supera la sua quota (32 MB) la restituisce, altrimenti ogni lettura decifra di nuovo tutte le pagine. Una riga della lista si ridisegna solo se cambia il suo modello (`ThreadRowModel`): tutto ciò che la riga mostra deve starci dentro. Le lunghezze minime per proporre un riassunto si misurano in byte UTF-8. |

## docs/registro-decisioni.md: Versioni

| 2026-12-26 | **2.32** | Aggiunta DEC-308: la lista prima dei conteggi. |
