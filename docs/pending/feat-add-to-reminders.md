# feat/add-to-reminders

## docs/piano-sviluppo.md: Stato

| — | `feat/add-to-reminders` | — | Unito (livello standard): "Add to Reminders", come "Add to Tasks" di Gmail: pulsante nella barra della conversazione, voce "Add to Reminders…" (con scadenza) nel menu More e in quello della selezione multipla, `⇧T`; promemoria nell'elenco predefinito di Promemoria con collegamento `dreamail://` alla conversazione, avviso con Undo (DEC-224). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-397** Promemoria vero (branch `feat/add-to-reminders`, DEC-224): con un account vero, `⇧T` su una conversazione chiede l'accesso a Promemoria la prima volta; concesso, compare "Added to Reminders" e il promemoria è nell'elenco predefinito di Promemoria sul Mac e, via iCloud, sull'iPhone, con l'oggetto come titolo; le note hanno mittente e anteprima solo se l'account ha "Show sender and subject in notifications", altrimenti solo il collegamento. Undo lo cancella da entrambi. More ▸ "Add to Reminders…" apre il selettore delle date: una proposta (es. Tomorrow) o una data scritta mettono data, ora e avviso; "No date" nessuna scadenza.
- ☐ **C-398** Collegamento e accesso negato (branch `feat/add-to-reminders`): sul Mac, il collegamento nelle note (o nel campo URL) del promemoria apre la conversazione in DreaMail. Con l'accesso negato in Impostazioni di Sistema ▸ Privacy e sicurezza ▸ Promemoria, `⇧T` mostra "DreaMail can't add reminders" e "Open System Settings" apre quel pannello.

## CHANGELOG.md: Unreleased

- **Add to Reminders.** As Gmail's "Add to Tasks", a conversation becomes a
  reminder in Apple's Reminders: the toolbar button, `⇧T`, or More ▸ Add to
  Reminders… with a due date (the snooze presets, a typed date, or none). It
  goes to your default list with the subject as its title and a link that
  opens the conversation in DreaMail; sender and preview are added only
  for accounts that show them in notifications. Works on several selected
  conversations too, and Undo deletes the reminder. DreaMail asks for
  access to Reminders the first time.

## docs/registro-decisioni.md: Decisioni

| DEC-224 | **Add to Reminders, come "Add to Tasks" di Gmail** | Come "Add to Tasks" di Gmail web (pulsante, `⇧T`), ma verso Promemoria di Apple tramite EventKit, scelta del proprietario: nessun nuovo ambito Google da verificare (#327). Accesso completo a Promemoria chiesto al primo uso (`NSRemindersFullAccessUsageDescription`; nella sandbox serve `com.apple.security.personal-information.calendars`, aggiunto a entrambi i file di entitlement). Un promemoria per conversazione nell'elenco predefinito: titolo l'oggetto; note con mittente e anteprima (al massimo 200 caratteri, mai per una conversazione cifrata) solo se l'account ha "Show sender and subject in notifications" (DEC-014, DEC-056), poi il collegamento `dreamail://thread/…` (anche nel campo URL), che Promemoria rende cliccabile. Scadenza facoltativa come nel pannello Tasks di Gmail: nessuna con il pulsante e `⇧T`; la voce "Add to Reminders…" del menu More apre il selettore delle date di Snooze (proposte, data scritta, oppure "No date"), e una data mette giorno, ora e avviso. Una voce semplice e non un sottomenu: macOS non disegna l'icona di un sottomenu nel menu More. `⇧T` agisce sulle conversazioni selezionate, altrimenti su quella attiva; il menu More della selezione multipla ha la stessa voce. Avviso "Added to Reminders" con Undo, che cancella i promemoria creati; se uno fallisce, quelli già creati vengono tolti. Accesso negato: avviso con il pulsante per Impostazioni di Sistema ▸ Privacy e sicurezza ▸ Promemoria. Nella posta dimostrativa e nei test i promemoria restano in memoria: nessuna richiesta di accesso, mai i promemoria veri. | Lo stesso gesto di Gmail senza allargare l'accesso a Google; il testo che lascia l'app (verso iCloud) segue la stessa regola di riservatezza delle notifiche. |

## docs/registro-decisioni.md: Versioni

| 2026-12-12 | **1.45** | Aggiunta DEC-224: Add to Reminders, come "Add to Tasks" di Gmail, verso Promemoria di Apple. |
