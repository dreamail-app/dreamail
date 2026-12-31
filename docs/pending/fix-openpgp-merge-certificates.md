# fix/openpgp-merge-certificates

## docs/piano-sviluppo.md: Stato

| — | `fix/openpgp-merge-certificates` | — | Unito (livello standard): importare di nuovo una chiave OpenPGP unisce il certificato del file a quello salvato, con la funzione della libreria; una copia di sicurezza più vecchia non toglie la parte segreta di una sottochiave più recente (DEC-342). Il pin non cambia. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-571** Importare di nuovo una chiave OpenPGP (branch `fix/openpgp-merge-certificates`, DEC-342), con chiavi di prova. (1) Importare una chiave pubblica scaduta e poi la copia rinnovata: l'elenco passa da "Expired" a valida, senza eliminarla prima. (2) Reimportare la copia vecchia due volte: la chiave resta valida e, la seconda volta, il messaggio è "DreaMail already has everything in that file.". (3) Importare come propria una chiave con una sottochiave di cifratura nuova, poi la copia di sicurezza precedente: il messaggio dice che la parte segreta salvata è rimasta, e un messaggio cifrato alla sottochiave nuova si apre ancora.

## CHANGELOG.md: Unreleased

- **Importing an OpenPGP key again updates it.** DreaMail now merges the file
  into the stored key: a renewal, a new address or a revocation is added, and
  an older copy undoes none of them. An expired key can be renewed without
  deleting it first. An older backup of your secret key no longer replaces one
  that holds a newer subkey, and DreaMail says so.

## docs/registro-decisioni.md: Decisioni

| DEC-342 | **OpenPGP: reimportare una chiave la unisce a quella salvata** (sostituisce la parte "Importazione" di DEC-338) | Su una chiave salvata valida o scaduta DreaMail salva l'unione dei due certificati (`dm_pgp_merge_certificates`): restano tutte le revoche, i nomi e le sottochiavi firmati dalla chiave, e la scadenza è quella della firma più recente del proprietario, anche se anticipata. Così una copia vecchia non annulla né un rinnovo né una revoca, e una chiave scaduta si rinnova senza eliminarla. Vale anche per la stessa chiave ripetuta nel file. Se la libreria rifiuta l'unione (troppo grande, o non più valida) non si importa nulla dal file, neanche le altre chiavi, e il messaggio dice di eliminare prima la chiave. **Restano com'erano** le chiavi salvate revocate, forse revocate, illeggibili o "Broken": una copia nuova non le sostituisce, salvo che porti una revoca, perché dalla 0.4.2 la libreria toglierebbe dall'unione le revoche che non conta. **Parte segreta**: la libreria non unisce le parti segrete. Quella salvata resta se a quella del file manca una sottochiave (o la chiave primaria) di cui il Mac ha il segreto, perché la posta cifrata a quella sottochiave non si leggerebbe più; vale anche se la salvata va protetta di nuovo, e il messaggio lo dice. Una che la libreria non legge si sostituisce. Entra invece ogni parte segreta che ha tutte quelle salvate, anche se il suo certificato scade prima. **Limite**: se a ciascuna manca una sottochiave dell'altra resta quella salvata, e il messaggio dice di conservare il file: la libreria unisce solo certificati pubblici e importa le chiavi segrete una per una, senza unirle. **Indirizzi**: un'importazione lega a una chiave già salvata solo gli indirizzi che sono sia nel file sia nel certificato salvato; quelli nuovi si legano dal certificato unito, quando l'elenco si aggiorna. **Messaggio**: "Imported" conta solo le chiavi in cui il file ha aggiunto qualcosa, anche solo una vecchia firma che mancava. |

## docs/registro-decisioni.md: Versioni

| 2026-12-31 | **2.65** | Aggiunta DEC-342 (sostituisce la parte "Importazione" di DEC-338): reimportare una chiave OpenPGP la unisce a quella salvata. |
