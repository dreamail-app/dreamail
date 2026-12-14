# fix/body-scrollbars

## docs/piano-sviluppo.md: Stato

| — | `fix/body-scrollbars` | — | Unito (livello standard; review ponytail full e audit di sicurezza): un messaggio aperto da un'anteprima preparata in background (↓/↑, introdotta per le immagini remote in #501) poteva restare impaginato alla larghezza dell'anteprima, più larga della card: testo tagliato a destra, altezza corta e due barre di scorrimento nel corpo fino a un ridimensionamento del pannello. Ora la vista preparata non viene più ridotta a 0×0 quando entra nella card, e dopo ogni cambio di larghezza della card, se WebKit è rimasto alla larghezza vecchia, la dimensione gli viene rimandata; l'altezza si rimisura. Causa dedotta dal codice e dai sorgenti di WebKit, non riprodotta in locale. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-421** Niente barre di scorrimento nel corpo (branch `fix/body-scrollbars`): il proprietario, con immagini remote "Sempre" e poi "Chiedi", apre un messaggio HTML semplice con firma in stile Outlook, poi passa con ↓/↑ ad altri messaggi e torna indietro, anche dopo aver mostrato o nascosto la barra laterale e spostato il divisore tra elenco e pannello; il testo va a capo alla larghezza della card, l'intero corpo è visibile e nel corpo non compaiono barre di scorrimento, né orizzontali né verticali.

## CHANGELOG.md: Unreleased

- **No scroll bars inside an email body.** An email opened with ↓/↑ could
  keep the width it was prepared at in the background: lines cut at the
  right edge, the end of the body hidden, and two scroll bars in the body
  until the pane was resized. It now wraps to the pane and shows whole.
