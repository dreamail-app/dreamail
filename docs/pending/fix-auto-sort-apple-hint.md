# fix/auto-sort-apple-hint

## docs/piano-sviluppo.md: Stato

| — | `fix/auto-sort-apple-hint` | — | Unito (livello a basso rischio): in Impostazioni → AI, con Ollama spento e Triage su un modello ospitato o su nessuno, la scritta sotto "Auto-sort new mail" mandava solo a Ollama, anche se il modello di Apple va bene per l'ordinamento (DEC-221). Ora indica prima "Apple (on this Mac)" quando il menu di Triage lo offre, altrimenti resta il suggerimento di Ollama. La scritta segue subito la scelta fatta in "Model per task": prima restava fino a un nuovo ridisegno della pagina. La nota di Ollama spento cita solo i riassunti automatici sul Mac, che usano solo Ollama (DEC-167). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-502** Suggerimento per l'ordinamento automatico (branch `fix/auto-sort-apple-hint`): in Impostazioni → AI, con "Use Ollama" spento, "Auto-sort new mail" acceso e Triage su un modello ospitato, la scritta propone "Apple (on this Mac)"; scegliendo Apple per Triage sparisce subito; tornando a un modello ospitato ricompare subito.

## CHANGELOG.md: Unreleased

- **Auto-sort points to Apple's model too.** With Ollama off, Settings → AI
  suggested only Ollama for auto-sort. It now suggests Apple's on-device
  model when this Mac has it, and the note follows your Triage choice at once.
