# feat/external-recipient-warning

## docs/piano-sviluppo.md: Stato

| — | `feat/external-recipient-warning` | — | Unito (livello basso rischio): negli account Google Workspace la composizione segna i destinatari fuori dall'organizzazione, come Gmail: chip arancione con icona e un'unica avvertenza sopra i destinatari ("<indirizzo> is outside your organization", "N recipients are outside your organization"). Solo avviso, mai blocco né conferma all'invio. Account personali invariati (DEC-256, #541). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-445** Avviso destinatari esterni (branch `feat/external-recipient-warning`, DEC-256): serve un account Google Workspace, che il proprietario non ha; la UI è coperta dalla demo (`ComposeExternalRecipientUITests`). Chi ha un account Workspace: scrivere un messaggio nuovo, aggiungere un destinatario dello stesso dominio (nessun avviso), poi uno di un altro dominio (chip arancione con icona e avviso sopra A), poi un secondo (conteggio); un indirizzo di un alias "Send mail as" verificato di un altro dominio non deve avvisare; con un account @gmail.com non cambia nulla; l'invio resta sempre possibile.

## CHANGELOG.md: Unreleased

- **External recipient warning for Google Workspace accounts.** As in Gmail,
  recipients outside your organization get an orange chip with an icon, and
  one line above the recipients says so ("ada@example.org is outside your
  organization", or "2 recipients are outside your organization"). It is only
  a warning: Send is never blocked. Personal Gmail accounts are unchanged.

## docs/registro-decisioni.md: Decisioni

| DEC-256 | **Compose: avviso sui destinatari esterni negli account Workspace, come Gmail** | Issue #541. Account Workspace = indirizzo non @gmail.com / @googlemail.com (l'`hd` del token non è salvato e servirebbe una migrazione: non usato; nessuno scope nuovo). Interni = il dominio dell'account più i domini degli alias "Send mail as" già scaricati; confronto senza maiuscole e con IDN normalizzato (Unicode e punycode uguali). Un sottodominio è esterno: la guida di Google parla solo di domini secondari e alias di dominio dell'organizzazione, non di sottodomini. Chip esterno: arancione con icona (non solo colore), chiaro e scuro; un'unica riga sopra i destinatari con l'indirizzo, o il numero se più di uno (testo preso dall'issue, non verificato su un account Workspace). Mai un blocco né una conferma all'invio. Limiti: l'impostazione dell'amministratore non è leggibile dall'API, quindi l'avviso c'è per ogni account Workspace; i domini secondari che DreaMail non vede sono esterni; Gmail non avvisa per chi è in Directory o Contatti, DreaMail sì. Nella demo l'account è personale, salvo `DREAMAIL_DEMO_WORKSPACE=1` nei test UI. |

## docs/registro-decisioni.md: Versioni

| 2026-12-15 | **1.78** | Aggiunta DEC-256: avviso sui destinatari esterni negli account Google Workspace, come Gmail. |
