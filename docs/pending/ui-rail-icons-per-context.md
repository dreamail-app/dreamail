# ui/rail-icons-per-context

## docs/piano-sviluppo.md: Stato

| — | `ui/rail-icons-per-context` | — | Unito (livello a basso rischio): richiesta del proprietario del 19/12/2026, i pulsanti Contatti e Chat della barra degli account compaiono solo dove l'account del contesto li ha collegati (DEC-289). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-491** Pulsanti Contatti e Chat per contesto (branch `ui/rail-icons-per-context`, DEC-289), con due account, uno con Contatti e Chat collegati e uno senza: passa all'account senza collegamenti: nella barra non ci sono i pulsanti Contatti e Chat e le voci Contatti e Chat del menu Vista mancano. Passa all'account collegato: i pulsanti ci sono. In "All accounts" i pulsanti ci sono, e i pannelli elencano solo i contatti e le conversazioni degli account collegati. Con il pannello Contatti (o Chat) aperto nell'account collegato, in Impostazioni → Account scollega Contatti (o Chat): il pannello si chiude e il pulsante sparisce. Un modulo Modifica contatto aperto in quel momento si chiude con il pannello. Lo stesso se disattivi la casella unificata con il pannello aperto in "All accounts" e l'account sullo schermo non ha il collegamento: il pannello si chiude. Un account il cui consenso va rinnovato mantiene il pulsante, e il pannello dice di ricollegarlo. I pannelli non offrono più il primo collegamento "Connect contacts" (si collega in Impostazioni → Account); "Reconnect contacts" per un'autorizzazione scaduta resta.

## CHANGELOG.md: Unreleased

- **Contacts and Chat buttons only where connected.** In the account rail,
  the Contacts and Chat buttons show only for an account that connected
  them (as Gmail's page has no Chat icon with Chat off). "All accounts"
  shows each button if at least one account connected it, and its panel
  lists only those accounts. Connecting stays in Settings → Accounts.

## docs/registro-decisioni.md: Decisioni

| DEC-289 | **Pulsanti Contatti e Chat solo dove l'account li ha collegati** | Richiesta del proprietario del 19/12/2026. I pulsanti Contatti e Chat della barra degli account seguono il contesto sullo schermo: con un solo account compaiono se quell'account ha un'autorizzazione (Contatti collegati o da rinnovare; Chat collegata, da rinnovare, da aggiornare o non disponibile, così il pannello può dire cosa non va); in "All accounts" compaiono se almeno un account li ha collegati e il pannello elenca solo quegli account. Come Gmail web, dove la pagina di un account con Chat spenta non ha l'icona Chat. Collegare resta in Impostazioni → Account: i pannelli non offrono più il primo collegamento, mentre "Reconnect" per un'autorizzazione scaduta resta. Le voci di menu (Vista) e le scorciatoie seguono il pulsante; un pannello aperto in un contesto dove il suo pulsante sparisce (scollegamento in Impostazioni, cambio di contesto) si chiude lì, anche quando un contesto che sparisce (casella unificata disattivata) lo porta sullo schermo; si perde con lui un modulo Modifica contatto aperto. L'interruttore di build (`ChatFeatures.isEnabled`) e la demo restano come prima: la demo mostra entrambi. |

## docs/registro-decisioni.md: Versioni

| 2026-12-19 | **2.11** | Aggiunta DEC-289: Contatti e Chat nella barra solo dove l'account li ha collegati. |
