# fix/highlighted-row-stays-closed

## docs/piano-sviluppo.md: Stato

| — | `fix/highlighted-row-stays-closed` | — | Unito (livello a basso rischio): cambiando account e tornando, una conversazione solo evidenziata nell'elenco resta chiusa. Prima si apriva: diventava letta e, senza riquadro di lettura, prendeva il posto dell'elenco. Una conversazione che era aperta torna aperta, come prima. Prove: C-539. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-539** Ritorno su un account (branch `fix/highlighted-row-stays-closed`), con il riquadro di lettura nascosto e la prima conversazione non letta: senza aprirla passa a un altro account e torna. L'elenco è ancora lì, con la stessa riga evidenziata e non letta. Aprine una, cambia account e torna: è di nuovo aperta.

## CHANGELOG.md: Unreleased

- **Coming back to an account no longer opens a conversation you had not
  opened.** The highlighted row stays closed and unread. A conversation that
  was open is open again, as before.
