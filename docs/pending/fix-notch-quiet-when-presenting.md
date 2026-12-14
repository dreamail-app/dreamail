# fix/notch-quiet-when-presenting

## docs/piano-sviluppo.md: Stato

| — | `fix/notch-quiet-when-presenting` | — | Unito (livello standard; review ponytail full e audit di sicurezza): con lo stile Notch, mentre si presenta (schermo duplicato, presentazione a tutto schermo) la posta nuova non mostra la pillola ma va alle notifiche di macOS, che applicano le regole dell'utente (DEC-236). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-422** Notch zitto mentre si presenta (branch `fix/notch-quiet-when-presenting`, DEC-236): con Settings ▸ General ▸ Notification style su "Notch", il proprietario (1) duplica lo schermo su un monitor o un proiettore (Impostazioni di Sistema ▸ Schermi ▸ Duplica) e si fa mandare una mail: nessuna pillola, la notifica di macOS segue la sua impostazione "Consenti le notifiche durante la duplicazione o la condivisione dello schermo" (spenta: nessun banner, la notifica è nel Centro notifiche); (2) avvia una presentazione in Keynote e in PowerPoint e si fa mandare una mail: nessuna pillola; (3) con Safari in uno Spazio a tutto schermo la pillola compare come prima; (4) una pillola già a schermo quando inizia la presentazione resta fino alla sua scadenza; (5) "Send test notification" mostra sempre la pillola; (6) in nessun momento compare una richiesta di Registrazione schermo e DreaMail non è elencata in Impostazioni di Sistema ▸ Privacy e sicurezza ▸ Registrazione schermo.

## CHANGELOG.md: Unreleased

- **Notch: quiet while you present.** With Notification style set to
  "Notch", new mail no longer shows the pill while a display is mirrored
  or an app plays a full-screen presentation (Keynote, PowerPoint): it goes
  to macOS notifications instead, which follow your own settings for
  mirroring and sharing. A full-screen app in its own Space still gets the
  pill. Focus and screen sharing in Zoom, Teams or Meet are not detected.

## docs/registro-decisioni.md: Decisioni

| DEC-236 | **Notch: niente pillola mentre si presenta (modifica DEC-218)** | Segnalazione del proprietario del 14/12/2026: la pillola è comparsa durante una presentazione, quando macOS zittisce i suoi banner. Con lo stile Notch la posta nuova va alle notifiche di macOS, non alla pillola, quando si presenta: (1) uno schermo attivo è in un gruppo di duplicazione (`CGDisplayIsInMirrorSet`); (2) una finestra copre un intero schermo sopra il livello normale ed è dell'app in primo piano (una presentazione di Keynote o PowerPoint), oppure è al livello dello schermo catturato (`CGShieldingWindowLevel`) di chiunque sia. Le finestre si leggono da `CGWindowListCopyWindowInfo` con solo PID del proprietario, livello e cornice, che non richiedono permessi; il nome della finestra (che chiede Registrazione schermo) non si legge, e nulla viene salvato o registrato. Un'app a tutto schermo nel suo Spazio resta al livello normale e non conta: macOS mostra i banner anche lì. Lo stato si legge una volta per ogni giro di posta nuova, senza timer; una pillola già a schermo quando la presentazione inizia resta. Il ripiego lascia a macOS le regole dell'utente ("Consenti le notifiche durante la duplicazione o la condivisione dello schermo", Full immersione), e la notifica resta nel Centro notifiche. "Send test notification" mostra sempre la pillola: è una prova esplicita. Scartati: `INFocusStatusCenter` per Full immersione e Non disturbare, perché secondo il codice di esempio di Apple richiede la capacità Communication Notifications (`com.apple.developer.usernotifications.communication`), un'entitlement riservata che su macOS va autorizzata da un profilo di provisioning (TN3125), e DreaMail è firmata Developer ID senza profilo; la condivisione dello schermo in Zoom, Teams o Meet, per cui non esiste un segnale pubblico senza il permesso di Registrazione schermo. Modifica DEC-218: il limite sullo stato di Full immersione resta, quello sulle presentazioni no. | Segnalazione del proprietario; come macOS, che zittisce i banner mentre si duplica lo schermo; nessun permesso nuovo e nessun dato delle finestre oltre a PID, livello e cornice. |

## docs/registro-decisioni.md: Versioni

| 2026-12-14 | **1.58** | Aggiunta DEC-236: notch, niente pillola mentre si presenta (modifica DEC-218). |
