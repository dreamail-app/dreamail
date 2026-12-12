# feat/compose-drag-recipient-chips

## docs/piano-sviluppo.md: Prove

- ☐ **C-359** Trascina un chip da A a Cc (e Bcc) come Gmail: il chip passa nel campo di arrivo e sparisce da A; rilasciato nello stesso campo non cambia nulla; se l'indirizzo c'è già nel campo di arrivo, sparisce solo dall'origine (branch `feat/compose-drag-recipient-chips`).
- ☐ **C-360** Trascina un chip fuori da DreaMail (es. in TextEdit): arriva l'indirizzo come testo; trascina un indirizzo testuale su un campo destinatari: diventa un chip (branch `feat/compose-drag-recipient-chips`).
- ☐ **C-361** VoiceOver sul chip: azioni "Move to Cc / Bcc / To" spostano il chip senza mouse; nel campo Invitati dell'evento il chip resta senza azioni di spostamento (branch `feat/compose-drag-recipient-chips`).

## CHANGELOG.md: Unreleased

- **Drag recipients between fields.** In compose, drag a recipient chip from
  To, Cc or Bcc to another of those fields and it moves there, as in Gmail.
  Dropping it on the same field does nothing, and an address already in the
  target is not added twice. Dragging a chip to another app gives the address
  as text, dropping an address as text on a field adds a chip, and VoiceOver
  gets "Move to To / Cc / Bcc" actions on each chip.
