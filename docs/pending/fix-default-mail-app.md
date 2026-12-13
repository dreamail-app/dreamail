# fix/default-mail-app

## docs/piano-sviluppo.md: Prove

- ☐ **C-407** App predefinita per la posta (branch `fix/default-mail-app`, DEC-229): sulla build Release in /Applications, Settings ▸ General ▸ "Make DreaMail your default email app" non mostra più "The file couldn't be opened.": o compare la conferma di sistema e l'handler di `mailto:` diventa DreaMail, o compare il messaggio breve che rimanda a Mail ▸ Settings ▸ General ▸ Default email reader con il pulsante "Open Mail", che apre Mail. Stesso esito dall'offerta al primo avvio ("Set as Default"), con l'avviso "Couldn't set the default email app". Il piè di sezione è una frase sola. In Console (sottosistema `io.github.bateman.DreaMail.diag`) compare `DEFAULT-MAIL-FAIL … code=256 underlying=NSOSStatusErrorDomain/-54`, senza dati personali.

## CHANGELOG.md: Unreleased

- **Default email app: a clear message instead of "The file couldn't be
  opened."** macOS does not let a sandboxed app change the default email
  app itself. Settings ▸ General now says so and offers to open Mail, where
  Settings ▸ General ▸ Default email reader makes DreaMail the default. The
  launch offer does the same.

## docs/registro-decisioni.md: Decisioni

| DEC-229 | **App predefinita per la posta: resta la sandbox, ripiego su Mail** `NSWorkspace.setDefaultApplication(at:toOpenURLsWithScheme:)` da un'app con App Sandbox fallisce sempre, senza conferma di sistema: `NSCocoaErrorDomain` 256 sopra `NSOSStatusErrorDomain` -54 (permErr), riprodotto su macOS 27 con un'app di prova sandboxed su uno schema privato; senza sandbox la stessa chiamata riesce, e le eccezioni temporanee `mach-lookup` non cambiano nulla. Apple (DTS, forum 731555) lo conferma: la sandbox impedisce di cambiare le associazioni. Non togliamo la sandbox per questo. Il pulsante tenta ancora la chiamata (una futura versione di macOS potrebbe permetterla); se fallisce l'app registra dominio e codice, mostra un messaggio breve e offre di aprire Mail, dove "Default email reader" lo imposta. L'annullamento della conferma di sistema non mostra nulla. | Segnalazione del proprietario (v0.12.0, "The file couldn't be opened."); Gmail web non ha un equivalente (usa il gestore di protocollo del browser); C-407. |

## docs/registro-decisioni.md: Versioni

| 2026-12-13 | **1.50** | Aggiunta DEC-229: app predefinita per la posta, la sandbox lo impedisce; ripiego su Mail. |
