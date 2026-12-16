# fix/archive-keeps-unread

## docs/piano-sviluppo.md: Stato

| — | `fix/archive-keeps-unread` | — | Unito (livello standard): archiviare non segna più come letto, come Gmail web; anche l'annullamento rimette solo la Posta in arrivo (DEC-264). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-451** Archiviare lascia non letto (branch `fix/archive-keeps-unread`, DEC-264): con una conversazione non letta nella Posta in arrivo, archiviala con `e` senza aprirla (o prima del ritardo di lettura), poi Annulla: torna nella Posta in arrivo ancora non letta. Archiviala di nuovo: in Gmail web, in Tutti i messaggi, resta non letta. Il conteggio della Posta in arrivo, il badge del Dock e il menu della barra la tolgono dai non letti mentre è archiviata e la rimettono dopo Annulla. Lo stesso con la selezione multipla, il pulsante della riga e Archive della notifica.

## CHANGELOG.md: Unreleased

- **Archiving no longer marks mail as read.** As in Gmail on the web,
  Archive only takes a conversation out of the Inbox: an unread
  conversation stays unread in All Mail and its labels, and Undo puts it
  back in the Inbox as it was. This holds for every way to archive: the
  row and toolbar buttons, `e`, `]` and `[`, a multi-select, "Select all",
  the notification and the notch pill, and Send + archive.

## docs/registro-decisioni.md: Decisioni

| DEC-264 | **Archiviare non segna come letto, come Gmail web** | Decisione del proprietario del 16/12/2026. Archiviare toglie solo INBOX, in locale e su Gmail (`modify` con `removeLabelIds: ["INBOX"]`); lo stato letto o non letto resta com'era. L'annullamento rimette solo INBOX (quando la conversazione l'aveva) e non tocca lo stato di lettura. Vale per ogni percorso di archiviazione: pulsante della riga e della barra, `e`, `]` e `[`, selezione multipla, "Select all N conversations" (DEC-262), Archive della notifica (DEC-217) e della pillola del notch (DEC-218), Send + archive (DEC-182) e Silenzia (DEC-098, che già toglieva solo INBOX). Le regole del segnare come letto all'apertura (DEC-123) non cambiano: una conversazione archiviata prima che scada il ritardo del riquadro di lettura resta non letta, come in Gmail. Prima l'app toglieva anche UNREAD, perché l'avanzamento della selezione annulla il ritardo; quel motivo non vale più. I conteggi dei non letti (Posta in arrivo, badge del Dock, menu della barra) contano solo la posta in arrivo e quindi escludono la conversazione archiviata; le etichette la contano, come Gmail. |

## docs/registro-decisioni.md: Versioni

| 2026-12-16 | **1.86** | Aggiunta DEC-264: archiviare non segna come letto, come Gmail web. |
