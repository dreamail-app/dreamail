# fix/compose-blank-draft-discard

## docs/piano-sviluppo.md: Stato

| — | `fix/compose-blank-draft-discard` | — | Unito (livello standard): richiesta del proprietario del 19/12/2026, una bozza vuota (nessun destinatario, oggetto vuoto, nel testo solo la firma inserita, nessun allegato né riunione) si scarta senza "Discard this draft?" (DEC-286). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-486** Bozza vuota scartata senza conferma (branch `fix/compose-blank-draft-discard`, DEC-286): da Contatti, o con una bozza riaperta, con la firma: togli il destinatario, premi il cestino: la composizione si chiude senza "Discard this draft?" e in Gmail non resta alcuna bozza. Con un carattere nel testo, un oggetto, un destinatario o un allegato il cestino chiede ancora. Una bozza Gmail riaperta che ha solo un allegato (anche se il file non si è ancora caricato), una bozza cifrata e una bozza con testo o un'immagine solo nella parte HTML chiedono ancora. Una risposta non toccata si chiude ancora senza chiedere.

## CHANGELOG.md: Unreleased

- **An empty draft is discarded without asking.** A draft with no
  recipients, no subject, no attachment and nothing in the text but your
  signature now closes at once when you press the trash button, and any
  copy saved for it is deleted. A draft with anything else in it still
  asks "Discard this draft?" first.

## docs/registro-decisioni.md: Decisioni

| DEC-286 | **Bozza vuota: scartata senza conferma** (precisa la conferma "Discard this draft?") | Richiesta del proprietario del 19/12/2026. La conferma prima di scartare una bozza è una scelta di DreaMail (Gmail web non chiede mai; introdotta con le azioni distruttive più sicure, commit 9596a1e9, senza una DEC propria) e resta. Non chiede più per una bozza vuota: nessun destinatario in To, Cc o Bcc (né chip né testo scritto), oggetto vuoto senza spazi, testo che, spazi esclusi, è vuoto o è solo il blocco della firma che DreaMail ha inserito (intatto: testo scritto sotto il delimitatore conta come firma modificata), nessun allegato (scelto, ripristinato o immagine nel testo) e nessuna riunione. I destinatari contano come contenuto, perché Gmail tiene una bozza che ha solo destinatari. Scartare una bozza vuota cancella comunque ciò che era stato salvato (bozza Gmail, bozza locale o cifrata). Risposte e inoltri: invariati; hanno destinatari o oggetto precompilati, quindi non sono mai vuoti per questa regola, e una risposta non toccata si chiude già senza chiedere. Una bozza riaperta vuota si scarta senza chiedere, tranne se la copia salvata contiene ciò che la composizione può non mostrare: righe di allegati salvate (i file arrivano dopo, o il download fallisce), una bozza cifrata (il testo di un altro client non viene decifrato nella composizione), o testo o immagini solo nella parte HTML con la parte di testo vuota; allora chiede, perché lo scarto cancella la copia di Gmail senza annullamento. Il criterio "modificata" usato per il salvataggio automatico e per gli altri punti non cambia. |

## docs/registro-decisioni.md: Versioni

| 2026-12-19 | **2.08** | Aggiunta DEC-286: una bozza vuota (solo la firma) si scarta senza conferma. |
