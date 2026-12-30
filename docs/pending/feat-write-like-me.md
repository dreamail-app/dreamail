# feat/write-like-me

## docs/piano-sviluppo.md: Stato

| — | `feat/write-like-me` | — | Unito (livello standard): AI scrive nello stile dell'utente; un modello ospitato riceve solo una descrizione delle abitudini di scrittura, mai testo di messaggi precedenti; "Write like me" spento per difetto e "See what is sent…" in Settings → AI (#697, DEC-330). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-555** Abitudini di scrittura (branch `feat/write-like-me`, #697, DEC-330), con AI accesa e un modello ospitato per Drafts: (1) in Settings → AI "Write like me" è spento; "See what is sent…" con l'indirizzo di una persona a cui hai già scritto mostra lingua, saluto, chiusura, lunghezza, forma di indirizzo e tono, senza parole dei tuoi messaggi, anche se il menu della lingua indica un'altra lingua; senza indirizzo chiede di scriverlo; con un indirizzo nuovo dice che non c'è nulla; (2) acceso "Write like me", lo stesso indirizzo nuovo mostra la descrizione, e qui cambia con la lingua scelta; (3) Help me write a una persona mai contattata, con la richiesta in una frase intera, usa il tuo saluto e la tua chiusura.
- ☐ **C-556** Qualità con un modello ospitato (branch `feat/write-like-me`, #697, DEC-330): su mail italiane e inglesi, formali e amichevoli, confronta il testo di Help me write con quello della versione precedente. Se è chiaramente meno vicino al tuo stile, la decisione torna al proprietario prima di inviare qualsiasi testo dei messaggi. Guarda anche se, con una persona nuova, risposte brevi mandate ad altri rendono troppo corto il primo messaggio.

## CHANGELOG.md: Unreleased

- **AI writes more like you, and hosted models no longer get your earlier
  mail.** Help me write and writing suggestions used to send up to three of
  your earlier messages to the same people. A hosted model now gets only a
  short description of your habits, worked out on your Mac: usual greeting and
  closing, length, tu or Lei, tone, lists, exclamation marks and emoji. A model
  on this Mac still gets the messages. The draft and the conversation you
  answer are sent as before (#697).
- **Write like me.** Settings → AI → "Write like me", off by default, also
  looks at your other sent messages in the same language when you have written
  little to the recipients. "See what is sent…" shows the lines a
  hosted model gets for a new message; the tone of a draft or of a
  conversation can change them (#697).

## docs/registro-decisioni.md: Decisioni

| DEC-330 | **Un modello ospitato riceve le abitudini di scrittura, mai testo di messaggi precedenti** (modifica DEC-138 e DEC-149) | Decisione del proprietario (26 dicembre 2026, #697). Sostituisce, per i modelli ospitati, i 3 messaggi agli stessi destinatari che Help me write (anche Polish e Refine) e i suggerimenti di scrittura mandavano. **Descrizione**: saluto e chi nomina, chiusura, lunghezza tipica del messaggio e delle frasi, tu o Lei (solo italiano), tono, elenchi, punti esclamativi, emoji. È un tipo fatto solo di numeri e casi di elenchi fissi nell'app, e il testo inviato si costruisce solo da quel tipo: "Ciao Marco" diventa "Ciao", poi il nome. Un saluto o una chiusura fuori elenco non conta; "nessuna chiusura" solo se il testo finisce con una frase. Anche la lingua ("Write in", "The draft is in", DEC-273) e il registro ricavati sul Mac dai messaggi precedenti restano: sono un nome di lingua del riconoscitore di sistema e uno di due valori. **Dove si decide**: la richiesta porta due testi, quello per tutti e quello per un modello su questo Mac; `LLMClient.stream` usa il secondo solo se la richiesta resta sul Mac, con lo stesso controllo di DEC-300 e nello stesso punto. Per un modello Ollama lo richiede di nuovo a Ollama subito prima (un modello può essere sostituito con lo stesso nome), e la stessa risposta decide che cosa nasconde DEC-300. Origine ignota o nessuna risposta: descrizione. Il testo dei messaggi si legge solo se il modello risulta locale. **Modello su questo Mac**: riceve i messaggi come prima; se sono meno di 3, altri fino a 3, i più vicini per lingua e registro ("Write like me" acceso). **"Write like me"**, spento per difetto: con meno di 3 messaggi ai destinatari nella lingua del testo, legge gli ultimi 50 inviati dallo stesso account (al massimo 20.000 caratteri di testo ciascuno) e usa quelli nella stessa lingua, e nello stesso registro, mai di un altro: se non ce ne sono, nessuna descrizione; se ai destinatari ne esiste già qualcuno, si completa solo fino a 3, così gli altri non prevalgono; se la lingua non si riconosce non legge altro. Spento, non si legge nulla oltre ai destinatari. **Mai** da messaggi cifrati, bozze, spam o cestino; citazioni, inoltri e firma con delimitatore tolti prima; un invio ancora annullabile non conta. **Memoria**: la finestra di scrittura tiene solo identificativi e abitudini, fino alla chiusura; niente su disco né nei log. **"See what is sent…"** in Settings → AI mostra le righe di stile (lingua, registro, descrizione) con le stesse funzioni, per un messaggio nuovo a un indirizzo; la lingua scelta vale solo se i messaggi precedenti non la dicono. Il tono della bozza e della conversazione può cambiare i messaggi usati. La conversazione a cui si risponde e la bozza vanno al modello scelto, come prima. **Limiti**: la posta con etichetta SENT vale come scritta dall'utente (delegati, importazioni); gli alias di un account si mescolano; un testo scritto da un modello su questo Mac con i messaggi può poi arrivare a uno ospitato come bozza. | I campioni resi anonimi sono stati scartati: il riconoscimento dei nomi ne perde alcuni, e un testo può identificare qualcuno anche senza nome. |

## docs/registro-decisioni.md: Versioni

| 2026-12-30 | **2.53** | Aggiunta DEC-330 (modifica DEC-138 e DEC-149): un modello ospitato riceve le abitudini di scrittura, mai testo di messaggi precedenti; "Write like me". |
