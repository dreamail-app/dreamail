# fix/blocked-restart-notice

## docs/piano-sviluppo.md: Stato

| — | `fix/blocked-restart-notice` | — | Unito (livello standard): se macOS bloccherebbe il riavvio nella versione nuova già su disco, l'avviso nella barra laterale e in Settings ▸ Updates dice subito di uscire e riaprire DreaMail, con il pulsante Quit al posto di Restart (DEC-346). Corretto "You only do this once" nelle istruzioni per Homebrew. Prova C-578. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-578** Avviso di riavvio con una copia non approvata (branch `fix/blocked-restart-notice`, DEC-346; sostituisce il punto 6 di C-549), con la copia di prova e le precauzioni di C-549: (1) ad app di prova aperta, sostituisci il bundle con quello dell'ultima release, mettilo in quarantena non approvata (`xattr -w -r com.apple.quarantine "0181;00000000;test;"` sul bundle) e torna su DreaMail: la barra laterale e Settings ▸ Updates dicono "DreaMail X is installed. Quit and open it again to use it. macOS may ask you to allow it in System Settings ▸ Privacy & Security.", con il pulsante Quit e senza Restart; (2) con una bozza aperta Quit chiede prima e Cancel non fa nulla; (3) segna la copia come approvata (stesso comando con `01c1`) e torna su DreaMail: l'avviso propone di nuovo Restart; (4) rimetti `0181` dal Terminale e, senza che DreaMail diventi attiva prima del clic, premi Restart (se l'avviso è già passato a Quit, il punto è coperto dai test): DreaMail resta aperta e dice di uscire e riaprirla, poi l'avviso mostra Quit; (5) premi Quit: DreaMail si chiude e non si riapre da sola, la quarantena resta; riaprila e segui macOS: About mostra X.

## CHANGELOG.md: Unreleased

- **The restart notice says when you have to quit instead.** When a new
  version was installed while DreaMail was open and macOS has not approved it
  yet (for example after `brew reinstall` or `brew cu`), the notice offers
  Quit and tells you to open DreaMail again. Before, it offered a restart
  that could not work.

## docs/registro-decisioni.md: Decisioni

| DEC-346 | **Versione nuova su disco non approvata da macOS: l'avviso dice di uscire, non di riavviare** | Precisa DEC-326. Se la copia su disco supera le verifiche ma il suo relauncher è in quarantena non approvata, l'avviso (barra laterale e Settings ▸ Updates) dice subito di uscire e riaprire DreaMail, e che macOS può chiedere di consentirla; il pulsante è Quit. Quit chiede conferma se c'è una bozza aperta, ripete le verifiche della copia su disco, chiude il database ed esce, senza avviare nulla del bundle nuovo. Lo stato si rilegge insieme al controllo del disco (app che torna attiva, ogni ora, controllo degli aggiornamenti), fuori dal thread principale, e al clic: una copia approvata nel frattempo torna a proporre Restart. Una copia bloccata prevale anche su una versione più nuova su GitHub, a differenza di quanto dice DEC-326: aggiornare avvierebbe lo stesso relauncher bloccato; una volta approvata si propone di nuovo la versione di GitHub. Fra un controllo e l'altro l'avviso si fida della versione già verificata; il clic su Quit la verifica di nuovo, ⌘Q no. Il pulsante fa sempre quello che c'è scritto: Quit esce anche se la copia è stata approvata un attimo prima. Il blocco e il messaggio al clic di DEC-326 restano per ciò che si scopre solo allora; nessuna quarantena viene tolta e nessuna verifica cambia. Il caso nasce con `brew reinstall --cask`, usato anche da `brew cu`, che non conserva l'approvazione dell'utente, mentre `brew upgrade` la conserva (dalla lettura del codice di Homebrew, non provato): le istruzioni consigliano `brew upgrade --cask --greedy dreamail` o l'aggiornamento dall'app. |

## docs/registro-decisioni.md: Versioni

| 2027-01-02 | **2.69** | Aggiunta DEC-346 (precisa DEC-326): se macOS bloccherebbe il riavvio nella versione nuova su disco, l'avviso dice di uscire e riaprire. |
