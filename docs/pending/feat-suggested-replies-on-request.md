# feat/suggested-replies-on-request

## docs/piano-sviluppo.md: Stato

| — | `feat/suggested-replies-on-request` | — | Unito (livello standard): risposte suggerite solo su richiesta, con il pulsante "Suggest replies" nella risposta vuota; automatiche solo per scelta, con "Suggest replies automatically when you reply" spento per difetto (#694, DEC-328). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-553** Risposte suggerite su richiesta (branch `feat/suggested-replies-on-request`, #694, DEC-328), con AI accesa e un modello per Triage: (1) apri una risposta: accanto a "…" c'è "Suggest replies", nessun suggerimento arriva da solo e il consumo in "Usage (30 days)" non cambia; (2) premilo: arrivano fino a tre proposte e il pulsante sparisce; "Hide" lo riporta, e così scegliere una proposta e poi cancellare il testo; (3) scrivendo il pulsante sparisce; in un inoltro, in un messaggio nuovo e mentre "Help me write" scrive non c'è; (4) con un account su "Sign and encrypt" premi il pulsante appena la risposta si apre: le proposte non arrivano e il pulsante sparisce quando Encrypt si accende; (5) in Settings → AI accendi "Suggest replies automatically when you reply": le proposte arrivano da sole, senza pulsante.

## CHANGELOG.md: Unreleased

- **Suggested replies when you ask for them.** An empty reply now has a
  "Suggest replies" button, and nothing is sent to an AI model until you press
  it. To get suggestions at every reply as before, turn on Settings → AI →
  "Suggest replies automatically when you reply": it is off by default, also
  if the older setting was on (#694).

## docs/registro-decisioni.md: Decisioni

| DEC-328 | **Risposte suggerite su richiesta; automatiche solo per scelta** | Richiesta del proprietario (#694). Prima ogni risposta aperta mandava da sola il messaggio e parte della conversazione al modello di Triage, che può essere ospitato. Ora la risposta ha il pulsante "Suggest replies", sulla riga di "…", solo finché il suo testo è vuoto e nei casi in cui i suggerimenti sono possibili (risposta e non inoltro, strumento AI visibile, Encrypt spento); fino alla pressione non si costruisce nessuna richiesta. L'impostazione diventa "Suggest replies automatically when you reply", **spenta per difetto** come i suggerimenti di scrittura (DEC-149): accesa, i suggerimenti partono da soli come prima e il pulsante non c'è. La chiave è nuova (`ai.suggestRepliesAutomatically`) e il valore della vecchia non si legge: era accesa per difetto, quindi raramente una scelta. Il backup delle impostazioni porta la chiave nuova; quella vecchia in un file già salvato conta tra le voci saltate. Il pulsante e "Suggest again" seguono la stessa strada dell'avvio automatico: aspettano la ricerca della chiave OpenPGP del mittente (DEC-106), e intanto si vedono la striscia "Suggested replies" con l'indicatore di attività e i segnaposto; se Encrypt si accende, o se nel frattempo si scrive, la richiesta cade senza inviare nulla. In una risposta a un messaggio cifrato, o che contiene testo decifrato, i suggerimenti non ci sono mai, né col pulsante né automatici, anche se Encrypt è stato spento a mano: prima, cambiando mittente, potevano partire. Il pulsante non c'è mentre "Help me write" scrive. L'importazione delle impostazioni nomina sempre questa voce e "Writing suggestions" quando cambiano. Ai modelli ospitati resta nascosto quanto dice DEC-300. |

## docs/registro-decisioni.md: Versioni

| 2026-12-30 | **2.51** | Aggiunta DEC-328: risposte suggerite su richiesta, automatiche solo per scelta. |
