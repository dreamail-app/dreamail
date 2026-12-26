# fix/draft-attachments-kept

## docs/piano-sviluppo.md: Stato

| — | `fix/draft-attachments-kept` | — | Unito (livello standard): una bozza riaperta, o un inoltro, i cui file non si scaricano non li perde più. Il testo resta su questo Mac (Posta in uscita), la bozza su Gmail non si tocca, Send si rifiuta finché l'utente non sceglie Retry o la rimozione. Migrazione v110 (DEC-310). |

## docs/piano-sviluppo.md: Prove

- ☐ **C-516** Allegati della bozza mai persi (branch `fix/draft-attachments-kept`, DEC-310), con un account di prova e una bozza su Gmail con un allegato. (1) Senza rete, aprire la bozza: sopra il piè di pagina c'è la riga con il nome del file, "not loaded", Retry e ×. Chiudere senza modifiche: nulla nella Posta in uscita. (2) Riaprirla senza rete, scrivere una riga, aspettare "Saved locally", chiudere forzatamente l'app; riaprirla con la rete: la bozza è nella Posta in uscita con il triangolo, su Gmail web la bozza originale ha ancora il file. (3) Aprirla dalla Posta in uscita con la rete: il file torna una volta sola, poi la bozza su Gmail ha testo nuovo e file, e la Posta in uscita è vuota. (4) Di nuovo senza rete, riga presente: Send dice "Some attachments aren’t loaded…" e non invia; con × il file sparisce e Send parte (in coda). (5) Con un'immagine nel testo della bozza: dopo un fallimento, Retry senza modifiche la rimette al suo posto. (6) Con una chiave OpenPGP, attivare Encrypt mentre il file manca e chiudere: la bozza su Gmail resta, e l'avviso e il triangolo in Bozze lo dicono; dopo Retry sparisce. Rifarlo e scartare la riga da Bozze: sparisce anche la bozza su Gmail. (7) Con in Posta in uscita solo bozze con file mancanti: niente "Upload now", l'intestazione dice di aprire la bozza.

## CHANGELOG.md: Unreleased

- **Draft attachments are never lost to a failed download.** When the files of
  a reopened draft or of a forward can't be loaded, compose shows them with
  Retry and ×, and Send waits for your choice. Meanwhile your text is saved
  on this Mac and the draft in Gmail keeps its files.

## docs/registro-decisioni.md: Decisioni

| DEC-310 | **File della bozza non scaricati: la bozza su Gmail non si tocca finché l'utente non sceglie** (precisa DEC-097, DEC-157 e DEC-276) | Se i file di una bozza riaperta non si scaricavano, il salvataggio automatico sostituiva la bozza su Gmail con una senza file, unica copia persa, e Send inviava senza; anche una bozza chiusa durante lo scaricamento li perdeva se questo falliva. Idea da MishMail (aa6e63f, MIT), adattata. Ora la scheda sa quali messaggi hanno file non caricati (in corso o falliti). Finché ce n'è uno: il testo si salva nella Posta in uscita, che ricorda i file mancanti (v110) e non carica quella riga; la bozza su Gmail resta com'è; Send e Schedule si rifiutano con un messaggio breve. La riga del file in composizione offre **Retry** e × (rimozione voluta, dopo la quale si salva e si invia senza). Retry chiede solo i messaggi mancanti, quindi nessun file doppio. La chiusura riprova una volta; aprire la riga dalla Posta in uscita riprova da sé; il caricamento automatico della Posta in uscita no. Un crash o un'uscita dopo il salvataggio automatico (1,5 s) non perde il testo. **Inoltro** (anche di più messaggi e "Forward as attachment"): stessa riga e stessa regola, perché costa poco e partire senza file senza dirlo è un errore anche lì. **Per messaggio, non per file**: i file di un messaggio si caricano tutti o nessuno, quindi × li toglie tutti; anche un file che non si riesce a estrarre da una bozza cifrata conta come non caricato. **Limite**: inoltrando una propria risposta mentre la finestra di annullamento dell'invio è aperta, i suoi file risultano "not loaded" e Retry non può riuscire (il messaggio non è ancora su Gmail): usare × o inoltrare dopo l'invio. **Immagini nel testo**: Retry le rimette al loro posto se il testo non è cambiato dal fallimento, altrimenti tornano come allegati. **OpenPGP**: i file decifrati non entrano in un salvataggio verso Gmail: con Encrypt spento contano come mancanti; con Encrypt attivo la bozza in chiaro su Gmail si elimina solo quando i file ci sono o sono stati tolti, l'app lo dice (avviso, stato, riga in Bozze) e Discard da Bozze elimina anche quella (registrata nella stessa scrittura, quindi ritentata se manca la rete); un originale che non si decifra resta escluso come prima (DEC-097). Gmail web non ha un caso uguale: i file della bozza restano sul server. |

## docs/registro-decisioni.md: Versioni

| 2026-12-26 | **2.34** | Aggiunta DEC-310: file della bozza non scaricati, la bozza su Gmail non si tocca finché l'utente non sceglie. |
