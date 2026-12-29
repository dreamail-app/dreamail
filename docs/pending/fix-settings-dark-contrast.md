# fix/settings-dark-contrast

## docs/piano-sviluppo.md: Stato

| — | `fix/settings-dark-contrast` | — | Unito (basso rischio): nel tema scuro il testo dei menu a comparsa e dei pulsanti di Settings, del foglio "New view" e di "Use Gmail's Order" usa il colore del testo d'accento, sopra 4,5:1 (#709, DEC-318). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-547** Tema scuro, testo d'accento in Settings (branch `fix/settings-dark-contrast`, #709, DEC-318): con accento "Default" e poi con un accento scelto scuro, scorri tutti i riquadri di Settings, i loro fogli (firma, snippet, provider AI, chiave OpenPGP, filtro, mittente esterno, agente MCP, VIP), il foglio "New view" e Organize Labels. Atteso: menu a comparsa e pulsanti di solo testo, anche quelli distruttivi, chiari e leggibili; interruttori, scelte radio e segmentate e pulsanti pieni come prima. Nel tema chiaro nulla cambia.

## CHANGELOG.md: Unreleased

- **Readable Settings in the dark theme.** The pickers and buttons of Settings,
  of the "New view" sheet and "Use Gmail's Order" are now written in a lighter
  accent colour, above 4.5:1 contrast (#709).
