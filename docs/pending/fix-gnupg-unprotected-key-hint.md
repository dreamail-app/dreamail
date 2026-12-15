# fix/gnupg-unprotected-key-hint

## docs/piano-sviluppo.md: Prove

- ☐ **C-443** Chiave GnuPG senza passphrase rifiutata (branch `fix/gnupg-unprotected-key-hint`): in Impostazioni → OpenPGP → "Import your secret key…", scegliere una chiave segreta GnuPG esportata senza passphrase e rifiutata (circa 1 su 256), oppure un file di chiave segreta malformato; sotto "That file holds no key DreaMail can use." compare il suggerimento `gpg --passwd …` / `gpg --armor --export-secret-keys …`, selezionabile. "Import public key…" con un file malformato non mostra il suggerimento.

## CHANGELOG.md: Unreleased

- **Clearer hint when a GnuPG key without a passphrase can't be imported**
