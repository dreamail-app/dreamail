# feat/new-mail-sound

## docs/piano-sviluppo.md: Stato

| — | `feat/new-mail-sound` | — | Unito (livello basso rischio): la posta nuova suona col suono predefinito di macOS (#548); la pillola del notch suona se macOS permette i suoni a DreaMail; un lotto suona una volta (DEC-254). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-448** Suono della posta nuova (branch `feat/new-mail-sound`, DEC-254): con i suoni attivi per DreaMail in System Settings ▸ Notifications, una mail nuova suona; con i suoni spenti è silenziosa; lo stesso con lo stile Notch (suono di avviso di sistema, System Settings ▸ Sound, che può differire dal suono di notifica delle notifiche di macOS); dopo sospensione o blocco, un gruppo di mail suona una volta sola.

## CHANGELOG.md: Unreleased

- **New mail plays the default sound.** Notifications for new mail, and the
  notch pill, now play the macOS alert sound unless you turn sounds off for
  DreaMail in System Settings → Notifications. A batch of mail that arrives
  together, for example after the Mac wakes, rings once.

## docs/registro-decisioni.md: Decisioni

| DEC-254 | **Suono della posta nuova** | Cambia la parte "Suono: nessuno" di DEC-218 (nessuna decisione di silenzio per le notifiche di macOS: `.sound` era chiesto ma mai impostato). La posta nuova usa `content.sound = .default`, anche con testo generico (DEC-014); se suona resta scelta dell'utente in System Settings, nessuna impostazione nuova. La pillola del notch suona col suono di avviso di sistema solo se `soundSetting` è attivo per DreaMail. Un lotto (stessa sincronizzazione, per esempio dopo la sospensione) suona una volta: solo la prima notifica porta il suono. Il beep del notch ignora Focus, come la pillola (DEC-218, DEC-236). Promemoria e invii programmati restano silenziosi. | Come Gmail sul web; il proprietario (#548). |

## docs/registro-decisioni.md: Versioni

| 2026-12-15 | **1.76** | Aggiunta DEC-254: suono della posta nuova, notifiche e pillola del notch. |
