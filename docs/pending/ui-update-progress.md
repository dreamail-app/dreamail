# ui/update-progress

## docs/piano-sviluppo.md: Stato

| — | `ui/update-progress` | — | Unito (livello standard): la riga "Update to X and restart" della barra laterale mostra l'avanzamento dopo il clic. Durante il download un piccolo cerchio di avanzamento al posto della freccia e "Downloading X… NN%" (senza Content-Length, una rotellina senza percentuale); dopo il download (checksum, estrazione, firme, sostituzione) una rotellina e "Installing X…". Il pulsante di Settings ▸ Updates mostra lo stesso testo. La percentuale arriva da `UpdateChecker.save` solo quando cambia di un punto intero; limite di dimensione e verifiche invariati; lo stato si azzera su errore e quando si apre la pagina della release. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-431** Avanzamento dell'aggiornamento (branch `ui/update-progress`): con una build più vecchia dell'ultima release, cliccare "Update to X and restart" nella barra laterale: la freccia diventa un cerchio che si riempie e il testo dice "Downloading X… NN%" con la percentuale che sale; finito il download compaiono una rotellina e "Installing X…", poi l'app si riavvia alla versione nuova. Con VoiceOver la riga legge lo stesso testo, percentuale compresa. In Settings ▸ Updates il pulsante mostra lo stesso testo durante l'installazione. Staccando la rete a metà download la riga torna "Update to X and restart" e si apre la pagina della release.

## CHANGELOG.md: Unreleased

- **Update progress in the sidebar.** After a click on "Update to X and
  restart", the row shows a progress circle and "Downloading X… NN%", then a
  spinner and "Installing X…" while the update is checked and installed.
