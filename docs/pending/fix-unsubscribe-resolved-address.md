# fix/unsubscribe-resolved-address

## docs/piano-sviluppo.md: Prove

- ☐ **C-379** Unsubscribe one-click su indirizzo risolto (branch `fix/unsubscribe-resolved-address`): con un account di prova, un messaggio con `List-Unsubscribe` one-click verso un dominio reale funziona come prima ("Unsubscribed from this mailing list"); verso un nome che risolve a 127.0.0.1 (per esempio una voce in `/etc/hosts` su un dominio di prova) nessuna richiesta parte: con un mailto nell'intestazione arriva l'avviso "The unsubscribe link is not a valid HTTPS address; sent an unsubscribe email to … instead.", senza mailto l'errore "Unsubscribe failed: The unsubscribe link is not a valid HTTPS address."

## CHANGELOG.md: Unreleased

- **One-click unsubscribe checks where the link really points.** Before the
  request, DreaMail now resolves the unsubscribe link's host (and that of
  every redirect) and sends nothing when any address is local, private or
  link-local, as it already did for remote images. It then sends the
  list's unsubscribe email if the header offers one.
