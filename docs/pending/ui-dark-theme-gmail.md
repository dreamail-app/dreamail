# ui/dark-theme-gmail

## docs/piano-sviluppo.md: Stato

| — | `ui/dark-theme-gmail` | — | Unito (livello standard): colori del tema scuro confrontati con Gmail web (#438). Righe lette più scure delle non lette; riga selezionata scura con testo chiaro in lista, barra laterale e Settings; Help me schedule segue il tema; titoli dei pulsanti nel colore d'accento leggibili sul fondo scuro (DEC-318). Anche nel tema chiaro: ora della riga evidenziata di Snooze e pulsanti dei toast leggibili. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-535** Tema scuro, righe lette (branch `ui/dark-theme-gmail`, DEC-318): con il tema scuro le conversazioni lette sono più scure di quelle non lette, e la differenza si vede subito; con il tema chiaro l'elenco è identico a prima.
- ☐ **C-536** Tema scuro, riga selezionata (branch `ui/dark-theme-gmail`, DEC-318): in lista, barra laterale e Settings la riga selezionata è una fascia scura nella tinta dell'accento con testo bianco, sia con "Default" (blu scuro) sia con un colore scelto (per esempio arancione); stella, marcatore ed etichette si leggono; aprendo un'etichetta di colore scuro il suo cartellino nella barra laterale ha un bordo bianco. Nel tema chiaro resta il colore dell'accento com'era.
- ☐ **C-537** Tema scuro, Help me schedule (branch `ui/dark-theme-gmail`): da Compose → ⋮ → Help me schedule la settimana ha lo sfondo scuro, non più bianco; giorni, ore, righe ed eventi si leggono. Nel tema chiaro è invariata.
- ☐ **C-538** Tema scuro, pulsanti con testo nel colore d'accento (branch `ui/dark-theme-gmail`): "Reply" e "Forward" sotto un messaggio, "Today" e la data del pannello Calendar, i menu dell'editor di un evento e "Cancel" nei fogli si leggono bene, con "Default" e con un colore scelto. In entrambi i temi: nel foglio Snooze l'ora della riga evidenziata si legge, e i pulsanti del toast d'errore ("Copy", "Sync") sono bianchi.

## CHANGELOG.md: Unreleased

- **Dark theme closer to Gmail's.** Read conversations are now darker than
  unread ones, no longer lighter. The selected row in the list, the sidebar
  and Settings is a dark band in the accent colour with white text, instead of
  a light block with black text. "Help me schedule" no longer shows a white
  week, and the coloured button titles in the main window and its sheets are
  easier to read. In both themes the time on the highlighted Snooze row and
  the buttons of error messages are now readable; nothing else changes in the
  light theme.

## docs/registro-decisioni.md: Decisioni

| DEC-318 | **Tema scuro come Gmail web: righe lette più scure, riga selezionata scura con testo chiaro** (precisa DEC-077 e DEC-283 nel tema scuro) | **Misurato** su immagini pubbliche di Gmail web con il tema Dark (JPEG o ridotte, errore di poche unità). Righe: vecchia grafica, 2019, non letta #2F2F2F e letta #030303 nella stessa immagine; grafica attuale, agosto 2023, non letta #2C2C2C e letta #161616 nella stessa immagine; dopo luglio 2025, solo righe lette, #141414–#171717 in un pannello #2C2C2C. Riga selezionata, 2023: blu scuro #162C51 con testo chiaro. **Dedotto**: che la riga non letta di oggi sia ancora circa #2C2C2C; che la fascia scura valga anche con un accento scelto dall'utente, che Gmail non ha. **Scelta**: lo sfondo dell'app resta #191919. Le righe lette hanno un velo nero al 50% (#0D0D0D), la stessa quota che Gmail toglie nell'immagine del 2023; prima il velo era bianco e le rendeva più chiare. Il valore sta in un solo punto (`LabelPillStyle.readRowWashOpacity`), da cui dipendono anche i bordi delle etichette e i colori d'accento. La riga selezionata (lista, barra laterale, Settings, suggerimenti di Snooze, destinatari selezionati) usa l'accento scurito, stessa tinta, finché il bianco raggiunge 10:1, con testo bianco (`AccentPalette.selection`): con "Default" è #073D94. In Gmail la voce scelta della barra laterale è grigia: qui resta nell'accento (DEC-077). I pulsanti dei toast sono bianchi in entrambi i temi, perché il toast è scuro in entrambi, e l'ora della riga evidenziata di Snooze usa l'inchiostro della fascia. Il resto del tema chiaro non cambia. |

## docs/registro-decisioni.md: Versioni

| 2026-12-27 | **2.41** | Aggiunta DEC-318: nel tema scuro righe lette più scure delle non lette e riga selezionata scura con testo chiaro (precisa DEC-077 e DEC-283). |
