# fix/notch-close-whole-queue

## docs/piano-sviluppo.md: Stato

| — | `fix/notch-close-whole-queue` | — | Unito (livello basso rischio): con "Until I close it" la X della pillola nel notch chiude tutta la coda (DEC-303). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-509** Chiudere la coda del notch (branch `fix/notch-close-whole-queue`, DEC-303): con "Until I close it" e tre mail in attesa ("+2"), la X chiude tutto e non compare altro; le mail restano non lette in Posta in arrivo; una mail arrivata dopo mostra una pillola nuova. Lo stesso con Esc nel campo di risposta. Archive, Delete e la risposta inviata passano invece alla mail successiva. Con 6 secondi la X mostra la successiva, come prima. In C-506 non vale più "la seconda compare chiudendo la prima".

## CHANGELOG.md: Unreleased

- **One click clears the notch.** With "Keep on screen" set to "Until I
  close it", the pill's X (or Esc) also closes the new mail waiting behind
  it.

## docs/registro-decisioni.md: Decisioni

| DEC-303 | **"Until I close it": la X chiude tutta la coda del notch** | Scelta dell'owner (2026-12-26), modifica DEC-301. Con la durata senza limite, X ed Esc chiudono la pillola a schermo e tutte le mail in attesa dietro; le mail non cambiano stato. Come prima, chiudere la pillola in cui si sta scrivendo una risposta scarta il testo. La X sulla prova ("Send test notification") chiude solo la prova. Le azioni (Archive, Delete, Reply…) passano alla mail successiva, e con 4, 6 o 12 secondi anche la X, come prima. |

## docs/registro-decisioni.md: Versioni

| 2026-12-26 | **2.27** | Aggiunta DEC-303: con "Until I close it" la X chiude tutta la coda del notch. |
