# Analisi — Foto non disponibili dopo l'espulsione della scheda SD

**Stato:** implementata (ADR-020 accettato) · **Data:** 3 dicembre 2026 · **Requisiti:** F-16 (nuovo), precisa F-11, F-12, F-13 · **Decisione:** ADR-020 (proposta) · **Scenari:** T-38…T-44

> Issue GitHub: [RizzoG99/social-media-optimiser#31](https://github.com/RizzoG99/social-media-optimiser/issues/31). Questo file è la copia versionata dell'analisi. Decisioni dell'utente (3 dicembre 2026): riconoscimento della scheda rimontata tramite UUID del volume; lettura mappata solo dai dischi interni fissi; con "Esporta e apri…" la conferma di sostituzione ricompare per le foto non disponibili modificate.

## Contesto e problema

Il set di foto vive in memoria (ADR-005, ADR-014), ma gli originali restano dove l'utente li ha scelti (F-08). Solo la foto attiva è decodificata, quindi l'app torna a leggere il file in tre punti:

- `EditorModel.select(_:)` crea `ImageDocument(url:)` a ogni cambio foto.
- `exportAll(to:)` rilegge ogni originale non attivo (`loaded ?? ImageDocument(url: source)`).
- L'import legge ogni file una volta per la miniatura e poi rilascia il documento.

Se il volume viene espulso dopo l'import (scheda SD, chiavetta, disco esterno, condivisione di rete), la foto non si apre più e Esporta tutto fallisce con "Impossibile leggere l'immagine." oppure con l'errore di Foundation. Intanto modifiche, preset, cronologia e valutazione sono ancora in `PhotoItem`. L'utente non capisce che basta reinserire la scheda, e la pellicola non mostra nulla di diverso.

Il caso tipico è il flusso del fotografo: inserisce la scheda, importa la cartella `DCIM/…` senza copiarla, lavora e prima o poi la scheda viene tolta, a volte senza espellerla.

### Lettura mappata in memoria (verificato)

`ImageDocument(url:)` legge con `Data(contentsOf: url, options: .mappedIfSafe)`. Per JPEG, PNG e HEIC `CGImageSourceCreateImageAtIndex` restituisce una `CGImage` **a decodifica differita**: i pixel si leggono da quei `Data` al primo rendering e possono essere riletti se la cache di ImageIO viene liberata. Il documento della foto attiva quindi **non è indipendente dal file** se i dati sono mappati: un rendering dopo l'espulsione tocca pagine non più leggibili e il kernel invia SIGBUS, che termina l'app senza salvare nulla. I RAW sono sviluppati in una bitmap all'import (ADR-015) e il proxy è già una bitmap, ma la sorgente a piena risoluzione dei formati non RAW resta legata ai `Data`.

Prova del 3 dicembre 2026 su macOS 27.2.1, con un programma di prova fuori dal repository: un file da 30 MB su un'immagine disco montata (`hdiutil attach -nobrowse`), letto a cache fredda (volume appena montato), poi `hdiutil detach -force` e lettura di tutte le pagine:

| Lettura | exFAT | FAT (MS-DOS) | APFS |
|---|---|---|---|
| `.alwaysMapped` | **SIGBUS** (uscita 138 = 128 + 10) | non provato | non provato |
| `.mappedIfSafe` | nessun crash | nessun crash | nessun crash |
| senza opzioni | nessun crash | non provato | non provato |
| `.alwaysMapped`, espulsione normale (`hdiutil detach` senza `-force`) | espulsione rifiutata: "Resource busy" | non provato | non provato |

Conclusioni:

- Il meccanismo è reale: un file davvero mappato su un volume rimosso fa terminare l'app. Con un'espulsione normale il sintomo è diverso: la mappatura tiene il file in uso e macOS rifiuta l'espulsione finché SocialFrame è aperta. Il crash arriva con l'espulsione forzata o con la scheda tolta fisicamente.
- Con `.mappedIfSafe` Foundation, su questi volumi, ha evidentemente copiato i dati invece di mapparli. La regola che decide cosa è "sicuro" non è documentata e può cambiare tra versioni di macOS. Non va data per acquisita.
- Su immagini disco `volumeIsInternal` è `nil`, `volumeIsRemovable` e `volumeIsEjectable` sono `true`, `volumeIsLocal` è `true`.
- Non provati: lettore SD reale (interno o USB), SSD USB (espellibile ma non rimovibile), condivisioni di rete, volumi interni con file troncati da altri processi.

## Utenti e flusso

Il fotografo importa da una scheda, modifica alcune foto, espelle la scheda o la toglie, continua a lavorare sulla foto aperta, scorre la pellicola, prova a esportare tutto. Deve capire quali foto non sono raggiungibili e perché, non perdere nulla di quello che ha fatto e ritrovare tutto reinserendo la scheda, senza riaprire il set.

## Requisiti funzionali

### F-16 Foto non disponibili

- **Stato per foto.** Ogni foto del set è *disponibile* o *non disponibile*, con un motivo: volume espulso (con il nome del volume), file mancante, file diverso. Lo stato vive in `PhotoItem`, come la valutazione: fuori da `EditorSnapshot`, cronologia, `revision`, `PhotoStatus` ed export (ADR-018). Non è una modifica: non tocca annulla/ripristina né il badge "modificata".
- **Rilevamento.** Allo smontaggio di un volume (`NSWorkspace.didUnmountNotification`) le foto che stanno su quel volume diventano non disponibili; al montaggio (`didMountNotification`) e alla rinomina (`didRenameVolumeNotification`) tornano disponibili le foto il cui file è di nuovo raggiungibile **ed è lo stesso file** (vedi Identità del file). Senza notifica, una lettura fallita perché il file non esiste segna la foto come non disponibile (domanda 2).
- **Identità del file.** All'import si registrano UUID del volume (`volumeUUIDStringKey`), percorso relativo alla radice del volume, dimensione e data di modifica del file. Una foto torna disponibile solo se dimensione e data coincidono; altrimenti resta non disponibile con il motivo "file diverso". Le schede della stessa fotocamera hanno lo stesso nome di volume (`EOS_DIGITAL`, `NO NAME`) e gli stessi nomi di file (`DCIM/100CANON/IMG_0001.JPG`): senza questo controllo una scheda diversa caricherebbe una foto diversa sotto le modifiche di un'altra.
- **Pellicola.** Badge "non disponibile" proprio (simbolo di sistema di un disco con una croce, in basso a destra, libero), distinto dall'attenuazione di "Non mi piace". La miniatura resta. Il valore accessibile della cella aggiunge "non disponibile, scheda «NOME» espulsa" (o il motivo), insieme a valutazione e stato; il badge non è l'unico segnale.
- **Selezione di una foto non disponibile.** Si può selezionare e la navigazione non la salta (domanda 1). Il canvas mostra la miniatura con un messaggio sovrapposto: "Reinserisci la scheda «NOME» per modificare questa foto." (o "Il file è stato spostato o eliminato." / "Sulla scheda c'è un file diverso."). La barra di stato ripete il messaggio. Nessun avviso modale. Modifica, strumenti, export singolo, Autolivella e Mostra originale sono disattivati; la valutazione resta possibile (ADR-018).
- **Foto attiva al momento dell'espulsione.** Se il documento è già in memoria, la foto resta modificabile ed esportabile (vedi Lettura degli originali). La pellicola mostra comunque il badge e la barra di stato avvisa: "Scheda «NOME» espulsa: la foto aperta resta modificabile finché non cambi foto." Lasciandola, il documento viene rilasciato come oggi (ADR-014) e la foto diventa come le altre non disponibili.
- **Esporta tutto.** Salta le foto non disponibili, tranne la foto attiva con documento in memoria. Il pannello e il riepilogo le elencano a parte rispetto agli errori ("2 foto non disponibili saltate: reinserisci la scheda «NOME»."). I loro nomi non contano come conflitti, come per le rifiutate. Il comando è disabilitato se nessuna foto è esportabile (tutte rifiutate o non disponibili). Le foto esportate passano a "esportata" come oggi.
- **Protezione delle modifiche.** Una foto non disponibile con modifiche non esportate **resta protetta** (diversamente da "Non mi piace", ADR-018): reinserendo la scheda si può ancora esportarla. Sostituisci il set, Rimuovi dal set e l'uscita chiedono conferma come oggi; il testo della conferma indica quante foto protette non sono disponibili.
- **Rimuovi dal set** funziona anche su una foto non disponibile; il file non si tocca.
- **Gli originali non si toccano.** Nessun segnalibro persistente (con i progetti di ADR-022 il segnalibro si salva nel progetto, mai sull'originale), nessun attributo esteso, nessuna copia automatica della scheda in una cartella dell'app (fuori perimetro, vedi sotto).

### Lettura degli originali

- `ImageDocument(url:)` mappa il file solo se il volume è interno e non rimovibile né espellibile (`volumeIsInternal == true`, `volumeIsRemovable == false`, `volumeIsEjectable == false`); in tutti gli altri casi (esterno, rimovibile, espellibile, di rete, valore sconosciuto) legge i byte in memoria (`Data(contentsOf:)` senza opzioni di mappatura). La scelta è una funzione pura testabile (per esempio `readingOptions(isInternal:isRemovable:isEjectable:)`) e non dipende dalla regola non documentata di `.mappedIfSafe`.
- Con i dati in memoria la `CGImage` differita della foto attiva si decodifica sempre da RAM: la foto resta modificabile ed esportabile dopo l'espulsione, come chiede l'issue.

## Requisiti non funzionali

- **Nessun crash** con un volume rimosso, espulso o forzato, durante rendering, export, Autolivella o Mostra originale della foto attiva.
- **Nessun I/O sul MainActor:** il controllo dell'identità al montaggio (stat di dimensione e data di pochi file) avviene fuori dal MainActor; il model applica il risultato solo se il volume e la generazione del set sono ancora quelli (stesso schema di `revision`/`documentGeneration`).
- **Nessuna lettura in background dei file:** niente polling, niente FSEvents. Lo stato cambia per notifica di volume o per una lettura fallita richiesta dall'utente.
- **Memoria:** leggere senza mappare tiene in RAM i byte codificati della foto attiva per tutta la sua apertura, fino a 512 MB (limite di F-01), tipicamente 5–60 MB per JPEG e RAF. Durante l'import e l'export lo stesso costo è transitorio, una foto alla volta. Sui volumi interni il costo non cambia.
- **Osservazione (ADR-016):** disponibilità e motivo entrano in `FilmstripValues.Cell` (e in `==`), le condizioni di disabilitazione in `ShellValues`, `InspectorValues`, `StatusValues` ed `EditorMenuState`. Il pan non li cambia.
- **Localizzazione:** messaggi e conteggi in it/en, con regole plurali in `Localizable.stringsdict`.
- **Offline:** nessuna rete; un volume di rete è trattato come qualunque volume non interno.

## Casi limite

| Caso | Comportamento proposto |
|---|---|
| Scheda tolta senza espellerla | macOS invia comunque `didUnmountNotification` (verificato con `detach -force` su immagine disco; da confermare su lettore reale): stesso comportamento dell'espulsione. |
| `willUnmount` | Non usata: l'espulsione può essere rifiutata o fallire. Fa fede `didUnmount`. Poiché i file non mappati non restano aperti, l'app non blocca "Espelli" (con un file mappato l'espulsione normale viene rifiutata, verificato). |
| Lettura fallita prima che arrivi `didUnmount` (selezione immediata dopo l'espulsione, notifica persa) | Anche un volume smontato dà "file inesistente": se la radice del volume registrata non è più montata il motivo è "volume espulso" con "Reinserisci la scheda «NOME»", non "file mancante". |
| Volumi con nomi che sono prefissi (`SD` e `SD 1`) | Il volume di una foto si confronta per uguaglianza dell'URL del volume registrato (o dei componenti del percorso), mai per prefisso di stringa: smontando `SD` restano disponibili le foto di `SD 1`. |
| Espulsione durante l'apertura di una foto (`select`) | La lettura fallisce: la foto diventa non disponibile con il messaggio dedicato, non con l'errore generico. Vale la regola attuale sui risultati obsoleti. |
| Espulsione durante Esporta tutto | Le foto non ancora esportate di quel volume falliscono la lettura e finiscono nel riepilogo come non disponibili, non come errori. Lo stato di ogni foto era già fissato all'avvio. |
| Espulsione durante un import | I file non letti finiscono nel riepilogo dei file non importati, come oggi; nessun nuovo stato. |
| Destinazione di export sulla scheda espulsa | Errore di scrittura riepilogato come oggi; fuori dallo scopo di F-16. |
| Foto attiva su volume espulso, poi cambio foto | Il documento si rilascia; tornando alla foto compare il messaggio "Reinserisci…". |
| Stesso nome di volume, scheda diversa | UUID diverso o file con dimensione/data diverse: la foto resta non disponibile, motivo "file diverso". |
| Volume rimontato come `/Volumes/NOME 1` | Riconosciuto dallo UUID; il percorso della foto viene aggiornato (domanda 3). |
| Volume rinominato nel Finder | `didRenameVolumeNotification` con vecchio e nuovo URL: percorsi aggiornati con la stessa regola dello UUID. |
| Volume senza UUID (alcuni file system di rete) | Ripristino solo allo stesso percorso, con controllo di dimensione e data. Limite documentato. |
| File spostato, rinominato o eliminato sul volume ancora montato | Errore "file inesistente" alla lettura: foto non disponibile, motivo "file mancante". Si ricontrolla alla selezione successiva e al montaggio. |
| Altri errori di lettura (permessi, file corrotto) | Errore come oggi, la foto non cambia stato. |
| File modificato da un altro programma sul volume montato | Fuori perimetro: oggi la rilettura usa il nuovo contenuto senza avvisi; da valutare a parte. |
| File iCloud senza dati locali | Fuori perimetro: la lettura li scarica o fallisce come oggi. |
| Duplicati e protezione originali dopo un cambio di percorso | `ExportPlan.fileKey`, il controllo duplicati all'import e `protectedOriginals` usano il nuovo percorso; il percorso vecchio non protegge più nulla perché non esiste. |

## Domande aperte e raccomandazioni

### 1. Selezione di una foto non disponibile: avviso modale, barra di stato o salto?

**Raccomandazione: selezione permessa, nessun salto, messaggio sovrapposto al canvas più testo nella barra di stato, nessun avviso modale.**

- Le HIG macOS riservano gli avvisi alle informazioni importanti e rare; scorrendo con ⌘→ un set con dieci foto non disponibili si avrebbero dieci avvisi consecutivi. Il messaggio nel contenuto, accanto a ciò che manca, è il modello di Lightroom Classic per le foto mancanti e di Foto per gli originali non scaricati.
- Saltare la foto renderebbe la navigazione incoerente con la pellicola (la cella c'è ma non si raggiunge), impedirebbe di valutarla o rimuoverla dal set con i tasti, e nasconderebbe proprio la foto per cui l'utente cerca una spiegazione.
- Solo la barra di stato non basta: è testo breve e poco visibile (ADR-013); il canvas vuoto o con l'ultima immagine farebbe pensare a un errore.

**Conseguenza sul model:** oggi una foto selezionata ha sempre un documento decodificato. Con F-16 può esistere una selezione senza `document`. Vanno controllati i punti che presumono il contrario: `stashActive`/`activate` (salvare lo stato senza documento), `photoStatus`, `hasUnexportedChanges` (oggi `document != nil && …`), le guardie `document != nil` di modifica ed export, `canRate` (deve restare vero), e le condizioni di disabilitazione di toolbar, menu e inspector. La foto selezionata non disponibile mantiene in `PhotoItem` modifica, preset e cronologia: nulla si perde.

### 2. Lettura fallita per file mancante senza notifica: segnarla non disponibile?

**Raccomandazione: sì, ma solo per l'errore "file inesistente"** (`NSFileReadNoSuchFileError` / `ENOENT`, anche quando arriva da `resourceValues` prima della lettura). Lo stesso errore arriva da un volume già smontato, se la lettura precede la notifica o la notifica si perde: perciò si controlla se la radice del volume registrata all'import è ancora montata. Non montata → motivo "volume espulso" e "Reinserisci la scheda «NOME»"; montata → motivo "file mancante" e un messaggio proprio: "Il file «IMG_0001.JPG» non si trova più in «DCIM/100CANON». È stato spostato, rinominato o eliminato."

- Il risultato per l'utente è lo stesso di una scheda espulsa: la foto non si apre, le modifiche restano. Mostrarlo allo stesso modo evita un secondo percorso d'errore.
- Gli altri errori (permessi, file corrotto, formato non supportato) restano errori: segnarli non disponibili suggerirebbe che reinserire qualcosa li risolva.
- Lo stato si ricontrolla alla selezione successiva (una nuova lettura) e al montaggio di un volume: se il file è tornato ed è lo stesso, la foto torna disponibile. Nessuna sorveglianza continua del file system.
- Non si offre "Trova il file…" in questa issue: richiederebbe di ricollegare un percorso scelto dall'utente con controllo d'identità; possibile miglioramento successivo.

### 3. Volume rimontato con un percorso diverso (`/Volumes/NOME 1`)

**Raccomandazione: riconoscerlo tramite UUID del volume e percorso relativo, con lo stesso controllo di dimensione e data; senza UUID resta un limite documentato.**

- Il caso è comune: se un volume omonimo è già montato o il punto di montaggio non è stato liberato, macOS usa `NOME 1`. Con il solo percorso la foto resterebbe non disponibile pur con la scheda inserita, senza spiegazione.
- Il costo è contenuto perché l'identità serve comunque per la sicurezza (vedi F-16, Identità del file): allo stesso modo si gestisce la rinomina del volume.
- La prova su immagini disco exFAT e FAT del 3 dicembre 2026 restituisce uno UUID di volume valido; va confermato su una scheda reale. L'app non è in sandbox (nessun entitlement), quindi leggere il nuovo percorso non richiede un segnalibro con ambito di sicurezza; se l'app venisse messa in sandbox servirebbero segnalibri e questa decisione andrebbe rivista.

**Da confermare con l'utente:** in alternativa si può fare un primo passo con il solo stesso percorso (più controllo di dimensione e data) e lasciare il rimontaggio con altro nome come limite documentato. La raccomandazione resta il riconoscimento tramite UUID.

## Decisioni proposte (ADR-020)

**ADR-020 — Disponibilità degli originali su volumi rimovibili** (proposta; precisa ADR-014 e ADR-018).

- **Stato di disponibilità** in `PhotoItem` (enum con motivo: volume espulso con nome, file mancante, file diverso), fuori da snapshot, cronologia, `revision`, `PhotoStatus` ed export, come la valutazione. Non è persistito: il set vive in memoria (ADR-005).
- **Origine del file** registrata all'import in `PhotoItem`: URL e UUID del volume, percorso relativo, dimensione, data di modifica. Letti con `resourceValues` già nel task di import, fuori dal MainActor.
- **Rilevamento** in un oggetto separato dal model (`VolumeMonitor`), posseduto dall'app, che osserva `NSWorkspace.shared.notificationCenter` per mount, unmount e rinomina e chiama metodi del model: `volumeDidUnmount(at:)`, `volumeDidMount(at:)`, `volumeDidRename(from:to:)`. Il model non conosce `NSWorkspace`.
- **Dipendenze iniettate** nell'`init` di `EditorModel`, come `estimateLevel` (ADR-009): caricamento del documento (`(URL) throws -> ImageDocument`), lettura dell'origine e dell'identità di un file (`(URL) -> FileOrigin?`). I default usano `ImageDocument(url:)` e `resourceValues`.
- **Selezione senza documento** permessa per le foto non disponibili, con messaggio sul canvas e in barra di stato; nessun avviso, nessun salto in navigazione.
- **Lettura senza mappatura** degli originali fuori dai volumi interni fissi, decisa da una funzione pura in `SocialCore`.
- **Protezione:** le modifiche delle foto non disponibili restano protette; Esporta tutto le salta e le elenca a parte.

### Alternative scartate

| Alternativa | Motivo |
|---|---|
| Avviso modale alla selezione | Ripetuto durante la navigazione; contrario alle HIG per informazioni non rare. |
| Saltare le foto non disponibili in navigazione | Navigazione incoerente con la pellicola; impedisce valutazione e rimozione da tastiera. |
| Ripristino al solo stesso percorso, senza identità | Con schede della stessa fotocamera carica una foto diversa sotto le modifiche di un'altra. |
| Tenere in memoria il documento di ogni foto su volume rimovibile | Contrario ad ADR-014 (solo la foto attiva decodificata); memoria lineare nel numero di foto e nella loro dimensione. |
| Copiare automaticamente la scheda sul Mac all'import | Cambia F-08 (le foto restano dove le ha scelte l'utente) e occupa disco. La copia **facoltativa** è trattata a parte in [#32](https://github.com/RizzoG99/social-media-optimiser/issues/32) (`docs/analisi-copia-import.md`, F-17, ADR-021): le foto copiate non dipendono dalla scheda, F-16 resta necessario per quelle lette in posizione. |
| Segnalibri persistenti (`bookmarkData`) | Servono a ritrovare file tra avvii o in sandbox; il set non sopravvive al riavvio e l'app non è in sandbox. UUID e percorso relativo bastano. (Superato con i progetti, ADR-022: il set ora sopravvive al riavvio e ogni foto salva un segnalibro normale, non security-scoped, oltre ai percorsi e all'identità di F-16.) |
| Lettura sempre senza mappatura | Più semplice e copre anche troncamenti su volumi interni, ma aumenta la memoria residente della foto attiva anche dove la mappatura è sicura. **Da confermare con l'utente** se preferisce la semplicità. |
| Affidarsi a `.mappedIfSafe` | Nessun crash nelle prove, ma la regola non è documentata; il comportamento potrebbe cambiare. |
| Polling o FSEvents sui file del set | Lavoro continuo in background per un caso raro; le notifiche di volume e la lettura fallita bastano. |
| `willUnmountNotification` | Il volume può non essere espulso; fa fede `didUnmount`. |

## Criteri di accettazione

- [ ] Stato "non disponibile" per foto, con motivo, fuori da snapshot, cronologia, badge di stato ed export; aggiornato da smontaggio, montaggio e rinomina del volume.
- [ ] Reinserendo la scheda (stesso percorso o `NOME 1`) le foto tornano disponibili con modifiche, preset, cronologia e valutazione intatti; una scheda diversa con gli stessi nomi non le rende disponibili.
- [ ] Badge in pellicola distinto dalla valutazione, valore accessibile con il motivo; selezionando la foto compare il messaggio sul canvas e in barra di stato, senza avviso modale.
- [ ] ⌘← / ⌘→ e frecce della pellicola raggiungono anche le foto non disponibili; valutarle e rimuoverle funziona.
- [ ] La foto attiva già aperta resta modificabile ed esportabile dopo l'espulsione, anche in JPEG/PNG/HEIC.
- [ ] Esporta tutto salta le foto non disponibili, le elenca nel riepilogo separate dagli errori; è disabilitato se nessuna foto è esportabile.
- [ ] Modifiche non esportate di foto non disponibili protette da Sostituisci, Rimuovi e uscita.
- [ ] Lettura di un file mancante su volume montato: foto non disponibile con messaggio "file mancante"; altri errori invariati.
- [ ] Nessun crash con un originale mappato dopo l'espulsione (lettura senza mappatura sui volumi non interni).
- [ ] Test model su smontaggio, rimontaggio, rinomina e file diverso simulati, senza hardware.

## Scenari di test

| ID | Scenario | Risultato atteso |
|---|---|---|
| T-38 | Importare 4 foto da una scheda, modificarne 2 (una attiva), espellere la scheda | Le 4 celle mostrano il badge e VoiceOver legge "non disponibile, scheda «NOME» espulsa"; la foto attiva resta modificabile, la barra di stato lo spiega; nessun badge "modificata" cambia. |
| T-39 | Dopo T-38, scorrere con ⌘→ e selezionare una foto non disponibile; valutarla con P e rimuoverne un'altra | Nessun avviso modale; miniatura con "Reinserisci la scheda «NOME»…"; modifica ed export singolo disattivati; valutazione applicata; rimozione con conferma se ha modifiche. |
| T-40 | Reinserire la scheda; ripetere con un volume omonimo già montato (percorso `NOME 1`) e con una rinomina nel Finder | Le foto tornano disponibili con modifiche, preset, cronologia e valutazione; selezionandole si aprono; i percorsi aggiornati non creano doppioni all'import. |
| T-41 | Inserire un'altra scheda con lo stesso nome di volume e gli stessi nomi di file | Le foto restano non disponibili con motivo "file diverso"; nessuna foto si apre con le modifiche di un'altra. |
| T-42 | Esporta tutto con la scheda espulsa: foto attiva modificata, altre non disponibili, una rifiutata; poi tutte non disponibili tranne una rifiutata | Esportata la foto attiva; non disponibili e rifiutata saltate ed elencate a parte nel riepilogo; nessuna domanda di conflitto per i loro nomi; nel secondo caso il comando è disabilitato. Con "Esporta e apri…" la conferma di sostituzione ricompare indicando le foto non disponibili con modifiche. |
| T-43 | Con la scheda montata, rinominare o spostare nel Finder il file di una foto non attiva e selezionarla; poi rimetterlo a posto e riselezionarla | Messaggio "file mancante" senza errore generico; al ritorno del file la foto si apre. Un file corrotto dà invece l'errore di oggi. |
| T-44 | Foto JPEG attiva da un volume esterno; espellere a forza (`hdiutil detach -force` per un'immagine disco, o togliere la scheda), poi trascinare, Autolivella, Mostra originale, esportare | Nessun crash; anteprima, analisi ed export usano i dati in memoria; export con le dimensioni del preset. |

Test model proposti (non XCUITest), in un nuovo `Tests/SocialFrameTests/VolumeAvailabilityTests.swift`:

- Una cartella temporanea fa da "volume": `FileOrigin` iniettato la indica come radice con uno UUID fittizio. Spostando la cartella altrove e chiamando `volumeDidUnmount(at:)` le foto diventano non disponibili; rimettendola e chiamando `volumeDidMount(at:)` tornano disponibili.
- Rimontaggio con altro percorso: stessa radice spostata in `NOME 1`, stesso UUID fittizio → percorsi aggiornati, `ExportPlan.fileKey` coerente.
- File diverso: stesso percorso con contenuto di dimensione diversa → resta non disponibile.
- Selezione di una foto non disponibile: nessun caricamento chiamato (caricatore iniettato che conta le chiamate), `document == nil`, modifica ed export disattivati, `canRate` vero; tornando a una foto disponibile tutto si ripristina.
- Foto attiva dopo lo smontaggio: modifica, annulla ed export funzionano con il documento già caricato.
- Esporta tutto: richieste filtrate da una funzione pura (estensione di `ExportPlan.included`) con conteggi separati di rifiutate e non disponibili; conflitti calcolati senza di esse.
- Errore `NSFileReadNoSuchFileError` dal caricatore iniettato con radice del volume presente → "file mancante"; con radice assente (senza aver chiamato `volumeDidUnmount`) → "volume espulso"; un altro errore → stato invariato e messaggio d'errore.
- Volumi `SD` e `SD 1`: `volumeDidUnmount(at:)` di `SD` rende non disponibili solo le foto di `SD`.
- Protezione: `hasUnexportedItems` vero con una foto non disponibile modificata.
- Core: la funzione che sceglie le opzioni di lettura restituisce la mappatura solo per un volume interno, non rimovibile e non espellibile; ogni valore `nil` o rimovibile/espellibile → nessuna mappatura.

Il SIGBUS in sé non si prova nei test automatici (terminerebbe il processo di test): si verifica a mano con un'immagine disco come in T-44 e si annota in `docs/verifica.md`.

## Impatto sulla documentazione

- `docs/requisiti-prodotto.md`: nuovo **F-16**; in F-12 il badge "non disponibile"; in F-13 le foto saltate; in F-08 la nota che le foto su volumi rimovibili devono restare raggiungibili per essere riaperte.
- `docs/adr.md`: **ADR-020**; nota in ADR-014 (la selezione può non avere documento) e in ADR-016 (nuovi valori nelle porzioni).
- `docs/scenari-test.md`: sezione "Foto non disponibili (F-16, ADR-020)" con T-38…T-44.
- `docs/verifica.md`: esito dei test, collaudo con immagine disco e, se possibile, con scheda reale; prova SIGBUS di questa analisi e suoi limiti.
- `CLAUDE.md`: nell'architettura dell'app, stato di disponibilità e `VolumeMonitor` accanto a valutazione e set.
- `Localizable.strings` e `Localizable.stringsdict` (it, en) dell'app: badge, valori accessibili, messaggi del canvas, barra di stato, riepilogo di Esporta tutto, testo della conferma.
- `docs/analisi-set-foto.md`: riga nelle decisioni che rimanda a questa analisi.

## Rischi e limiti di verifica

- **Invariante "selezione = documento":** è il cambiamento più rischioso. Un controllo dimenticato può abilitare un comando senza documento (nessun crash, ma un'azione che non fa nulla) o, al contrario, disattivare la valutazione. Mitigazione: test model per ogni comando della toolbar e del menu con una foto non disponibile selezionata.
- **Ordine delle notifiche:** un rimontaggio rapido può arrivare mentre il controllo d'identità del precedente è in corso; serve un contatore per volume e scartare i risultati obsoleti. Il volume di una foto si confronta per uguaglianza, mai per prefisso del percorso (`/Volumes/SD` è prefisso di `/Volumes/SD 1/…`).
- **Memoria:** leggere senza mappare un file grande su volume esterno porta in RAM fino a 512 MB per la foto attiva; accettato perché la decodifica richiede comunque più memoria.
- **"Esporta e apri…":** poiché le foto non disponibili restano protette, dopo l'export la conferma di sostituzione ricompare (lo stesso tranello risolto in ADR-018 per le rifiutate, qui voluto). **Da confermare con l'utente** se preferisce che "Esporta e apri" sostituisca comunque il set dopo aver avvisato.
- **Rilevamento:** nessuna notifica per file spostati o volumi di rete che cadono senza smontarsi; li copre solo la lettura fallita.
- **Verifiche non ancora possibili:** le prove di questa analisi usano immagini disco; mancano lettore SD reale, SSD USB, volumi di rete e macOS 14/15. I valori di `volumeIsInternal`/`volumeIsRemovable`/`volumeIsEjectable` per il lettore SD integrato dei MacBook Pro vanno controllati su hardware; per questo la regola richiede tutti e tre, non solo `volumeIsInternal`.
- **Notifiche con montaggi senza Finder:** verificate con `hdiutil attach -nobrowse` (montaggio, `willUnmount` e `didUnmount` arrivano anche con `detach -force`); da ripetere con una scheda tolta fisicamente.
