# feat/notch-code-first

## docs/piano-sviluppo.md: Stato

| — | `feat/notch-code-first` | — | Unito (livello basso rischio): nel notch le mail con un codice di accesso passano davanti (DEC-304). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-510** Codice davanti nel notch (branch `feat/notch-code-first`, DEC-304): con "Until I close it" e una mail nel notch, l'arrivo di una mail con codice mostra subito il codice e "+1"; con Archive o Delete torna la mail di prima; con X si chiude tutto. Lo stesso arrivo con 6 secondi: il codice, poi la mail di prima per altri 6 secondi. Mentre si scrive una risposta nella pillola il codice aspetta ("+1") e compare dopo l'invio. Durante "Sending…" il codice compare quando l'invio finisce.

## CHANGELOG.md: Unreleased

- **Sign-in codes come first in the notch.** A new mail with a code shows at
  once instead of waiting behind older mail, which comes back after it. It
  waits only while you write a reply in the pill or can still undo a send.

## docs/registro-decisioni.md: Decisioni

| DEC-304 | **Nel notch i codici di accesso passano davanti** | Scelta dell'owner (2026-12-26), modifica DEC-218 e DEC-301; Gmail non ha una pillola nel notch. Una mail nuova con un codice (DEC-217) si mostra subito, con ogni durata; la pillola che era a schermo torna in testa alla coda e ha di nuovo il suo tempo intero. Di più codici, davanti c'è il più recente, lo stesso che va negli appunti (DEC-222). Il codice aspetta, primo della coda, se nella pillola a schermo c'è una risposta iniziata o se è "Sending…" o "Sent". Dopo Copy code la pillola resta, come prima. La X con "Until I close it" chiude anche le mail dietro il codice (DEC-303), tranne una con una risposta iniziata, che torna a schermo con il testo. |

## docs/registro-decisioni.md: Versioni

| 2026-12-26 | **2.28** | Aggiunta DEC-304: nel notch le mail con un codice di accesso passano davanti. |
