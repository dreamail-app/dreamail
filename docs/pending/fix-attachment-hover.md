# fix/attachment-hover

## docs/piano-sviluppo.md: Stato

| — | `fix/attachment-hover` | — | Unito (livello basso rischio): il riquadro di un allegato segue il puntatore con un'area di tracciamento AppKit invece di `.onHover`, che per il proprietario non scattava sulla 0.13.0 (mail HTML aperta dalla ricerca); causa non trovata, correzione da confermare con C-462. Il test UI controlla che occhio, download e Drive si vedano, non solo che esistano, e che spariscano uscendo dal riquadro anche dopo uno scorrimento sotto il puntatore fermo. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-462** Hover sugli allegati (branch `fix/attachment-hover`): con un account vero cerca una mail HTML con un allegato, aprila dai risultati, scorri fino agli allegati e passa il puntatore sul riquadro: compaiono occhio, download e Drive; spostando il puntatore fuori spariscono. Poi lascia il puntatore fermo dove arriverà il riquadro e scorri finché ci passa sotto: i pulsanti compaiono al primo movimento del puntatore; spostalo fuori: spariscono. Con il puntatore fermo sul riquadro, scorri finché esce da sotto il puntatore: i pulsanti spariscono.

## CHANGELOG.md: Unreleased

- **Attachment hover buttons follow the pointer directly.** The preview,
  download and Add to Drive buttons of an attachment tile now track the
  pointer through macOS itself; on 0.13.0 they could fail to appear under an
  HTML message.
