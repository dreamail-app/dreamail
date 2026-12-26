# fix/auto-sort-list-mail

## docs/piano-sviluppo.md: Stato

| — | `fix/auto-sort-list-mail` | — | Unito (livello basso rischio): l'ordinamento automatico mette in Newsletter gli avvisi in abbonamento, e una mail rifiutata dal modello di Apple non lo ferma più (DEC-305). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-511** Categorie degli avvisi (branch `fix/auto-sort-list-mail`, DEC-305), con Triage su "Apple (on this Mac)": i nuovi avvisi di Google Scholar arrivano tutti in Newsletter; un avviso di accesso al proprio account resta in FYI, una ricevuta in Receipt, una domanda in Reply needed. Una mail del tipo "Your password was changed", se il modello la rifiuta, va in Other e quelle più vecchie vengono comunque ordinate.

## CHANGELOG.md: Unreleased

- **Auto-sort treats alike mail alike.** Alerts you subscribe to, such as new
  articles and citations, go to Newsletter instead of sometimes FYI. Mail
  already sorted keeps its category.
- **One refused mail no longer stops auto-sort.** Apple's on-device model
  declines some mail, such as password notices. It now goes to Other and the
  rest is sorted.

## docs/registro-decisioni.md: Decisioni

| DEC-305 | **Ordinamento automatico: la posta di lista è Newsletter** | Scelta dell'owner (2026-12-26). Gli avvisi in abbonamento (Google Scholar) finivano a caso in FYI o in Newsletter, perché le due definizioni si sovrapponevano. Le istruzioni ora mettono in Newsletter anche gli avvisi su articoli, citazioni e ricerche, e in FYI le informazioni su account, consegne, impegni e lavoro di chi legge. In più, se l'ultima mail ricevuta della conversazione ha `List-Unsubscribe` o `Precedence: list` o `bulk`, FYI e Other diventano Newsletter; Receipt e Reply needed restano come li sceglie il modello. Limite: anche un messaggio informativo di una persona su una lista di discussione, o una notifica di servizio con `List-Unsubscribe`, va in Newsletter. Una mail che il modello di Apple non vuole trattare (controllo di sicurezza, rifiuto, lingua non prevista, testo troppo lungo) va in Other, anche se è di lista, e ci resta cambiando modello; l'ordinamento a mano dice quante sono. Il motivo: prima fermava ogni passaggio e le mail più vecchie non venivano ordinate. Le categorie già assegnate non cambiano; correggerle a mano resta nella #672. |

## docs/registro-decisioni.md: Versioni

| 2026-12-26 | **2.29** | Aggiunta DEC-305: nell'ordinamento automatico la posta di lista è Newsletter. |
