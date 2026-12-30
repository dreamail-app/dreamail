# fix/empty-text-at-launch

## docs/piano-sviluppo.md: Stato

| — | `fix/empty-text-at-launch` | — | Unito (livello standard): all'avvio la lista non dice più "Nothing in Inbox" prima che la prima lettura locale sia finita; lo stesso quando da una lista vuota si passa a un'altra vista, account, ricerca o filtro. Prima di quella lettura non parte più nemmeno la richiesta a Gmail della posta più vecchia (DEC-124). Se quella richiesta fallisce con la rete attiva, la lista non la ripete da sola: si riprova con "Load older conversations", ora anche sotto il testo di lista vuota. I filtri tornano quelli iniziali a ogni cambio di vista, anche senza finestre aperte. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-552** Nessun testo di lista vuota prima della lettura (branch `fix/empty-text-at-launch`), nella inbox demo: (1) apri l'app più volte: la lista passa da vuota alle righe, senza "Nothing in Inbox"; (2) apri una vista vuota (per esempio Snoozed): il suo testo compare; da lì vai su Inbox: nessun "Nothing in Inbox" prima delle righe; (3) cerca un testo che non esiste: "No local matches" compare; chiudi la ricerca: tornano le righe, senza altri testi; (4) lo stesso con un filtro senza risultati e "Clear filters". Con un account vero: (5) apri un'etichetta che ha solo posta più vecchia della finestra di sincronizzazione: "Loading older messages…", poi le conversazioni arrivano da Gmail; (6) in Starred metti un filtro che non dà risultati, chiudi la finestra e apri una conversazione dell'Inbox da una notifica: la finestra si apre su Inbox con le sue righe e senza quel filtro.

## CHANGELOG.md: Unreleased

- **No more "Nothing in Inbox" at launch.** The list no longer says it is
  empty before it has read the mail on this Mac, at launch or when you leave
  an empty view, search or filter. DreaMail also no longer asks Gmail for
  older mail at that moment.
- **An empty label no longer asks Gmail again and again after an error.** It
  asks once, then shows "Load older conversations" to try again.
- **A filter no longer follows you to another view** when a notification
  reopens the window.
