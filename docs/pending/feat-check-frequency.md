# feat/check-frequency

## docs/piano-sviluppo.md: Stato

| — | `feat/check-frequency` | — | Unito (livello standard): richiesta del proprietario del 21/12/2026, impostazione "Check for new mail" in Settings ▸ General, come "Controlla nuovi messaggi" di Apple Mail, che può solo rendere i controlli automatici meno frequenti (DEC-297). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-500** Frequenza del controllo della posta (branch `feat/check-frequency`, DEC-297), con un account di prova e "Instant new mail" spento: in Settings ▸ General ▸ "Check for new mail" la scelta predefinita è "Automatically (default)" e la posta arriva come prima, entro un minuto con l'app in primo piano. Con "Every 15 minutes", un messaggio inviato da Gmail web non arriva al minuto, ma dopo circa 15 minuti (con l'app in secondo piano il timer batte ogni 3 minuti, quindi fino a circa 18); tornare all'app in primo piano non lo scarica prima. Con "Manually" compare la riga "New mail arrives only when you check, or through Instant new mail."; dopo il riavvio dell'app la posta si scarica una volta, poi nessun messaggio arriva da solo, né in primo piano né dopo aver spento e riacceso il Wi-Fi, finché non si usa Sync All, "Check for Mail" nel menu della barra dei menu o il pulsante di sincronizzazione; un promemoria o un posticipo scaduto arriva comunque all'ora giusta. Sempre con "Manually", archiviare un messaggio e scrivere una bozza a Wi-Fi spento, poi riaccenderlo: entro un minuto l'archiviazione compare su Gmail web e la bozza tra le bozze, senza un controllo manuale, e il controllo di sincronizzazione non resta su "Offline". Accesa "Instant new mail", con "Manually" un messaggio nuovo arriva entro pochi secondi.

## CHANGELOG.md: Unreleased

- **Check for new mail less often.** Settings ▸ General ▸ "Check for new
  mail", as in Apple Mail: Automatically (as before), about every 5, 15 or
  30 minutes, or Manually (one check at launch, then only when you check).
  The choice can only make checks less frequent.
  Instant new mail, your own syncs, reminders, snoozes, scheduled sends and
  changes made offline keep working in every mode.

## docs/registro-decisioni.md: Decisioni

| DEC-297 | **"Check for new mail": controlli automatici solo meno frequenti, IMAP IDLE a parte** (precisa la cadenza di `PollCadence`) | Impostazione globale in Settings ▸ General, chiave `mailCheckFrequency`: Automatically (predefinita, valore sconosciuto incluso), Every 5/15/30 minutes, Manually. Regola solo la sincronizzazione automatica della posta: il tick del timer, il recupero quando l'app torna in primo piano e la sincronizzazione al ritorno della rete. Il timer resta alla cadenza di oggi (60 s in primo piano, 180 s in secondo piano, 300 s in Low Power) perché esegue anche promemoria, posticipi e invii programmati; prima della sua `syncAll` una funzione pura (`PollCadence.shouldAutoSync`) salta se l'ultimo tentativo ha meno dell'intervallo scelto, con 30 s di margine per la durata della sincronizzazione; in secondo piano il timer batte ogni 180 s, quindi "ogni 5 minuti" vale circa 6. Mai più frequente di oggi: la scelta si consulta solo negli eventi in cui Automatically sincronizza già, e la più breve (300 s) non è sotto nessuna cadenza di oggi; serve a risparmiare richieste e batteria, non ad aggiungerne. Ogni scelta sincronizza una volta per sessione, al primo controllo dopo il lancio. Con Manually poi nessuna sincronizzazione automatica: solo le azioni dell'utente (Sync All, "Check for Mail", pulsante e palette, clic sulla cartella aperta). Quando la posta non si scarica, le code offline (azioni sui messaggi, bozze dell'Outbox, cancellazioni di bozze, invii programmati) si svuotano comunque, così nulla resta bloccato fino a un controllo manuale; con le code vuote è solo una lettura locale. Se l'app è ancora "Offline" dopo il passaggio, una sola lettura del profilo Gmail verifica la rete e, riuscita, toglie lo stato offline (solo una richiesta di Gmail riuscita lo toglie); anche un rifiuto HTTP di Google prova che la rete c'è (un errore TLS di un captive portal o una cancellazione no), e un token revocato segna l'account per un nuovo accesso, così la verifica successiva passa a un altro account. Lo stato offline si toglie solo se nessuna richiesta lo ha rimesso durante la verifica. Anche un passaggio di sole code conta per il limite di 60 s del ritorno in primo piano, così cambiare app non ripete le code contro Gmail; le cancellazioni di bozze sul server non si sovrappongono. "Instant new mail" (IMAP IDLE, DEC-295) resta un interruttore per account separato e funziona con ogni scelta. La scelta viaggia con l'esportazione delle impostazioni. Chat e modalità demo invariate. Decisione del proprietario del 21/12/2026. |

## docs/registro-decisioni.md: Versioni

| 2026-12-21 | **2.20** | Aggiunta DEC-297: "Check for new mail", controlli automatici solo meno frequenti, IMAP IDLE a parte. |
