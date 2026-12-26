# feat/suggestions-keep-ghost

## docs/piano-sviluppo.md: Stato

| — | `feat/suggestions-keep-ghost` | — | Unito (livello standard): suggerimenti di scrittura che restano mentre si scrivono le loro stesse parole (DEC-299, modifica DEC-149), senza nuova richiesta né sfarfallio, e pausa più lunga dopo i suggerimenti ignorati (da 400 ms, 100 ms in più per ciascuno, fino a 1.000 ms); accettarne uno o 10 minuti senza scrivere la riportano a 400 ms. Prova: C-503. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-503** Suggerimento che resta mentre lo si scrive (branch `feat/suggestions-keep-ghost`, build locale con AI attiva, DEC-299): con Impostazioni ▸ AI ▸ "Writing suggestions" acceso, comparso il testo grigio, scriverne le prime lettere, spazio iniziale compreso: il grigio si accorcia di una lettera alla volta senza sparire né spostarsi; Tab o → inseriscono il resto e un solo ⌘Z lo toglie; una lettera diversa, Canc, un clic o una freccia lo nascondono come prima. Con VoiceOver il suggerimento è letto una volta sola. Ignorati alcuni suggerimenti (5 o più caratteri diversi dopo ciascuno), il successivo compare dopo una pausa più lunga, al massimo un secondo; accettatone uno, la pausa torna breve. Una volta, con le previsioni in linea di macOS accese (Impostazioni di Sistema ▸ Tastiera ▸ Sorgenti di input ▸ Modifica ▸ "Mostra testo predittivo in linea"): potrebbero comparire come testo in composizione e nascondere il nostro grigio; annotare che cosa si vede.

## CHANGELOG.md: Unreleased

- **Writing suggestions stay while you type them.** Type the words of the
  grey suggestion and the rest of it stays, ready for Tab or →. When you
  keep ignoring suggestions, DreaMail waits a little longer before the next
  one, up to one second; accepting one brings back the short pause.

## docs/registro-decisioni.md: Decisioni

| DEC-299 | **Suggerimenti di scrittura: restano mentre li si scrive, meno frequenti se ignorati** (modifica DEC-149) | Sostituisce "ogni altro tasto lo nasconde" di DEC-149. (1) Se una modifica aggiunge solo testo al cursore e quel testo è l'inizio del suggerimento mostrato, quei caratteri escono dal testo grigio e il resto rimane, senza nuova richiesta e senza un nuovo annuncio di VoiceOver; Tab o → inseriscono il resto, un passo di annullamento. Il confronto è per caratteri interi (una "e" non inizia una "è"). Ogni altra modifica (anche una correzione automatica), spostamento, cancellazione o selezione lo nasconde come prima. Gli apostrofi e le virgolette singole tipografici del modello diventano dritti, come li scrive l'editor; i caratteri invisibili sono tolti. Scritto tutto, parte la pausa normale. Mentre lo si scrive lo nascondono ancora: impostazione spenta, Encrypt, saluto (che vince), metodo di input in composizione, perdita del focus. Le esclusioni sul testo (firma, righe di dati) valgono quando il suggerimento è chiesto e non si ripetono mentre lo si scrive: "Il 12 gennaio" passa per "Il 1", che da solo sembra una riga di dati, e in una firma nessun suggerimento può iniziare. (2) La pausa di 400 ms cresce di 100 ms per ogni suggerimento ignorato, fino a 1.000 ms; torna a 400 ms accettandone uno o dopo 10 minuti senza scrivere. Ignorato vuol dire 5 o più caratteri scritti oltre un suggerimento mostrato, oppure anche uno solo se intanto ne compare un altro, oppure Esc su di esso; uno che ricompare dopo un clic o il ritorno del focus non conta; ciascuno conta una volta e scriverlo non è ignorarlo. Nella finestra principale Esc salva e chiude il messaggio, come prima, e il conteggio finisce con esso. Solo in memoria, nessuna impostazione, un conteggio per messaggio in scrittura: vive nel controllore che già esiste per ognuno, senza stato condiviso da azzerare. | Meno richieste al provider e niente testo grigio che sparisce proprio quando è giusto. Che cosa faccia Gmail quando si scrivono le parole suggerite non è verificato: la guida di Google (support.google.com/mail/answer/9116836) parla solo di Tab, gli articoli pubblici dicono solo che continuando a scrivere il suggerimento sparisce e lo studio su Smart Compose (arXiv 1906.00080) solo che ogni tasto invia una richiesta. |

## docs/registro-decisioni.md: Versioni

| 2026-12-25 | **2.23** | Aggiunta DEC-299 (modifica DEC-149): i suggerimenti di scrittura restano mentre li si scrive; pausa più lunga dopo quelli ignorati. |
