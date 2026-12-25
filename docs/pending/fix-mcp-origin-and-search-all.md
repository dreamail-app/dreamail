# fix/mcp-origin-and-search-all

## docs/piano-sviluppo.md: Stato

| — | `fix/mcp-origin-and-search-all` | — | Unito (livello standard): il server MCP locale rifiuta con 403 ogni richiesta con l'header Origin; la ricerca MCP su Gmail copre tutti gli account, o quello indicato nella chiamata (DEC-302) |

## docs/piano-sviluppo.md: Prove

- ☐ **C-507** Origin sul server MCP (branch `fix/mcp-origin-and-search-all`, DEC-302), con il server acceso in Settings ▸ AI: Claude Code, collegato con il comando mostrato dall'app, elenca gli account come prima; lo stesso vale per un client collegato con `mcp-remote`. La stessa richiesta fatta con `curl`, token giusto e `-H 'Origin: http://localhost:3000'` riceve 403.
- ☐ **C-508** Ricerca MCP su tutti gli account (branch `fix/mcp-origin-and-search-all`, DEC-302), con due account di prova e la finestra sul primo: da un client MCP cercare un messaggio del secondo account più vecchio del periodo sincronizzato: compare. Con `account` uguale al primo account non compare; con un account inesistente la risposta è "Unknown account". Se l'accesso del primo account è scaduto, i risultati del secondo arrivano lo stesso. In Ask AI, con la finestra sul primo account, la ricerca su Gmail resta sul primo.

## CHANGELOG.md: Unreleased

- **Local MCP server closed to web pages.** A request that carries an
  `Origin` header, as every request from a web page does, now gets 403 even
  with the right token. Claude Code, `mcp-remote` and other native clients
  work as before.
- **MCP search covers every account.** When `search_threads` goes to Gmail
  for older mail it now asks every linked account, not only the one shown in
  the window. A client can pass `account` to search just one.

## docs/registro-decisioni.md: Decisioni

| DEC-302 | **Server MCP locale: nessuna pagina web, ricerca su tutti gli account** | **Origin:** la specifica MCP 2026-07-28 (Streamable HTTP, "Security & Endpoint") chiede di validare `Origin` contro il DNS rebinding e di rispondere 403 se non è valido. Nessuna origine è ammessa: l'header presente, con qualsiasi valore (loopback, `null`, vuoto, ripetuto), dà 403 prima di percorso, metodo e token. Solo i browser lo mandano, e su ogni POST; una pagina su un'altra porta di localhost è comunque una pagina web. Claude Code e il `fetch` di Node (usato da `mcp-remote` e dal proxy di MCP Inspector) non lo mandano. Resta esclusa la connessione diretta dal browser di MCP Inspector, che già non funzionava perché il server non risponde al preflight CORS. **Host** non è controllato: ogni POST di un browser ha già `Origin`, e un elenco di host romperebbe chi arriva con un altro nome (per esempio da un container). **Ricerca:** `search_threads` via MCP copre tutti gli account qualunque sia quello mostrato, o solo quello passato in `account`. Ogni account può dare fino a `limit` risultati, poi l'unione è ordinata dal più recente e tagliata a `limit`; un account che fallisce non blocca gli altri. La ricerca dell'app e Ask AI continuano a seguire l'account mostrato nella finestra. |

## docs/registro-decisioni.md: Versioni

| 2026-12-25 | **2.26** | Aggiunta DEC-302: il server MCP locale rifiuta le richieste con Origin e la sua ricerca copre tutti gli account. |
