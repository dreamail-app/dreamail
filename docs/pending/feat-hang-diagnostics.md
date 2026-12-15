# feat/hang-diagnostics

## docs/piano-sviluppo.md: Stato

| — | `feat/hang-diagnostics` | — | Unito (livello standard): i blocchi dell'interfaccia (thread principale fermo 3 s o più) sono registrati su questo Mac, al massimo i 5 più recenti, e compaiono in Impostazioni → Diagnostica e nel rapporto (#544, DEC-261). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-447** Blocchi dell'interfaccia nella Diagnostica (branch `feat/hang-diagnostics`, DEC-261): avviare una build Debug con `DREAMAIL_DEBUG_HANG_SECONDS=5` (e `DREAMAIL_DEMO=1`); dopo circa 2 s la finestra resta bloccata per 5 s. Aprire Impostazioni → Diagnostica (Aggiorna se il rapporto era già aperto): la sezione "Hangs" mostra una riga `HANG duration=5.xs app=… build=… macos=…` con l'ora d'inizio; la stessa riga è nel testo copiato con Copy. Nella riga e nel file `~/Library/Containers/<id dell'app>/Data/Library/Logs/DreaMail/hangs.log` nessun indirizzo, nome, oggetto o percorso con il nome utente. Senza la variabile, o in una build Release, nessun blocco forzato. Poi, senza la variabile: tenere aperto un menu della barra dei menu per 10 s; ridimensionare la finestra trascinandone l'angolo per 5 s; in Impostazioni → Diagnostica premere Save… e lasciare aperto il pannello per 10 s, poi Annulla. Dopo ognuno, Refresh: nessuna nuova riga `HANG` (attendere non è un blocco).

## CHANGELOG.md: Unreleased

- **Freezes are recorded on your Mac.** When the window stops responding
  for 3 seconds or more, DreaMail notes when it happened and for how long
  (the 5 most recent), and Settings → Diagnostics shows them in the report.
  The record holds only the time, the duration and the app and macOS
  versions; nothing is sent unless you copy, save or send the report.

## docs/registro-decisioni.md: Decisioni

| DEC-261 | **Blocchi dell'interfaccia: watchdog locale, non MetricKit** (#544) | MetricKit (`MXMetricManager`, `MXHangDiagnostic`, macOS 12+; in macOS 27 anche `MetricManager`/`HangDiagnostic`) consegna i rapporti di diagnostica "subito" secondo la documentazione Apple, ma solo quando il sistema li ha raccolti e, per i dati di analisi, solo con la condivisione con gli sviluppatori attiva. Prova del 15/12/2026 su questo Mac (condivisione attiva, app minima con sandbox firmata ad hoc): blocco del thread principale di 6 s, `pastDiagnosticPayloads` vuoto e nessun `didReceive` né nella stessa sessione né al riavvio. Inutilizzabile per una build firmata in locale, e comunque in ritardo di una sessione. Quindi l'app misura da sé il thread principale. Un osservatore del run loop principale (modi comuni, gli stessi in cui gira `DispatchQueue.main`) annota in tempo di uptime, che si ferma durante lo stop del Mac, quando il thread si sveglia e quando torna in attesa: un passaggio del run loop di 3 s o più è un blocco, misurato esattamente (un primo tentativo con un ping al secondo sottostimava fino a 1 s e perdeva i blocchi tra 3 e 4 s). L'attesa non conta mai, quindi App Nap che ritarda un risveglio e lo stop del Mac non sono blocchi; il lavoro di avvio fino alla prima attesa conta come un passaggio, così anche un avvio lento è registrato. Un thread di controllo guarda una volta al secondo solo mentre il thread principale lavora e resta fermo mentre attende: nessun risveglio proprio con l'app inattiva. Da 3 s scrive il blocco con `duration=unfinished` (così resta traccia anche di un'uscita forzata), poi lo riscrive con la durata quando il thread principale torna in attesa. Un processo fermato per intero (debugger) conta come blocco: succede solo agli sviluppatori. Nessuno stack del thread principale: leggerlo da un altro thread richiede di sospenderlo e percorrerne i frame, con rischio di stallo su un lock che tiene (malloc), e non è economico. Registro `Logs/DreaMail/hangs.log` nel contenitore dell'app, cartella 0700, file 0600, una riga per blocco (ora d'inizio, durata, versione e build dell'app, versione di macOS, ogni campo filtrato come `DiagnosticLog.token`), i 5 più recenti; il rapporto di Impostazioni → Diagnostica tiene solo righe di quella forma e le ripulisce come il registro. Nessun invio automatico. Sempre attivo, nessun interruttore: memoria e avvio senza differenze misurabili con `scripts/bench-memory-startup.py`, risvegli a riposo uguali entro il rumore: app demo Release ferma 60 s dopo 30 s di assestamento, cambi di contesto (`top`, CSW) base 166, 761, 201 e nuova 171, 194, 811 (mediane 201 e 194), risvegli da CPU inattiva (IDLEW) 0 per entrambe perché il Mac, condiviso con altri agenti, non era mai inattivo. Nessun percorso "cancella tutti i dati" esiste; la rimozione di un account non tocca il registro, che non contiene dati di account. Il blocco forzato per le prove (`DREAMAIL_DEBUG_HANG_SECONDS`) esiste solo nelle build Debug. |

## docs/registro-decisioni.md: Versioni

| 2026-12-15 | **1.83** | Aggiunta DEC-261: blocchi dell'interfaccia registrati in locale da un osservatore del run loop principale, non da MetricKit. |
