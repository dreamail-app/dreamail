# feat/notch-arrows

## docs/piano-sviluppo.md: Stato

| — | `feat/notch-arrows` | — | Unito (livello basso rischio): frecce per scorrere le notifiche nel notch (DEC-306). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-512** Frecce nel notch (branch `feat/notch-arrows`, DEC-306): con tre mail in attesa, in alto compare "‹ 1 of 3 ›"; le frecce mostrano le altre senza cambiare nulla in Posta in arrivo, e restano sotto il puntatore anche tra pillole di altezza diversa. Prima e ultima hanno la freccia spenta. Una risposta iniziata si ritrova tornando indietro. Archive sull'ultima mostra quella prima. Con una sola mail le frecce non ci sono. Con VoiceOver si leggono "Previous notification", "1 of 3" e "Next notification".

## CHANGELOG.md: Unreleased

- **Arrows in the notch.** With more than one new mail waiting, "‹ 1 of 3 ›"
  at the top of the pill moves between them. A reply you started stays with
  its mail.

## docs/registro-decisioni.md: Decisioni

| DEC-306 | **Frecce per scorrere le notifiche nel notch** | Scelta dell'owner (2026-12-26), segue DEC-303: con "Until I close it" la X chiude tutta la coda, e per vedere la mail successiva serviva un'azione. Con almeno due notifiche, le pillole di mail hanno in alto "‹ 1 of 3 ›" al posto di "+N" ("Sending…" e "Sent" tengono "+N"), con ogni durata; in alto perché le frecce non si spostino quando cambia l'altezza. Scorrere non tocca le mail: quella lasciata resta in coda, con la risposta iniziata. Non si gira in tondo. Dopo un'azione si passa alla successiva, o a quella prima se era l'ultima. Con 4, 6 o 12 secondi la mail lasciata indietro è già stata vista: se ne va quando scade l'ultima, tranne se ha una risposta iniziata, che torna a schermo. Un nuovo messaggio in una conversazione lasciata indietro torna in fondo alla coda (con un codice passa davanti, DEC-304). Le frecce non hanno l'attesa contro il doppio clic delle altre azioni, che resta sui pulsanti della pillola appena comparsa. |

## docs/registro-decisioni.md: Versioni

| 2026-12-26 | **2.30** | Aggiunta DEC-306: frecce per scorrere le notifiche nel notch. |
