# fix/default-mail-app

## docs/piano-sviluppo.md: Prove

- ☐ **C-407** App predefinita per la posta (branch `fix/default-mail-app`, DEC-229): sulla build Release in /Applications, con un'altra app come predefinita, Settings ▸ General ▸ "Default email app" mostra una riga ("Choose DreaMail in Mail ▸ Settings ▸ General ▸ Default email reader.") e il pulsante "Open Mail", che apre Mail; nessun messaggio "The file couldn't be opened.". Scelto DreaMail in Mail e tornati in DreaMail, la sezione mostra "DreaMail is your default email app". Il piè di sezione è una frase sola. L'offerta al primo avvio ha "Open Mail" (apre Mail) e "Not Now"; dopo l'uno o l'altro non ricompare al lancio successivo.

## CHANGELOG.md: Unreleased

- **Default email app: no more "The file couldn't be opened."** macOS does
  not let a sandboxed app make itself the default email app. Settings ▸
  General and the launch offer now say how to do it, in Mail ▸ Settings ▸
  General ▸ Default email reader, and open Mail for you.

## docs/registro-decisioni.md: Decisioni

| DEC-229 | **App predefinita per la posta: l'app non tenta più il cambio, rimanda a Mail** L'app non chiama più `NSWorkspace.setDefaultApplication(at:toOpenURLsWithScheme:)`. Settings ▸ General ▸ "Default email app", quando DreaMail non è predefinita, mostra una riga ("Choose DreaMail in Mail ▸ Settings ▸ General ▸ Default email reader.") e il pulsante "Open Mail"; quando lo è, lo stato "DreaMail is your default email app". L'offerta al primo avvio ha come pulsante principale "Open Mail" con la stessa istruzione e non ricompare dopo "Open Mail" o "Not Now". | Da un'app con App Sandbox la chiamata fallisce sempre, senza conferma di sistema: `NSCocoaErrorDomain` 256 sopra `NSOSStatusErrorDomain` -54 (permErr), riprodotto su macOS 27 con un'app di prova sandboxed su uno schema privato; senza sandbox riesce, e le eccezioni temporanee `mach-lookup` non cambiano nulla. Apple (DTS, forum 731555): la sandbox impedisce di cambiare le associazioni. Non togliamo la sandbox per questo, e un pulsante che fallisce sempre è peggio dell'istruzione detta subito. Segnalazione del proprietario (v0.12.0); Gmail web non ha un equivalente (usa il gestore di protocollo del browser); C-407. |

## docs/registro-decisioni.md: Versioni

| 2026-12-13 | **1.50** | Aggiunta DEC-229: app predefinita per la posta, l'app non tenta più il cambio (la sandbox lo impedisce) e rimanda a Mail. |
