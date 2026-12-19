# ui/address-suggestions-fit-content

## docs/piano-sviluppo.md: Prove

- ☐ **C-487** Elenco suggerimenti dei destinatari (branch `ui/address-suggestions-fit-content`): in Scrivi, nel campo A digita il prefisso di un solo contatto: l'elenco è largo quanto la riga (nome e indirizzo), non 380 pt, con un minimo di circa 200 pt, e l'evidenziazione copre tutta la larghezza; con un nome o indirizzo molto lungo l'elenco si ferma a 380 pt e il testo finisce con «…»; clic, passaggio del mouse e frecce funzionano come prima; lo stesso nell'invitato di un evento del calendario.

## CHANGELOG.md: Unreleased

- **Recipient suggestions fit their content.** The autocomplete list under a recipient is as wide as its longest suggestion, not a fixed wide bar; long names and addresses are cut with an ellipsis.
