# fix/writing-ghost-signoff

## docs/piano-sviluppo.md: Stato

| — | `fix/writing-ghost-signoff` | — | Unito (livello a basso rischio): due segnalazioni del proprietario del 16 dicembre 2026 (v0.13.0) su "Writing suggestions". Prima: dopo "Grazie, resto a tua disposizione." e "- F" il testo grigio "Nel caso in cui serva altro, fammi sapere." compariva attaccato alla F. Il fix C-425 riconosceva solo una riga uguale a un saluto della lista, e un suggerimento senza spazio iniziale veniva attaccato alla parola a metà. Come Gmail, nessuna richiesta dopo una riga con trattino e nome ("- F", "-- Fabio", "— F."; più righe con trattino di fila restano un elenco), dopo un saluto da solo seguito da al massimo tre righe corte (come C-425, anche "il team DreaMail" o "fabio"), o dopo una riga che apre con un saluto ("Grazie, …", "Thanks, …", "Grazie mille e a presto.") seguita da una riga con un nome (da una a tre parole con l'iniziale maiuscola; "L'allegato" e "I'm" non sono nomi). Senza spazio iniziale il suggerimento deve completare la parola ("contrat" → "to"); se apre con una maiuscola viene scartato. Seconda: con il cursore dopo "importo: 5000€ lordi", a metà della bozza, il suggerimento inventava una frase con nomi e argomenti presi da mail vecchie. Il modello vedeva solo il testo prima del cursore e credeva che la mail finisse lì. Ora nessuna richiesta quando sotto il cursore c'è altro testo della mail (righe vuote, un saluto finale, la firma e la citazione non contano): mandare anche il testo dopo il cursore avrebbe cambiato cosa riceve il provider (DEC-149), e Gmail a metà testo resta zitto. Nessuna richiesta neanche su una riga di dati: "etichetta: valore" corta con un numero nel valore ("Nota: domani non ci sono" resta testo), una riga fatta per lo più di numeri e codici, o una riga corta sotto una riga che finisce con ":" (anche le voci brevi di un elenco), salvo che la frase continui in minuscolo. "Grazie in anticipo" e "Thanks in advance" contano come saluti finali. Il prompt dice che le mail precedenti dell'utente servono solo per tono e parole, mai per nomi di altre persone, fatti, date, importi o argomenti; numero e lunghezza dei campioni restano quelli di DEC-149. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-464** Suggerimenti di scrittura dopo la firma con trattino e a metà bozza (branch `fix/writing-ghost-signoff`): con Impostazioni ▸ AI ▸ "Writing suggestions" acceso, scritto "Caro Goffredo,", "Come da accordi, ecco le informazioni per il nuovo contratto:", "importo: 5000€ lordi", "Dati:" con alcune righe di dati, "Grazie, resto a tua disposizione." e "- F" su righe separate, con il cursore dopo "- F" non compare testo grigio; lo stesso con "Fabio" al posto di "- F". Riportato il cursore alla fine di "importo: 5000€ lordi", con il resto della mail sotto, e alla fine di una riga di dati, non compare testo grigio, né una frase nuova né fatti presi da mail precedenti. A metà frase in fondo alla mail ("Grazie per il file, ti scrivo") il suggerimento compare ancora; scritta una parola a metà ("contrat") il suggerimento la completa senza spazio, e non compare mai una parola nuova con la maiuscola attaccata alla parola.

## CHANGELOG.md: Unreleased

- **Writing suggestions: quieter and on topic.** No suggestion after a
  sign-off such as "- F", "-- Fabio" or "— F.", or a closing sentence
  ("Grazie, resto a tua disposizione.", "Thanks, talk soon.") followed by
  your name, as in Gmail. No suggestion either on a data line ("importo:
  5000€ lordi", codes, short lines under "Dati:") or with more of the mail
  below the caret. A suggestion right after a half-typed word only
  finishes that word, and your earlier messages set the tone only: other
  people's names, facts and topics in them are not reused.
