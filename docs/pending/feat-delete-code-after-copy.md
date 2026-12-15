# feat/delete-code-after-copy

## docs/piano-sviluppo.md: Stato

| — | `feat/delete-code-after-copy` | — | Unito (livello standard): "Delete code mails after copying" sposta nel Cestino la mail da cui è stato copiato un codice di accesso, come "Delete After Use" di Apple (DEC-248). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-435** Settings ▸ Notifications ▸ "Delete code mails after copying" acceso: Copy code dalla pillola del notch, da una notifica di macOS o dal menu della barra dei menu sposta nel Cestino solo la mail del codice (avviso "Moved to Trash" con Undo nella finestra); con l'impostazione spenta la mail resta dov'è; una mail senza codice non va mai nel Cestino.
- ☐ **C-436** Con "Copy sign-in codes as they arrive" e "Delete code mails after copying" accesi: all'arrivo di una mail con codice il codice va negli appunti e la mail resta in Inbox; dopo 10 minuti va nel Cestino. Un Copy code prima dei 10 minuti la sposta subito; dopo il suo Undo non viene cestinata di nuovo.

## CHANGELOG.md: Unreleased

- **Delete code mails after copying.** A new setting in Settings ▸
  Notifications, off by default, moves a sign-in code's mail to Trash once
  you copy its code from the notch, a notification or the menu bar menu, as
  Apple's "Delete After Use" does. A code copied automatically as it arrives
  leaves its mail in the inbox for 10 minutes first. Trash only, with Undo;
  never a permanent delete.

## docs/registro-decisioni.md: Decisioni

| DEC-248 | **Cancella le mail dei codici dopo la copia** (affina DEC-217 e DEC-222) | Richiesta del proprietario; Gmail web non ha nulla di simile, si segue "Delete After Use" di Apple (Mail, Messaggi, Password ▸ "Clean up automatically"). In Settings ▸ Notifications, sotto "Copy sign-in codes as they arrive", "Delete code mails after copying", spenta per impostazione predefinita, per tutta l'app, inclusa nel backup delle impostazioni. Accesa, Copy code dalla pillola del notch, da una notifica di macOS o dal menu della barra dei menu sposta nel Cestino la conversazione da cui il codice è stato copiato, con `trash` (stessa sincronizzazione Gmail, coda offline e Annulla della finestra), mai un'eliminazione definitiva (DEC-019, DEC-095). La conversazione è quella del codice copiato (l'id della pillola, della notifica o della voce di menu), riletta dal database: va nel Cestino solo se il suo oggetto e la sua anteprima danno ancora con `VerificationCode` lo stesso codice, e solo per un account ancora presente; così una mail senza codice, o un'altra mail della coda, non è mai toccata. Copia automatica (DEC-222): Apple cancella dopo l'uso, che l'app non può vedere; il codice può non essere ancora stato letto, quindi la mail va nel Cestino solo dopo 10 minuti (`MenuBarContent.codeWindow`, quanto il menu della barra dei menu continua a offrire il codice), con l'impostazione riletta in quel momento. Un Copy code esplicito prima della scadenza la sposta subito e annulla l'attesa, così dopo il suo Undo non torna nel Cestino. Limite: se DreaMail si chiude prima dei 10 minuti la mail resta dov'è. | Richiesta del proprietario; comportamento di Apple; il Cestino e l'Annulla dell'app. |

## docs/registro-decisioni.md: Versioni

| 2026-12-15 | **1.70** | Aggiunta DEC-248: le mail dei codici vanno nel Cestino dopo la copia, spenta di default. |
