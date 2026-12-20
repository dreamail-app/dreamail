# fix/send-as-stays

## CHANGELOG.md: Unreleased

- **No more January 2027 notice for external senders.** Settings →
  Accounts no longer says that Gmail stops sending as other providers'
  addresses in January 2027: on 16 December 2026 Google confirmed that
  "Send mail as" for them stays. Without a password, such an address keeps
  sending through Gmail, as before.

## docs/registro-decisioni.md: Decisioni

| DEC-291 | **"Invia come" per indirizzi di terzi resta in Gmail** (corregge DEC-270) | Il 16/12/2026 Google ha confermato che Gmail non toglie più "Invia come" per gli indirizzi non Google, anche con un server SMTP esterno; a gennaio 2027 su Gmail web chiudono solo Gmailify e il recupero della posta via POP. Non vale più la frase di DEC-270 "Da gennaio 2027 Gmail non invierà più come indirizzi di terzi", né quella fine come motivazione. Il resto di DEC-270 resta: l'invio dal server dell'indirizzo serve ancora alla posta firmata (SPF e DKIM del dominio), e la lista propria resta utile se l'alias è tolto da Gmail. Senza password l'indirizzo continua a partire da Gmail, senza scadenza; il testo in Impostazioni → Accounts non annuncia più la fine. La pulizia prevista per gennaio 2027 (#628) non si fa. | Pagina di Google "Learn about changes to third-party email account support in Gmail" (support.google.com/mail/answer/17101213, aggiornata il 16/12/2026), segnalata dal proprietario il 20/12/2026. |

## docs/registro-decisioni.md: Versioni

| 2026-12-20 | **2.13** | Aggiunta DEC-291: "Invia come" per indirizzi di terzi resta in Gmail; tolto l'annuncio della fine a gennaio 2027. |
