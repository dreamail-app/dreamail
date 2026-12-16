# fix/attach-check-subject-docs-2

## docs/piano-sviluppo.md: Stato

| — | `fix/attach-check-subject-docs-2` | — | Unito (livello a basso rischio): segnalazione del proprietario del 16/12/2026. Una mail con oggetto "Documenti da firmare", senza file e con un corpo che non nominava l'allegato, partiva senza la domanda "Did you mean to attach files?". Il controllo dell'allegato dimenticato ora legge anche l'oggetto scritto dall'utente (non quello di "Re:" e "Fwd:") e riconosce un documento mandato ("ti mando il file", "ecco la scansione", "here is the signed form"), DEC-272. Il testo della domanda dice "You mentioned a file in your message". Citazione e firma restano fuori. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-468** Allegato dimenticato dall'oggetto (branch `fix/attach-check-subject-docs-2`, DEC-272): nuovo messaggio con oggetto "Documenti da firmare" e corpo "Ciao Marco, completa i campi in fondo e rimandameli, grazie", con la firma, senza file: premi Invia e compare "Did you mean to attach files?". Allega un file e premi Invia: nessuna domanda, il messaggio parte. Con oggetto "Pranzo" e corpo "Ti mando il file" senza file la domanda compare; con "Ti mando il file domani" no.

## CHANGELOG.md: Unreleased

- **Forgotten-attachment check reads the subject and spots documents.**
  A subject such as "Documenti da firmare", "Contratto" or "Signed
  contract" with no file attached now asks "Did you mean to attach
  files?", and so does a body that sends a document ("ti mando il file",
  "ecco la scansione", "here is the signed form"). A reply's or forward's
  subject, the quote and the signature do not count; "ti mando il file
  domani" waits for tomorrow.

## docs/registro-decisioni.md: Decisioni

| DEC-272 | **Allegato dimenticato: oltre Gmail, anche oggetto e documenti mandati** (estende DEC-255) | Segnalazione del proprietario del 16/12/2026: oggetto "Documenti da firmare", nessun file, nessuna domanda. Gmail web chiede solo per le parole dell'allegato nel corpo; DreaMail, su richiesta del proprietario, fa un po' di più, con poche domande inutili. Oggetto: conta solo quello scritto dall'utente (non se inizia con "Re:", "Fwd:" o "Fw:"); valgono le regole del corpo, e in più basta da solo un documento nominato: documento/i, pdf, modulo/i, contratto/i, scansione/i, "da firmare", document(s), contract(s); non negato nelle 4 parole prima ("Nessun documento") e non in una domanda (oggetto con "?"). "file", "form", "scan", "firmato/a/i/e", "signed", "to sign" da soli nell'oggetto non bastano: troppo generici ("File server down", "Contact form"). Corpo e oggetto: oltre alle parole di DEC-255, un documento mandato, cioè una frase d'invio ("ti mando", "vi mando", "ti invio", "vi invio", "ecco il/lo/la/i/gli/le", "trovi qui", "in calce", "here is", "here are", "here's", "please find", "sending you") seguita entro 3 parole, nella stessa frase, da un documento (la lista dell'oggetto più quelle generiche). Non conta: una negazione dalle 4 parole prima della frase d'invio fino al documento ("Non ti mando il file"); una parola che rimanda a dopo nella stessa frase (domani, dopodomani, stasera, tardi, presto, tomorrow, tonight, later, soon: "ti mando il documento domani"); un "al/alla/allo/ai/agli/alle/all'" prima del documento ("firma in calce al modulo" dice dove firmare). Un documento nel corpo senza frase d'invio non basta ("Il documento è pronto, te lo mando domani", "Ti ho mandato il file ieri", "Firma qui sotto per conferma"). Citazione, righe con ">", firma dopo "-- " e link restano fuori, come DEC-255. Il testo della domanda diventa "You mentioned a file in your message, but there are no files attached. Send anyway?", perché la parola trovata non è sempre "attached". |

## docs/registro-decisioni.md: Versioni

| 2026-12-16 | **1.95** | Aggiunta DEC-272: il controllo dell'allegato dimenticato legge anche l'oggetto e riconosce un documento mandato. |
