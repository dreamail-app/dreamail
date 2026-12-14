# perf/memory-release

## docs/piano-sviluppo.md: Stato

| — | `perf/memory-release` | — | Unito (livello standard; review ponytail full e audit di sicurezza): meno memoria residente. Quando l'app passa in secondo piano o viene nascosta libera ciò che finora liberava solo sotto pressione di memoria (le viste web parcheggiate, ognuna un processo WebContent, le conversazioni in cache e le cache di pagina di SQLite), senza toccare la conversazione aperta; la composizione affiancata apre solo le 5 schede più recenti (le altre si aprono con un clic; `;` apre ancora tutto, come Gmail); ogni connessione di sola lettura al database tiene 8 MB di cache di pagina invece di 32 (lo scrittore resta a 32); la cache delle conversazioni ha un tetto di 32 MB che conta anche i documenti HTML preparati, oltre al limite di 10 conversazioni. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-426** Memoria a riposo (branch `perf/memory-release`): il proprietario usa DreaMail qualche minuto (↓/↑ tra conversazioni HTML), passa a un'altra app e dopo qualche secondo guarda Monitoraggio Attività: la memoria di DreaMail scende e i processi "DreaMail Web Content" restano al più quelli dei messaggi aperti; tornando all'app la conversazione aperta è intatta e ↓ apre la successiva (la prima volta senza anteprima pronta). In una risposta affiancata a una conversazione di più di 5 messaggi solo gli ultimi 5 sono aperti; un clic su uno più vecchio lo apre e `;` li apre tutti.

## CHANGELOG.md: Unreleased

- **Lighter in the background.** When you switch to another app or hide
  DreaMail, it now frees the prepared neighbour messages, the cached
  conversations and the database page caches, as it already did under
  memory pressure; the open conversation stays as it is. Side-by-side reply
  opens the newest 5 messages instead of every one (click an older one to
  open it; `;` still opens all), the database's read connections use a
  smaller page cache, and the conversation cache is capped by size as well
  as by count.
