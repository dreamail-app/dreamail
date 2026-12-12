# feat/notch-notifications

## docs/piano-sviluppo.md: Stato

| — | `feat/notch-notifications` | — | Unito (livello standard): azioni sulle notifiche di posta nuova (Reply, Archive, Delete, Mark as read, Copy code; DEC-217). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-373** Azioni sulla notifica (branch `feat/notch-notifications`, DEC-217): con un account Gmail vero e DreaMail in secondo piano, una mail nuova arriva come notifica di macOS; dal menu Options della notifica Archive, Delete e Mark as read agiscono senza portare DreaMail davanti, la notifica sparisce e Gmail web mostra la conversazione archiviata, nel Cestino (non eliminata per sempre) o letta. Senza rete l'azione va nella coda e arriva a Gmail al ritorno della rete. Un clic sulla notifica apre la conversazione.
- ☐ **C-374** Reply dalla notifica (branch `feat/notch-notifications`, DEC-217): con "Show sender and subject in notifications" acceso, Reply apre il campo di testo nella notifica; Send invia una risposta (non Reply All) dall'indirizzo che ha ricevuto la mail, con la firma di risposta dell'account e la citazione sotto, dopo l'attesa di Undo send; la risposta compare nel thread in Gmail web. Con l'impostazione spenta la notifica dice solo "New mail" e non offre Reply.
- ☐ **C-375** Copy code (branch `feat/notch-notifications`, DEC-217): una mail "Your verification code is 482193" (o "codice di verifica: 7731") mostra Copy code, anche con le notifiche generiche; Copy code mette il codice negli appunti senza aprire DreaMail. Una mail con un numero d'ordine, un telefono, una data o un prezzo non mostra Copy code.

## CHANGELOG.md: Unreleased

- **Act on new mail from its notification.** A new-mail notification
  offers Archive, Delete (to Trash, as Gmail does) and Mark as read, and
  Copy code when the mail holds a sign-in or verification code. Accounts
  that show sender and subject in notifications also get Reply: type the
  answer in the notification and it is sent as a plain reply from the
  address that received the mail, with the account's signature and the
  usual Undo send delay. The actions work without bringing DreaMail
  forward; a click on the notification opens the conversation.

## docs/registro-decisioni.md: Decisioni

| DEC-217 | **Azioni sulle notifiche di posta nuova e privacy** | Ogni notifica di posta nuova di una sola conversazione ha una categoria con le azioni Archive, Delete e Mark as read; Copy code se l'oggetto o l'anteprima contengono un codice di accesso o di verifica; Reply (campo di testo, pulsante Send) solo per gli account con "Show sender and subject in notifications" acceso. Le notifiche con un conteggio ("3 new messages") non hanno azioni. Nessuna azione porta DreaMail davanti e tutte chiedono il Mac sbloccato; solo il clic sulla notifica apre la conversazione. Le azioni usano le stesse operazioni dello store della finestra (archive, trash, setRead), con sincronizzazione Gmail, coda offline e Annulla; Delete sposta nel Cestino come Gmail, mai un'eliminazione definitiva; poi la notifica viene tolta. Reply è una risposta semplice, non Reply All, come la risposta rapida di Gmail: all'ultimo messaggio non bozza, dall'indirizzo che l'ha ricevuto, con la firma di risposta predefinita dell'account e la citazione sotto, attraverso `queueSend` e quindi con l'attesa di Undo send; per un originale cifrato OpenPGP apre invece la finestra di composizione con il testo scritto, perché la risposta va cifrata. Il codice viene riconosciuto in modo prudente: 4–8 cifre, o 6–8 maiuscole e cifre con almeno una di ciascuna, isolate e a non più di 40 caratteri da una parola chiave (code, OTP, PIN, verification, verify, sign-in, login, 2FA, one-time, codice, accesso, verifica); numeri attaccati a `#`, `-`, `/`, a una valuta o a una parte decimale, anni a 4 cifre e gruppi di numeri più lunghi (telefoni) non contano. Copia negli appunti segnata come nascosta e transitoria (marcatori nspasteboard.org). Privacy (DEC-014, DEC-056): nella notifica non c'è nessun dato della posta oltre al testo già deciso da `NotificationContent`; il codice non va nella notifica né nei suoi `userInfo`, e l'azione ritrova la conversazione dall'identificatore con hash salati, rileggendo il codice dalla posta salvata. Reply rivela il contenuto, quindi solo con mittente e oggetto visibili; Copy code è offerto anche con le notifiche generiche, per scelta del proprietario del 12/12/2026 (non vede un rischio di privacy): la notifica resta "New mail". Un account rimosso non è più un candidato: le sue notifiche non agiscono su nulla. | Richiesta del proprietario; come le azioni delle notifiche di Gmail; nessun contenuto in più nel database delle notifiche di macOS. |

## docs/registro-decisioni.md: Versioni

| 2026-12-12 | **1.38** | Aggiunta DEC-217: azioni sulle notifiche di posta nuova e privacy. |
