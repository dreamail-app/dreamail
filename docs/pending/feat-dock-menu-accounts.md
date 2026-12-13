# feat/dock-menu-accounts

## docs/piano-sviluppo.md: Stato

| — | `feat/dock-menu-accounts` | — | Unito (livello standard): menu dell'icona nel Dock con un account per riga (colore, etichetta, non lette del badge), New Message e Check for Mail; menu della barra dei menu raggruppato per account, fino a 3 conversazioni ciascuno (DEC-227). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-401** Menu del Dock con due account (branch `feat/dock-menu-accounts`, DEC-227): clic destro sull'icona nel Dock mostra, sopra l'elenco delle finestre, una riga per account nell'ordine della barra degli account, con il pallino del suo colore (visibile in chiaro, in scuro e sulla riga evidenziata) e il numero di non lette uguale al badge dell'avatar; con "Unread badge counts" su un solo account, solo quello ha il numero. Un clic su un account apre la sua Inbox nella finestra principale, anche dopo averla chiusa (si riapre, senza una seconda finestra). New Message apre una nuova bozza; Check for Mail sincronizza.
- ☐ **C-402** Menu della barra dei menu per account (branch `feat/dock-menu-accounts`, DEC-227): con "Show in menu bar" acceso, "Unread badge counts" = All accounts e due account con mail non letta, il menu ha una sezione per account (pallino, etichetta, conteggio) con al più 3 conversazioni; un account senza non lette non compare; un account con notifiche generiche mostra solo "New mail", mai mittente o oggetto. Un clic sull'intestazione apre la Inbox di quell'account. Con il badge su un solo account, una sola sezione.

## CHANGELOG.md: Unreleased

- **Accounts in the Dock menu.** Right-click the Dock icon to see each
  account with its colour and unread count, and open its Inbox; New Message
  and Check for Mail are there too. The menu bar menu now groups unread mail
  by account, up to 3 conversations each.

## docs/registro-decisioni.md: Decisioni

| DEC-227 | **Menu del Dock e menu della barra dei menu per account** | Gmail web non ha né l'uno né l'altro; come i client di posta per macOS. Il menu del Dock elenca ogni account nell'ordine della barra degli account, con il pallino del suo colore, l'etichetta (`AccountLabelColor.title`) e il numero di non lette dello stesso predicato del badge del Dock; il numero compare solo per gli account nell'ambito del badge. Un clic apre la Inbox dell'account nella finestra principale, riaprendola se era chiusa; seguono New Message e Check for Mail. Il menu della barra dei menu (DEC-223) passa da un elenco unico di 5 conversazioni a una sezione per account con mail non letta, nell'ordine della barra: intestazione con pallino, etichetta e conteggio (cliccabile: apre la Inbox), poi le 3 più recenti; con il badge su un solo account, una sola sezione. Privacy come le notifiche (DEC-014, DEC-056): un account senza "Show sender and subject in notifications" mostra solo una riga "New mail" sotto la sua intestazione; il menu del Dock non mostra mai mittente o oggetto. Il pallino è un'immagine non template, per non essere tinto come il testo. |

## docs/registro-decisioni.md: Versioni

| 2026-12-13 | **1.48** | Aggiunta DEC-227: menu del Dock e menu della barra dei menu per account. |
