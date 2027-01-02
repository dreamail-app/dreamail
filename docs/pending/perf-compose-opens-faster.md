# perf/compose-opens-faster

## docs/piano-sviluppo.md: Stato

| — | `perf/compose-opens-faster` | — | Unito (livello standard): la scheda di composizione si apre più in fretta. (1) La barra degli strumenti si costruisce una volta sola: quanti strumenti entrano si calcola dalla larghezza, mentre prima SwiftUI costruiva e misurava una barra per ogni numero possibile. (2) Il cursore va nel testo al giro successivo e non dopo 150 ms; la richiesta ritardata resta come riserva e non toglie il cursore a un altro campo. Ciò che arriva da solo dopo un'attesa (una risposta di Help me write, un caricamento su Drive, un'immagine incollata, un salvataggio o un invio non riuscito, un link `mailto:` che aspettava un'altra scheda) lascia il cursore nel campo in cui si sta scrivendo. (3) Un clic su una riga con la sola bozza non apre più la sua conversazione dietro l'editor. Con i prototipi, dal clic alla scheda pronta: bozza vuota da 1028 a 250 ms, con citazione da 900 a 282, con firma di Gmail da 1033 a 306. L'animazione di ingresso non cambia. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-581** Composizione più rapida (branch `perf/compose-opens-faster`), nella inbox demo: (1) in Bozze, clic su una bozza e scrivi subito: ogni lettera finisce nel testo, all'inizio, e nessuna fa da scorciatoia; lo stesso con una risposta (`r`); (2) messaggio nuovo (`c`): il cursore è in "To"; scrivi un indirizzo, premi Tab e continua a scrivere l'oggetto: il cursore non salta nel testo; un clic in "To" o nell'oggetto appena si apre una bozza lo lascia lì; un link `mailto:` apre con il cursore nel testo; (3) allarga e stringi la finestra con la scheda nella conversazione, affiancata, flottante e a schermo intero: gli strumenti passano in "⋮" e tornano uno alla volta, nessuno è tagliato o sopra Send o il cestino, e all'apertura non si vede una barra diversa per un istante; lo stesso con Encrypt acceso e con un altro ordine in Settings → Appearance; (4) con una conversazione aperta nel riquadro, clic su una bozza: la conversazione si chiude e si apre la scheda; un secondo clic sulla stessa riga non ne apre un'altra; una conversazione con messaggi e bozza si apre come prima; (5) VoiceOver sulla barra: legge Send, gli strumenti visibili, "More options" e il cestino, una volta ciascuno e in quest'ordine; (6) con l'AI accesa, avvia Help me write in una risposta e, mentre scrive, clic nella ricerca e continua a scrivere: all'arrivo del testo il cursore resta nella ricerca e nella bozza non finisce nessuna lettera; senza toccare altro, il cursore va nel testo; (7) incolla un'immagine nel testo: il cursore resta subito dopo l'immagine e ⌘Z la toglie; (8) Undo di un invio e "Edit in Compose" di un messaggio programmato, anche con il cursore nella ricerca: la scheda torna con il cursore nel testo; (9) con il cursore in "To" trascina un'immagine nel testo: il cursore va subito dopo l'immagine.

## CHANGELOG.md: Unreleased

- **Compose opens faster.** Drafts, replies and new messages appear sooner
  after a click, and a draft or a reply takes what you type at once. The
  toolbar looks the same at every width.
- **Compose no longer takes the keyboard while you type elsewhere.** When a
  Help me write answer, a Drive upload or a pasted image arrives, a save or a
  send fails, or an email link that waited opens, and you are typing in another
  field, such as the passphrase of an encrypted message, the caret stays there.
