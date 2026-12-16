# fix/compose-attachments-wrap

## docs/piano-sviluppo.md: Stato

| — | `fix/compose-attachments-wrap` | — | Unito (livello a basso rischio): in compose gli allegati sono elencati uno per riga, come in Gmail web: nome (tagliato a metà se lungo, intero nel tooltip), dimensione tra parentesi e ×. Prima stavano in una sola riga di chip e dal terzo in poi finivano oltre il bordo della finestra. Oltre circa tre righe l'elenco scorre da solo, così corpo e barra degli strumenti restano visibili; vale nella finestra flottante e nella risposta in linea. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-466** Allegati in compose uno per riga (branch `fix/compose-attachments-wrap`): in un nuovo messaggio nella finestra flottante allega 5 allegati con nomi lunghi (per esempio PDF come "si_sicurezza_reti_mallardi_signed_signed.pdf"): ognuno ha la sua riga con nome, dimensione tra parentesi e ×, nessuno esce dal bordo; un nome lungo è tagliato a metà e il tooltip lo mostra intero. L'elenco scorre da solo e il corpo, la riga "Signed with your key …" (se c'è) e la barra con Invia restano visibili. Rifai lo stesso in una risposta in linea nel pannello di lettura. Il × toglie l'allegato giusto; trascinare file nel corpo li aggiunge ancora all'elenco.

## CHANGELOG.md: Unreleased

- **Compose lists every attachment.** Attachments in the compose window
  and in an inline reply now sit one per row, as in Gmail: the name (cut
  in the middle when long, whole in the tooltip), the size and ×. They no
  longer run off the edge of the window in a single row of chips. Past
  about three rows the list scrolls on its own, so the body and the
  toolbar stay in view.
