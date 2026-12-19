# ui/recipient-chip-menu

## docs/piano-sviluppo.md: Prove

- ☐ **C-488** Menu del chip destinatario e nome del contatto (branch `ui/recipient-chip-menu`, DEC-287): in un nuovo messaggio, un indirizzo di un contatto Google salvato mostra sul chip il nome del contatto (non quello scritto dal suo programma di posta, ad esempio "Cognome, Nome"). Un clic sul chip apre un menu, ogni voce con la sua icona: gli altri indirizzi dello stesso contatto (sceglierne uno cambia il chip, che resta al suo posto), "Copy email address" (copia l'indirizzo semplice), "Edit", "Remove"; anche il clic destro lo apre. Un doppio clic modifica il chip; trascinare il chip tra To, Cc e Bcc, la × e la selezione da tastiera (Backspace, frecce, ⌘C) funzionano come prima.

## CHANGELOG.md: Unreleased

- **Recipient chips: a menu, and the contact's own name.** As in Gmail, a
  click (or right click) on a recipient chip opens a menu: switch to another
  address of the same contact, copy the address, edit or remove it. A double
  click edits the chip. A chip now shows the name saved in Google Contacts
  rather than the one the sender's mail program writes.

## docs/registro-decisioni.md: Decisioni

| DEC-287 | **Chip destinatario: un clic apre un menu, il doppio clic modifica, il nome è quello del contatto salvato** Un clic (o un clic destro) su un chip di To, Cc, Bcc o degli invitati apre un menu, come il menu del chip di Gmail web: un indirizzo per ogni altro indirizzo dello stesso contatto (stesso account e stesso `resourceName`, contatti salvati e altri contatti, come li raggruppa il pannello Contatti), che sostituisce il chip al suo posto (solo i contatti dell'account del campo); "Copy email address", che copia l'indirizzo semplice; "Edit"; "Remove". In un campo di sola lettura (invitati non modificabili) il menu ha solo "Copy email address" e il doppio clic non modifica. L'indirizzo del chip è quello che legge l'intestazione inviata (`AddressHeader`), così nome, copia e altri indirizzi non possono riferirsi a un indirizzo diverso da quello a cui va la posta. Ogni voce ha un'icona SF Symbol. Il menu aspetta l'intervallo del doppio clic: un doppio clic modifica il chip, come in Gmail; un tasto o un clic nel frattempo, o il puntatore uscito dal chip, lo annullano. Il nome sul chip è quello del contatto Google salvato (quello dell'account del campo, se l'indirizzo è salvato in più account), poi quello ricavato dalle intestazioni della posta, poi l'indirizzo; ⌘C sui chip selezionati usa lo stesso nome. Le intestazioni To e Cc in uscita restano con il solo indirizzo, come prima. | Richiesta del proprietario del 2026-12-19: il chip mostrava "Cognome, Nome" mentre il pannello Contatti mostrava "Nome Cognome", e un contatto con più indirizzi non permetteva di cambiarlo dal chip. Gmail mostra il nome del contatto e offre, nel menu del chip, la copia dell'indirizzo e il cambio d'indirizzo. |

## docs/registro-decisioni.md: Versioni

| 2026-12-19 | **2.09** | Aggiunta DEC-287: un clic sul chip destinatario apre un menu (altri indirizzi del contatto, copia, modifica, rimozione), il doppio clic modifica, il nome del chip è quello del contatto salvato. |
