# feat/hang-diagnostics

## docs/piano-sviluppo.md: Stato

| — | `feat/hang-diagnostics` | — | Unito (livello standard): i blocchi dell'interfaccia (thread principale fermo 3 s o più) sono registrati su questo Mac, al massimo i 5 più recenti, e compaiono in Impostazioni → Diagnostica e nel rapporto (#544, DEC-261). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-447** Blocchi dell'interfaccia nella Diagnostica (branch `feat/hang-diagnostics`, DEC-261): avviare una build Debug con `DREAMAIL_DEBUG_HANG_SECONDS=5` (e `DREAMAIL_DEMO=1`); dopo circa 2 s la finestra resta bloccata per 5 s. Aprire Impostazioni → Diagnostica (Aggiorna se il rapporto era già aperto): la sezione "Hangs" mostra una riga `HANG duration=5.xs app=… build=… macos=…` con l'ora d'inizio; la stessa riga è nel testo copiato con Copy. Nella riga e nel file `~/Library/Containers/<id dell'app>/Data/Library/Logs/DreaMail/hangs.log` nessun indirizzo, nome, oggetto o percorso con il nome utente. Senza la variabile, o in una build Release, nessun blocco forzato.

## CHANGELOG.md: Unreleased

- **Freezes are recorded on your Mac.** When the window stops responding
  for 3 seconds or more, DreaMail notes when it happened and for how long
  (the 5 most recent), and Settings → Diagnostics shows them in the report.
  The record holds only the time, the duration and the app and macOS
  versions; nothing is sent unless you copy, save or send the report.

## docs/registro-decisioni.md: Decisioni

| DEC-261 | **Blocchi dell'interfaccia: watchdog locale, non MetricKit** (#544) | MetricKit (`MXMetricManager`, `MXHangDiagnostic`, macOS 12+; in macOS 27 anche `MetricManager`/`HangDiagnostic`) consegna i rapporti di diagnostica "subito" secondo la documentazione Apple, ma solo quando il sistema li ha raccolti e, per i dati di analisi, solo con la condivisione con gli sviluppatori attiva. Prova del 15/12/2026 su questo Mac (condivisione attiva, app minima con sandbox firmata ad hoc): blocco del thread principale di 6 s, `pastDiagnosticPayloads` vuoto e nessun `didReceive` né nella stessa sessione né al riavvio. Inutilizzabile per una build firmata in locale, e comunque in ritardo di una sessione. Quindi un thread di controllo (non un timer del run loop principale, che App Nap ritarda) invia ogni secondo un blocco vuoto alla coda principale e misura la risposta con il tempo di uptime, che si ferma durante lo stop. Da 3 s registra un blocco (`duration=unfinished`, così resta traccia anche di un'uscita forzata), poi lo riscrive con la durata quando il thread principale risponde. Un intervallo tra due controlli oltre 2,5 s (App Nap, debugger) o un orologio di sistema avanti di oltre 1 s rispetto all'uptime (stop e riattivazione) annullano quel controllo: il tempo sospeso non conta come blocco. Nessuno stack del thread principale: leggerlo da un altro thread richiede di sospenderlo e percorrerne i frame, con rischio di stallo su un lock che tiene (malloc), e non è economico. Registro `Logs/DreaMail/hangs.log` nel contenitore dell'app, cartella 0700, file 0600, una riga per blocco (ora d'inizio, durata, versione e build dell'app, versione di macOS, ogni campo filtrato come `DiagnosticLog.token`), i 5 più recenti; il rapporto di Impostazioni → Diagnostica tiene solo righe di quella forma e le ripulisce come il registro. Nessun invio automatico. Sempre attivo: un risveglio al secondo, costo non misurabile con `scripts/bench-memory-startup.py` (numeri nella pull request), quindi nessun interruttore. Nessun percorso "cancella tutti i dati" esiste; la rimozione di un account non tocca il registro, che non contiene dati di account. Il blocco forzato per le prove (`DREAMAIL_DEBUG_HANG_SECONDS`) esiste solo nelle build Debug. |

## docs/registro-decisioni.md: Versioni

| 2026-12-15 | **1.83** | Aggiunta DEC-261: blocchi dell'interfaccia registrati in locale da un thread di controllo, non da MetricKit. |
