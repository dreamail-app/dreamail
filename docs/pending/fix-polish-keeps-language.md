# fix/polish-keeps-language

## docs/piano-sviluppo.md: Stato

| — | `fix/polish-keeps-language` | — | Unito (livello a basso rischio): bug del proprietario del 16 dicembre 2026. Polish riscriveva in italiano una bozza scritta in inglese. Il prompt delle riscritture prendeva la lingua dalla conversazione, poi dai messaggi precedenti dell'utente agli stessi destinatari, e solo per ultimo dal testo da riscrivere: con un thread o mail passate in italiano chiedeva "Write in: Italian". Ora, come Gmail web, Polish, Formalize, Friendly, Shorten, Elaborate e l'istruzione libera di Refine tengono la lingua della bozza (in una bozza mista, quella di ogni parte) e non traducono, salvo che l'istruzione lo chieda: il prompt lo dice subito dopo l'operazione e aggiunge "The draft is in English" (o la lingua letta dal testo con NaturalLanguage, da 8 parole: prima i nomi propri ingannano il riconoscimento, "Hi Francesca Bianchi, I" risulta catalano); i messaggi precedenti restano solo per tono e parole, mai per la lingua. Con un testo troppo corto per riconoscerne la lingua non c'è indizio, mai quello del thread. Stesso difetto e stessa correzione per i suggerimenti di scrittura: continuano nella lingua della bozza, e con una bozza troppo corta seguono ancora il thread (DEC-138). Create resta com'era, anche da appunti: un testo nuovo segue la lingua della conversazione (DEC-138), e la regola di sistema dice che la riga "Write in:" della richiesta decide la lingua del testo nuovo. DEC-273. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-470** Le riscritture AI tengono la lingua della bozza (branch `fix/polish-keeps-language`, DEC-273): a un destinatario a cui si sono già mandate mail in italiano, o in risposta a un thread in italiano, scritta una bozza in inglese di almeno 12 parole, Polish la restituisce in inglese; lo stesso con Formalize e Shorten. Scritta una bozza in italiano a un destinatario con mail passate in inglese, Polish, Formalize e Shorten la restituiscono in italiano. Con Impostazioni ▸ AI ▸ "Writing suggestions" acceso, una frase inglese in risposta a un thread in italiano viene continuata in inglese.

## CHANGELOG.md: Unreleased

- **AI rewrites keep your draft's language.** Polish, Formalize, Friendly,
  Shorten, Elaborate and Refine no longer translate an English draft into
  Italian (or the reverse) because the conversation or your earlier
  messages to the same people are in another language, as in Gmail. A
  draft that mixes languages keeps each part's language. Writing
  suggestions continue in the draft's language too.

## docs/registro-decisioni.md: Decisioni

| DEC-273 | **Le riscritture AI tengono la lingua della bozza** | Bug del proprietario del 16 dicembre 2026; precisa DEC-138 e DEC-148. Come Gmail web, che nelle rifiniture di "Help me write" non traduce mai: Polish, Formalize, Friendly, Shorten, Elaborate, l'istruzione libera di Refine e i suggerimenti di scrittura tengono la lingua del testo che riscrivono o continuano, non quella della conversazione, dei messaggi precedenti agli stessi destinatari, della richiesta o del sistema; in una bozza mista ogni parte tiene la sua lingua. Traducono solo se l'istruzione dell'utente lo chiede. Il Mac legge la lingua dal testo (NaturalLanguage, da 8 parole e 20 caratteri: prima i nomi propri ingannano il riconoscimento) e la passa come "The draft is in …"; i messaggi precedenti servono solo per tono e parole, mai per la lingua. Riscrittura di un testo troppo corto per dirlo: nessun indizio di lingua. Suggerimenti su una bozza troppo corta e Create, anche da appunti (testo nuovo): lingua della conversazione, poi dei messaggi precedenti, come DEC-138; la riga "Write in:" della richiesta decide la lingua del testo nuovo. |

## docs/registro-decisioni.md: Versioni

| 2026-12-16 | **1.96** | Aggiunta DEC-273: le riscritture AI tengono la lingua della bozza. |
