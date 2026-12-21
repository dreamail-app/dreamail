# feat/check-frequency

## docs/piano-sviluppo.md: Stato

| — | `feat/check-frequency` | — | Unito (livello standard): richiesta del proprietario del 21/12/2026, impostazione "Check for new mail" in Settings ▸ General, come "Controlla nuovi messaggi" di Apple Mail, che può solo rendere i controlli automatici meno frequenti (DEC-297). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-500** Frequenza del controllo della posta (branch `feat/check-frequency`, DEC-297), con un account di prova e "Instant new mail" spento: in Settings ▸ General ▸ "Check for new mail" la scelta predefinita è "Automatically (default)" e la posta arriva come prima, entro un minuto con l'app in primo piano. Con "Every 15 minutes", un messaggio inviato da Gmail web non arriva al minuto, ma al più entro 15 minuti; tornare all'app in primo piano non lo scarica prima. Con "Manually" compare la riga "New mail arrives only when you check, or through Instant new mail."; nessun messaggio arriva da solo, né in primo piano né dopo aver spento e riacceso il Wi-Fi, finché non si usa Sync All, "Check for Mail" nel menu della barra dei menu o il pulsante di sincronizzazione; un promemoria o un posticipo scaduto arriva comunque all'ora giusta. Sempre con "Manually", archiviare un messaggio e scrivere una bozza a Wi-Fi spento, poi riaccenderlo: entro un minuto l'archiviazione compare su Gmail web e la bozza tra le bozze, senza un controllo manuale. Accesa "Instant new mail", con "Manually" un messaggio nuovo arriva entro pochi secondi.

## CHANGELOG.md: Unreleased

- **Check for new mail less often.** Settings ▸ General ▸ "Check for new
  mail", as in Apple Mail: Automatically (as before), every 5, 15 or 30
  minutes, or Manually. The choice can only make checks less frequent.
  Instant new mail, your own syncs, reminders, snoozes, scheduled sends and
  changes made offline keep working in every mode.

## docs/registro-decisioni.md: Decisioni

| DEC-297 | **"Check for new mail": controlli automatici solo meno frequenti, IMAP IDLE a parte** (precisa la cadenza di `PollCadence`) | Impostazione globale in Settings ▸ General, chiave `mailCheckFrequency`: Automatically (predefinita, valore sconosciuto incluso), Every 5/15/30 minutes, Manually. Regola solo la sincronizzazione automatica della posta: il tick del timer, il recupero quando l'app torna in primo piano e la sincronizzazione al ritorno della rete. Il timer resta alla cadenza di oggi (60 s in primo piano, 180 s in secondo piano, 300 s in Low Power) perché esegue anche promemoria, posticipi e invii programmati; prima della sua `syncAll` una funzione pura (`PollCadence.shouldAutoSync`) salta se l'ultimo tentativo ha meno dell'intervallo scelto, con 30 s di margine per la durata della sincronizzazione, e il minimo è sempre il massimo tra la scelta e la cadenza di oggi: mai più frequente di oggi, perché la scelta serve a risparmiare richieste e batteria, non a aggiungerne. Con Manually nessuna sincronizzazione automatica: solo le azioni dell'utente (Sync All, "Check for Mail", pulsante e palette, clic sulla cartella aperta) e quella al lancio. Quando la posta non si scarica, le code offline (azioni sui messaggi, bozze dell'Outbox, cancellazioni di bozze, invii programmati) si svuotano comunque, così nulla resta bloccato fino a un controllo manuale; con le code vuote è solo una lettura locale. "Instant new mail" (IMAP IDLE, DEC-295) resta un interruttore per account separato e funziona con ogni scelta. La scelta viaggia con l'esportazione delle impostazioni. Chat e modalità demo invariate. Decisione del proprietario del 21/12/2026. |

## docs/registro-decisioni.md: Versioni

| 2026-12-21 | **2.20** | Aggiunta DEC-297: "Check for new mail", controlli automatici solo meno frequenti, IMAP IDLE a parte. |
