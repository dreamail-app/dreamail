# ui/sidebar-own-column

## docs/piano-sviluppo.md: Prove

- ☐ **C-416** Barra laterale istantanea (branch `ui/sidebar-own-column`, DEC-231): il proprietario mostra e nasconde la barra laterale con due e con tre riquadri, con il pulsante della barra degli strumenti, con Vista ▸ Mostra/Nascondi barra laterale (⌃⌘S) e con ←/→, e verifica che il cambio sia istantaneo, senza scorrimento, e che nulla resti fuori posto (pulsanti della barra degli strumenti, campo di ricerca, banda in alto, divisori, larghezza della barra laterale).

## CHANGELOG.md: Unreleased

- **The sidebar shows and hides at once.** The sidebar button, ⌃⌘S and
  ←/→ now open and close the sidebar instantly, as in Gmail, instead of
  sliding it, which stuttered.

## docs/registro-decisioni.md: Decisioni

| DEC-231 | **Barra laterale: apertura e chiusura istantanee, come Gmail web** | La barra laterale si mostra e si nasconde in un solo passaggio, senza animazione, con due e con tre riquadri e da ogni comando (pulsante, ⌃⌘S, ←/→). Motivo: lo scorrimento animato della colonna di `NavigationSplitView` rifaceva il layout di tutta la finestra e della barra degli strumenti a ogni fotogramma (Instruments: da 60 a 80 fotogrammi lenti per ogni apertura o chiusura). La causa era `withAnimation` attorno alla scrittura di `sidebarHidden`: senza, la colonna di sistema cambia in un passaggio. La colonna resta quella di sistema, con larghezza, divisori e barra degli strumenti di prima; una colonna propria non serve. Un test di unità impedisce di rimettere l'animazione. |

## docs/registro-decisioni.md: Versioni

| 2026-12-13 | **1.52** | Aggiunta DEC-231: barra laterale istantanea, come Gmail web. |
