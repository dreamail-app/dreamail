# fix/compose-signature-scrollbar

## docs/piano-sviluppo.md: Stato

| — | `fix/compose-signature-scrollbar` | — | Unito (livello a basso rischio; review ponytail full): la firma Gmail nella composizione aveva una barra di scorrimento propria con "Mostra barre di scorrimento: Sempre" (proprietario, 16/12/2026, 0.13.0). L'altezza della firma era misurata una sola volta al caricamento; quando la pagina superava la cornice (larghezza cambiata, testo a capo diversamente, contenuto più largo) WebKit disegnava una barra classica, che con le barre sovrapposte di CI e degli screenshot non si vede. Ora la pagina non ha barre (`scrollbar-width: none`) e riporta la sua altezza a ogni cambiamento (ResizeObserver), quindi la cornice segue il contenuto; vale anche per l'anteprima in Impostazioni ▸ Signature. Riprodotto fuori schermo con WebKit e barre classiche; il percorso esatto sul Mac del proprietario non è stato visto. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-463** Firma senza barra di scorrimento (branch `fix/compose-signature-scrollbar`): con "Mostra barre di scorrimento: Sempre" in Impostazioni di Sistema ▸ Aspetto, un nuovo messaggio con una firma Gmail ricca (nome e ruolo in grassetto, riga orizzontale, link) non mostra alcuna barra di scorrimento accanto alla firma, in aspetto chiaro e scuro, nella finestra mobile e nella risposta in linea; la firma è intera, anche dopo aver ridimensionato la finestra o mostrato e nascosto la barra laterale con la risposta in linea aperta.

## CHANGELOG.md: Unreleased

- **No scroll bar beside the signature in compose.** With "Show scroll
  bars: Always", a Gmail signature in a new message or a reply could show a
  scroll bar of its own. The signature now takes its full height at any
  width and never draws a scroll bar, in compose and in Settings ▸
  Signature.
