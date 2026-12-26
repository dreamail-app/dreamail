# feat/notch-pill-duration

## docs/piano-sviluppo.md: Stato

| — | `feat/notch-pill-duration` | — | Unito (livello standard): durata della pillola di nuova mail nel notch, a scelta (DEC-301). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-506** Durata della pillola (branch `feat/notch-pill-duration`, DEC-301): Settings → General → "Keep on screen" compare solo con lo stile Notch; con 4, 6 e 12 secondi "Send test notification" resta per quel tempo; con "Until I close it" resta finché non la si chiude con X, due mail mostrano "+1" e la seconda compare chiudendo la prima; "Sending…" e "Sent" hanno i tempi di sempre. Con la pillola senza limite: passando a 6 secondi se ne va dopo 6 s; passando a "macOS notifications" sparisce subito; condividendo lo schermo con una presentazione o in mirroring si nasconde entro pochi secondi e torna alla fine, anche cambiando il tempo nel frattempo; con una presentazione a schermo intero e il focus su un'altra app (secondo display) resta nascosta; "Send test notification" compare sempre; scollegando e ricollegando il display si ripresenta. Rispondendo dalla pillola (o dalla notifica di macOS) dopo che un secondo mittente ha scritto nella stessa conversazione, la risposta va al mittente mostrato; se intanto si sta scrivendo, la pillola nuova aspetta. Dopo 10 minuti il codice di accesso sparisce dalla pillola. Rispondendo a una notifica di macOS, macOS la toglie da sé; una successiva della stessa conversazione resta.

## CHANGELOG.md: Unreleased

- **Choose how long the notch pill stays.** Settings → General → "Keep on
  screen": 4, 6 (default) or 12 seconds, or until you close it. It applies to
  new mail only. A sign-in code leaves the pill after 10 minutes.
- **Reply answers the message you were shown.** A reply typed in the notch
  pill or in a notification goes to that message's sender, even if someone
  else wrote in the conversation meanwhile.

## docs/registro-decisioni.md: Decisioni

| DEC-301 | **Durata della pillola di nuova mail nel notch** | Scelta in Settings → General, sotto "Show on" e solo con lo stile Notch: 4, 6 (predefinito, come prima) o 12 secondi, oppure finché non la si chiude. Vale solo per le pillole di nuova mail (anche quella di prova); "Sending…" e "Sent" tengono i loro tempi; i banner di macOS li decide il sistema. Con "Until I close it" le mail successive aspettano in coda, dalla più vecchia, contate da "+N"; si passa alla successiva chiudendo con X (o Esc nel campo risposta), con un'azione, o leggendo, archiviando o eliminando la mail altrove. Un cambio di impostazione vale anche per la pillola già a schermo; lasciando lo stile Notch le pillole di mail spariscono. Una pillola senza limite si nasconde (non si elimina) mentre si presenta (DEC-236), controllo ogni 3 secondi. La prova ("Send test notification") si vede sempre. Condivisione e registrazione dello schermo non sono rilevate (DEC-236): la pillola senza limite resta visibile, e Settings lo dice sotto il menu. Il codice di accesso lascia la pillola dopo 10 minuti, come nella barra dei menu; la pillola resta. La risposta da un avviso va al messaggio mostrato (nella notifica di macOS viaggia solo l'hash salato del suo id, DEC-217); se non si sa quale fosse o non c'è più, si apre la finestra di composizione. Se la notifica nuova di una conversazione va a macOS, la sua pillola si chiude, e così tutte le pillole di mail se avvisi o anteprime sono spenti: mai però quella in cui si sta scrivendo una risposta, che resta finché non è inviata o chiusa. La bozza torna con la sua pillola dopo un "Sending…" o la prova. "Important mail only" ritira le pillole di quell'account (la pillola non dice se la mail è importante); il Centro Notifiche resta com'era. Limiti della presentazione: un'app con un overlay permanente a tutto schermo, stata in primo piano una volta, tiene il notch zitto finché l'overlay resta; una presentazione che parte senza pillole a schermo e perde il focus prima di un controllo non viene vista. La scelta viaggia con l'esportazione delle impostazioni. |

## docs/registro-decisioni.md: Versioni

| 2026-12-25 | **2.25** | Aggiunta DEC-301: durata della pillola di nuova mail nel notch. |
