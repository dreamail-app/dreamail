# fix/empty-text-at-launch

## docs/piano-sviluppo.md: Stato

| — | `fix/empty-text-at-launch` | — | Unito (livello standard): all'avvio la lista non dice più "Nothing in Inbox" prima che la prima lettura locale sia finita; lo stesso quando da una lista vuota si passa a un'altra vista, account, ricerca o filtro. Prima di quella lettura non parte più nemmeno la richiesta a Gmail della posta più vecchia (DEC-124). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-552** Nessun testo di lista vuota prima della lettura (branch `fix/empty-text-at-launch`), nella inbox demo: (1) apri l'app più volte: la lista passa da vuota alle righe, senza "Nothing in Inbox"; (2) apri una vista vuota (per esempio Snoozed): il suo testo compare; da lì vai su Inbox: nessun "Nothing in Inbox" prima delle righe; (3) cerca un testo che non esiste: "No local matches" compare; chiudi la ricerca: tornano le righe, senza altri testi; (4) lo stesso con un filtro senza risultati e "Clear filters". Con un account vero: (5) apri un'etichetta che ha solo posta più vecchia della finestra di sincronizzazione: "Loading older messages…", poi le conversazioni arrivano da Gmail.

## CHANGELOG.md: Unreleased

- **No more "Nothing in Inbox" at launch.** The list no longer says it is
  empty before it has read the mail on this Mac, at launch or when you leave
  an empty view, search or filter. DreaMail also no longer asks Gmail for
  older mail at that moment.
