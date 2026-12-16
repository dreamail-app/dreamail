# fix/writing-ghost-signoff

## docs/piano-sviluppo.md: Stato

| — | `fix/writing-ghost-signoff` | — | Unito (livello a basso rischio): segnalazione del proprietario del 16 dicembre 2026 (v0.13.0), dopo "Grazie, resto a tua disposizione." e "- F" il testo grigio "Nel caso in cui serva altro, fammi sapere." compariva attaccato alla F. Due lacune del fix C-425: il saluto finale doveva essere una riga uguale a un saluto della lista, e un suggerimento senza spazio iniziale veniva attaccato alla parola a metà. Come Gmail, nessuna richiesta dopo una riga con trattino e nome ("- F", "-- Fabio", "— F."; più righe con trattino di fila restano un elenco) o dopo una riga che apre con un saluto ("Grazie, …", "Thanks, …", "Grazie mille e a presto.") seguita da una riga con un nome (da una a tre parole con l'iniziale maiuscola). "Grazie per il file, ti scrivo domani" e una riga dopo il saluto che non è un nome ricevono ancora suggerimenti. Senza spazio iniziale il suggerimento deve completare la parola ("contrat" → "to"); se apre con una maiuscola viene scartato. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-464** Nessun testo grigio dopo la firma con trattino (branch `fix/writing-ghost-signoff`): con Impostazioni ▸ AI ▸ "Writing suggestions" acceso, scritto "Caro Goffredo,", "Come da accordi, ecco le informazioni per il nuovo contratto:", alcune righe di dati, "Grazie, resto a tua disposizione." e "- F" su righe separate, con il cursore dopo "- F" non compare testo grigio; lo stesso con "Fabio" al posto di "- F". A metà frase ("Grazie per il file, ti scrivo") il suggerimento compare ancora; scritta una parola a metà ("contrat") il suggerimento la completa senza spazio, e non compare mai una parola nuova con la maiuscola attaccata alla parola.

## CHANGELOG.md: Unreleased

- **Writing suggestions: no ghost after "- F".** A sign-off such as
  "- F", "-- Fabio" or "— F.", or a closing sentence ("Grazie, resto a
  tua disposizione.", "Thanks, talk soon.") followed by your name, ends
  the mail: no suggestion appears there, as in Gmail. A suggestion right
  after a half-typed word only finishes that word; a new capitalised word
  glued to it is dropped.
