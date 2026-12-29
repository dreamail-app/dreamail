# fix/sync-own-limits

## docs/piano-sviluppo.md: Stato

| — | `fix/sync-own-limits` | — | Unito (livello standard): se tutti i messaggi nuovi di un passaggio (almeno tre) superano i limiti di lettura di DreaMail (DEC-200), la sincronizzazione li salta e va avanti. Vale anche per un solo messaggio annidato oltre i 255 livelli, che il decodificatore JSON non legge, e nella posta più vecchia caricata scorrendo: lì manca solo quel messaggio, non la conversazione. Prima li scambiava per un errore dell'intero account e ripeteva lo stesso passaggio finché non arrivava un altro messaggio. I messaggi nuovi saltati restano contati nella riga di stato e vengono ritentati. |

## CHANGELOG.md: Unreleased

- **Sync no longer repeats when every new message is too large to read.** Three
  or more new messages over DreaMail's own reading limits, and nothing else,
  looked like a failure of the whole account, so the same sync ran again until
  other mail arrived. One message with parts nested very deeply did the same on
  its own. They are now skipped, as other unreadable messages already were, and
  older mail keeps loading, without that message only.
