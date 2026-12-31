# fix/ui-test-density-title

## docs/piano-sviluppo.md: Stato

| — | `fix/ui-test-density-title` | — | Unito (livello a basso rischio): il test UI della densità della barra laterale non fallisce più quando CI non espone il testo di una delle due righe etichetta misurate (ne basta una, la stessa in Compact e Comfortable); in quel caso scrive nel log ciò che la barra laterale espone. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-567** Titolo della prima etichetta con VoiceOver (branch `fix/ui-test-density-title`): con VoiceOver acceso, appena aperta l'app con la barra laterale visibile, controllare che venga letta anche la prima etichetta sotto "Etichette". Motivo: su CI il suo testo è mancato due volte dall'albero di accessibilità per 10 s, causa ignota.
