# feat/chat-reddit-previews

## docs/piano-sviluppo.md: Stato

| — | `feat/chat-reddit-previews` | — | Unito (livello standard): in Google Chat un link a un post di Reddit aveva una scheda con la sola scritta "Reddit", perché la pagina senza script non contiene altro. Ora la scheda ha il titolo del post e "u/<autore> in r/<comunità>", dalla risposta oEmbed di Reddit; vale anche per i link di condivisione `/r/<comunità>/s/<token>`. Un link a una comunità, a un profilo o a un post che Reddit non descrive non ha scheda. La migrazione v113 toglie le schede di Reddit salvate (DEC-336). Test unitari in `ChatLinkPreviewTests`. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-562** Anteprima dei post di Reddit in Google Chat (branch `feat/chat-reddit-previews`, DEC-336): in una chat di prova manda un messaggio con solo il link a un post pubblico, prima nella forma `https://www.reddit.com/r/<comunità>/comments/<id>/<titolo>/`, poi come link di condivisione dell'app di Reddit (`https://www.reddit.com/r/<comunità>/s/<token>`). Atteso: sotto ognuno una scheda con "reddit.com · Reddit", il titolo del post e "u/<autore> in r/<comunità>", senza immagine; un clic apre il post nel browser. Un link a una comunità, a un profilo o a un post inesistente non ha scheda. Un link di Reddit che prima mostrava solo "Reddit" ora ha la scheda completa o nessuna. Un link a YouTube e uno a un altro sito hanno la scheda di prima.

## CHANGELOG.md: Unreleased

- **Reddit links in Google Chat show the post.** A message with a link to a
  Reddit post, also a share link from the Reddit app, now has a card with the
  post's title, author and community; it used to say only "Reddit". Links to a
  community or a profile, and posts Reddit does not describe, have no card.

## docs/registro-decisioni.md: Decisioni

| DEC-336 | **Google Chat: anteprima dei post di Reddit dalla risposta oEmbed** (applica DEC-147, come DEC-280) | La pagina di un post di Reddit, chiesta senza script, è quasi vuota: `<title>Reddit</title>` e nessun tag `og:`. I crawler noti ricevono i tag, ma DreaMail non si finge uno di loro: resta lo User-Agent di DEC-147. Si chiede invece l'oEmbed di Reddit: `GET https://www.reddit.com/oembed?url=https%3A%2F%2Fwww.reddit.com%2Fr%2F<comunità>%2Fcomments%2F<id>%2F`, un JSON di circa 1 KB; il titolo nell'indirizzo non serve. Host riconosciuti, esatti: `reddit.com`, `www.`, `old.`, `new.`, `m.reddit.com` e `redd.it`; un host simile resta sulla strada delle pagine. Comunità (`[A-Za-z0-9_]`, da 2 a 22 caratteri) e id (`[a-z0-9]`, al massimo 10) si controllano qui e l'URL oEmbed si costruisce solo da questi, mai dal testo del messaggio né dai parametri. Un link di condivisione `/r/<comunità>/s/<token>` è rifiutato dall'oEmbed (400): si segue prima, senza i suoi parametri e senza leggere la pagina, solo per sapere dove arriva; dall'indirizzo finale, se è ancora un post su quegli host, si prendono comunità e id, e i parametri di tracciamento aggiunti da Reddit non passano all'oEmbed. Sono tre richieste (link, pagina del post, oEmbed). Stesse regole di DEC-280: `RemoteImageFetcher.download`, nessun cookie, risposta oltre 16 KB rifiutata, tipi controllati, testo ripulito e troncato. Scheda: `title`, sotto "u/<`author_name`> in r/<comunità>", sito "Reddit" accanto all'host del link, nessuna immagine; il campo `html` non si usa. Una scheda con la sola scritta "Reddit" non aiuta nessuno: un link a una comunità, a un profilo, a `redd.it` o a un'altra pagina di Reddit non ha scheda e non fa richieste; un post che l'oEmbed rifiuta (4xx) non ha scheda, ricordato per 7 giorni; 429 e 5xx non si salvano. Limiti: `redd.it/<id>` non ha scheda, perché né l'indirizzo né quello a cui arriva (`/comments/<id>`) dicono la comunità, e l'oEmbed rifiuta un indirizzo senza (400); non l'hanno neanche i post sui profili (`/user/<nome>/comments/…`), che non stanno in una comunità; la comunità mostrata è quella scritta nel link, perché Reddit risponde anche se non è quella del post. La migrazione v113 cancella una volta le righe salvate dei link di Reddit (con la scheda "Reddit" o senza), che si richiedono quando il messaggio si mostra. |

## docs/registro-decisioni.md: Versioni

| 2026-12-31 | **2.59** | Aggiunta DEC-336: anteprima dei post di Reddit in Google Chat dalla risposta oEmbed (applica DEC-147 e DEC-280). |
