# feat/mask-sensitive-values

## docs/piano-sviluppo.md: Stato

| — | `feat/mask-sensitive-values` | — | Unito (livello standard): i modelli che non girano su questo Mac ricevono segnaposto al posto di codici di accesso, password, numeri di carta e link di accesso; DreaMail rimette i valori veri in ciò che l'utente vede o inserisce (DEC-300). L'avviso di Ask AI sulla posta inviata compare anche per i modelli cloud di Ollama |

## docs/piano-sviluppo.md: Prove

- ☐ **C-504** Valori sensibili nascosti ai modelli ospitati (branch `feat/mask-sensitive-values`, DEC-300), con un modello ospitato e una mail di prova con un codice inventato ("Your code is 482915") e una riga "Password: Prova-77": (1) in Ask AI chiedere "what is my code?": la risposta mostra il codice vero, senza `[code-…]` nemmeno mentre arriva; (2) chiedere una bozza con il codice nel testo: la scheda di conferma mostra il codice vero e la bozza creata è uguale; (3) la riga dello strumento, aperta, mostra "[hidden value]" e non il codice; (4) continuare la chat per tre domande con un modello Claude 5.5: nessun errore sul ragionamento; (5) Summarize, Help me write, risposte suggerite e suggerimenti di scrittura sulla stessa mail: nessun segnaposto nel testo.
- ☐ **C-505** Avviso di Ask AI con un modello cloud di Ollama (branch `feat/mask-sensitive-values`): scelto un modello `…-cloud` dell'Ollama locale, il riquadro "This chat sends mail and attachment text to …" compare; con un modello locale no.

## CHANGELOG.md: Unreleased

- **Hosted AI models no longer see the codes and passwords DreaMail finds.**
  Before text goes to the model, DreaMail replaces sign-in codes, passwords
  written next to the word "password", payment card numbers, and sign-in or
  password-reset links with placeholders, and puts the real values back in
  what you see. This covers Ask AI, Help me write, summaries, reply and
  writing suggestions, and sorting. It is always on. Recognition follows
  fixed rules, so a value written in an unusual way can still be sent.
- **Ask AI says when an Ollama cloud model gets your mail.** The notice was
  missing because such a model is reached through Ollama on your Mac.

## docs/registro-decisioni.md: Decisioni

| DEC-300 | **I modelli ospitati non vedono codici, password, carte e link di accesso** | Decisione del proprietario: sempre attivo, nessuna impostazione. **Cosa**: codici di accesso (le regole di `VerificationCode`, DEC-217 e DEC-294, su tutto il testo), password accanto a una parola che le nomina (italiano e inglese), numeri di carta (prefisso e lunghezza di un circuito, cifra di Luhn), link di accesso o di reimpostazione che portano un token. **Quando**: per ogni richiesta che non resta su questo Mac. Restano in chiaro solo il modello di Apple e un modello Ollama non cloud su loopback. Un Ollama sulla rete locale è un altro computer: si filtra (nessuna decisione precedente diceva altro). Si filtra anche un server compatibile OpenAI o Anthropic su loopback, che può inoltrare a un servizio ospitato. **Dove**: in `LLMClient.stream`, da cui passa ogni richiesta; il testo torna con i valori veri prima di arrivare al codice che lo pulisce, lo misura o lo inserisce. Prompt di sistema e strumenti non cambiano: una riga nel messaggio che contiene segnaposto dice al modello che cosa sono. **Ask AI**: la chat tiene una sola tabella in memoria, quindi un valore ha sempre lo stesso segnaposto. Un testo già inviato non cambia più, anche se un messaggio successivo rivela che conteneva un valore (vincolo di DEC-271 e della cache): quel testo era già partito. Una chat riaperta ha una tabella nuova. **Segnaposto**: `[code-7f3a2c-1]`, con una parte casuale per tabella, che una mail non può indovinare; un testo vero con la stessa forma è trattato come un valore e torna identico. Un segnaposto cambiato dal modello si riconosce se restano parte casuale e numero; altrimenti si mostra "[hidden value]", neutro ma visibile, perché un vuoto nasconderebbe che manca qualcosa. **Strumenti**: il valore vero torna solo negli argomenti che la scheda di conferma mostra per intero (testo della bozza, oggetto e riassunto fino a 60 caratteri, titolo, luogo e note di un evento) e in quelli che cercano nella posta dell'utente (ricerca, id). Destinatari, invitati, VIP e ogni argomento nuovo ricevono "[hidden value]". Un valore non torna mai dentro un indirizzo web: una mail potrebbe far scrivere al modello un link che lo porta a un sito. **Tracce ed errori**: "[hidden value]" al posto dei valori. **Limiti**: il riconoscimento segue regole fisse; sfuggono i codici divisi ("482 915", "G-482915"), i codici a più di 40 caratteri da una parola chiave, le password di più parole (si nasconde la prima) e quelle di sole lettere in una frase ("la password è gattonero"). Il server MCP per client esterni è fuori da questa decisione: riceve i testi veri, come prima. |

## docs/registro-decisioni.md: Versioni

| 2026-12-25 | **2.24** | Aggiunta DEC-300: i modelli ospitati non vedono codici, password, carte e link di accesso. |
