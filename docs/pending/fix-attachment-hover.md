# fix/attachment-hover

## docs/piano-sviluppo.md: Stato

| — | `fix/attachment-hover` | — | Unito (livello basso rischio): l'hover sul riquadro di un allegato mostra di nuovo occhio, download e Drive anche sotto un corpo HTML nel pannello scorso (segnalazione del proprietario sulla 0.13.0). Il riquadro segue il puntatore con un'area di tracciamento AppKit invece di `.onHover`; il test UI controlla che i pulsanti si vedano, non solo che esistano. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-462** Hover sugli allegati (branch `fix/attachment-hover`): con un account vero cerca una mail HTML con un allegato, aprila dai risultati, scorri fino agli allegati e passa il puntatore sul riquadro: compaiono occhio, download e Drive; spostando il puntatore fuori spariscono.

## CHANGELOG.md: Unreleased

- **Attachment hover buttons are back under HTML mail.** Pointing at an
  attachment under an HTML message, also after scrolling the conversation,
  shows the preview, download and Add to Drive buttons again, as in Gmail.
