# fix/draft-attachment-resave

## docs/piano-sviluppo.md: Stato

| — | `fix/draft-attachment-resave` | — | Unito (livello standard): aprire una bozza con un allegato o un'immagine, senza toccarla, non la salva più su Gmail. I file scaricati contavano come una modifica: dopo circa 2 secondi la bozza era sostituita da una identica e, se intanto era stata cambiata su Gmail web o sul telefono, potevano restarne due. Ora i file che la bozza aveva già non contano come modifica. Si salva come prima ciò che cambia l'utente, anche durante lo scaricamento, e si salvano i file che la copia salvata non ha: inoltro come allegato, copia in Posta in uscita, bozza OpenPGP su questo Mac. Corretto anche il caso opposto: un file tolto e sostituito subito da un altro con lo stesso nome non risultava una modifica: su Gmail restava il vecchio e, chiudendo un inoltro, il nuovo andava perso. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-580** Bozza con allegato aperta senza modifiche (branch `fix/draft-attachment-resave`), con Gmail web aperto accanto a DreaMail. (1) Su Gmail web creare una bozza con un PDF e una con un'immagine nel testo; in DreaMail aprire ciascuna, aspettare 10 secondi e chiudere: su Gmail web l'ora della bozza non cambia e in Bozze ce n'è una sola. (2) Aprire in DreaMail la bozza con il PDF, non toccarla, cambiarne il testo su Gmail web e chiuderla in DreaMail: resta una sola bozza, con il testo nuovo. (3) Aprire la bozza con un file grande e scrivere subito, prima che il file compaia: su Gmail web arrivano il testo e il file, in una sola bozza. (4) Togliere il file dopo lo scaricamento: su Gmail web la bozza resta senza file. Poi, in una bozza con un PDF, toglierlo e trascinare subito al suo posto un altro PDF con lo stesso nome: su Gmail web arriva quello nuovo. (5) "Forward as attachment" con un destinatario: la bozza compare su Gmail web con il file .eml.

## CHANGELOG.md: Unreleased

- **Opening a draft with an attachment no longer saves it again.** DreaMail
  took the files it had just downloaded for a change and replaced the draft on
  Gmail with an identical one. If you had edited the draft on Gmail web or your
  phone in the meantime, you could end up with two. Now a draft you open and
  close without changes stays as it is. What you change is still saved, even
  while the files are loading. If you remove a file and quickly attach a newer
  one with the same name, the draft on Gmail now gets the newer one.
