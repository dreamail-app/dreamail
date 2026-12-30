# test/fragile-divider-and-paste

## docs/piano-sviluppo.md: Stato

| — | `test/fragile-divider-and-paste` | — | Unito (livello standard): dopo aver incollato un'immagine nel messaggio, ⌘Z annulla solo l'ultima modifica e non anche l'incolla; lo stesso dopo un cambio di firma e dopo un'emoticon diventata emoji nella chat. Nei test dell'interfaccia i trascinamenti brevi durano almeno 0,5 s, così il runner non li riduce a un solo evento. Prove: C-548 |

## docs/piano-sviluppo.md: Prove

- ☐ **C-548** ⌘Z dopo un'immagine incollata (branch `test/fragile-divider-and-paste`, DEC-276): in un nuovo messaggio incollare uno screenshot grande con ⌘V, lasciare subito i tasti e, senza muovere il mouse, aspettare che appaia; premere Canc: l'immagine sparisce. Un ⌘Z la riporta, un secondo ⌘Z la toglie. Ripetere scrivendo una lettera al posto di Canc: il primo ⌘Z toglie solo la lettera. In una chat scrivere ":) ", che diventa 🙂, poi "x": il primo ⌘Z toglie solo la "x", il secondo ridà ":) ".

## CHANGELOG.md: Unreleased

- **⌘Z after a pasted image undoes one step.** What you typed or deleted
  right after pasting an image in a message could be undone together with
  the image. It is now a step of its own, and so is typing after a
  signature change, or after ":)" becomes 🙂 in a chat.
