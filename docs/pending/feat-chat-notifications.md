# feat/chat-notifications

## docs/piano-sviluppo.md: Stato

| — | `feat/chat-notifications` | — | Unito (livello standard): notifiche facoltative di Google Chat, per account, spente di default (#792, DEC-348). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-584** Notifiche di Chat (branch `feat/chat-notifications`, DEC-348), su un account con Chat connessa: Settings → Accounts mostra "Chat notifications", spenta; accenderla. Con DreaMail non in primo piano, da un altro account scrivere un messaggio diretto, uno in una chat di gruppo, uno in uno spazio senza menzione e uno con @menzione: arrivano tre notifiche (non quella dello spazio senza menzione), nello stile scelto in General, con il solo testo "New chat message". Accendere "Show sender and subject in notifications": mittente e nome dello spazio, mai il testo. Un clic, con un altro account in vista, apre DreaMail su quella conversazione nel suo account. Leggerla sul telefono: entro la lettura successiva la notifica sparisce. Con il suono di Chat acceso si sente un solo suono; con la conversazione aperta e in vista, lo schermo bloccato o una presentazione in corso, nessuna notifica. Spegnere l'opzione: le notifiche di Chat già mostrate spariscono.

## CHANGELOG.md: Unreleased

- **Google Chat notifications, if you want them.** Settings → Accounts →
  "Chat notifications", off by default: direct messages, group chats and
  @mentions, as macOS notifications or in the notch like new mail. They say
  only "New chat message" unless the account shows sender and subject, and
  never the text. A click opens the conversation; reading it anywhere
  removes the notification. The setting travels with "Export settings…".

## docs/registro-decisioni.md: Decisioni

| DEC-348 | **Chat: notifiche facoltative per account, spente di default (modifica DEC-120, DEC-263 e DEC-243)** | Decisione del proprietario del 02/01/2027 (#792). In Settings ▸ Accounts, con Chat connessa, "Chat notifications", spenta per tutti, anche per chi usa già DreaMail (DEC-120 la voleva accesa; DEC-263 ammetteva solo il suono). Notificano messaggi diretti, chat di gruppo e @menzioni dell'utente, non gli altri messaggi di uno spazio. Stesso percorso della posta: notifica di macOS o notch secondo General, testo generico "New chat message" e, solo con "Show sender and subject in notifications" dell'account, mittente e nome dello spazio; mai il testo del messaggio, niente nei log (DEC-121), e nell'identificativo solo hash con sale. Nessuna notifica per i propri messaggi, alla prima lettura dopo l'avvio, per una conversazione aperta e in vista o già letta altrove, con lo schermo bloccato o durante una presentazione: lì non passa nemmeno alle notifiche di macOS, a differenza della posta. Una notifica per conversazione, sostituita dalla successiva; oltre tre conversazioni insieme, un solo conteggio "N new chat messages", come la posta. Si ritira quando la conversazione è letta qui o altrove, lasciata o eliminata, allo spegnimento, alla disconnessione o alla perdita del permesso, e con la rimozione dell'account. Il suono è uno solo, quello di Chat scelto in General (DEC-263): con quello spento la notifica è muta. Nel notch la pillola ha solo Close; il clic apre la conversazione nel suo account. Il badge del Dock conta sempre solo la posta. Il file delle impostazioni porta la scelta per gli account collegati anche sull'altro Mac (DEC-243 lasciava fuori le impostazioni per account). Limite: DreaMail legge Chat a intervalli, quindi la notifica può arrivare dopo quella del telefono, e solo con DreaMail aperta. |

## docs/registro-decisioni.md: Versioni

| 2027-01-02 | **2.71** | Aggiunta DEC-348: notifiche facoltative di Google Chat, per account, spente di default (modifica DEC-120, DEC-243 e DEC-263). |
