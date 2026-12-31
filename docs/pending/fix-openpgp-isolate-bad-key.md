# fix/openpgp-isolate-bad-key

## docs/piano-sviluppo.md: Stato

| — | `fix/openpgp-isolate-bad-key` | — | Unito (livello standard): una chiave OpenPGP salvata che la libreria non sa leggere riguarda solo quella chiave, e una chiave letta come revocata resta revocata qualunque cosa dica poi la libreria (v114, DEC-338). Prepara il passaggio alla libreria 0.4.2; deve uscire in una versione precedente a quella con il nuovo pin, che qui non cambia. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-564** Chiavi OpenPGP illeggibili o revocate (branch `fix/openpgp-isolate-bad-key`, DEC-338). Con questa versione: (1) Settings → OpenPGP keys elenca le stesse chiavi di prima; (2) una chiave revocata mostra "Revoked" e, eliminandola, l'avviso dice che DreaMail non ricorderà più la revoca; se era una propria chiave con la revoca importata dopo, ora l'elenco dice "Revoked" e non "Valid". Di nuovo dopo il passaggio alla libreria 0.4.2: (3) stesse chiavi e stessi stati; una chiave che la libreria non legge mostra "Unsupported" (o "May be revoked") e non sparisce; (4) un messaggio firmato e uno cifrato già letti prima si aprono con lo stesso esito; (5) un messaggio cifrato a un destinatario con chiave valida parte; se c'è anche un destinatario con chiave "Unsupported" o revocata, la finestra lo nomina e non invia nulla.

## CHANGELOG.md: Unreleased

- **One unreadable OpenPGP key no longer affects the others.** If the OpenPGP
  library can't read one of the stored keys, the other keys still check
  signatures, decrypt and take encrypted mail. Settings → OpenPGP keys lists
  that key as "Unsupported", and a message to its owner is not sent. To
  replace it, delete it and import it again.
- **A revoked OpenPGP key stays revoked.** DreaMail now remembers it, whatever
  a later version of the OpenPGP library says, until you delete the key. A key
  whose stored copy holds a revocation that can't be confirmed reads "May be
  revoked": DreaMail doesn't encrypt or sign with it, and its signatures are
  not shown as valid.
- **An older copy of an OpenPGP key no longer replaces a newer one.** A copy
  that expires earlier, or lacks a revocation the stored key has, is not
  imported over a valid key, and DreaMail says so. If the owner really
  shortened the expiry, or shares a newer copy without its old revocations,
  delete the key first, then import the file again.

## docs/registro-decisioni.md: Decisioni

| DEC-338 | **OpenPGP: una chiave illeggibile riguarda solo se stessa, e una revoca non si dimentica** (precisa DEC-064) | La libreria riceve più chiavi in una sola chiamata e, dalla 0.4.2, le rifiuta tutte se una ha una sottochiave di un'altra versione; inoltre non conta più una revoca firmata da una chiave ECDSA con un hash più corto della curva. **Chiave illeggibile**: DreaMail legge le chiavi una per una e ripete la chiamata senza quelle illeggibili. Verifica e decifratura vanno avanti con le altre; una firma che nomina la chiave illeggibile risulta "unsupported", non "unknown key", e nessuna sua firma è valida, neanche se la chiave segreta si legge ancora. Nell'elenco resta, "Unsupported", con i nomi letti dai suoi pacchetti. A chi la possiede non si scrive cifrato e il messaggio non parte per nessuno, neanche se un'altra chiave valida ha lo stesso indirizzo: sceglie l'utente. Un indirizzo di invio legato a quella chiave non passa da solo a un'altra. Lo stesso vale per una chiave "Broken", di cui la libreria non dà i nomi: DreaMail li legge dai pacchetti. **Revoca**: quando la libreria legge una chiave come revocata, DreaMail lo registra nella riga della chiave (`pgpKey.revoked`, v114), a ogni avvio per tutte le chiavi salvate e a ogni importazione; da lì prevale su ciò che la libreria dirà: elenco, avviso di eliminazione, invio, importazione, esito delle firme. Il segno va via solo con la chiave o con l'account. **Ordine delle versioni**: il segno si può scrivere solo finché l'app contiene la libreria attuale, quindi questa versione deve uscire prima di quella con il nuovo pin. Per chi la salta: una copia salvata che contiene una revoca della chiave non contata dalla libreria vale come possibile revoca, "May be revoked": non si usa per cifrare né firmare e le sue firme non sono valide. Lo stesso per la revoca di una sola sottochiave con hash troppo corto: vale per tutta la chiave, perché per una firma la libreria non dice quale sottochiave l'ha fatta (per la cifratura lo dice nel piano, `encryption_key_fingerprint`, ma una sola regola è più semplice e più prudente). **Limite**: con la 0.4.2, se la copia di una chiave importata per la prima volta, o sopra una copia salvata valida, contiene una revoca con hash troppo corto, la libreria la scarta e DreaMail non la vede. **Da decidere prima del nuovo pin**, se possibile nella libreria: una firma autentica di una chiave che la 0.4.2 legge come "Broken" appare "Invalid signature", perché la libreria risponde "bad" senza nominare chi ha firmato. **Elenco**: nomi, stato, scadenza e capacità di una propria chiave sono quelli del certificato, come per firma e cifratura. Il certificato può dire "può firmare" quando la parte segreta su questo Mac non può (una nuova sottochiave di firma il cui segreto è altrove, o una copia segreta scaduta e non protetta come richiesto): la firma è rifiutata e non parte nulla, ma l'indirizzo resta su quella chiave finché l'utente non la cambia; un'importazione non lega un indirizzo a una chiave la cui copia salvata non è valida. **Importazione**: il certificato salvato e valido resta quando il file non porta una revoca (della chiave, di una sottochiave o di un nome) che gli manca e il file è più vecchio: scade prima, o è già scaduto, oppure gli manca una revoca che il salvato ha. L'esito dell'importazione lo dice; la parte segreta del file entra comunque (la libreria però non importa una chiave segreta scaduta). Se a ciascuna copia manca una revoca dell'altra, nessuna delle due va bene: resta quella salvata, segnata come revocata, finché l'utente non la elimina. **Limite**: non entrano così neanche una scadenza anticipata dal proprietario né un'esportazione più recente senza le vecchie revoche, finché non si elimina la chiave; il messaggio lo dice. Una copia più vecchia che non differisce in nessuno dei due modi (per esempio solo nella scadenza di una sottochiave) sostituisce ancora quella salvata. Una copia nuova non sostituisce quella revocata, scaduta, illeggibile o "Broken"; prima si elimina la vecchia, e l'avviso dice che così la revoca si dimentica o, se la copia non si legge, che non si sa se la chiave era revocata. |

## docs/registro-decisioni.md: Versioni

| 2026-12-31 | **2.61** | Aggiunta DEC-338 (precisa DEC-064): una chiave OpenPGP illeggibile riguarda solo se stessa; una chiave letta come revocata resta revocata. |
