# feat/imap-idle

## docs/piano-sviluppo.md: Stato

| — | `feat/imap-idle` | — | Unito (livello standard): richiesta del proprietario del 21/12/2026, posta nuova in pochi secondi con IMAP IDLE sulla Posta in arrivo, solo come segnale per la sincronizzazione via API, con il permesso di accesso completo già usato per l'invio OpenPGP (DEC-295). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-497** Posta nuova istantanea (branch `feat/imap-idle`, DEC-295), con due account di prova: in Settings ▸ Accounts accendere "Instant new mail" sul primo (Google chiede il permesso nel browser; se l'invio OpenPGP lo ha già, nessun browser). Con l'app in primo piano, inviare un messaggio dal secondo account da Gmail web: compare nella Posta in arrivo entro pochi secondi, non al minuto. Poi lo stesso con l'app in secondo piano: la notifica arriva entro pochi secondi. Letto o archiviato su Gmail web, la lista si aggiorna entro pochi secondi. Dopo stop e risveglio del Mac, e dopo aver spento e riacceso il Wi-Fi, un nuovo messaggio arriva di nuovo in pochi secondi. Spento l'interruttore, la posta torna ad arrivare al ritmo del controllo periodico; se l'invio OpenPGP usa il permesso, firmare un messaggio non chiede di nuovo il permesso. Revocato l'accesso su myaccount.google.com, il controllo periodico continua e Settings dice che Google ha ritirato il permesso.

## CHANGELOG.md: Unreleased

- **Instant new mail.** With Settings ▸ Accounts ▸ "Instant new mail" on, new
  mail in the Inbox shows up within seconds, as in Gmail, instead of at the
  next check. DreaMail keeps one IMAP IDLE connection per account, only to
  learn when to sync; all mail still comes from the Gmail API. It uses
  Google's permission for full access to your Gmail, the same one signed and
  encrypted sending asks for, so an account that already has it gets instant
  mail without a new consent.

## docs/registro-decisioni.md: Decisioni

| DEC-295 | **Posta nuova istantanea: IMAP IDLE solo come segnale, con il permesso di accesso completo** (precisa DEC-104) | Per account, una connessione TLS a imap.gmail.com:993, accesso XOAUTH2, `EXAMINE INBOX` (sola lettura), poi IDLE; un `EXISTS`, `EXPUNGE` o `FETCH` non richiesto avvia `sync(accountId:)`, al più circa una volta al secondo. Da IMAP non si legge né si salva alcun dato dei messaggi: tutto arriva ancora dall'API di Gmail, e il controllo periodico resta invariato come rete di sicurezza (altre etichette, account senza permesso). IMAP con OAuth accetta solo `https://mail.google.com/`, il permesso che DEC-104 chiede per l'invio OpenPGP: si riusa lo stesso consenso e lo stesso token (`smtpRefreshToken.<account>`), senza un terzo consenso. Un elenco per account (`fullMailGrantUses.<account>`) dice chi lo usa (invio OpenPGP, posta istantanea); il token si cancella solo quando nessuno dei due lo usa più, e sempre alla rimozione dell'account; un token di prima dell'elenco vale per entrambi, quindi un account che ha già il permesso riceve la posta istantanea da sé. Interruttore per account "Instant new mail" in Settings ▸ Accounts: acceso chiede il consenso se manca, spento chiude la connessione. Ciclo di vita: avvio al lancio, stop alla rimozione dell'account (DEC-019), con l'accesso da rifare, in modalità demo (nessuna connessione) e all'uscita; IDLE ripetuto ogni 25 minuti (RFC 2177); riconnessione con attesa esponenziale da 2 s fino a 5 minuti, subito dopo un cambio di rete o il risveglio del Mac, e una sincronizzazione dopo ogni riconnessione. Accesso rifiutato: un secondo tentativo con un token nuovo, poi stop fino a interruttore spento e riacceso; permesso revocato (`invalid_grant`): stop, il controllo periodico continua e Settings lo dice. Le risposte del server sono dati non fidati: righe al più di 8 KB, letterali `{n}` saltati senza allocarli; nulla viene registrato nei log. Alternative scartate: un controllo periodico più frequente (più chiamate e batteria per una latenza peggiore); le notifiche push di Gmail (richiedono un server Pub/Sub). Decisione del proprietario del 21/12/2026. |

## docs/registro-decisioni.md: Versioni

| 2026-12-21 | **2.17** | Aggiunta DEC-295: posta nuova istantanea con IMAP IDLE solo come segnale, con il permesso di accesso completo di DEC-104. |
