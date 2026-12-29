# feat/sender-address-checks

## docs/piano-sviluppo.md: Stato

| — | `feat/sender-address-checks` | — | Unito (livello standard): riga "REPLY-TO" nei dettagli del messaggio quando le risposte vanno a un indirizzo diverso dal mittente (DEC-322). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-545** Reply-To nei dettagli (branch `feat/sender-address-checks`, DEC-322): apri un messaggio vero le cui risposte vanno a un altro indirizzo (una newsletter, un sistema di ticket) e clicca "to me ⌄": sotto FROM compare "REPLY-TO" con tutti gli indirizzi, e Rispondi scrive a quelli. In un messaggio normale la riga non c'è. L'intestazione chiusa non cambia.

## CHANGELOG.md: Unreleased

- **See where a reply goes.** The details of a message ("to me ⌄") now have a
  "Reply-to" line when replies go to an address other than the sender's.

## docs/registro-decisioni.md: Decisioni

| DEC-322 | **Reply-To nei dettagli del messaggio, solo quando è diverso dal mittente** | Come Gmail web, i dettagli aperti del messaggio elencano gli indirizzi di `Reply-To` quando almeno uno non è nel From. Si confrontano gli indirizzi, non i nomi, senza distinguere maiuscole e minuscole. Nessuna nota nell'intestazione chiusa e nessuna rete; l'avviso di DEC-219 resta com'è. Le righe sincronizzate prima della colonna `replyToHeader` (v43) e mai riscaricate non hanno il dato: lì la riga manca, senza migrazione. | Newsletter e sistemi di ticket usano `Reply-To` di continuo: una nota su ogni messaggio insegnerebbe a ignorarla. |

## docs/registro-decisioni.md: Versioni

| 2026-12-29 | **2.45** | Aggiunta DEC-322: Reply-To nei dettagli del messaggio quando è diverso dal mittente. |
