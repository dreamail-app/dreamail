# deps/dreamail-openpgp-v0.4.3

## docs/piano-sviluppo.md: Stato

| — | `deps/dreamail-openpgp-v0.4.3` | — | Unito (livello standard): dreamail-openpgp passa dalla v0.4.1 alla v0.4.3 (rPGP 0.23.1), con le correzioni dei tre avvisi di sicurezza accettati finora (DEC-051). Una firma autentica di una chiave "Broken" non appare più "Invalid signature" ma "Can’t verify the signature: broken key", senza dire di chi è la chiave (DEC-345). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-577** Libreria OpenPGP v0.4.3 (branch `deps/dreamail-openpgp-v0.4.3`, DEC-051 e DEC-345). (1) Prima di aggiornare, annotare lo stato di ogni chiave in Settings → OpenPGP keys; dopo, le chiavi sono le stesse e una revocata resta "Revoked" (o "May be revoked"); una chiave ECDSA può diventare "Broken". (2) Un messaggio firmato e uno cifrato già letti prima si aprono con lo stesso esito. (3) Inviare a sé stessi un messaggio firmato e cifrato: si decifra e la firma è valida. (4) Se una chiave è diventata "Broken", un suo messaggio firmato mostra l'avviso arancione "Can’t verify the signature: broken key" e nei dettagli solo l'impronta, senza nome, con l'invito a guardarne lo stato in Settings → OpenPGP keys.

## docs/registro-decisioni.md: Decisioni

| DEC-345 | **OpenPGP: la firma di una chiave "Broken" non si può verificare** (chiude il punto aperto di DEC-338) | La libreria v0.4.3 distingue una firma autentica fatta con una chiave il cui certificato è "Broken" (`key_unusable`) da una firma che non corrisponde ai dati (`bad`). DreaMail la mostra con un avviso arancione, "Can’t verify the signature: broken key", mai come valida e mai con il sigillo. Nei dettagli c'è solo l'impronta della chiave che ha firmato, senza nomi e senza dirla del mittente, con la frase che non si sa di chi sia e l'invito a guardarne lo stato in Settings → OpenPGP keys: nulla nel certificato è affidabile. Un messaggio modificato resta "Invalid signature". Se nel messaggio c'è anche una firma valida del mittente, vale quella, come per una chiave sconosciuta. **Limite**: la libreria può nominare una sottochiave, quindi se DreaMail ricorda quella chiave come revocata (DEC-338) l'avviso sulla firma non lo dice; lo dice l'elenco delle chiavi. Un esito che DreaMail non conosce resta "Can’t verify the signature". |

## docs/registro-decisioni.md: Versioni

| 2027-01-01 | **2.68** | Aggiunta DEC-345 (chiude il punto aperto di DEC-338): la firma di una chiave OpenPGP "Broken" non si può verificare. Aggiornata DEC-051 per la libreria v0.4.3: nessun avviso di sicurezza accettato. |
