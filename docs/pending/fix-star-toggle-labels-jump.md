# fix/star-toggle-labels-jump

## docs/piano-sviluppo.md: Prove

- ☐ **C-438** Stella e etichette (branch `fix/star-toggle-labels-jump`): nell'inbox demo il proprietario aggiunge un'etichetta a una conversazione dalla lista (o ne toglie una), poi mette e toglie la stella più volte, dalla riga e dall'intestazione del messaggio; le etichette della riga e del pannello di lettura restano al loro posto, nello stesso ordine, senza sparire né tornare indietro.

## CHANGELOG.md: Unreleased

- **Labels stay put when you star.** Starring or unstarring a conversation
  right after adding or removing a label no longer drops the new label (or
  brings the removed one back) until the next sync.
