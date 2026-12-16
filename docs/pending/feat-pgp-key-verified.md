# feat/pgp-key-verified

## docs/piano-sviluppo.md: Stato

| — | `feat/pgp-key-verified` | — | Unito (livello standard): chiavi OpenPGP "Verified by you" come GnuPG e Thunderbird (DEC-268). Le chiavi proprie non mostrano più la nota "nobody has verified them" nel popover della firma; le chiavi altrui si segnano verificate in Impostazioni → OpenPGP keys o dal popover, dopo il confronto dell'impronta completa. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-455** Chiavi OpenPGP verificate (branch `feat/pgp-key-verified`, DEC-268): apri un messaggio firmato con la tua chiave (generata in DreaMail o importata con un indirizzo di invio): il popover della firma non mostra nessuna nota sugli ID utente. Apri un messaggio firmato da una chiave altrui importata: compare la nota "Name and address come from the key itself…" e il pulsante "Verify…"; la conferma mostra l'impronta completa a gruppi di 4; dopo "I compared it" il popover mostra "Verified by you" senza nota, e il segno di spunta verde "Body signed by …" resta com'era. In Impostazioni → OpenPGP keys la stessa chiave mostra "Verified by you"; aperti i dettagli, "Remove verification" la riporta non verificata. Una chiave scaduta o revocata non offre "Mark as verified…" e conserva il suo stato. Reimporta la stessa chiave con un ID utente in più: torna non verificata. Elimina la chiave e reimportala: torna non verificata. Su un messaggio in parte cifrato, dopo «Decrypt the encrypted part» il riquadro mostra lo stato giusto del firmatario (propria chiave senza nota; chiave verificata «Verified by you»).

## CHANGELOG.md: Unreleased

- **Mark someone's OpenPGP key as verified.** Your own keys no longer show
  "nobody has verified them" under a signature. For anyone else's key,
  Settings → OpenPGP keys (key details) and the signature popover offer
  "Mark as verified…" / "Verify…": you compare the full fingerprint with
  its owner, confirm, and the key shows "Verified by you", as in GnuPG and
  Thunderbird. The mark stays on this Mac, bound to that exact key; deleting
  the key or the account removes it, and so does re-importing the key with
  a name or address it did not have before. Signature colours do not change.

## docs/registro-decisioni.md: Decisioni

| DEC-268 | **OpenPGP: chiavi proprie fidate e "Verified by you" per le chiavi altrui, come GnuPG e Thunderbird** | Decisione del proprietario del 16/12/2026. Le chiavi proprie (con chiave segreta e un indirizzo di invio in DreaMail) sono fidate: nel popover della firma, come già in Impostazioni → OpenPGP keys, nessuna nota "nobody has verified them". Una chiave altrui resta non verificata finché l'utente non la segna, dopo aver confrontato l'impronta con il titolare per un altro canale (Thunderbird: "Yes, I've verified in person this key has the correct fingerprint"): "Mark as verified…" nei dettagli della chiave in Impostazioni, "Verify…" nel popover per una firma valida; la conferma (un avviso di sistema, con Cancel come pulsante predefinito) mostra l'impronta completa. Il segno sta solo su questo Mac, nella riga della chiave (`pgpKey.verifiedAt`, v106), per account e legato all'impronta completa: mai all'ID breve né all'ID utente, quindi un'altra chiave con lo stesso ID utente resta non verificata. Il segno vale per gli ID utente che la chiave aveva quando è stato dato (GnuPG certifica ogni ID utente, Thunderbird salva l'accettazione con gli indirizzi di quel momento). Ciclo di vita: eliminare la chiave o l'account toglie il segno; reimportare la stessa impronta con gli stessi ID utente (scadenza prolungata, nuova sottochiave) lo conserva; una copia che porta un ID utente che la copia salvata non aveva lo toglie, e la chiave torna non verificata; dopo un'eliminazione la chiave reimportata parte non verificata. Il segno non cambia stato né colore della firma (il verde di "Body signed by …" resta) e non prevale su revoca o scadenza: a una chiave scaduta o revocata non si offre. Esportazione delle impostazioni (DEC-243): il segno non viaggia, perché le chiavi OpenPGP non si esportano e un segno senza la sua chiave non avrebbe a cosa legarsi. | Come GnuPG e Thunderbird; richiesta del proprietario. |

## docs/registro-decisioni.md: Versioni

| 2026-12-16 | **1.90** | Aggiunta DEC-268: chiavi OpenPGP proprie fidate e "Verified by you" per le chiavi altrui, legato all'impronta completa. |
