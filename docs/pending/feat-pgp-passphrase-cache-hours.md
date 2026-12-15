# feat/pgp-passphrase-cache-hours

## docs/piano-sviluppo.md: Stato

| — | `feat/pgp-passphrase-cache-hours` | — | Unito (livello standard): la passphrase OpenPGP resta in memoria 8 ore di default, contate da quando è stata digitata (prima 5 minuti dall'ultimo uso per la firma). Nuova scelta Settings ▸ OpenPGP keys "Remember passphrase" (5 minutes, 1 hour, 4 hours, 8 hours, 24 hours, Until DreaMail quits), per firma e lettura, con il pulsante "Forget now". Solo la durata va nel backup delle impostazioni (DEC-251). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-441** Durata della passphrase OpenPGP (branch `feat/pgp-passphrase-cache-hours`, DEC-251): in Settings ▸ OpenPGP keys "Remember passphrase" mostra "8 hours". Firmare un messaggio digitando la passphrase, poi firmarne un altro dopo più di 5 minuti: non la chiede. Scegliere "5 minutes", firmare digitandola, firmare ancora dopo 4 minuti e poi dopo altri 2: la terza volta la chiede (l'uso non allunga il tempo). Decifrare un messaggio cifrato, poi premere "Forget now": il messaggio chiede di nuovo la passphrase. Il testo sotto i campi della passphrase (lettura e firma) nomina la durata scelta. Esportare le impostazioni: il file contiene `rememberPassphraseDuration` e nessuna passphrase.

## CHANGELOG.md: Unreleased

- **OpenPGP passphrase remembered for as long as you choose.** DreaMail now
  keeps a typed passphrase for 8 hours (signing asked again after 5 minutes).
  Settings → OpenPGP keys → "Remember passphrase" offers 5 minutes, 1 hour,
  4 hours, 8 hours, 24 hours or until DreaMail quits, counted from when you
  typed it; "Forget now" clears it at once. It stays in memory only and still
  goes when the screen locks or the Mac sleeps.

## docs/registro-decisioni.md: Decisioni

| DEC-251 | **OpenPGP: passphrase ricordata per la durata scelta, 8 ore di default** (modifica DEC-097) | Richiesta del proprietario del 15/12/2026: 5 minuti sono troppo pochi; "fino all'uscita, o al massimo N ore", e per lui "una volta al giorno andrebbe bene". Gmail non ha OpenPGP, quindi si segue GnuPG (`max-cache-ttl`), senza timeout di inattività breve. Impostazione "Remember passphrase" in Settings ▸ OpenPGP keys, per tutti gli account: 5 minutes, 1 hour, 4 hours, 8 hours (default), 24 hours, Until DreaMail quits (chiave `rememberPassphraseDuration`). Vale per la passphrase di firma (prima 5 minuti dall'ultimo uso) e per quella di lettura (prima fino all'uscita). Il tempo conta da quando la passphrase è stata digitata e un uso non lo allunga: è un tetto vero, e con 24 hours la passphrase si chiede di nuovo dopo un giorno anche se DreaMail non è mai stato chiuso. Ogni passphrase tiene la durata scelta quando è stata digitata; cambiare la scelta in Settings, o premere "Forget now", dimentica subito le passphrase ricordate e il testo decifrato, come il blocco dello schermo. Solo in memoria (mai Portachiavi, disco, database o log), azzerata da un timer alla scadenza, e comunque cancellata all'uscita, al blocco dello schermo, allo stop del Mac e alla rimozione dell'account o di una chiave. Nel backup delle impostazioni va solo la durata. |

## docs/registro-decisioni.md: Versioni

| 2026-12-15 | **1.73** | Aggiunta DEC-251: durata della passphrase OpenPGP a scelta, 8 ore di default (modifica DEC-097). |
