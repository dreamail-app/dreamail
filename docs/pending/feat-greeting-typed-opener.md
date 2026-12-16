# feat/greeting-typed-opener

## docs/piano-sviluppo.md: Stato

| — | `feat/greeting-typed-opener` | — | Unito (livello basso rischio): il saluto si completa con il nome dopo una parola digitata (Cara, Caro, Dear…) e propone di default l'apertura usata nell'ultima mail inviata allo stesso destinatario. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-461** Saluto con la parola digitata (branch `feat/greeting-typed-opener`, DEC-269): rispondi in italiano a una persona con nome (non una casella di ruolo), scrivi "Cara ": il testo grigio mostra il nome e Tab dà "Cara Nome, ". "Car" da solo non propone nulla (genere ambiguo). Invia; in una risposta successiva alla stessa persona il corpo vuoto propone "Cara Nome, " invece di "Ciao Nome, ". Con un'ultima mail inviata che inizia diversamente, resta il saluto di prima.

## CHANGELOG.md: Unreleased

- **Greeting ghost completes the opener you type.** Type "Cara ", "Caro ", "Gent.ma ", "Egregio ",
  "Dear ", "Salve " and so on and Tab adds the name ("Cara Anna, ");
  the gender is the one you type. With an empty body the suggestion now
  repeats the opener of your last sent mail to that person, as Gmail's
  personal suggestions do.

## docs/registro-decisioni.md: Decisioni

| DEC-269 | **Saluto: parola digitata e abitudine con il destinatario** | Scritta una parola di apertura (Cara, Caro, Care, Cari, Carissima/o, Gentilissima/o, Gent.mo/ma/mi/me, Egregio/a, Buonasera, Salve; Dear, Good morning, Good afternoon) il testo grigio la completa con il nome; il genere lo sceglie chi scrive, mai dedotto, e un prefisso ambiguo ("Car") non propone nulla. A corpo vuoto l'apertura è quella dell'ultima mail inviata allo stesso primo destinatario, se inizia con una qualsiasi parola di apertura (anche Ciao, Buongiorno, Gentile, Hi, Hey, Hello, in entrambe le lingue) seguita dal suo nome o dal nome e cognome, con il nome completo del contatto o il nome, come nell'ultima mail (lettura locale, una per destinatario), come i suggerimenti personali di Gmail; altrimenti restano lingua e tono di DEC-246. Precisa DEC-246. |

## docs/registro-decisioni.md: Versioni

| 2026-12-16 | **1.91** | Aggiunta DEC-269: saluto con parola digitata e apertura abituale con il destinatario. |
