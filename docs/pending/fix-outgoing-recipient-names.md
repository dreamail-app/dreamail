# fix/outgoing-recipient-names

## docs/piano-sviluppo.md: Prove

- ☐ **C-492** Destinatario con virgolette o commento non chiusi (branch `fix/outgoing-recipient-names`): in un nuovo messaggio incollare `<a@example.com> (()` nel campo To, poi aggiungere `b@example.com (b)`. Il primo chip è rosso, il secondo no; Send rifiuta il messaggio con il messaggio di Gmail sull'indirizzo `<a@example.com> (()`. Lo stesso per `"Anna <a@example.com>` (virgolette non chiuse). Tolti i chip rossi, il messaggio parte e arriva a `b@example.com`.

## CHANGELOG.md: Unreleased

- **A recipient with an unclosed quote or bracket is refused.** A pasted
  recipient such as `<a@example.com> (()` now shows as a red chip and Send
  refuses it, as Gmail does. Before, it was accepted and could hide the
  recipient after it, who then did not get the message.
