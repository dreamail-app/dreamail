# fix/body-regex-freeze

## docs/piano-sviluppo.md: Stato

| — | `fix/body-regex-freeze` | — | Unito (livello standard): un messaggio costruito apposta non blocca più l'app. Le ricerche nel corpo di un messaggio (testo e HTML, citazioni, immagini nel testo, esportazione, risposta e inoltro) impiegano un tempo proporzionale alla lunghezza, non più al suo quadrato. Il risultato sulla posta normale non cambia. Prove: C-551. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-551** Lettura, risposta e inoltro dopo la revisione delle ricerche nel corpo (branch `fix/body-regex-freeze`): aprire una newsletter con immagini, una conversazione lunga con citazioni di Gmail, Outlook e Apple Mail e un messaggio con immagini nel testo. Anteprime nell'elenco, testo citato nascosto e immagini sono come prima. Rispondere e inoltrare uno di questi messaggi a un proprio account di prova: citazione, collegamenti e immagini arrivano come prima. Esportare la conversazione: testo e collegamenti sono leggibili.

## CHANGELOG.md: Unreleased

- **A crafted message can no longer freeze the app.** Some malformed messages
  could keep DreaMail busy for minutes. It now reads, quotes and exports them
  at normal speed; ordinary mail looks the same.
