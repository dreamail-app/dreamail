# feat/chat-sound

## docs/piano-sviluppo.md: Stato

| — | `feat/chat-sound` | — | Unito (livello a basso rischio): suono per i nuovi messaggi di Chat, solo suono, spento di default, DEC-263. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-450** Suono per i messaggi di Chat (branch `feat/chat-sound`, DEC-263): in Impostazioni → Appearance → Google Chat attiva "Play a sound for new Chat messages" e scegli un suono (l'anteprima suona). Con DreaMail in secondo piano ricevi un messaggio Chat: suona, nessun banner né pillola. Un tuo messaggio, la conversazione aperta con DreaMail attivo, lo schermo bloccato e la presentazione: silenzio. Opzione spenta: silenzio.

## CHANGELOG.md: Unreleased

- **A sound for new Google Chat messages.** Settings → Appearance → Google Chat
  has "Play a sound for new Chat messages" (off by default) and a choice of
  macOS sounds, played once when you pick one. One sound per batch of new
  messages from others, never a banner. Silent for your own messages, the
  conversation you are looking at, a locked screen, presenting, and at launch.

## docs/registro-decisioni.md: Decisioni

| DEC-263 | **Chat: solo un suono per i nuovi messaggi, nessun banner e nessun contenuto (chiarisce DEC-121)** | Decisione del proprietario del 16/12/2026. Opzione "Play a sound for new Chat messages", spenta di default, con la scelta di un suono di sistema (`/System/Library/Sounds`, letti a runtime, default Pop; l'anteprima suona alla scelta); chiavi `chatSoundEnabled` e `chatSoundName` nel backup delle impostazioni. Un suono per ogni lettura (sondaggio dell'elenco o lettura della conversazione aperta) che porta almeno un messaggio nuovo di altri, più recente di quanto già in cache per lo spazio (l'orologio del server, non quello del Mac; uno spazio senza messaggi in cache, come un nuovo DM, usa il più recente dell'account; nessun messaggio in cache, silenzio), al massimo un suono ogni 10 secondi. Silenzio: opzione spenta, propri messaggi, primo sondaggio dopo l'avvio, conversazione aperta e visibile con l'app attiva, schermo bloccato, presentazione (stessa verifica della pillola, DEC-236). Mai una `UNNotification` né la pillola per Chat; nessun testo, mittente o nome di spazio nei log né nel suono (DEC-121). La Chat non ha silenziamento: nulla da rispettare. Focus non si legge, per il motivo di DEC-236 (`INFocusStatusCenter` chiede l'entitlement Communication Notifications, che chiede un provisioning profile che una build Developer ID senza Apple Developer Program, #406, non può avere): il controllo è l'interruttore. |

## docs/registro-decisioni.md: Versioni

| 2026-12-16 | **1.85** | Aggiunta DEC-263: Chat, solo un suono per i nuovi messaggi (chiarisce DEC-121). |
