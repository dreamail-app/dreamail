# fix/pgp-v4-keys

## docs/piano-sviluppo.md: Prove

- ☐ **C-408** Chiave GnuPG v4 per un alias (branch `fix/pgp-v4-keys`, DEC-230; richiede la release di dreamail-openpgp con `v4_legacy_signing`): con una chiave creata da GnuPG 2.4 (`gpg --quick-gen-key 'Nome <alias@example.com>' default default`, con passphrase) ed esportata con `gpg --armor --export-secret-keys`, Impostazioni → OpenPGP → "Import your secret key…" chiede la passphrase della chiave (due volte); con una passphrase sbagliata non importa nulla; con quella giusta la chiave compare come propria, "Signs mail from:" elenca l'alias "Send mail as" che nomina, e un messaggio firmato da quell'alias, ricevuto e salvato come `.eml`, passa `gpg --verify` sulla firma staccata e sulla parte firmata (CRLF). L'opzione Encrypt resta non disponibile per i destinatari GnuPG.

## CHANGELOG.md: Unreleased

- **Sign with a key made by GnuPG.** "Import your secret key…" asks for
  the passphrase of a key made by another app, such as GnuPG, and protects
  it as DreaMail protects its own keys, keeping that passphrase. GnuPG's
  default Ed25519 keys can then sign mail from the addresses they name,
  "Send mail as" aliases included, and GnuPG users can verify that mail.
  Encrypted mail still needs keys that support the newer OpenPGP format.

## docs/registro-decisioni.md: Decisioni

| DEC-230 | **OpenPGP: firma con chiavi v4 di GnuPG** (modifica DEC-097) | La firma accetta anche chiavi v4 EdDSALegacy (l'Ed25519 di GnuPG, algoritmo 22) e la firma con la chiave primaria quando ha il flag di firma e non c'è una sottochiave di firma valida (preferita, come fa GnuPG), perché chi usa GnuPG possa firmare con la sua chiave e farla verificare a GnuPG. All'import di una chiave segreta che la libreria segnala come `needs_reprotection` DreaMail chiede la passphrase e la riprotegge (Argon2id, AES-256-GCM) mantenendo quella passphrase; la protezione richiesta per firmare non cambia. La cifratura resta come in DEC-097: solo SEIPD v2 e sottochiavi X25519/P-256, quindi nessuna cifratura verso chi usa GnuPG. Decisione del proprietario del 13/12/2026. |

## docs/registro-decisioni.md: Versioni

| 2026-12-13 | **1.51** | Aggiunta DEC-230: firma con chiavi v4 di GnuPG e riprotezione all'import (modifica DEC-097). |
