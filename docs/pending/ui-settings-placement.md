# ui/settings-placement

## docs/piano-sviluppo.md: Stato

| — | `ui/settings-placement` | — | Unito (livello a basso rischio): ogni opzione di Appearance è al posto giusto, DEC-265. Restano in Appearance solo tema, barra degli account, colore, apertura delle conversazioni, Priority, VIP, densità, marcatori di importanza, testo e barra di Compose; il resto è in General. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-452** Posto delle opzioni (branch `ui/settings-placement`, DEC-265): apri ogni pannello di Impostazioni e trova ogni opzione spostata. In General: Notifications (stile, "Send test notification", codici, suono Chat), Dock badge, Menu bar, Remote images, Block tracking pixels, Show sender logos, Google Chat (link previews), Send and Archive, personal level indicators, Greeting, Spelling and grammar, Downloads, Settings file. In Appearance restano: Theme, rail, unified inbox, accent, Opening a conversation, Mark as read, Priority, VIP, List density, importance markers, Sidebar density, Text size, Compose toolbar. Nulla è cambiato nel comportamento: i valori scelti prima restano, "Send test notification" mostra ancora la pillola, il suono Chat suona dall'anteprima. C-221, C-322, C-385, C-403 e C-450: quelle opzioni ora sono in General ▸ Notifications o in General ▸ Remote images.

## CHANGELOG.md: Unreleased

- **Settings: each option in its place.** Settings → Appearance now keeps
  only what changes how DreaMail looks. Notifications (style, test button,
  sign-in codes, the Chat sound), Dock badge, Menu bar, Remote images,
  tracking pixels, sender logos, Chat link previews, personal level
  indicators, Greeting suggestions, Spelling and grammar and Downloads moved
  to General, as in Gmail web where Gmail has the option. No setting changed its value.

## docs/registro-decisioni.md: Decisioni

| DEC-265 | **Impostazioni: ogni opzione nel suo pannello** | Appearance contiene solo ciò che cambia l'aspetto: tema, barra degli account, colore, apertura delle conversazioni, "Mark as read", Priority e VIP (come "Inbox type" nelle impostazioni rapide di Gmail), densità, marcatori di importanza, dimensione del testo, barra di Compose. In General, come Gmail web: immagini remote e tracker ("Images"), indicatori di livello personale, suggerimenti di saluto (Smart Compose), ortografia e grammatica, notifiche sul desktop con il loro suono. Dove Gmail non ha un equivalente, per soggetto: suono di Chat accanto alle notifiche; Dock badge e barra dei menu con le notifiche; anteprime dei link di Chat e loghi dei mittenti con le immagini; Downloads in General. Nessun pannello nuovo. Solo la posizione cambia: comportamento, chiavi, valori predefiniti, identificatori e file delle impostazioni (DEC-243) restano. |

## docs/registro-decisioni.md: Versioni

| 2026-12-16 | **1.87** | Aggiunta DEC-265: posto delle opzioni nei pannelli delle Impostazioni. |
