# feat/all-accounts-row-mark

## docs/piano-sviluppo.md: Stato

| — | `feat/all-accounts-row-mark` | — | Unito (livello standard): #696, in "All accounts" ogni riga dell'elenco dice di quale account è la conversazione, con il pallino del colore dell'account e il suo nome (DEC-315). Nelle viste di un solo account, o con un solo account, le righe non cambiano. Prove: C-527, C-528, C-529. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-527** Account sulle righe di "All accounts" (branch `feat/all-accounts-row-mark`, DEC-315): con due o più account, in "All accounts" ogni riga mostra pallino e nome dell'account; accanto al mittente, su una riga e su tre; se il nome non ci sta resta il pallino, con il nome al passaggio del mouse. L'altezza delle righe è la stessa di un account solo, in Compact e in Comfortable.
- ☐ **C-528** Dove il segno non c'è (branch `feat/all-accounts-row-mark`, DEC-315): scegliendo un account nella barra, o l'etichetta di un account da "All accounts", le righe non hanno il segno; una ricerca fatta da "All accounts" lo ha.
- ☐ **C-529** Segno aggiornato e letto (branch `feat/all-accounts-row-mark`, DEC-315): cambiando nome o colore di un account in Settings → Accounts, le righe di "All accounts" cambiano subito; VoiceOver legge "Account" e il nome su ogni riga.

## CHANGELOG.md: Unreleased

- **"All accounts" shows each conversation's account.** A dot in the
  account's color and its name next to the sender, also read by VoiceOver.
  The dot stays when the name does not fit. Lists of a single
  account look as before (#696).

## docs/registro-decisioni.md: Decisioni

| DEC-315 | **"All accounts": l'account su ogni riga** | Gmail web non ha una casella unica, quindi non c'è un modello da seguire; idea da MishMail. Il segno è un pallino nel colore della label dell'account con il suo nome (`AccountLabelColor`, DEC-030): label, altrimenti mittente, altrimenti indirizzo; due account con lo stesso nome mostrano l'indirizzo, accorciato al centro se è lungo. Sta nello spazio del mittente, a destra, così non toglie larghezza a oggetto e data; il nome del mittente ha la precedenza: se quello dell'account non ci sta resta il pallino, e il suggerimento al passaggio del mouse dice il nome. Compare solo dove l'elenco può mescolare account: ambito "All accounts" con almeno due account, tranne le viste di un solo account (la sua etichetta, una vista salvata limitata a lui); una ricerca copre tutti gli account, quindi lo mostra sempre. Il segno non cambia l'altezza della riga. VoiceOver legge "Account" e il nome. Nessuna lettura in più dal database: i segni si calcolano una volta per impaginazione dagli account già in memoria. Costo accettato: passare a "All accounts" richiede circa 20 ms in più (3-4%, `make bench-switch` con 20.000 conversazioni per account), probabilmente perché le righe in comune prendono o perdono il segno e si ridisegnano; il cambio di cartella non rallenta in modo misurabile. |

## docs/registro-decisioni.md: Versioni

| 2026-12-27 | **2.39** | Aggiunta DEC-315: in "All accounts" ogni riga mostra il suo account. |
