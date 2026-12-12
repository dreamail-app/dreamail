# feat/block-tracking-pixels

## docs/piano-sviluppo.md: Stato

| — | `feat/block-tracking-pixels` | — | Unito (livello standard): i pixel di tracciamento vengono tolti dal messaggio e mai scaricati, con qualsiasi impostazione delle immagini remote; nota "Tracking pixels blocked (N)" nell'intestazione; interruttore "Block tracking pixels", attivo per impostazione predefinita (DEC-220). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-383** Newsletter vera (branch `feat/block-tracking-pixels`, DEC-220): aprendo una newsletter Mailchimp, SendGrid o HubSpot con le immagini su Always, le immagini normali (logo, immagine principale) si vedono, l'impaginazione non cambia e accanto a "to me" compare l'occhio barrato con il numero di pixel; il suggerimento dice "Tracking pixels blocked (N)".
- ☐ **C-384** Nessuna richiesta (branch `feat/block-tracking-pixels`): con Little Snitch (o un proxy come Proxyman) che registra le connessioni di DreaMail, aprendo la stessa newsletter nessuna richiesta parte verso l'indirizzo del pixel (es. `list-manage.com/track/open.php`), né dalla vista del messaggio né dal client delle immagini di DreaMail; con "Block tracking pixels" spento la richiesta riparte.
- ☐ **C-385** Interruttore (branch `feat/block-tracking-pixels`): in Settings → Appearance "Block tracking pixels" è attivo su un'installazione nuova; spegnendolo, le conversazioni aperte dopo non mostrano più la nota e caricano il pixel come prima; riaccendendolo il pixel torna escluso. Le immagini `cid:` (firma con logo) restano sempre.

## CHANGELOG.md: Unreleased

- **Tracking pixels blocked.** Tiny or hidden images, and images from
  known open-tracking addresses, are removed from a message before it is
  shown and are never fetched, whatever the remote image setting. Normal
  images still load as before. An open message shows how many were
  removed (an eye with a slash next to "to me"). On by default; turn it
  off in Settings → Appearance → "Block tracking pixels". The known
  addresses come from MailTrackerBlocker's list (BSD-3-Clause), shipped
  with the app and never downloaded.

## docs/registro-decisioni.md: Decisioni

| DEC-220 | **Pixel di tracciamento bloccati, attivo per impostazione predefinita** | Un `<img>` che contatterebbe un server (`https:`, `http:`, `//` in `src` o `srcset`) è un pixel se è dichiarato di 0 o 1 px in larghezza o altezza (attributo o stile in linea), se è nascosto (`hidden`, `display:none`, `visibility:hidden`, `opacity:0`, `max-height:0`, `max-width:0`) o se il suo indirizzo corrisponde all'elenco di MailTrackerBlocker (BSD-3-Clause, commit `7463682`, incluso nell'app con la licenza, mai scaricato in esecuzione) o a poche regole di DreaMail. Le immagini `cid:` e `data:` non contattano nessuno e restano sempre. Il pixel viene tolto intero dal documento caricato nella vista del messaggio e dal corpo da cui il client delle immagini di DreaMail sceglie cosa scaricare, con ogni scelta di "Load remote images" (anche dopo "Load images"): nessuna richiesta parte. Nell'intestazione del messaggio aperto un occhio barrato con il numero, con suggerimento e etichetta di accessibilità "Tracking pixels blocked (N)" (Gmail non lo fa: fa passare le immagini dal suo proxy). Il conteggio è locale, non viene registrato né inviato. Interruttore "Block tracking pixels" sotto le immagini remote in Settings → Appearance, attivo per impostazione predefinita; vale per le conversazioni aperte dopo il cambio. L'elenco di Ugly Email è stato escluso: il suo repository non ha licenza. DEC-033 resta: le immagini remote si caricano ancora all'apertura, ma il costo accettato si riduce, perché i pixel di apertura dei mittenti più comuni e quelli minuscoli o nascosti non partono più; resta per le immagini visibili, che un mittente può comunque usare per sapere dell'apertura. | Protegge dalla maggior parte del tracciamento delle aperture senza togliere le immagini che servono; un elenco con licenza permissiva evita di copiare quello di MailVault, che non ne ha. |

## docs/registro-decisioni.md: Versioni

| 2026-12-12 | **1.41** | Aggiunta DEC-220: pixel di tracciamento bloccati, attivo per impostazione predefinita; riduce il costo accettato di DEC-033. |
