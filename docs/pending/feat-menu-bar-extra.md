# feat/menu-bar-extra

## docs/piano-sviluppo.md: Stato

| — | `feat/menu-bar-extra` | — | Unito (livello standard): icona facoltativa nella barra dei menu con il conteggio del badge del Dock, le ultime conversazioni non lette, l'ultimo codice di accesso, Open DreaMail, Check for Mail e Quit (DEC-223, issue #456). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-394** Icona nella barra dei menu (branch `feat/menu-bar-extra`, DEC-223): con un account Gmail vero, Settings ▸ General ▸ "Show in menu bar" è spento all'inizio; acceso, compare l'icona a busta con lo stesso numero del badge del Dock (anche cambiando "Unread badge counts"), spento sparisce. Il menu elenca fino a 5 conversazioni non lette, la più recente in alto; un clic apre la conversazione nella finestra, anche dopo aver chiuso la finestra (DreaMail resta aperta). Con "Show sender and subject in notifications" spento l'account mostra solo "New mail — <account>"; acceso mostra mittente e oggetto, e spegnerlo li toglie subito. Open DreaMail porta avanti la finestra senza aprirne una seconda; Check for Mail sincronizza; Quit DreaMail chiude l'app.
- ☐ **C-395** Codice nella barra dei menu (branch `feat/menu-bar-extra`, DEC-223): una mail vera "Your verification code is 482193" arrivata da meno di 10 minuti fa comparire in cima al menu "Copy code" (con un account dalle notifiche generiche) o "Copy code 482193" (con mittente e oggetto accesi); il clic mette il codice negli appunti. Dopo 10 minuti, alla sincronizzazione successiva, la voce sparisce. Una mail con un numero d'ordine o un prezzo non la fa comparire.

## CHANGELOG.md: Unreleased

- **DreaMail in the menu bar.** Settings ▸ General ▸ "Show in menu bar"
  (off by default) adds an envelope icon with the Dock badge's unread
  count. Its menu lists the latest unread conversations (a click opens
  one), offers Copy code for a sign-in code that arrived in the last 10
  minutes, and has Open DreaMail, Check for Mail and Quit, also while no
  DreaMail window is open. Accounts with generic notifications show only
  "New mail" and the account there too.

## docs/registro-decisioni.md: Decisioni

| DEC-223 | **Icona nella barra dei menu, facoltativa** | Gmail web non ha un equivalente; come i client desktop (Mimestream), Settings ▸ General ▸ "Show in menu bar", spento per impostazione predefinita, aggiunge un'icona (menu di sistema, non una finestra) con il conteggio del badge del Dock e le sue stesse conversazioni (stesso predicato e stesso ambito), fino a 5. Privacy come le notifiche (DEC-014, DEC-056): un account senza "Show sender and subject in notifications" mostra solo "New mail" e l'account. "Copy code" compare per ogni account per una mail arrivata da meno di 10 minuti, come l'azione della notifica (DEC-217); le cifre si vedono solo per gli account con mittente e oggetto. Chiudere l'ultima finestra non chiude DreaMail, come già prima: l'icona non introduce un nuovo funzionamento in background. |

## docs/registro-decisioni.md: Versioni

| 2026-12-12 | **1.44** | Aggiunta DEC-223: icona facoltativa nella barra dei menu (issue #456). |
