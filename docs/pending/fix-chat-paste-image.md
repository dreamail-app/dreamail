# fix/chat-paste-image

## docs/piano-sviluppo.md: Stato

| — | `fix/chat-paste-image` | — | Unito (livello basso rischio): ⌘V in Google Chat usa la regola di Compose per le immagini incollate (`ComposeAttachmentDrop.pastedAttachment` e `pngData`); codice duplicato eliminato. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-477** ⌘V di un'immagine in Google Chat come in Compose (branch `fix/chat-paste-image`): "Copia immagine" in Safari o Chrome, poi ⌘V nel box della Chat: diventa un allegato; una selezione di pagina web con testo e immagine, poi ⌘V: incolla il testo.

## CHANGELOG.md: Unreleased

- **Pasting an image in Google Chat works as in Compose.** Images copied
  with only their web address (Copy Image in a browser) now paste as an
  attachment in Google Chat, as in Compose.
