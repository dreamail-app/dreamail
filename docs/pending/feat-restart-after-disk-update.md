# feat/restart-after-disk-update

## docs/piano-sviluppo.md: Stato

| — | `feat/restart-after-disk-update` | — | Unito (livello standard): se un altro programma (di solito `brew upgrade`) sostituisce DreaMail mentre è aperta, al posto dell'avviso di aggiornamento compare "DreaMail X is installed. Restart to use it." con il pulsante Restart, senza scaricare nulla (DEC-326). Se GitHub ha una versione ancora più nuova resta l'aggiornamento normale. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-549** Riavvio dopo un aggiornamento su disco (branch `feat/restart-after-disk-update`, DEC-326), con una copia dell'app e non con quella che usi (stesso bundle id, stessi dati: chiudi prima l'app vera e usa un utente o un Mac di prova): (1) in una cartella di prova metti una build Release firmata con il tuo team e con il canale di aggiornamento, con `MARKETING_VERSION` più bassa dell'ultima release, e aprila; (2) dal Terminale sostituisci il bundle con quello dell'ultima release, senza chiudere l'app, e torna su DreaMail: entro pochi secondi, anche senza rete, la barra laterale e Settings ▸ Updates dicono "DreaMail X is installed. Restart to use it."; (3) con una bozza aperta Restart chiede prima e Cancel non fa nulla; (4) Restart chiude e riapre la versione nuova, About mostra X, nessun download; (5) ripeti mettendo una copia firmata ad hoc (`codesign --force --deep --sign -`): nessun avviso; (6) ripeti con il bundle nuovo in quarantena non approvata (`xattr -w -r com.apple.quarantine "0181;00000000;test;"`): Restart non chiude l'app e dice di uscire e riaprirla, la quarantena resta; (7) con il cask, `brew upgrade --greedy --cask dreamail` ad app aperta: avviso e Restart come in (2) e (4); (8) senza sostituire nulla su disco, dalla copia installata del punto (1), firmata con il Personal Team, fai un aggiornamento normale dall'app ("Update to X and restart"): scarica, installa e riapre la versione nuova, senza passare all'installazione manuale.

## CHANGELOG.md: Unreleased

- **Restart after an update made outside DreaMail.** When `brew upgrade`
  replaces the app while it is open, DreaMail now says "DreaMail X is
  installed. Restart to use it." with a Restart button, and no longer offers
  to download the version already on the Mac. Only a complete copy signed by
  the same developer is offered.

## docs/registro-decisioni.md: Decisioni

| DEC-326 | **Versione nuova già su disco: riavvio, solo dopo le verifiche dell'aggiornamento** | Se il bundle nel percorso dell'app in esecuzione è più nuovo del processo, l'avviso propone il riavvio invece del download, salvo che GitHub abbia una versione ancora più nuova. Il controllo gira quando l'app torna attiva, ogni ora e a ogni controllo degli aggiornamenti, senza rete. L'avviso compare solo se il bundle supera gli stessi controlli di un aggiornamento scaricato (firma completa, bundle id, versione, macOS minimo, Team ID), confrontati con il team letto all'avvio del processo: una copia scritta a metà, ad hoc o di un altro team non dà avviso. I controlli si ripetono al clic, prima di avviare il relauncher: quello nel percorso dell'app appartiene al bundle nuovo e toglie la quarantena fidandosi del proprio team, quindi non parte mai da un bundle non verificato. Anche l'aggiornamento normale verifica sempre il bundle installato prima di avviarne il relauncher, pure a parità di versione, e confronta la copia scaricata con il bundle id e il team letti all'avvio; se la copia installata non supera le verifiche (per esempio firmata Developer ID ma non notarizzata) si passa all'installazione manuale. Una build Apple Development del team gratuito, non notarizzata, le supera. Una bozza aperta dopo il clic su Restart ferma il riavvio e lascia l'avviso. Se il relauncher è in quarantena non approvata, manca o non risponde, DreaMail resta aperta e chiede di uscire e riaprirla: decide macOS. Resta un intervallo minimo fra verifica e avvio, sfruttabile solo da chi può già scrivere nel bundle. |

## docs/registro-decisioni.md: Versioni

| 2026-12-29 | **2.49** | Aggiunta DEC-326: versione nuova già su disco, riavvio solo dopo le verifiche dell'aggiornamento. |
