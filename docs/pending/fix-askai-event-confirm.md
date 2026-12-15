# fix/askai-event-confirm

## docs/piano-sviluppo.md: Prove

- ☐ **C-434** Ask AI, conferma dell'evento (branch `fix/askai-event-confirm`): nell'inbox demo, con AI e Calendar accesi, il proprietario apre una conversazione e chiede ad Ask AI di creare un evento; la scheda di conferma mostra subito i dettagli interi (luogo e descrizione), senza "Show full details" né la nota arancione, e "Add to calendar" è attivo; la riga dello strumento sopra dice "Waiting for your confirmation" senza la rotella; dopo il clic l'evento è aggiunto e la riga diventa spuntata. Poi chiede una bozza: "Create draft" resta disattivato fino a "Show full draft", e anche lì la riga dice "Waiting for your confirmation".

## CHANGELOG.md: Unreleased

- **Ask AI: calendar events are confirmed in one click.** The confirm card
  shows the event details whole from the start, so "Add to calendar" no
  longer waits for "Show full details". While a tool waits for your answer,
  its line in the transcript says "Waiting for your confirmation" instead of
  a spinner and "Running…".
