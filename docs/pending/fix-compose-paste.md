# fix/compose-paste

## docs/piano-sviluppo.md: Stato

| — | `fix/compose-paste` | — | Unito (livello a basso rischio): segnalazione del proprietario del 16 dicembre 2026 (v0.13.0): ⌘V di un'immagine nel corpo di un messaggio non faceva nulla. Il corpo è un `NSTextView` di solo testo (Markdown), che non sa leggere un'immagine: Modifica ▸ Incolla restava spento e ⌘V suonava. Nessuna scorciatoia rubava ⌘V. Ora, come Gmail, un'immagine copiata (uno screenshot, "Copia immagine" da un browser o da Anteprima) diventa un allegato `image.png` (la seconda `image 2.png`), anche da TIFF; file copiati nel Finder diventano allegati, non il loro nome come testo. Il testo vince quando arriva con l'immagine (una pagina, un documento o celle di un foglio di calcolo copiati, anche una cella con solo un link o vuota); l'immagine vince solo quando il testo è assente o è soltanto l'indirizzo dell'immagine e non c'è testo formattato (HTML o RTF), come in "Copia immagine" di Safari. Il testo si controlla prima di leggere l'immagine, così incollare testo da un grande intervallo di un foglio non aspetta l'immagine. Gmail mette l'immagine nel testo; DreaMail non ha ancora immagini in linea nel messaggio, quindi resta un allegato. Testo semplice e testo formattato si incollano come prima (come testo semplice), anche in A/Cc/Ccn e Oggetto; l'editor della firma in Settings non cambia. Sopra 25 MB l'immagine va su Drive come i file trascinati. Test unitari in `ComposeAttachmentDropTests`, test UI `ComposePasteUITests`. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-469** Incollare in composizione (branch `fix/compose-paste`): in un nuovo messaggio (finestra mobile) incollare con ⌘V un testo copiato in Note nel corpo, in A e in Oggetto: compare dove si incolla. Incollare nel corpo un testo copiato da una pagina web e da Word: compare il testo, senza formattazione. Fare uno screenshot negli appunti (⌃⇧⌘4) e incollarlo nel corpo: compare l'allegato `image.png` e il corpo non cambia; un secondo screenshot dà `image 2.png`. "Copia immagine" in Safari e in Chrome e incollare: un allegato, non l'indirizzo. Copiare un PDF nel Finder e incollarlo nel corpo: diventa un allegato col suo nome. Copiare una cella di Numbers o di Excel che contiene un link e incollarla nel corpo: si incolla come testo, non come immagine; lo stesso per un intervallo di celle. Le stesse prove nella risposta dentro la conversazione e a schermo intero. Modifica ▸ Incolla fa lo stesso di ⌘V. Inviare a se stessi: gli allegati arrivano e si aprono.

## CHANGELOG.md: Unreleased

- **Paste an image or a file into a message.** ⌘V of a screenshot or of
  an image copied from a browser or Preview attaches it as `image.png`;
  files copied in Finder are attached too, instead of pasting their
  names. Before, the paste did nothing. Gmail puts a pasted image inside
  the text; DreaMail attaches it, as it has no inline images in messages
  yet. Text pastes as before.
