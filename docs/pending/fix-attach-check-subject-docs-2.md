# fix/attach-check-subject-docs-2

## docs/piano-sviluppo.md: Stato

| — | `fix/attach-check-subject-docs-2` | — | Unito (livello a basso rischio): segnalazione del proprietario del 16/12/2026. Una mail con oggetto "Documenti da firmare", senza file e con un corpo che non nominava l'allegato, partiva senza la domanda "Did you mean to attach files?". Il controllo dell'allegato dimenticato ora legge anche l'oggetto scritto dall'utente (non quello di "Re:" e "Fwd:") e riconosce un documento mandato ("ti mando il file", "ecco la scansione", "here is the signed form"), DEC-272. Un oggetto che parla di un documento o lo chiede ("Rinnovo contratto", "Richiesta documenti", "PDF non ricevuto") non chiede nulla; un link nel testo può essere il file condiviso. Il testo della domanda dice "You mentioned a file in your message". Citazione e firma restano fuori. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-468** Allegato dimenticato dall'oggetto (branch `fix/attach-check-subject-docs-2`, DEC-272): nuovo messaggio con oggetto "Documenti da firmare" e corpo "Ciao Marco, completa i campi in fondo e rimandameli, grazie", con la firma, senza file: premi Invia e compare "Did you mean to attach files?". Allega un file e premi Invia: nessuna domanda, il messaggio parte. Con oggetto "Pranzo" e corpo "Ti mando il file" senza file la domanda compare; con "Ti mando il file domani" o "Ecco il documento: https://www.example.com/doc" no. Con oggetto "Rinnovo contratto" o "Richiesta documenti" e corpo "Ciao" nessuna domanda.

## CHANGELOG.md: Unreleased

- **Forgotten-attachment check reads the subject and spots documents.**
  A subject such as "Documenti da firmare", "Scansione passaporto" or
  "PDF del preventivo" with no file attached now asks "Did you mean to
  attach files?", and so does a body that sends a document ("ti mando il
  file", "ecco la scansione", "here is the signed form"). A reply's or
  forward's subject, a subject that discusses or asks for a document
  ("Rinnovo contratto", "Richiesta documenti"), the quote and the
  signature do not count; "ti mando il file domani" waits for tomorrow,
  and a link in the text may be the shared file.

## docs/registro-decisioni.md: Decisioni

| DEC-272 | **Allegato dimenticato: oltre Gmail, anche oggetto e documenti mandati** (estende DEC-255) | Segnalazione del proprietario del 16/12/2026: oggetto "Documenti da firmare", nessun file, nessuna domanda. Gmail web chiede solo per le parole dell'allegato nel corpo; DreaMail, su richiesta del proprietario, fa un po' di più, con poche domande inutili. Oggetto: conta solo quello scritto dall'utente (non se inizia con "Re:", "Fwd:" o "Fw:"), e non conta se il testo scritto ha un link (`http…`, `www.`: il file può essere condiviso lì). Valgono le regole del corpo, e in più basta da solo un documento nominato: documento/i, pdf, scansione/i, "da firmare", document(s). L'oggetto è una riga corta, quindi si guarda tutto: niente domanda se contiene "?", una negazione (DEC-255: "PDF non ricevuto") o una richiesta (richiesta, mancanti, mancano, servono, request, missing, needed: "Richiesta documenti", "Documenti mancanti"). Una parola che rimanda a dopo non conta nell'oggetto, perché lì è una scadenza ("Documenti da firmare entro domani" chiede); rimanda l'invio solo dopo una frase d'invio ("Ti invio il contratto domani" non chiede). Da soli nell'oggetto non bastano, perché spesso sono l'argomento e non il file: modulo/i, contratto/i, contract(s) ("Rinnovo contratto", "Lezione modulo 2", "Contract renewal call") e i generici file, form, scan, firmato/a/i/e, signed ("File server down", "Contact form"). Corpo e oggetto: oltre alle parole di DEC-255, un documento mandato, cioè una frase d'invio ("ti mando", "vi mando", "ti invio", "vi invio", "ecco il/lo/la/i/gli/le", "trovi qui", "in calce", "here is", "here are", "here's", "please find", "sending you") seguita entro 3 parole, nella stessa frase, da un documento (tutte le parole sopra: quelle dell'oggetto, modulo/i, contratto/i, contract(s) e i generici). Non conta: un link nel testo ("Ecco il documento: https://…" lo condivide; le parole dell'allegato con un link chiedono ancora, DEC-255); una negazione dalle 4 parole prima della frase d'invio fino al documento ("Non ti mando il file"); una parola che rimanda a dopo nella stessa frase (domani, dopodomani, stasera, tardi, presto, dopo, poi, appena, quando, prossima, prossimo, tomorrow, tonight, later, soon, next, when, once: "ti mando il documento domani"); un "al/alla/allo/ai/agli/alle/all'/col/nel/nella/sul/sulla" prima del documento ("firma in calce al modulo" dice dove firmare, "ecco il problema col file" ne parla). "to sign" non è un documento ("Here's how to sign up"). Un documento nel corpo senza frase d'invio non basta ("Il documento è pronto, te lo mando domani", "Ti ho mandato il file ieri", "Firma qui sotto per conferma"). Citazione, righe con ">" e firma dopo "-- " restano fuori, come DEC-255. Il testo della domanda diventa "You mentioned a file in your message, but there are no files attached. Send anyway?", perché la parola trovata non è sempre "attached". |

## docs/registro-decisioni.md: Versioni

| 2026-12-16 | **1.95** | Aggiunta DEC-272: il controllo dell'allegato dimenticato legge anche l'oggetto e riconosce un documento mandato. |
