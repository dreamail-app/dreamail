# feat/pgp-passphrase-cache-hours

## docs/piano-sviluppo.md: Stato

| — | `feat/pgp-passphrase-cache-hours` | — | Unito (livello standard): la passphrase OpenPGP resta in memoria 8 ore di default, contate da quando è stata digitata (prima 5 minuti dall'ultimo uso per la firma). Nuova scelta Settings ▸ OpenPGP keys "Remember passphrase" (5 minutes, 1 hour, 4 hours, 8 hours, 24 hours, Until DreaMail quits), per firma e lettura, con il pulsante "Forget now". Nuovo interruttore "Forget when the Mac locks or sleeps", spento di default: blocco dello schermo e stop non cancellano più passphrase e testo decifrato. Nel backup delle impostazioni vanno solo le due scelte (DEC-251). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-441** Durata della passphrase OpenPGP (branch `feat/pgp-passphrase-cache-hours`, DEC-251): in Settings ▸ OpenPGP keys "Remember passphrase" mostra "8 hours". Firmare un messaggio digitando la passphrase, poi firmarne un altro dopo più di 5 minuti: non la chiede. Scegliere "5 minutes", firmare digitandola, firmare ancora dopo 4 minuti e poi dopo altri 2: la terza volta la chiede (l'uso non allunga il tempo). Sempre con "5 minutes", decifrare un messaggio cifrato e lasciarlo aperto: dopo 5 minuti chiede di nuovo la passphrase. Decifrare un messaggio cifrato, poi premere "Forget now": il messaggio chiede di nuovo la passphrase. Con "Forget when the Mac locks or sleeps" spento (predefinito): decifrare un messaggio, bloccare lo schermo (⌃⌘Q) e sbloccare: il messaggio resta leggibile e firmare non chiede la passphrase; lo stesso dopo lo stop del Mac. Accendere l'interruttore e ripetere: dopo il blocco il messaggio chiede la passphrase e firmare la chiede. Il testo sotto i campi della passphrase (lettura e firma) nomina la durata scelta. Esportare le impostazioni: il file contiene `rememberPassphraseDuration` e `forgetPassphraseOnLockOrSleep` e nessuna passphrase; importarlo con valori diversi: la conferma nomina le due scelte.

## CHANGELOG.md: Unreleased

- **OpenPGP passphrase remembered for as long as you choose.** DreaMail now
  keeps a typed passphrase for 8 hours (signing asked again after 5 minutes).
  Settings → OpenPGP keys → "Remember passphrase" offers 5 minutes, 1 hour,
  4 hours, 8 hours, 24 hours or until DreaMail quits, counted from when you
  typed it; when it runs out, decrypted messages ask for it again. "Forget
  now" clears it at once. Locking the screen or putting the Mac to sleep no
  longer clears it or your decrypted messages, unless you turn on "Forget when
  the Mac locks or sleeps". It stays in memory only and always goes when
  DreaMail quits.

## docs/registro-decisioni.md: Decisioni

| DEC-251 | **OpenPGP: passphrase ricordata per la durata scelta, 8 ore di default; blocco e stop non la cancellano più** (modifica DEC-097 e la regola del passo 4B, PR #68) | Richiesta del proprietario del 15/12/2026: 5 minuti sono troppo pochi; "fino all'uscita, o al massimo N ore", e per lui "una volta al giorno andrebbe bene". Gmail non ha OpenPGP, quindi si segue GnuPG (`max-cache-ttl`), senza timeout di inattività breve. Impostazione "Remember passphrase" in Settings ▸ OpenPGP keys, per tutti gli account: 5 minutes, 1 hour, 4 hours, 8 hours (default), 24 hours, Until DreaMail quits (chiave `rememberPassphraseDuration`). Vale per la passphrase di firma (prima 5 minuti dall'ultimo uso) e per quella di lettura (prima fino all'uscita). Il tempo conta da quando la passphrase è stata digitata e un uso non lo allunga: è un tetto vero, e con 24 hours la passphrase si chiede di nuovo dopo un giorno anche se DreaMail non è mai stato chiuso. Il timer che la azzera usa l'ora dell'orologio, così conta anche il tempo in cui il Mac dorme. Alla scadenza della passphrase di lettura se ne va anche il testo decifrato con essa per quell'account, e i messaggi aperti la chiedono di nuovo. Ogni passphrase tiene la durata scelta quando è stata digitata; cambiare la scelta in Settings, o premere "Forget now", dimentica subito le passphrase ricordate e il testo decifrato. Blocco e stop: dal passo 4B (PR #68, perimetro B di DEC-045; ripreso per la firma da DEC-097) il blocco dello schermo, lo spegnimento del display, lo stop del Mac e il passaggio a un altro utente cancellavano passphrase e testo decifrato. Decisione del proprietario: nuovo interruttore "Forget when the Mac locks or sleeps", sotto "Remember passphrase", **spento di default** come in GnuPG, che non svuota la cache al blocco: spento, questi eventi non cancellano più nulla, e passphrase e testo decifrato vanno solo con la durata scelta, all'uscita, con "Forget now" e con la rimozione dell'account o di una chiave; acceso, il comportamento di prima. Solo in memoria (mai Portachiavi, disco, database o log), azzerata da un timer alla scadenza. Nel backup delle impostazioni vanno solo le due scelte (chiavi `rememberPassphraseDuration` e `forgetPassphraseOnLockOrSleep`), e la conferma dell'importazione le nomina sempre. |

## docs/registro-decisioni.md: Versioni

| 2026-12-15 | **1.73** | Aggiunta DEC-251: durata della passphrase OpenPGP a scelta, 8 ore di default; blocco e stop la cancellano solo con l'interruttore acceso (modifica DEC-097). |
