# fix/notification-open-account

## docs/piano-sviluppo.md: Stato

| — | `fix/notification-open-account` | — | Unito (livello basso rischio; review ponytail full): un clic su una pillola del notch, su una notifica di macOS, su una riga della barra dei menu o su un link Gmail apre la conversazione nel suo account, come Gmail. Segnalazione del proprietario sulla 0.12.2: con un altro account in vista DreaMail veniva avanti ma mostrava quell'account e non apriva nulla, perché `openThread` appuntava la riga nella lista dell'account in vista senza cambiare ambito. Ora `openFromOutside` porta avanti la finestra, passa all'account della posta (resta su "All accounts" se è in vista), va alla Inbox se la conversazione non è nella vista e la apre dopo il caricamento; se la lista non la contiene (archiviata, altra cartella) la appunta. Prova UI `testPillOpensTheMailInItsOwnAccount`. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-423** Clic sulla notifica nell'account giusto (branch `fix/notification-open-account`): con due account, uno in vista e DreaMail dietro un'altra app, arriva posta nuova all'altro account; un clic sulla pillola del notch, sulla notifica di macOS e sulla riga della barra dei menu porta avanti DreaMail sull'account della posta, in Inbox, con la conversazione aperta. Con "All accounts" in vista resta "All accounts". Con la finestra chiusa o ridotta nel Dock torna e apre la conversazione.

## CHANGELOG.md: Unreleased

- **Opening new mail from a notification shows the right account.** A click
  on a notch pill, a macOS notification, a menu bar row or a Gmail link now
  opens the conversation in its own account's Inbox, as in Gmail. It used to
  bring DreaMail forward on the account in view and open nothing.
