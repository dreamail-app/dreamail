# fix/greeting-name-from-address

## docs/piano-sviluppo.md: Prove

- ☐ **C-495** Saluto da indirizzo `nome.cognome@…` (branch `fix/greeting-name-from-address`, DEC-293): nuovo messaggio a un indirizzo nudo `nome.cognome@…` senza contatto, scrivere "Ciao " suggerisce "Ciao Nome,". A `nomecognome@…` o `info.ufficio@…` non suggerisce nulla. Anche `cognome.nome@` saluta con il nome. Con un contatto salvato si usa il nome del contatto.

## CHANGELOG.md: Unreleased

- **Greeting from a first.last address.** In a new message to an address
  like `anna.rossi@example.com` with no saved contact, typing "Ciao " or "Hi "
  now suggests the first name, as Gmail does. Single-word and role addresses
  (`annarossi@`, `info.office@`) still suggest nothing.

## docs/registro-decisioni.md: Decisioni

| DEC-293 | **Saluto: nome dal formato nome.cognome dell'indirizzo, come Gmail** | Ultimo ripiego, dopo intestazione, contatto e nome esplicito del token e solo per un indirizzo nudo. La parte locale (senza `+tag`) si divide su `.`, `_`, `-` in almeno due parti; tutte hanno solo lettere (niente cifre), la prima almeno 2; nessuna è un'etichetta di ruolo (elenco condiviso più un elenco solo per la parte locale: jobs, press, care, staff, legal, security, customer, general, che sono anche cognomi o parti di nome e quindi restano validi in un nome visualizzato). Le parti che sono un nome di battesimo di un breve elenco incluso (italiano, inglese, altri occidentali; senza i nomi che sono anche cognomi comuni, come Lee, Bruno, Rosa) passano davanti, nell'ordine, poi le altre: `rossi.anna.maria@` dà "Anna Maria Rossi", saluto "Anna"; `giulia.verdi@` dà "Giulia"; senza nomi in elenco resta l'ordine dell'indirizzo (`ahmed.lee@` dà "Ahmed"). Le particelle (de, di, da, del, della, van, von, le, la, mc, mac) non sono mai il nome: una parte locale che inizia con una di esse (`de.luca@`, `di.maria@`) non dà nulla, `maria.de.luca@` dà "Maria". Nessun nome per `tomconerly@`, `j.doe@`, `jdoe@`, `info.office@`, `no-reply@`, `no.reply@`, `mario2.rossi@`, `123.456@`. Una bozza digitata nel campo A si usa solo se l'indirizzo è completo (una lettera dopo l'ultimo punto del dominio). Un nome vero (intestazione, contatto, token) vince sempre. Limite noto: un cognome fuori elenco prima di un nome fuori elenco resta il primo. Precisa DEC-208 e DEC-269 e sostituisce in parte la regola di non inventare nomi dalla parte locale. |

## docs/registro-decisioni.md: Versioni

| 2026-12-19 | **2.15** | Aggiunta DEC-293: saluto con il nome ricavato da un indirizzo nome.cognome. |
