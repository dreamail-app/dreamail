# fix/bench-smooth-noise

## docs/piano-sviluppo.md: Stato

| — | `fix/bench-smooth-noise` | — | In corso (livello basso rischio): `make bench-smooth-compare` ripete ogni albero 3 volte (`--runs N`), alternando riferimento e albero corrente, confronta le mediane e chiede un peggioramento oltre il 10%, oltre la soglia fissa e oltre 1,5 volte la dispersione delle esecuzioni, stampata sotto le tabelle; lo stesso codice confrontato con sé stesso non fallisce più per rumore. Strumento locale, non in CI. |
