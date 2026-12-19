# feature/panels-per-account

## docs/piano-sviluppo.md: Stato

| — | `feature/panels-per-account` | — | Unito (livello standard): richiesta del proprietario del 19/12/2026, la composizione, il pannello Contatti e il pannello Chat appartengono al contesto di account in cui sono stati aperti; "All accounts" è un contesto a sé (DEC-288). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-489** Pannelli e composizione per account (branch `feature/panels-per-account`, DEC-288), con due account collegati e la casella unificata attiva: nell'account A apri una composizione, scrivi testo, allega un file e apri il pannello Contatti; passa all'account B dalla barra degli account (clic e ⌘2/⌘3): la composizione e il pannello non ci sono. In B apri il pannello Chat su una conversazione e una composizione con altro testo. Torna ad A: la sua composizione torna com'era (testo, allegato, ridotta o a schermo intero se lo era), con il pannello Contatti, e il cursore nel testo; i tasti (`c`, Esc, `e`) agiscono solo sulla composizione visibile. Torna a B: la sua Chat sulla stessa conversazione e la sua composizione. In "All accounts" apri una composizione con From di B: resta in "All accounts" e non compare in B. Una risposta in linea o affiancata in A torna come scheda mobile. In "All accounts", da Bozze, apri la bozza già aperta in A: si torna ad A sulla scheda già aperta, senza un secondo editor. Fuori linea: la bozza di A nella Posta in uscita non viene caricata mentre sei in B. Una risposta da notifica che richiede la composizione (cifrata o firmata) per l'account A, mentre sei in B, si apre nel contesto di A. Disattivando la casella unificata con una composizione in "All accounts", la composizione resta sullo schermo. Rimuovendo un account con una composizione parcheggiata, la bozza si salva in Bozze.

## CHANGELOG.md: Unreleased

- **Compose, Contacts and Chat stay with their account.** As with one
  Gmail tab per account, a message you are writing and the Contacts or
  Chat panel belong to the account where you opened them. Switching
  account in the rail hides them; switching back shows them as you left
  them, with the text and attachments of the draft. "All accounts" keeps
  its own.

## docs/registro-decisioni.md: Decisioni

| DEC-288 | **Composizione, Contatti e Chat appartengono al contesto di account** | Richiesta del proprietario del 19/12/2026, approccio approvato da lui. Come Gmail web con una scheda del browser per account, ognuna con le sue composizioni aperte: un contesto è un account oppure "All accounts" (la vista unificata), che è un contesto a sé. La composizione, il pannello Contatti e il pannello Chat (mostrato, ridotto, a schermo intero, conversazione aperta) appartengono al contesto in cui sono stati aperti. Cambiare account nella barra (clic, ⌘1…⌘9, menu della barra dei menu e del Dock, apertura da fuori) li nasconde; tornare li mostra com'erano. In ogni contesto si vede solo ciò che vi è stato aperto; una sola composizione è visibile, quella del contesto corrente. Una composizione aperta in "All accounts" resta lì qualunque sia il suo From; Contatti e Chat aperti lì mostrano tutti gli account, come prima. La composizione nascosta resta montata, non disegnata (come una ridotta, che già tiene il suo stato senza editor): testo, allegati, salvataggio automatico, invio, annullamento dell'invio e invio programmato restano quelli della sua vista; non ha il fuoco della tastiera, non risponde a scorciatoie né a Esc, e le sue bozze (Gmail, Posta in uscita, cifrate) restano sue. Scelto invece di salvare e riaprire la bozza perché la vista ha un centinaio di stati (firma, citazione, cifratura, riunione, controlli prima dell'invio) che un salvataggio non riporta tutti. Una risposta in linea o affiancata torna come scheda mobile. Riaprire una bozza già aperta in un altro contesto porta a quel contesto. Una composizione aperta da una notifica per l'account X si apre nel contesto di X (vi passa), come la notifica di Gmail apre la scheda di quell'account; da "All accounts" resta lì, che mostra già X. "New Message" del Dock, `mailto:`, Ask AI, l'annullamento dell'invio e le bozze riaperte si aprono nel contesto corrente. Un contesto che sparisce (account rimosso, casella unificata disattivata) passa ciò che aveva al contesto sullo schermo se questo non ha nulla al suo posto; altrimenti la composizione si chiude salvandosi in Bozze, come una scheda sostituita. In memoria soltanto: un riavvio parte senza pannelli, come prima. |

## docs/registro-decisioni.md: Versioni

| 2026-12-19 | **2.10** | Aggiunta DEC-288: composizione, Contatti e Chat appartengono al contesto di account; "All accounts" ha il suo. |
