# feat/pre-send-checks

## docs/piano-sviluppo.md: Stato

| — | `feat/pre-send-checks` | — | Unito (livello basso rischio): controlli prima dell'invio come Gmail, oggetto vuoto e allegato dimenticato (#539, DEC-255). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-444** Controlli prima dell'invio (branch `feat/pre-send-checks`, DEC-255): scrivere «in allegato» senza file e premere Invia → finestra «Did you mean to attach files?», «Send» invia; aggiungere un file (o un link Drive) → nessuna finestra; oggetto vuoto → finestra «Send this message without a subject or text in the body?», Cancel resta nella bozza; vale anche per Invia e archivia e Pianifica invio; la citazione, la firma e un inoltro non contano.

## CHANGELOG.md: Unreleased

- **Checks before sending, as in Gmail.** Send, Send + archive and Schedule send
  ask first when the subject is empty, or when your text says "attached" (or
  "allegato", in English or Italian) and no file is attached. A snippet
  placeholder such as `{first_name}` left in the text is flagged too. You can
  always send anyway.

## docs/registro-decisioni.md: Decisioni

| DEC-255 | **Controlli prima dell'invio, come Gmail** | Prima dell'invio (Invia, Invia e archivia, Pianifica invio) e prima della finestra di annullamento, una finestra per controllo, nell'ordine oggetto, allegato, segnaposto; mai un blocco («Cancel» / «Send»). Allegato: legge solo il testo scritto (non citazione, firma, blocco inoltrato, righe che iniziano con «>»); parole inglesi `attach*`, `enclosed` e italiane `allego`, `allegato/a/i/e`, `allegare`, `allegando`, `allegh*` (senza accenti e maiuscole; «allegro» e «allegation» no; i link `http…`/`www.` non contano); negazione = «no, not, without, never, nothing, none, cannot, …n't, senza, non, nessun*, niente, nulla, mai» nelle 4 parole prima, nella stessa frase (la virgola la interrompe). Conta come allegato: un file allegato (anche di un inoltro) o un link Drive nel testo. Segnaposto degli snippet (variabili note di `SnippetExpander`) rimasto nel testo scritto: avviso; `{id}`, `{1}`, JSON no. Nessuna domanda se l'invio verrebbe comunque rifiutato (destinatari, chip non valido, Cifra o Firma senza chiave). Da «Pick date & time» la domanda arriva a foglio chiuso. Oggetto vuoto: un solo testo, con o senza corpo, «Send this message without a subject or text in the body?», pulsanti Cancel / OK (come Gmail web). |

## docs/registro-decisioni.md: Versioni

| 2026-12-15 | **1.77** | Aggiunta DEC-255: controlli prima dell'invio (oggetto vuoto, allegato dimenticato, segnaposto). |
