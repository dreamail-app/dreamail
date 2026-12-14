# feat/pgp-v4-encrypt-generate

## docs/piano-sviluppo.md: Stato

| — | `feat/pgp-v4-encrypt-generate` | — | Unito (livello standard; review ponytail full e audit di sicurezza): dreamail-openpgp passa a v0.4.0. DreaMail cifra anche verso chiavi v4 (Ed25519/Cv25519 di GnuPG, RSA da 3072 bit in su) in SEIPD v1 quando una chiave non accetta SEIPD v2; l'elenco delle chiavi mostra v4/v6 per ogni chiave; "Generate key…" offre la versione, v6 (predefinita) o v4 per chi usa GnuPG; l'avviso sulle chiavi rifiutate dice il motivo (DEC-234). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-419** Cifratura verso GnuPG e chiavi v4 (branch `feat/pgp-v4-encrypt-generate`, DEC-234): il proprietario invia da DreaMail un messaggio cifrato e firmato a una chiave GnuPG 2.4 Ed25519 (`gpg --quick-gen-key 'Nome <a@example.com>' default default`) e a una chiave RSA-3072 (`rsa3072` con sottochiave `rsa3072` di cifratura), poi in GnuPG lo apre con `gpg --decrypt` e verifica la firma; verifica che una chiave RSA-2048 resti rifiutata con l'avviso "RSA keys need 3072 bits or more"; genera in DreaMail una chiave con "Version" su "v4 (for GnuPG users)" (tipo fisso "Ed25519 / Cv25519" e la riga su GnuPG), ne importa la chiave pubblica in GnuPG, risponde da GnuPG con un messaggio cifrato e firmato e lo legge in DreaMail con la firma valida; invia un messaggio a destinatari v4 e v6 insieme e verifica che tutti lo leggano; verifica che ogni chiave in Impostazioni → OpenPGP mostri l'etichetta v4 o v6.

## CHANGELOG.md: Unreleased

- **Encrypted mail to GnuPG users, and v4 keys.** DreaMail now encrypts to
  v4 keys: GnuPG's default Ed25519 keys and RSA keys of 3072 bits or more.
  When any key in a message, yours included, does not take the newer
  format, the whole message uses the older one (SEIPD v1 with integrity
  protection), which GnuPG reads. Settings ▸ OpenPGP shows each key's
  version (v4 or v6), and "Generate key…" lets you choose it: v6
  (recommended) or v4 for GnuPG users. GnuPG can't import a v4 secret key
  made by DreaMail; its public key works there. A key still refused says
  why, e.g. "RSA keys need 3072 bits or more". The OpenPGP library moves to
  v0.4.0; docs/DEPENDENCIES.md has the pin and its checks.

## docs/registro-decisioni.md: Decisioni

| DEC-234 | **OpenPGP: cifratura verso chiavi v4 e scelta della versione alla generazione** (modifica DEC-097 e DEC-230) | DreaMail non rifiuta più le chiavi v4 per il loro formato: mostra la versione di ogni chiave (v4/v6) e cifra anche verso chiavi v4 con sottochiave Cv25519 (l'Ed25519 di GnuPG) o RSA da 3072 bit in su (anche la chiave primaria RSA deve averne almeno 3072); RSA sotto i 3072 bit, DSA/ElGamal e gli altri algoritmi restano rifiutati, e l'avviso ne dice il motivo. RSA non firma mai. Se tutte le chiavi del messaggio, mittente compreso, dichiarano SEIPD v2 si usa SEIPD v2 con AES-GCM; altrimenti tutto il messaggio è SEIPD v1 con MDC (AES-256, altrimenti AES-128), senza ripiego su altro. Alla generazione l'utente sceglie la versione: v6 (consigliata, predefinita) o v4 (profilo `v4_compatible` della libreria: primaria Ed25519 legacy [SC] e sottochiave Cv25519, solo SEIPD v1, segreto protetto con Argon2id e AES-256-GCM). Limite noto: GnuPG 2.4 non importa la chiave segreta v4 generata (protezione Argon2id, S2K 253); se ne condivide solo la chiave pubblica. Non verificato: lettura in OpenPGP.js di un messaggio SEIPD v1 misto v4+v6. Decisione del proprietario del 14/12/2026. |

## docs/registro-decisioni.md: Versioni

| 2026-12-14 | **1.56** | Aggiunta DEC-234: cifratura verso chiavi v4 (GnuPG Ed25519, RSA ≥ 3072) in SEIPD v1 e scelta v4/v6 alla generazione (modifica DEC-097 e DEC-230). |
