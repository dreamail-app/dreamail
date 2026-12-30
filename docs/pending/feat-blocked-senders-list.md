# feat/blocked-senders-list

## docs/piano-sviluppo.md: Stato

| — | `feat/blocked-senders-list` | — | Unito (livello standard): Settings → "Blocked senders" elenca i mittenti bloccati in DreaMail, li sblocca e blocca un indirizzo scritto a mano (#695, DEC-329). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-554** Mittenti bloccati in Settings (branch `feat/blocked-senders-list`, #695, DEC-329), con due account di prova: apri Settings → "Blocked senders" e lascia la finestra aperta. (1) Blocca un mittente dal menu ⋮ di un suo messaggio: compare subito nell'elenco, in ordine alfabetico; "Unblock" sul messaggio lo toglie. (2) Bloccalo di nuovo e premi "Unblock" nell'elenco: chiede conferma (la posta già in Spam resta lì), poi sparisce, la sua posta già in Spam resta lì e quella nuova arriva in Inbox. (3) Scrivi `Nome <indirizzo>` di un mittente con posta in Inbox e premi Invio: compare la stessa conferma del menu del messaggio, che avvisa che anche la posta già in Inbox va in Spam; "Cancel" non cambia nulla e il testo resta nel campo; premendo Invio due volte di seguito il blocco non parte senza che la conferma si sia vista; "Block Sender" lo mette nell'elenco senza il nome e la sua posta in Inbox va in Spam. (4) Sono rifiutati, con il motivo sotto il campo: un testo che non è un indirizzo, due indirizzi insieme, un indirizzo già bloccato, l'indirizzo di ciascuno dei due account e un loro alias "Send mail as". (5) Con una ventina di indirizzi l'elenco scorre e la nota in basso resta visibile; "Support" si raggiunge ancora nella barra laterale. Ripeti l'aspetto nel tema scuro.

## CHANGELOG.md: Unreleased

- **See and edit who is blocked.** Settings → "Blocked senders" lists every
  address blocked in DreaMail. Unblock one there, or type an address to block
  it, after a confirmation; your own addresses and aliases are refused. The list is DreaMail's own:
  blocks made in Gmail are not shown, and these are not sent to Gmail (#695).

## docs/registro-decisioni.md: Decisioni

| DEC-329 | **Elenco dei mittenti bloccati in Settings, solo locale** | Settings → "Blocked senders", nel gruppo "App" perché un blocco vale per tutti gli account, elenca gli indirizzi bloccati in DreaMail, permette di sbloccarli e di bloccarne uno scritto a mano. Decisione del proprietario (27/12/2026): l'elenco è locale, nulla è scritto su Gmail e nessun filtro Gmail viene creato (manderebbe la posta nel Cestino, non in Spam). La pagina dice che i blocchi fatti in Gmail non si vedono qui e viceversa, e che a DreaMail chiuso la posta può arrivare in Inbox, per esempio sul telefono. Un indirizzo scritto a mano ha lo stesso effetto del blocco da un messaggio (DEC-313): la posta del mittente in Inbox va in Spam una volta, quella nuova all'arrivo; sbloccare non riporta indietro nulla. Prima di salvare un indirizzo scritto a mano chiede la stessa conferma degli altri menu, perché sposta conversazioni intere anche su Gmail e non c'è Undo; il testo della conferma, per tutti, ora dice che va in Spam anche la posta già in Inbox o posposta. Anche lo sblocco dalla pagina chiede conferma, come nelle impostazioni di Gmail. Nella inbox demo l'elenco è vuoto: non mostra i blocchi veri. Il controllo sugli indirizzi propri è più stretto che da un messaggio: lì si può bloccare un altro proprio account (DEC-267), qui nessun messaggio dice da quale account si blocca, quindi sono rifiutati gli indirizzi e gli alias "Send mail as" di tutti gli account, anche quelli salvati sul Mac quando Gmail non risponde. Limite: un alias che DreaMail non ha mai letto da Gmail non è riconosciuto come proprio. Le varianti di Gmail (punti, `+tag`, `googlemail.com`) non contano come proprie, come nel resto dell'app. Il dominio di un indirizzo scritto a mano è salvato in ASCII (`xn--`), la forma usuale nel From; una posta con il dominio in Unicode nel From (raro) non viene riconosciuta da quel blocco, e il blocco fatto da un suo messaggio resta nella forma del messaggio. Il confronto con i blocchi già presenti è sul testo salvato, così le due forme possono stare insieme. L'elenco non entra nel file di "Export settings". | L'API di Gmail non dà accesso ai suoi indirizzi bloccati. Finora per sbloccare qualcuno bisognava ritrovare un suo messaggio. |

## docs/registro-decisioni.md: Versioni

| 2026-12-30 | **2.52** | Aggiunta DEC-329: elenco dei mittenti bloccati in Settings, solo locale. |
