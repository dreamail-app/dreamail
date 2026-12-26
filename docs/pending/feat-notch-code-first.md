# feat/notch-code-first

## docs/piano-sviluppo.md: Stato

| — | `feat/notch-code-first` | — | Unito (livello basso rischio): nel notch le mail con un codice di accesso passano davanti (DEC-304). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-510** Codice davanti nel notch (branch `feat/notch-code-first`, DEC-304): con "Until I close it" e una mail nel notch, l'arrivo di una mail con codice mostra subito il codice e "+1"; con Archive o Delete torna la mail di prima; con X si chiude tutto. Lo stesso arrivo con 6 secondi: il codice, poi la mail di prima per altri 6 secondi. Con il puntatore sulla pillola, o il cursore nel campo di risposta anche vuoto, il codice aspetta ("+1") e compare spostando il puntatore, inviando o chiudendo con X o Esc. Durante "Sending…" il codice compare quando l'invio finisce.

## CHANGELOG.md: Unreleased

- **Sign-in codes come first in the notch.** A new mail with a code shows at
  once instead of waiting behind older mail, which comes back after it. It
  waits only while you point at the pill, write a reply in it, or a send is
  on screen.

## docs/registro-decisioni.md: Decisioni

| DEC-304 | **Nel notch i codici di accesso passano davanti** | Scelta dell'owner (2026-12-26), modifica DEC-218 e DEC-301; Gmail non ha una pillola nel notch. Una mail nuova con un codice (DEC-217) si mostra subito, con ogni durata; la pillola che era a schermo torna in testa alla coda e ha di nuovo il suo tempo intero. Di più codici, davanti c'è il più recente, lo stesso che va negli appunti (DEC-222). Il codice aspetta, primo della coda, finché la pillola a schermo è in uso (puntatore sopra, cursore nel campo di risposta, risposta iniziata) o è "Sending…" o "Sent"; poi compare subito. Dopo Copy code la pillola resta, come prima. La X con "Until I close it" chiude anche le mail dietro il codice (DEC-303), tranne il codice più recente arrivato mentre la pillola era in uso e non ancora mostrato, che compare, e una mail con una risposta iniziata, che torna a schermo con il testo. Limite: un codice nella stessa conversazione della pillola a schermo la aggiorna subito, come ogni suo nuovo messaggio, a meno che la risposta abbia già del testo. |

## docs/registro-decisioni.md: Versioni

| 2026-12-26 | **2.28** | Aggiunta DEC-304: nel notch le mail con un codice di accesso passano davanti. |
