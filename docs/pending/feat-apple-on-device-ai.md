# feat/apple-on-device-ai

## docs/piano-sviluppo.md: Stato

| — | `feat/apple-on-device-ai` | — | Unito (livello standard; review ponytail full e audit di sicurezza): provider "Apple (on this Mac)" con il modello sul dispositivo di Apple Intelligence (`FoundationModels`), per riassunti e triage; stato e motivo in Impostazioni → AI (DEC-221). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-386** Mac con Apple Intelligence acceso, build con AI (branch `feat/apple-on-device-ai`): Impostazioni → AI → "Model providers" mostra "Apple (on this Mac)" con "Runs on this Mac: no key, no download, no network…"; in "Model per task" compare solo per Summaries e Triage. Scelto per Summaries, nella demo inbox Summarize su un thread lungo dà un riassunto in italiano su un thread italiano e in inglese su uno inglese, con il Wi-Fi spento.
- ☐ **C-387** Apple Intelligence spento in Impostazioni di Sistema: la riga dice "Turn on Apple Intelligence in System Settings." e "Open System Settings" apre il pannello "Apple Intelligence e Siri"; un'attività già assegnata ad Apple resta nel suo menu e, avviata, mostra lo stesso motivo.
- ☐ **C-388** Triage su "Apple (on this Mac)" con "Auto-sort new mail" acceso e Ollama spento: dopo una sincronizzazione i nuovi thread ricevono le categorie, nessun avviso "Auto-sort needs a local model", e le risposte suggerite in una risposta arrivano dal modello Apple.

## CHANGELOG.md: Unreleased

- **Apple Intelligence on this Mac.** Settings → AI lists "Apple (on this
  Mac)", Apple's on-device model: no key, no download, and mail text never
  leaves your Mac. Pick it for Summaries and Triage (auto-sort and suggested
  replies). When it cannot run, the row says why, for example "Turn on Apple
  Intelligence in System Settings", with a button to that pane. Ask AI,
  drafts and writing suggestions need more than its context window and keep
  their models.

## docs/registro-decisioni.md: Decisioni

| DEC-221 | **Modello sul dispositivo di Apple come provider, senza cambiare i predefiniti** | Si aggiunge "Apple (on this Mac)" (`FoundationModels`, SDK macOS 27: `SystemLanguageModel.default`, solo questo, mai `PrivateCloudComputeLanguageModel`) accanto agli altri provider, senza sostituirne nessuno. Nessuna chiave, nessun download, nessuna rete: la richiesta non passa dal trasporto di rete, e con le funzioni AI spente nella build si rifiuta come le altre. Non è mai un predefinito: un'attività va su Apple solo se l'utente lo sceglie in "Model per task"; restano DEC-162 (primo provider ospitato collegato) e DEC-167 (Ollama solo con l'interruttore acceso), e chi ha già delle scelte le tiene. Gmail usa di default il suo modello (Gemini) senza chiedere; qui scegliere un modello resta dell'utente come per Ollama, e un ordinamento automatico che parte da solo su ogni messaggio sarebbe una sorpresa. Compare solo nelle attività che stanno nella sua finestra di contesto (4.096 token su macOS 27): Summaries e Triage; Ask AI e Handle with AI no (agente con strumenti, che il wire non mappa), Drafts e Writing suggestions dai 8.192 token in su (campioni di stile e testo citato non limitati dal taglio del thread). Il thread si taglia con lo stesso `LLMPrompts.threadContext` dei modelli locali, a (contesto − 1.024) × 2,5 caratteri. Nel menu compare se disponibile, o se l'attività lo usa già, così il menu mostra sempre la scelta che gira. Stato in Impostazioni → AI: pronto, "This Mac cannot run Apple Intelligence.", "Turn on Apple Intelligence in System Settings." (con il pulsante al pannello, URL `x-apple.systempreferences:` non documentato come quello delle notifiche) o "still getting ready". Conta come locale: l'ordinamento automatico gira con lui. |

## docs/registro-decisioni.md: Versioni

| 2026-12-12 | **1.42** | Aggiunta DEC-221: modello sul dispositivo di Apple come provider per riassunti e triage, senza cambiare i predefiniti. |
