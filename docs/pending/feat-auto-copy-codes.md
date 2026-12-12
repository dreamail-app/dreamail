# feat/auto-copy-codes

## docs/piano-sviluppo.md: Stato

| — | `feat/auto-copy-codes` | — | Unito (livello standard): impostazione "Copy sign-in codes as they arrive", spenta per impostazione predefinita, che copia negli appunti il codice di una mail nuova e lo dice nell'avviso (DEC-222, #455). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-392** Copia automatica dei codici (branch `feat/auto-copy-codes`, DEC-222): con un account Gmail vero, Settings ▸ General ▸ "Copy sign-in codes as they arrive" è spenta all'inizio; una mail nuova "Your verification code is 482193" mostra Copy code ma gli appunti non cambiano. Accesa, la stessa mail mette negli appunti esattamente "482193", senza toccare la notifica, e la notifica di macOS (generica o con mittente e oggetto) o la pillola del notch dice "Code copied", mai il codice. Un gestore di appunti che rispetta i marcatori nspasteboard.org (per esempio Maccy o Raycast) non tiene il codice; gli appunti non vengono svuotati dopo.
- ☐ **C-393** Niente copia per la posta vecchia (branch `feat/auto-copy-codes`, DEC-222): con l'impostazione accesa, aggiungere un account la cui casella ha già mail con codici, o allargare "Keep mail from", non copia nulla; nemmeno una mail con codice di un account con "Mail notifications" su Off, o con gli avvisi di DreaMail spenti in Impostazioni di Sistema. Con più mail nuove insieme si copia solo il codice della più recente.

## CHANGELOG.md: Unreleased

- **Copy sign-in codes as they arrive.** A new setting under Settings ▸
  General ▸ New mail notifications, off by default, puts the sign-in or
  verification code of a new mail straight on the clipboard, so you can
  paste it without touching the notification. The notification or the
  notch pill says "Code copied". The clipboard item is marked concealed and
  transient, so clipboard managers that honour those markers do not keep
  it, and it stays on this Mac: Universal Clipboard does not send it to
  your other devices (Copy code works the same way). Mail from a first sync or older mail found on a sync is never copied.

## docs/registro-decisioni.md: Decisioni

| DEC-222 | **Copia automatica dei codici di accesso** | Richiesta del proprietario (#455); Gmail web non ha un'opzione simile, è una funzione dei client desktop (PostEmail la offre nelle notifiche). In Settings ▸ General ▸ New mail notifications, "Copy sign-in codes as they arrive", spenta per impostazione predefinita, per tutta l'app. Accesa, quando arriva posta nuova che riceve un avviso, il codice riconosciuto da `VerificationCode` (lo stesso di Copy code, DEC-217) della mail più recente che ne ha uno va negli appunti, uno solo per giro di notifiche; l'avviso lo dice: la notifica di macOS ha "Code copied" nel testo (generica: solo "New mail" e "Code copied"; con mittente e oggetto: "Code copied" sopra l'oggetto; un conteggio aggiunge "Code copied"), la pillola del notch mostra "Code copied" al posto di Copy code, che resta cliccabile per copiare di nuovo. Il codice non va mai nel testo della notifica (DEC-014, DEC-056, DEC-217). Si copia solo dove l'avviso può comparire: posta che passa da `NewMailNotifications.fresh` (mai la prima sincronizzazione, il pregresso di un account nuovo o di un "Keep mail from" più ampio, la posta bloccata, nascosta o fuori dalla Posta in arrivo), solo per gli account la cui "Mail notifications" la lascia passare, e solo con gli avvisi di DreaMail permessi da macOS. Appunti: un solo elemento con il codice come testo e i tipi `org.nspasteboard.ConcealedType` e `org.nspasteboard.TransientType`, così i gestori di appunti che li rispettano non lo tengono, e solo su questo Mac (`currentHostOnly`: Appunti universali non lo portano su altri dispositivi; vale anche per Copy code); gli appunti non vengono svuotati dopo. Limite: la copia sostituisce quello che c'era negli appunti, e una mail che si finge un codice lo fa comunque; per questo l'impostazione è spenta di default e il riconoscimento resta quello prudente di DEC-217. | Richiesta del proprietario; stesso rilevatore e stesso percorso della posta nuova di DEC-217 e DEC-218; nessun dato della posta in più nelle notifiche. |

## docs/registro-decisioni.md: Versioni

| 2026-12-12 | **1.43** | Aggiunta DEC-222: copia automatica dei codici di accesso negli appunti, spenta di default. |
