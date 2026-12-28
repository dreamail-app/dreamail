# fix/calendar-title-height

## docs/piano-sviluppo.md: Stato

| — | `fix/calendar-title-height` | — | Unito (livello semplice): trovata e corretta la causa di #712. Il campo del titolo nell'editor di un evento misurava 25 o 18 punti da un aggiornamento all'altro e spostava tutto il modulo di 7; se succedeva fra pressione e rilascio, il clic si perdeva. Ora l'altezza è fissa. Sul Mac, con la × di prima (10,5 punti): 2 clic persi su 40 senza la correzione, tutti e due con il titolo che cambiava altezza; 0 su 40 con la correzione. |

## CHANGELOG.md: Unreleased

- **The Calendar event editor no longer jumps.** Its title field could change
  height by itself and move the whole form by a few points, sometimes right
  under a click (#712).
