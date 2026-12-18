# test/compose-attachment-remove

## docs/piano-sviluppo.md: Stato

| — | `test/compose-attachment-remove` | — | Unito (livello basso rischio): `ComposeAttachmentListUITests.testReplyListsEveryAttachmentAndRemoveWorks` falliva su un Mac con Xcode 27.3 ("× removes the file: 8 left"). Causa nel test: con la risposta nel pannello di lettura la lista è alta una riga (29,5 pt) e il test si fermava quando il centro della × cadeva a 0,25 pt dal bordo del ritaglio, dove il clic non raggiunge il pulsante. Ora scorre finché il centro è almeno 6 pt dentro la lista. Nessuna modifica all'app. |
