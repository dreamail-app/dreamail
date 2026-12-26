# fix/list-and-reader-jumps

## docs/piano-sviluppo.md: Stato

| — | `fix/list-and-reader-jumps` | — | Unito (livello standard): quattro salti visivi, ognuno misurato nell'app demo prima e dopo. Aprire un messaggio sotto uno lungo aperto non porta più fuori posto; una conversazione aperta per la prima volta compare già al suo posto (DEC-314); la lista non corre più da sola quando si scorre in su dopo un salto; Invio nella composizione non mostra più la barra di scorrimento. |

## docs/piano-sviluppo.md: Prove

- ☐ **C-522** Aprire un messaggio sotto uno lungo (branch `fix/list-and-reader-jumps`): in una conversazione con un messaggio lungo aperto, scorri fino alla sua fine e fai clic sul messaggio chiuso subito sotto. Il lungo si chiude e l'intestazione cliccata resta visibile, senza finire a metà del testo. Se la conversazione ora è corta, l'intestazione può salire o scendere fin dove arriva l'inizio della conversazione.
- ☐ **C-523** Apertura di una conversazione (branch `fix/list-and-reader-jumps`, DEC-314): con il riquadro di lettura visibile, apri con il clic alcune conversazioni HTML lontane tra loro e mai aperte. Ognuna compare in un colpo solo, senza vuoto e senza spostarsi; fino ad allora resta quella di prima, per un attimo. La prima conversazione dopo l'avvio può ancora assestarsi una volta. Apri poi più conversazioni in rapida successione: alla fine resta l'ultima. Con la freccia "Next" seguita subito da Elimina va nel cestino la nuova, non quella di prima.
- ☐ **C-525** Scorrere in su dopo un salto (branch `fix/list-and-reader-jumps`): in una lista lunga trascina la barra di scorrimento verso il fondo, poi scorri in su piano con il trackpad. Le righe seguono le dita, senza scatti. Ripeti con densità Compatta e Comoda e con la lista stretta (righe su tre linee): l'altezza delle righe è quella di prima. In fondo alla lista "Load older conversations" è basso come prima e carica da solo.
- ☐ **C-526** Invio nella composizione (branch `fix/list-and-reader-jumps`): con le barre di scorrimento "Durante lo scorrimento" (Impostazioni di Sistema → Aspetto), scrivi e premi Invio più volte, in un testo corto e in uno più lungo della finestra. La barra non compare; compare quando scorri, con il trackpad e, se ne hai uno, con la rotella del mouse.

## CHANGELOG.md: Unreleased

- **Fewer jumps while reading.** Opening a message below a long open one
  keeps the header you clicked in view. A conversation you open for the first
  time appears already in place, instead of moving when its text is laid out.
- **Steadier list and compose.** Scrolling up in a long list after a jump no
  longer makes the rows run ahead of your fingers, and the scroll bar no
  longer flashes in compose each time you press Return.

## docs/registro-decisioni.md: Decisioni

| DEC-314 | **La conversazione aperta compare quando è pronta** | Con il riquadro di lettura visibile, al clic su una conversazione il cui testo HTML più recente non è mai stato misurato resta visibile quella di prima finché il testo ha la sua altezza, al massimo 300 ms dal primo clic, anche se intanto se ne aprono altre (`ReadingPaneHold`). Prima la nuova compariva subito attorno a un'altezza stimata e si spostava, fino a 363 pt nell'app demo. Oltre i 300 ms si apre come prima. Intanto barra degli strumenti, tasti e menu agiscono già sulla nuova. Una conversazione archiviata o eliminata non resta mai visibile. Limite: il primo testo dopo l'avvio si assesta ancora una volta, perché la larghezza del riquadro non è nota. |

## docs/registro-decisioni.md: Versioni

| 2026-12-26 | **2.38** | Aggiunta DEC-314: la conversazione aperta compare quando è pronta. |
