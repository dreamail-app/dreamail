# test/compose-attachment-remove

## docs/piano-sviluppo.md: Stato

| — | `test/compose-attachment-remove` | — | Unito (livello basso rischio): `ComposeAttachmentListUITests.testReplyListsEveryAttachmentAndRemoveWorks` falliva su un Mac con Xcode 27.3 ("× removes the file: 8 left"). Causa nel test, misurata: con la risposta nel pannello di lettura la lista è alta 29,5 pt e il test si fermava non appena il centro della × era dentro la lista, a 0,25 pt dal bordo del ritaglio (non a fine scorrimento), dove il clic non rimuove il file. Scorrendo fino in fondo la riga intera entra nella lista, il centro della × sta circa 11 pt dentro e il clic rimuove il file: nessun difetto nell'app. Ora il test scorre finché il centro è almeno 6 pt dentro la lista. Nessuna modifica all'app. |
