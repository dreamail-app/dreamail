# fix/writing-suggestions-text-only

## docs/piano-sviluppo.md: Stato

| — | `fix/writing-suggestions-text-only` | — | Unito (livello basso rischio; review ponytail full): segnalazione del proprietario del 14 dicembre 2026, dopo "Ciao,\n- F" il testo grigio di "Writing suggestions" mostrava il ragionamento del modello ("Il draft termina con … quindi il caret…"). Come Gmail, nessuna richiesta dopo un saluto finale ("Ciao,", "Grazie,", "Cordiali saluti,", "Best,", "Regards,"…) seguito da al massimo tre righe corte con il nome, né con il cursore dentro la firma (dopo la riga `-- `); un saluto sulla prima riga resta un saluto iniziale. Il prompt dice che la risposta viene inserita così com'è, che una risposta vuota è valida e che non deve commentare la bozza, il cursore o il compito. Il testo che nomina il cursore o l'utente, apre come una risposta ("Sure", "Certo", "Ecco"…), cita la bozza tra virgolette o è un blocco `<think>` non diventa testo grigio. Il ragionamento dei provider era già spento per `suggest` e scartato dallo stream: la causa era il prompt, non il canale di ragionamento. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-425** Suggerimenti di scrittura dopo il saluto (branch `fix/writing-suggestions-text-only`): con Impostazioni ▸ AI ▸ "Writing suggestions" acceso, scritto "Cari,", "… fate pure.", "Ciao," e "- F" su righe separate, con il cursore dopo "- F" non compare testo grigio; lo stesso con "Best regards," e "Fabio" e con il cursore dentro la firma. A metà frase ("vi scrivo per") il suggerimento compare ancora ed è solo testo della mail, nella lingua della bozza, mai un commento sul compito.

## CHANGELOG.md: Unreleased

- **Writing suggestions: email text only.** No suggestion appears once the
  mail is signed off ("Ciao," or "Best," then your name) or with the caret
  in the signature, as in Gmail. The model is told that an empty answer is
  fine, and a reply that talks about the draft, the caret or the task is
  dropped instead of being shown as grey text.
