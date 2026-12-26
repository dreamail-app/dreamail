# fix/spam-and-priority

## docs/piano-sviluppo.md: Stato

| — | `fix/spam-and-priority` | — | Unito (livello standard): lo spam non compare più nei suggerimenti di ricerca, in "attach a conversation" di Ask AI e nella ricerca MCP (DEC-312); la posta dei VIP non consuma più i posti di "Pin at most" nella sezione Priority; "Not spam" su un mittente bloccato avvisa che la posta tornerà in Spam e offre "Unblock" (DEC-313). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-519** Niente spam nei suggerimenti (branch `fix/spam-and-priority`, DEC-312): con una conversazione solo in Spam, scrivi una parola del suo oggetto nella ricerca: non è tra i suggerimenti, mentre una conversazione viva con la stessa parola c'è. Lo stesso in Ask AI, allegando una conversazione. `in:spam` con quella parola, confermata con Invio, la trova.
- ☐ **C-520** VIP e "Pin at most" (branch `fix/spam-and-priority`): Priority su "Starred", "Also pin mail from VIP senders" acceso, "Pin at most" su un numero piccolo. Con più conversazioni VIP di quel numero, tutte più recenti di quelle con stella, la sezione Priority mostra i VIP e anche le conversazioni con stella, fino al limite. C'è una sola sezione Priority.
- ☐ **C-521** "Not spam" su un mittente bloccato (branch `fix/spam-and-priority`, DEC-313), con un account di prova: blocca un mittente, apri Spam e segna una sua conversazione "Not spam". In basso compaiono due avvisi: il mittente è bloccato e la posta tornerà in Spam, con "Unblock"; "Marked as not spam" con "Undo". (1) "Unblock": dopo una sincronizzazione la conversazione è ancora in Inbox. (2) Ripeti senza toccare nulla: a una sincronizzazione successiva che porta novità torna in Spam. (3) Ripeti con "Undo": torna subito in Spam e l'avviso del blocco sparisce. (4) Ripeti con più conversazioni selezionate e con "Select all conversations". Con un mittente non bloccato c'è solo "Undo".

## CHANGELOG.md: Unreleased

- **No spam in search suggestions.** Conversations marked as spam no longer
  appear while you type a search or attach a conversation in Ask AI, and MCP
  clients no longer get them from a search that does not ask for `in:spam`.
- **VIP mail no longer pushes starred mail out of Priority.** "Pin at most"
  now counts only the other conversations, however many VIPs are pinned.
- **"Not spam" says when the sender is blocked.** Mail from a blocked sender
  goes back to Spam at a later sync. DreaMail now tells you, and "Unblock"
  keeps it in the Inbox.

## docs/registro-decisioni.md: Decisioni

| DEC-313 | **"Not spam" non sblocca il mittente, ma lo dice** | Come in Gmail, un mittente resta bloccato finché non lo si sblocca: "Not spam" non toglie il blocco e la posta torna in Spam a una sincronizzazione successiva. Un avviso lo dice e offre "Unblock", accanto a "Undo"; con più mittenti bloccati ne dà il numero e "Unblock" li sblocca tutti. Il controllo è lo stesso dello spostamento automatico (`NewMailNotifications.blockedSenders`). Finché l'avviso è visibile, quello spostamento lascia stare le sue conversazioni, così "Unblock" le trova sempre in Inbox. Con "Select all conversations" l'avviso conosce solo i mittenti delle conversazioni salvate su questo Mac. |

## docs/registro-decisioni.md: Versioni

| 2026-12-26 | **2.37** | Aggiunta DEC-313: "Not spam" non sblocca il mittente, ma lo dice. |
