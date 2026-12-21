# feat/imap-idle

## docs/piano-sviluppo.md: Stato

| — | `feat/imap-idle` | — | Unito (livello standard): richiesta del proprietario del 21/12/2026, posta nuova in pochi secondi con IMAP IDLE sulla Posta in arrivo, solo come segnale per la sincronizzazione via API, con il permesso di accesso completo già usato per l'invio OpenPGP (DEC-295). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-497** Posta nuova istantanea (branch `feat/imap-idle`, DEC-295), con due account di prova: in Settings ▸ Accounts accendere "Instant new mail" sul primo (Google chiede il permesso nel browser; se l'invio OpenPGP lo ha già, nessun browser). Con l'app in primo piano, inviare un messaggio dal secondo account da Gmail web: compare nella Posta in arrivo entro pochi secondi, non al minuto. Poi lo stesso con l'app in secondo piano: la notifica arriva entro pochi secondi. Letto o archiviato su Gmail web, la lista si aggiorna entro pochi secondi. Dopo stop e risveglio del Mac, e dopo aver spento e riacceso il Wi-Fi, un nuovo messaggio arriva di nuovo in pochi secondi. Archiviare o leggere messaggi in DreaMail non avvia una sincronizzazione al secondo: al più una, una decina di secondi dopo l'ultima azione. Spento l'interruttore, la posta torna ad arrivare al ritmo del controllo periodico; se l'invio OpenPGP usa il permesso, firmare un messaggio non chiede di nuovo il permesso. Un account che aveva già il permesso per l'invio OpenPGP prima di questa versione ha l'interruttore spento; acceso, non si apre il browser. Revocato l'accesso su myaccount.google.com, il controllo periodico continua e Settings dice che Google ha ritirato il permesso.

## CHANGELOG.md: Unreleased

- **Instant new mail.** With Settings ▸ Accounts ▸ "Instant new mail" on, new
  mail in the Inbox shows up within seconds, as in Gmail, instead of at the
  next check. DreaMail keeps one IMAP IDLE connection per account, only to
  learn when to sync; all mail still comes from the Gmail API. It uses
  Google's permission for full access to your Gmail, the same one signed and
  encrypted sending asks for: an account that already has it turns the switch
  on without a new consent.

## docs/registro-decisioni.md: Decisioni

| DEC-295 | **Posta nuova istantanea: IMAP IDLE solo come segnale, con il permesso di accesso completo** (precisa DEC-104) | Per account, una connessione TLS a imap.gmail.com:993, accesso XOAUTH2, `EXAMINE INBOX` (sola lettura), poi IDLE; un `EXISTS` non richiesto avvia `sync(accountId:)` circa un secondo dopo; `FETCH` ed `EXPUNGE`, che Gmail manda anche per le azioni dell'utente in DreaMail (archiviare, leggere), dopo 10 secondi senza altri avvisi. Da IMAP non si legge né si salva alcun dato dei messaggi: tutto arriva ancora dall'API di Gmail, e il controllo periodico resta invariato come rete di sicurezza (altre etichette, account senza permesso). IMAP con OAuth accetta solo `https://mail.google.com/`, il permesso che DEC-104 chiede per l'invio OpenPGP: si riusa lo stesso consenso e lo stesso token (`smtpRefreshToken.<account>`), senza un terzo consenso. Un elenco per account (`fullMailGrantUses.<account>`) dice chi lo usa (invio OpenPGP, posta istantanea); ogni uso lo accende l'utente, il token si cancella solo quando nessuno dei due lo usa più, e sempre alla rimozione dell'account. Un token di prima dell'elenco ha avuto il consenso solo per l'invio firmato o cifrato: una migrazione, una volta al lancio e prima di ogni consenso, gli dà solo quell'uso se il Portachiavi conferma il token (con il Portachiavi illeggibile riprova al lancio dopo), e la posta istantanea resta spenta finché l'utente non la accende (senza browser, perché il token c'è già). Un accesso SMTP rifiutato cancella il token e lascia l'elenco: entrambi gli usi risultano ritirati e un solo nuovo consenso li riporta. Interruttore per account "Instant new mail" in Settings ▸ Accounts: acceso chiede il consenso se manca, spento chiude la connessione. Ciclo di vita: avvio al lancio, stop alla rimozione dell'account (DEC-019), con l'accesso da rifare, in modalità demo (nessuna connessione) e all'uscita; IDLE ripetuto ogni 25 minuti (RFC 2177); riconnessione con attesa esponenziale da 2 s fino a 5 minuti, che riparte da 2 s solo dopo 60 s in IDLE (un server che accetta IDLE e chiude subito non fa ripetere ogni 2 s), subito dopo un cambio di rete o il risveglio del Mac, e una sincronizzazione dopo ogni riconnessione. Accesso rifiutato: un secondo tentativo con un token nuovo, poi stop fino a interruttore spento e riacceso; permesso revocato (`invalid_grant`, visto da un invio o da IDLE): il token si cancella, stop, la posta istantanea esce dall'elenco (un nuovo consenso per l'invio OpenPGP non la riaccende), il controllo periodico continua e Settings lo dice. Le risposte del server sono dati non fidati: righe al più di 8 KB, letterali `{n}` saltati senza allocarli; nulla viene registrato nei log. Alternative scartate: un controllo periodico più frequente (più chiamate e batteria per una latenza peggiore); le notifiche push di Gmail (richiedono un server Pub/Sub). Decisione del proprietario del 21/12/2026. |

## docs/registro-decisioni.md: Versioni

| 2026-12-21 | **2.17** | Aggiunta DEC-295: posta nuova istantanea con IMAP IDLE solo come segnale, con il permesso di accesso completo di DEC-104. |
