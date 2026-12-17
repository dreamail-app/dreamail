# fix/chat-paste-image

## docs/piano-sviluppo.md: Stato

| — | `fix/chat-paste-image` | — | Unito (livello basso rischio): ⌘V in Google Chat usa la regola di Compose per le immagini incollate (`ComposeAttachmentDrop.pastedAttachment` e `pngData`); codice duplicato eliminato. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-477** ⌘V di un'immagine in Google Chat come in Compose (branch `fix/chat-paste-image`): copia un'immagine da un'app che mette sugli appunti anche testo o altri formati immagine (es. "Copia immagine" in Safari, un'immagine da Anteprima o da una pagina web): nel box di Chat ⌘V aggiunge l'immagine come allegato; copiando solo testo, ⌘V incolla il testo.

## CHANGELOG.md: Unreleased

- **Pasting an image in Google Chat works as in Compose.** Images copied
  from apps that also put text or other image formats on the clipboard now
  paste as an attachment.
