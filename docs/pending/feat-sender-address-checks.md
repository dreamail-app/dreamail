# feat/sender-address-checks

## docs/piano-sviluppo.md: Stato

| — | `feat/sender-address-checks` | — | Unito (livello standard): riga "REPLY-TO" nei dettagli del messaggio quando le risposte vanno a un indirizzo diverso dal mittente (DEC-322); dominio del mittente e del Reply-To in `xn--` quando sembra latino e non lo è (DEC-323). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-545** Reply-To nei dettagli (branch `feat/sender-address-checks`, DEC-322): apri un messaggio vero le cui risposte vanno a un altro indirizzo (una newsletter, un sistema di ticket) e clicca "to me ⌄": sotto FROM compare "REPLY-TO" con tutti gli indirizzi, e Rispondi scrive a quelli. In un messaggio normale la riga non c'è. L'intestazione chiusa non cambia.
- ☐ **C-546** Domini che imitano quelli latini (branch `feat/sender-address-checks`, DEC-323): da un account di prova invia a te stesso un messaggio con un Reply-To su un dominio con una lettera cirillica (`service@pаypal.com`, la prima "а" cirillica) e apri i dettagli: REPLY-TO mostra `service@xn--pypal-4ve.com`, anche nel suggerimento al passaggio del mouse e con VoiceOver. "Copy" copia l'indirizzo vero (con la "а" cirillica) e Rispondi lo mostra in `xn--` nel campo A. Un mittente su un dominio come `münchen.de` resta leggibile.

## CHANGELOG.md: Unreleased

- **See where a reply goes.** The details of a message ("to me ⌄") now have a
  "Reply-to" line when replies go to an address other than the sender's.
- **Look-alike sender domains are shown for what they are.** When a sender's
  or Reply-To domain uses letters of another alphabet to look like a Latin
  one (`pаypal.com` with a Cyrillic "а"), DreaMail shows its `xn--` form.
  Domains such as `münchen.de` stay readable, and copying, replying and
  blocking still use the real address. Links follow the same, wider rule, and
  Chinese, Japanese and Korean domains in links now stay readable too.
- **A crafted sender can no longer freeze DreaMail.** A very long word or run
  of accents in the sender's name could hang the list or an opened message.

## docs/registro-decisioni.md: Decisioni

| DEC-322 | **Reply-To nei dettagli del messaggio, solo quando è diverso dal mittente** | Come Gmail web, i dettagli aperti del messaggio elencano gli indirizzi di `Reply-To` quando almeno uno non è nel From. L'indirizzo resta sempre visibile accanto al nome; se è più largo della riga si accorcia all'inizio, così il dominio si legge. Si confrontano gli indirizzi, non i nomi, senza distinguere maiuscole e minuscole. Nessuna nota nell'intestazione chiusa e nessuna rete; l'avviso di DEC-219 resta com'è. Le righe sincronizzate prima della colonna `replyToHeader` (v43) e mai riscaricate non hanno il dato: lì la riga manca, senza migrazione. | Newsletter e sistemi di ticket usano `Reply-To` di continuo: una nota su ogni messaggio insegnerebbe a ignorarla. |
| DEC-323 | **Domini che imitano quelli latini in `xn--`, per indirizzi e link** | Estende la regola di DEC-219 (`LinkHoverLabel.displayHost`), unica per link, mittente e Reply-To. Il dominio è mostrato in `xn--` quando un'etichetta mescola alfabeti (contano anche le cifre: lo zero bengalese si legge come una "o"), contiene caratteri che un dominio non ha (invisibili, punteggiatura, forme di compatibilità come `ｐ`), oppure, sotto un dominio di primo livello latino (anche con accenti), è fatta solo di lettere cirilliche, greche o armene disegnate come latine (`аррӏе.com`), come fa Chrome, oppure solo di lettere cherokee, copte, lisu o deseret. La tabella è piccola di proposito: le lettere solo simili restano fuori, perché con `к` finirebbero in `xn--` parole come `рука`, `сок`, `урок` e con `ь` parole come `Русь`; `пример.com` resta leggibile. Cinese, giapponese e coreano contano come una sola scrittura: prima i loro domini nei link finivano in `xn--` a torto. Un'etichetta che li mescola con lettere latine (`日本shop.jp`) resta in `xn--` di proposito: altrimenti `paypal.comノx.evil.example`, dove `ノ` sembra una barra, sarebbe leggibile come `paypal.com`. Un dominio oltre 253 caratteri non viene normalizzato e mostra `�`. Senza un punto (o un segno che gli somiglia) dopo `@` il testo resta com'è (`Mario @Caffè`), tranne quando mescola alfabeti o contiene punteggiatura non ASCII: è il prezzo per riconoscere `a@pаypal`, e un nome come `@IT-отдел` appare in `xn--`. Restano leggibili di proposito le lettere latine con segni (`lınkedin.com`, `paypaḷ.com`), usate da lingue vere, e le parole con lettere solo simili (`ьеѕт.com`). Solo visualizzazione, VoiceOver compreso: copiare, rispondere, bloccare, cercare e raggruppare usano l'indirizzo vero, come tutto ciò che è salvato o esce dall'app (stampa, esportazione, citazioni, Ask AI, MCP, Promemoria). "Show original" mostra l'intestazione com'è. | Un dominio che si legge come un altro inganna nel mittente quanto in un link, e due regole diverse si contraddirebbero. Una parola vera fatta solo di quelle lettere (`сахар.com`) appare in `xn--`: un falso positivo raro, che non blocca nulla. |

## docs/registro-decisioni.md: Versioni

| 2026-12-29 | **2.45** | Aggiunta DEC-322: Reply-To nei dettagli del messaggio quando è diverso dal mittente. |
| 2026-12-29 | **2.46** | Aggiunta DEC-323: domini che imitano quelli latini in `xn--`, per indirizzi e link (estende DEC-219). |
