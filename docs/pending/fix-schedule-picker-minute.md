# fix/schedule-picker-minute

## docs/piano-sviluppo.md: Stato

| — | `fix/schedule-picker-minute` | — | Unito (livello a basso rischio): in "Pick date & time" l'ora proposta, se non modificata, segue l'orologio, e "Schedule send" funziona anche se nel frattempo è passato il minuto (prima il clic non faceva nulla). Un'ora scelta e ormai passata mostra "Pick a time in the future". |

## docs/piano-sviluppo.md: Prove

- ☐ **C-544** Schedule send e minuto che passa (branch `fix/schedule-picker-minute`, DEC-181): aprire "Pick date & time" senza toccare i campi, aspettare due cambi di minuto: l'ora segue l'orologio e "Schedule send" programma il messaggio. Riaprire, scegliere l'ora del minuto successivo e aspettare che passi: compare "Pick a time in the future" e il pulsante si spegne.

## CHANGELOG.md: Unreleased

- **Schedule send no longer ignores the click after the minute turns.** In
  "Pick date & time", a time you have not changed now follows the clock, and a
  time you chose that has since passed says so and turns the button off.
