# perf/list-page-50

## docs/piano-sviluppo.md: Stato

| — | `perf/list-page-50` | — | Unito (livello standard): la lista carica 50 conversazioni alla volta, come Gmail web, invece di 100. Misurato il 1/1/2027 sul database demo ampliato (mediane di 8 avvii per versione, alternati): dall'avvio al primo fotogramma con le righe da 1858 a 1650 ms, dalla pubblicazione della lista a quel fotogramma da 882 a 667 ms. Le altre si caricano scorrendo, e ora anche arrivando all'ultima riga con la tastiera, con "Next" o archiviando. Resta a 100 ciò che cerca tra le righe più recenti: i VIP in Priority, la conversazione ripresa al cambio di account, le liste non raggruppate per data. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-575** Lista a 50 conversazioni (branch `perf/list-page-50`, DEC-343), con più di 100 conversazioni nella Posta in arrivo: all'avvio la lista si vede piena; scorrendo fino in fondo le altre compaiono da sole. Con la finestra a tutta altezza, densità Compact e testo "Smallest" la lista arriva in fondo alla finestra senza clic. Tenere premuto `j` dall'alto: la selezione supera la cinquantesima riga. Aprire una conversazione a tutta finestra e andare avanti con "Next" oltre la cinquantesima. Una conversazione di un VIP tra la 51ª e la 100ª riga è in Priority appena si apre la Posta in arrivo. Raggruppare per "Unread": le non lette tra le prime 100 sono in alto. Selezionare una conversazione oltre la cinquantesima riga, cambiare account e tornare: è ancora selezionata e in vista. Casella di selezione: "All N conversations on this page are selected", dove N sono le righe caricate (50 più quelle in Priority, poi le pagine seguenti), con il link a tutte. Aprire da una notifica o dalla barra dei menu una conversazione di un altro account tra la 51ª e la 100ª riga: resta aperta anche dopo la sincronizzazione. Lo stesso aprendo da una risposta di Ask AI una conversazione tra la 51ª e la 100ª riga.

## CHANGELOG.md: Unreleased

- **Shorter first page in the conversation list.** The list loads 50
  conversations at a time, as Gmail does, instead of 100; older ones load as
  you scroll. Moving to the last one with the keyboard or the Next button
  loads more too. "Select all" checks the loaded conversations, then offers
  all of them, as before.

## docs/registro-decisioni.md: Decisioni

| DEC-343 | **Lista a pagine di 50 conversazioni, come Gmail web** (modifica DEC-262: la "pagina" parte da 50 righe, non 100) | **Perché:** il primo fotogramma costa per riga (circa 7 ms), la lettura dal database no (3-6 ms per 100 righe). Misura del 1/1/2027, database demo ampliato, mediane di 8 avvii: dalla pubblicazione della lista al primo fotogramma 882 ms con pagine di 100 e 667 con 50; dall'avvio 1858 e 1650 ms; pagina seguente, dallo scorrimento alle righe, 306 e 253 ms. **Cosa:** primo caricamento e pagine successive di 50 (`ThreadListPaging.pageSize`), il predefinito di Gmail web; la ricerca resta a 300. La lettura arriva comunque a 100 righe (`lookupDepth`) e ne mostra 50: un VIP tra le prime 100 resta in Priority, e la pagina si allunga a 100 righe quando la conversazione da riprendere (cambio di account) o quella aperta è tra la 51ª e la 100ª. Le liste non raggruppate per data e la vista Labels mostrano 100 righe, perché le loro sezioni si formano dalle righe caricate. **Fine della lista:** l'ultima riga raggiunta con la tastiera, "Next" o dopo un'archiviazione carica la pagina seguente dalla cache, anche con la conversazione a tutta finestra. **Conseguenze accettate:** la casella di selezione e ⌘A spuntano le righe caricate (50 più quelle in Priority, poi le pagine seguenti) e il banner "All N conversations on this page" ne dà il numero e offre tutte; Star e Snooze agiscono solo su quelle; con una conversazione aperta tra la 51ª e la 100ª riga ogni ricarica ne mostra 100, e la lista torna a 50 solo quando cambia (vista, account, ricerca o filtri); il comando per ordinare la posta con l'AI lavora sulle righe caricate. |

## docs/registro-decisioni.md: Versioni

| 2027-01-01 | **2.66** | Aggiunta DEC-343 (modifica DEC-262): la lista carica 50 conversazioni alla volta, come Gmail web. |
