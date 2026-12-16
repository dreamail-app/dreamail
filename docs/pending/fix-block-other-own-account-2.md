# fix/block-other-own-account-2

## docs/piano-sviluppo.md: Stato

| — | `fix/block-other-own-account-2` | — | Unito (livello basso rischio): "Block" compare anche per un mittente che è un altro account dell'utente aggiunto in DreaMail, come su Gmail web, nel menu ⋮ del messaggio, nel menu ⋯ della conversazione e nel menu del partecipante; "me" è solo l'account del messaggio e i suoi alias. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-453** Con due account, aprire in uno la posta ricevuta dall'altro: il menu ⋮ del messaggio, il menu ⋯ della conversazione e il menu sul nome del mittente offrono "Block"; per un messaggio inviato dall'account stesso o da un suo alias no; bloccato b@ dall'Inbox di a@, l'Inbox di b@ resta intatta dopo il blocco (e dopo la sincronizzazione successiva) (branch `fix/block-other-own-account-2`).

## CHANGELOG.md: Unreleased

- **Block for your other accounts.** "Block" is offered for mail from another
  of your accounts, as Gmail does; only the message's own account and its
  send-as aliases count as you.
