# ui/app-menu-updates-toggle

## docs/piano-sviluppo.md: Prove

- ☐ **C-409** Menu DreaMail ▸ "Check for Updates…" subito dopo "About DreaMail" (branch `ui/app-menu-updates-toggle`): non apre le Impostazioni; con un aggiornamento disponibile compare il pulsante nella barra laterale, altrimenti un avviso "DreaMail is up to date"; la voce è disattivata durante un controllo o un'installazione.
- ☐ **C-410** Tema scuro, barra laterale chiusa: l'icona di apertura della barra laterale sta a destra del bordo verticale della fascia dell'elenco account, con circa 6 pt di margine (misurato: bordo 106 pt, simbolo da 112 pt; branch `ui/app-menu-updates-toggle`); controllare anche chiaro, con e senza la colonna account, barra laterale aperta e chiusa: il resto della barra degli strumenti non si sposta.

## CHANGELOG.md: Unreleased

- **Check for Updates… in the app menu.** DreaMail ▸ Check for Updates…, right
  after About DreaMail, runs the same check as Settings ▸ Updates without
  opening Settings.
- **Sidebar toggle clears the account rail's edge.** With the sidebar closed,
  the toggle icon no longer sits on the line between the rail's top band and
  the content.
