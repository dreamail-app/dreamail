# fix/mcp-origin-and-search-all

## docs/piano-sviluppo.md: Stato

| — | `fix/mcp-origin-and-search-all` | — | Unito (livello standard): il server MCP locale rifiuta con 403 ogni richiesta con l'header Origin; la ricerca MCP su Gmail copre tutti gli account, o quello indicato nella chiamata (DEC-302) |

## docs/piano-sviluppo.md: Prove

- ☐ **C-507** Origin sul server MCP (branch `fix/mcp-origin-and-search-all`, DEC-302), con il server acceso in Settings ▸ AI: Claude Code, collegato con il comando mostrato dall'app, elenca gli account come prima; lo stesso vale per un client collegato con `mcp-remote`. La stessa richiesta fatta con `curl`, token giusto e `-H 'Origin: http://localhost:3000'` riceve 403.
- ☐ **C-508** Ricerca MCP su tutti gli account (branch `fix/mcp-origin-and-search-all`, DEC-302), con due account di prova e la finestra sul primo: da un client MCP cercare un messaggio del secondo account più vecchio del periodo sincronizzato: compare, anche quando il primo account ha già un risultato locale per la stessa ricerca (caso misto: compaiono entrambi, dal più recente). Con `account` uguale al primo account non compare; con quello del secondo, scritto in maiuscolo, compare; con `account` uguale a un account che ha già qualche risultato locale compaiono anche i suoi messaggi più vecchi, compresi quelli che contengono la parola solo nel testo; con un account inesistente la risposta è "Unknown account". Se l'accesso del primo account è scaduto, i risultati del secondo arrivano lo stesso. In Ask AI, con la finestra sul primo account, la ricerca su Gmail resta sul primo.

## CHANGELOG.md: Unreleased

- **Local MCP server closed to web pages.** A request that carries an
  `Origin` header, as every POST from a web page does, now gets 403 even
  with the right token. Clients that do not send it, such as Claude Code,
  work as before.
- **MCP search covers every account.** `search_threads` now asks Gmail for
  older mail in every linked account that has no match on this Mac. Before,
  it asked only the account shown in the window, and only when no account had
  a match. A client can pass `account` to search just one, and Gmail is
  then asked whenever its matches on this Mac do not fill the page.

## docs/registro-decisioni.md: Decisioni

| DEC-302 | **Server MCP locale: nessuna pagina web, ricerca su tutti gli account** | **Origin:** la specifica MCP 2026-07-28 (Streamable HTTP, "Security & Endpoint") chiede di validare `Origin` contro il DNS rebinding e di rispondere 403 se non è valido. Nessuna origine è ammessa: l'header presente, con qualsiasi valore (loopback, `null`, vuoto, ripetuto), dà 403 prima di percorso, metodo e token. I browser lo mandano su ogni POST; una pagina su un'altra porta di localhost è comunque una pagina web. Claude Code e il `fetch` di Node non lo mandano e il proxy di MCP Inspector non lo inoltra; un client nativo che lo mandasse sarebbe rifiutato anche lui. Resta esclusa la connessione diretta dal browser di MCP Inspector, che già non funzionava perché il server non risponde al preflight CORS. **Host** non è controllato: ogni POST di un browser ha già `Origin`, e un elenco di host romperebbe chi arriva con un altro nome (per esempio da un container). **Ricerca:** `search_threads` via MCP copre tutti gli account qualunque sia quello mostrato, o solo quello passato in `account`. Alla prima pagina Gmail è interrogato per ogni account senza risultati locali, tutti insieme: un risultato locale in un account non nasconde la posta più vecchia degli altri. Un account indicato in `account` è interrogato ogni volta che i suoi risultati locali non riempiono la pagina, perché una ricerca precedente può averne indicizzato solo una parte. Dopo lo scaricamento la ricerca locale si ripete e le sue righe restano tutte, perché la pagina 2 salta `limit` righe dell'indice locale; i risultati di Gmail che l'indice non trova (solo nel testo del messaggio) occupano i posti rimasti, e la pagina va dal più recente. Un account che fallisce non blocca gli altri. Restano due limiti senza `account`: di un account con qualche risultato locale non si cerca la posta più vecchia, e se i risultati locali riempiono la pagina quelli trovati da Gmail solo nel testo restano fuori. Per averli si passa `account`, con un `limit` più alto se anche i suoi risultati locali riempiono la pagina. La ricerca dell'app e Ask AI continuano a seguire l'account mostrato nella finestra. |

## docs/registro-decisioni.md: Versioni

| 2026-12-25 | **2.26** | Aggiunta DEC-302: il server MCP locale rifiuta le richieste con Origin e la sua ricerca copre tutti gli account. |
