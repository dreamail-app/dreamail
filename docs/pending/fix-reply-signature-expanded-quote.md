# fix/reply-signature-expanded-quote

## docs/piano-sviluppo.md: Prove

- ☐ **C-351** Firma sopra la citazione aperta (branch `fix/reply-signature-expanded-quote`): con una firma Gmail resa come predefinita, rispondere a un messaggio e cliccare "…": la firma resa sparisce da sotto l'editor e il suo testo compare nel corpo dopo il testo scritto e sopra la citazione; lo stesso con un messaggio che a sua volta ne cita un altro (citazione annidata).
- ☐ **C-352** Stessa risposta inviata con la citazione aperta (branch `fix/reply-signature-expanded-quote`): il testo semplice e l'HTML hanno la firma prima di "On … wrote:", una sola volta (la firma esce come testo, non con la veste resa).

## CHANGELOG.md: Unreleased

- **Reply signature above an expanded quote.** Clicking "…" on a reply no
  longer leaves a Gmail signature below the quote: it moves into the text,
  above the quote, and is sent there. It is then sent as text, without its
  rendered look.
