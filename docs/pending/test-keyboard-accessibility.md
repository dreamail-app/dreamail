# test/keyboard-accessibility

## docs/piano-sviluppo.md: Stato

| — | `test/keyboard-accessibility` | — | Unito (livello basso rischio; review ponytail full): test UI della tastiera (tasti di Gmail, Tab, fuoco visibile a confronto di pixel) e `ACCESSIBILITY.md` con le lacune note; ⇧Tab dal corpo torna all'oggetto, nomi VoiceOver per corpo e oggetto, scorciatoie che richiedono ⌥ (es. `#` sulla tastiera italiana), `r`/`a`/`f` non rispondono più a una reazione emoji (#385). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-367** VoiceOver sulla finestra principale (branch `test/keyboard-accessibility`): con VoiceOver acceso, demo inbox (`make demo`), la riga della lista si legge come in `ACCESSIBILITY.md` (letto/non letto, mittente, oggetto, numero di messaggi, data) e VO-⌘-Spazio offre Archive, Delete, Star, Snooze; nel riquadro di lettura i pulsanti Reply, Forward e "Open message from …" hanno il loro nome; aggiornare `ACCESSIBILITY.md` con quel che VoiceOver dice davvero.
- ☐ **C-368** "Navigazione da tastiera" di macOS accesa (Impostazioni di Sistema → Tastiera): Tab raggiunge i pulsanti della barra e del riquadro di lettura e ognuno mostra l'anello di fuoco; Previous, Next, "Back to inbox" ed "Exit Focus" restano fuori, come dice il documento.
- ☐ **C-369** Compose da tastiera (branch `test/keyboard-accessibility`): `c`, poi Tab da To a Subject e al corpo, ⇧Tab dal corpo torna a Subject con il testo intatto; VoiceOver legge "Subject" e "Message body" anche dopo aver scritto.
- ☐ **C-370** Tastiera italiana (branch `test/keyboard-accessibility`): con una conversazione aperta `#` (⌥à) la elimina, `]` (⌥+) archivia e apre la successiva, `[` (⌥è) archivia e apre la precedente; `/` (⇧7) apre la ricerca; ⌥H continua a lucidare la bozza in compose. Poi `r` su "Intro: you <> Sarah at Northwind" della demo risponde a Marcus, non a Sarah che ha reagito con 👍.

## CHANGELOG.md: Unreleased

- **Shortcuts that need ⌥ on your keyboard.** As in Gmail, a shortcut is
  the character you type: `#` (⌥à on the Italian layout), `[` and `]` now
  work where they need ⌥.
- **Reply from the keyboard to the right message.** `r`, `a` and `f` (and
  the list's menu) no longer pick an emoji reaction as the message to
  answer; they take the newest message the conversation shows.
- **Keyboard and VoiceOver.** ⇧Tab in the message body goes back to
  Subject, as in Gmail, and VoiceOver names the Subject and message body
  fields. `ACCESSIBILITY.md` lists what works with the keyboard and with
  VoiceOver, the known gaps and how to report a problem.
