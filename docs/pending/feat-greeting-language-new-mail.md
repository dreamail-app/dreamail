# feat/greeting-language-new-mail

## docs/piano-sviluppo.md: Stato

| — | `feat/greeting-language-new-mail` | — | Unito (livello basso rischio): la lingua del saluto di un nuovo messaggio segue l'ultima mail con il primo destinatario, poi l'oggetto, poi la lingua del Mac (DEC-246). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-432** Nuovo messaggio a un contatto con cui hai scambiato mail in italiano: il saluto fantasma è "Ciao Nome, " (non "Hi"); cambiando destinatario con uno inglese passa a "Hi".
- ☐ **C-433** Nuovo messaggio a un indirizzo senza mail locali: l'oggetto lungo in italiano ("Riunione di domani in ufficio") porta al saluto italiano; senza oggetto vale la lingua del Mac.

## CHANGELOG.md: Unreleased

- **Greeting language for new messages.** The greeting suggestion in a new
  message follows the language of your latest mail with the first recipient,
  then the subject, then the Mac's language, so an Italian contact gets
  "Ciao Anna," instead of "Hi Anna,".

## docs/registro-decisioni.md: Decisioni

| DEC-246 | **Lingua del saluto in un nuovo messaggio** | Ordine: ultima mail scambiata con il primo destinatario (snippet locale, nessuna rete), poi l'oggetto se abbastanza lungo, poi la prima lingua preferita del Mac se supportata (italiano), altrimenti inglese. Mai dedotta dal dominio dell'indirizzo. Il tono resta com'era. |

## docs/registro-decisioni.md: Versioni

| 2026-12-15 | **1.68** | Aggiunta DEC-246 (lingua del saluto in un nuovo messaggio). |
