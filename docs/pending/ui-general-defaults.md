## docs/piano-sviluppo.md: Stato

| — | `ui/general-defaults` | — | Unito (livello standard): nuovi valori predefiniti di Settings ▸ General, per scelta del proprietario, solo per chi non li ha mai cambiati: stile delle notifiche Notch, "Copy sign-in codes as they arrive" acceso, suono per i nuovi messaggi di Chat acceso con Blow, indicatori di livello personale accesi, "Send & Archive" mostrato nella risposta. "Delete code mails after copying" resta spento; acceso, sposta sempre nel Cestino. I valori salvati restano (DEC-285). |

## CHANGELOG.md: Unreleased

- **New defaults in Settings → General.** If you never changed them, new
  mail now shows in the Notch style (macOS notifications when its
  previews are set to Never), sign-in codes are copied as they
  arrive (not when macOS previews are set to Never, since the alert could
  not say so), new Chat messages play the Blow sound, the personal level
  indicators (› and ») show in the list, and replies show the "Send &
  Archive" button. Settings you changed stay as you set them. "Delete code
  mails after copying" stays off; when on, it moves the mail to Trash. If
  you had already turned it on but never touched automatic copying, each
  new code is now copied and its mail moved to Trash after 10 minutes,
  without a click (you can undo it).
  With the Notch style the pill shows a sign-in code on screen for every
  account, even with generic notifications, during Focus and while
  sharing the screen; set macOS notification previews to Never, or choose
  macOS notifications, to keep codes off the screen.

## docs/registro-decisioni.md: Decisioni

| DEC-285 | **Nuovi valori predefiniti di Settings ▸ General, per scelta del proprietario** (modifica DEC-170, DEC-218, DEC-222 e DEC-263; conferma DEC-248) | Per scelta del proprietario, i valori che ha in Settings ▸ General diventano i predefiniti di chi non li ha mai cambiati: "Notification style" Notch (modifica DEC-218, dove era "macOS notifications"; senza schermi su cui mostrarla, con "Show on" su Built-in senza schermo integrato o con gli avvisi di DreaMail non permessi da macOS si usano ancora le notifiche di macOS, come stabilito da DEC-218 e DEC-235, e ora anche quando le anteprime delle notifiche di macOS sono su "Mai" (`UNNotificationSettings.showPreviewsSetting == .never`). Con il nuovo predefinito il codice di accesso compare sullo schermo, in grande nella pillola, per ogni account, anche per quelli con notifiche generiche e anche durante Focus e la condivisione dello schermo, dove la notifica di macOS non mostra mai il codice (DEC-222): il proprietario lo accetta. Con lo stile Notch, solo le anteprime su "Mai" (o una presentazione, DEC-236) lo evitano; con le anteprime su "Mai" Settings lo dice sotto "Send test notification", dopo il clic); "Copy sign-in codes as they arrive" accesa (modifica DEC-222, che la teneva spenta per il rischio di sostituire gli appunti: il rischio resta e il proprietario lo accetta; si copia solo dove l'avviso che lo dice può comparire, e ora solo con le anteprime di macOS diverse da "Mai": con "Mai" il banner mostra solo "DreaMail" e la copia non avrebbe alcun avviso visibile, quindi non si copia); "Play a sound for new Chat messages" accesa e suono Blow invece di Pop (modifica DEC-263); "Show personal level indicators" accesa (modifica DEC-170, che seguiva Gmail con gli indicatori spenti); "Send & Archive" mostrato nella risposta (il codice seguiva Gmail, che lo nasconde). "Delete code mails after copying" resta spenta per impostazione predefinita; accesa, le mail dei codici vanno nel Cestino, per scelta del proprietario, mai eliminate per sempre, da ogni percorso (pillola, notifica di macOS, barra dei menu, copia automatica): `MailStore.trash`, cioè `threads.trash` di Gmail con Annulla, come DEC-248 già stabiliva. Ogni valore predefinito è una costante accanto alla sua chiave, usata da ogni `@AppStorage` e da ogni lettura (`object(forKey:) == nil ? predefinito : bool(forKey:)`: `bool(forKey:)` dà falso a chiave assente, e `as? Bool` non leggerebbe il "NO" in stringa di un argomento di avvio). I valori salvati restano; il backup delle impostazioni (DEC-243) esporta solo le chiavi salvate, quindi un file senza la chiave lascia il valore del Mac che lo importa (quello salvato, o il predefinito). Chi aveva già acceso "Delete code mails after copying" senza mai toccare la copia automatica ora vede ogni nuovo codice copiato e la sua mail spostata nel Cestino dopo 10 minuti senza alcun clic (annullabile). | Scelta del proprietario. |

## docs/registro-decisioni.md: Versioni

| 2026-12-18 | **2.07** | Aggiunta DEC-285: nuovi valori predefiniti di Settings ▸ General per scelta del proprietario (modifica DEC-170, DEC-218, DEC-222, DEC-263). |
