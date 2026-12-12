# feat/deceptive-link-warnings

## docs/piano-sviluppo.md: Stato

| — | `feat/deceptive-link-warnings` | — | Unito (livello standard): avvisi per i link ingannevoli (conferma "This link looks suspicious" al clic, triangolo nella pillola del link) e per i mittenti che si spacciano per altri (banner giallo "Be careful with this message" con "Looks safe"), come Gmail web (DEC-219). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-380** Link ingannevole (branch `feat/deceptive-link-warnings`, DEC-219): in un messaggio vero con un link il cui testo è un indirizzo web di un sito e la cui destinazione è un altro sito, passando sopra al link la pillola in basso mostra il triangolo arancione e il dominio vero; al clic compare "This link looks suspicious" con il dominio vero in grassetto; "Go back" non apre nulla, "Open anyway" apre il browser. Un link "Click here" o un link a un sottodominio dello stesso sito si apre senza conferma.
- ☐ **C-381** Banner del mittente (branch `feat/deceptive-link-warnings`): un messaggio con nome visualizzato `"qualcuno@altrodominio.example" <x@mittente.example>` mostra sopra il corpo il banner giallo "Be careful with this message"; "Looks safe" lo toglie, e non torna riaprendo un altro messaggio dello stesso mittente né dopo il riavvio. La posta inviata da un proprio indirizzo non lo mostra mai.
- ☐ **C-382** Reply-To e DMARC (branch `feat/deceptive-link-warnings`): un messaggio con Reply-To su un altro dominio mostra il banner solo se Gmail ha scritto `dmarc=fail` nell'Authentication-Results (visibile in "Show original"); con `dmarc=pass` nessun banner. Con VoiceOver il banner e la conferma del link si leggono per intero.

## CHANGELOG.md: Unreleased

- **Warnings for deceptive links and impersonating senders, as in Gmail.**
  A link whose text is a web address on one site but which goes to another
  asks first ("This link looks suspicious", the real destination in bold,
  Go back or Open anyway); the link pill under the pointer marks it with a
  warning sign. A message whose sender name holds another site's address,
  or that failed Gmail's sender check and sends replies to another domain,
  shows a yellow "Be careful with this message" banner; "Looks safe" stops
  it for that sender. Everything is decided on the Mac, with no network.

## docs/registro-decisioni.md: Decisioni

| DEC-219 | **Avvisi di link ingannevoli e di mittenti che si spacciano per altri, come Gmail web** | Link: ingannevole quando il testo visibile è tutto un indirizzo web (con `http(s)://` o `www.`) o un dominio nudo (TLD alfabetico, non un'estensione di file) e il dominio registrabile della destinazione `http(s)` è diverso; un testo come "Click here", un indirizzo e-mail o una destinazione `mailto:` non lo sono mai. Il dominio registrabile è quello di `ListUnsubscribe.registrableDomain` (ultime due etichette, tre sotto `co.uk`, `com.au` e simili), senza Public Suffix List; gli host sono confrontati in ASCII (punycode), con percent-encoding, credenziali, porta e punto finale tolti. Al clic su un tale link compare una conferma come la pagina di avviso di Gmail web ("This link looks suspicious", il dominio vero in grassetto, in punycode quando le etichette mescolano alfabeti), "Go back" predefinito e "Open anyway"; la pillola del link mostra un triangolo e VoiceOver legge "Suspicious link". Assunzione: Gmail web mostra una propria pagina; la formulazione la segue nel senso. Mittente: banner giallo "Be careful with this message" sopra il messaggio per (a) un nome visualizzato che contiene un indirizzo di un altro dominio registrabile rispetto al From, anche per mittenti autenticati, o (b) un Reply-To su un altro dominio registrabile solo quando il verdetto DMARC di Gmail è un fallimento (DMARC fallisce quando né SPF né DKIM sono allineati al From; verdetto assente = nessun avviso). Mai per i propri indirizzi né nel Cestino. "Looks safe" lo toglie per quel mittente, salvato nelle preferenze (`impersonationLooksSafeSenders`); nella posta fittizia solo per la sessione. Il dominio simile a quello di un contatto (c) non è controllato: servirebbero una tabella di caratteri confondibili e una regola di distanza i cui falsi allarmi sui domini fratelli insegnerebbero a ignorare il banner. Nessuna rete, nessuna dipendenza. | Il comportamento di Gmail web, con segnali prudenti: un avviso che scatta spesso a torto non protegge. I newsletter che mostrano il proprio dominio ma passano da un dominio di tracciamento chiedono conferma: è il prezzo del controllo locale. |

## docs/registro-decisioni.md: Versioni

| 2026-12-12 | **1.40** | Aggiunta DEC-219: avvisi di link ingannevoli e di mittenti che si spacciano per altri, come Gmail web. |
