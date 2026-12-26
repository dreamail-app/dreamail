# fix/accounts-kept-apart

## docs/piano-sviluppo.md: Stato

| — | `fix/accounts-kept-apart` | — | Unito (livello standard): un account da riautorizzare non blocca più le bozze offline degli altri, e le etichette di account diversi con lo stesso id non si mescolano più (DEC-309). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-515** Account separati (branch `fix/accounts-kept-apart`, DEC-309), con due account. (1) Con un account da riautorizzare, scrivere offline una bozza per ciascuno e tornare online: quella dell'altro account arriva in Drafts, la prima resta nell'Outbox; "Upload now" chiede di nuovo l'accesso e, dopo l'accesso, la bozza parte. (2) Nella posta unificata, il filtro Labels mostra una riga per nome; scegliendo un'etichetta si vedono solo conversazioni che la portano, di tutti gli account che hanno quel nome. Lo stesso con "does not contain", con `label:` nella ricerca e con una vista salvata da "Save as view…". (3) Nell'editor delle viste, con un account scelto il menu Label elenca solo le sue etichette.

## CHANGELOG.md: Unreleased

- **One signed-out account no longer holds back the others' offline drafts.**
  Drafts written offline upload for every account that is signed in. Those of
  an account that needs a new sign-in wait in the Outbox, and "Upload now"
  asks for it.
- **Labels of different accounts no longer mix.** With several accounts, the
  Labels filter, a saved view or a `label:` search could also show mail with
  an unrelated label of another account. They now follow the label's name on
  each account, as Gmail's search does. A saved view of all accounts made in
  the view editor before this version has no name stored: open it, check the
  label and save it once.
- **Labels set while writing stay with their account.** Changing From no
  longer turns a picked label into another one of the new account.

## docs/registro-decisioni.md: Decisioni

| DEC-309 | **Un account non tocca l'altro: bozze offline ed etichette (modifica DEC-130)** | (1) **Outbox**: DEC-130 fermava tutto il giro quando un account era da riautorizzare, perché i caricamenti successivi sarebbero falliti allo stesso modo; vale solo dentro quell'account. Ora si saltano solo le sue bozze, le altre partono, e l'accesso viene chiesto per ogni account che ne ha bisogno. Conta l'account da cui la bozza parte davvero: una risposta usa quello della conversazione. Un account già noto come da riautorizzare non viene riprovato (ogni tentativo è una richiesta a Google con un token morto); "Upload now" mostra di nuovo la richiesta. La rete assente ferma ancora tutto. (2) **Etichette**: gli id di Gmail (`Label_12`) sono unici solo dentro un account. La ricerca `label:` confronta ora account e id insieme. Il filtro Labels e le viste salvate di tutti gli account conservano id e nome, senza account: valgono per l'etichetta con quel nome su ogni account (maiuscole ignorate), come `label:` in Gmail; per questo nella posta unificata gli elenchi mostrano una riga per nome. Nessuna migrazione: il nome era già salvato da "Save as view…". Se nessun account ha più quel nome (etichetta rinominata su Gmail), o se la vista non ha un nome (fatta nell'editor prima di questa versione), vale l'id da solo, come prima: può ancora mescolare, finché la vista non viene salvata di nuovo. In una vista di un solo account l'id è esatto e resta la regola. Una vista di tutti gli account sparisce con l'ultima etichetta di quel nome (DEC-019). Le etichette di sistema non cambiano. (3) Le etichette scelte nel compose restano dell'account su cui sono state scelte. |

## docs/registro-decisioni.md: Versioni

| 2026-12-26 | **2.33** | Aggiunta DEC-309: bozze offline ed etichette separate per account (modifica DEC-130). |
