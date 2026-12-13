# feat/notch-pill-account

## docs/piano-sviluppo.md: Prove

- ☐ **C-403** Notifica di prova (branch `feat/notch-pill-account`, DEC-228): in Settings ▸ Appearance ▸ New mail notifications, con lo stile Notch, "Send test notification" mostra una pillola di esempio sugli schermi scelti in "Show on"; Archive, Delete, Mark as read, Reply e Close la chiudono soltanto, nessuna mail cambia. Con "macOS notifications" compare una notifica di macOS di esempio, senza pulsanti. Il testo segue l'account in vista (o il primo): generico, "New mail"; con mittente e oggetto, "Alex Rivera" e "Lunch on Friday?". Con le notifiche di DreaMail negate in System Settings, sotto il pulsante compare la frase che lo dice e "Open System Settings" apre Notifiche.
- ☐ **C-404** Pillola compatta con l'account (branch `feat/notch-pill-account`, DEC-228): con un account che mostra mittente e oggetto, la pillola è più stretta e bassa di prima e resta leggibile; a sinistra l'avatar del mittente con l'iniziale e in basso a destra un piccolo bollino con la foto dell'account o, senza foto, il suo colore; in alto a destra il nome dell'account (etichetta, non l'indirizzo). Le azioni sono pulsanti tondi a icona con il suggerimento al passaggio del puntatore; con un codice c'è una riga a parte con la chiave, le cifre grandi e Copy. Leggibile su sfondo scrivania chiaro e scuro; lo sfondo resta nero.
- ☐ **C-405** Pillola di un account generico (branch `feat/notch-pill-account`, DEC-228): con "Show sender and subject in notifications" spento, la pillola mostra "New mail", l'avatar dell'account (foto o iniziale) e il nome dell'account, senza mittente, oggetto, anteprima né Reply; VoiceOver legge "New mail" e il nome dell'account.

## CHANGELOG.md: Unreleased

- **Send test notification, and a compact notch pill that shows the account.**
  Settings ▸ Appearance ▸ New mail notifications has "Send test notification":
  an invented mail in the chosen style (the notch on the displays in "Show on",
  or a macOS notification), with the privacy setting of the account in view;
  its buttons only close it, and it says so when macOS does not allow
  DreaMail's notifications. The notch pill is smaller, with round icon
  buttons, the sender's avatar with a badge of the receiving account, the
  account's name instead of its address, and a sign-in code on its own row.
  Accounts that do not show sender and subject show the account's avatar and
  name only.

## docs/registro-decisioni.md: Decisioni

| DEC-228 | **Pillola del notch compatta con l'account e notifica di prova (modifica DEC-218)** | Richiesta del proprietario. Pillola: larga 360 pt invece di 420, margini e testo più stretti, sfondo sempre nero perché esce dal notch. A sinistra un avatar di 32 pt: con mittente e oggetto quello del mittente (iniziale su disco colorato) con in basso a destra un bollino di 14 pt dell'account che riceve, con la sua foto se DreaMail ne ha una, altrimenti il colore dell'etichetta dell'account; con la privacy generica l'avatar dell'account (foto o iniziale), mai del mittente. Il nome dell'account (`AccountLabelColor.title`: etichetta, poi nome del mittente, poi indirizzo) sta in alto a destra in entrambe le modalità e prende il posto dell'indirizzo che la pillola generica mostrava; VoiceOver lo legge dopo il titolo. Le azioni (Reply con Send, Archive, Delete, Mark as read, Close) sono pulsanti tondi solo icona con suggerimento ed etichetta di accessibilità; il codice ha una riga sua (chiave, cifre grandi, Copy) solo quando c'è. Notifica di prova: in Settings, sotto lo stile, "Send test notification" mostra una mail inventata ("Alex Rivera", "Lunch on Friday?") nello stile scelto: con Notch sugli schermi di "Show on" (senza schermi, come la posta nuova, una notifica di macOS); con macOS una notifica di macOS senza pulsanti. Segue la privacy dell'account in vista, o del primo: generica, solo "New mail". Non ha conversazione né identificatore di notifica reale (`sample`): le azioni della pillola la chiudono soltanto, un clic sulla notifica di macOS porta DreaMail davanti e basta. Se macOS non permette gli avvisi di DreaMail, sotto il pulsante una frase lo dice e offre System Settings; la pillola di prova compare comunque, perché è una finestra di DreaMail. Nessun dato della posta in più esce dal processo. | Richiesta del proprietario; principi di layout approvati dal proprietario da un'altra app, disegno proprio; la privacy di DEC-014 e DEC-056 resta. |

## docs/registro-decisioni.md: Versioni

| 2026-12-13 | **1.49** | Aggiunta DEC-228: pillola del notch compatta con l'account e notifica di prova (modifica DEC-218). |
