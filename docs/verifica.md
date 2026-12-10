# Verifica della versione 0.1

## Ritocchi dell'inspector e anello del canvas — 10 dicembre 2026

- Pulsanti −/+ di Zoom e Livella: il simbolo sta in un riquadro fisso 12 × 12 pt, perché `minus` è più basso di `plus` e il pulsante − risultava meno alto. A schermo i quattro pulsanti misurano 32 × 18.
- Dettagli esportazione: elenco puntato di sei righe brevi (it/en); VoiceOver legge l'elenco come un solo elemento, senza i pallini. Verificato a schermo in inglese con una build temporanea che apriva la sezione: `AXPress` in background non espande un `DisclosureGroup` del `Form`.
- Strumento clone: `Toggle` con stile pulsante e controllo grande al posto dell'interruttore. A schermo: spento grigio, acceso con l'accento e i controlli del timbro sotto; per l'accessibilità resta un interruttore ("Clone Tool").
- Anello di focus del canvas (A-01): visibile solo con la navigazione da tastiera di sistema attiva (`NSApp.isFullKeyboardAccessEnabled`, riletto a ogni cambio di focus); con il mouse il clic sulla foto non mostra più un bordo che sembra una selezione. Cambiare l'impostazione mentre il canvas ha il focus aggiorna l'anello solo al cambio di focus successivo. L'anello della pellicola resta com'era. A schermo, con la navigazione da tastiera spenta, un clic sulla foto non mostra l'anello; con la navigazione accesa non provato (avrebbe cambiato un'impostazione di sistema dell'utente).

## Collaudo nell'app reale dopo l'audit — 9 dicembre 2026

Copia di prova di `build-app.sh` con identificatore distinto (`it.socialframe.collaudo`), interfaccia in inglese, due JPEG 3000 px ricavati dagli sfondi di sistema; controllo del computer (accessibilità e tastiera reale), non XCUITest. Copia, preferenze e campioni cancellati dopo la prova.

- **Confermato a schermo:** con l'inspector nascosto, in Ritaglia, Invio applica il ritaglio ed Esc lo annulla; Modifica › Annulla toglie il ritaglio in un passo. Con il canvas a fuoco ⇧↓ riduce la selezione attorno al centro senza spostarla. Anello di focus visibile attorno alla foto dopo un clic sul canvas. Menu Immagine: Applica/Annulla ritaglio, Cambia sorgente ed Elimina timbri disattivati fuori contesto; Strumento clone dal menu passa a Strumenti con il clone acceso; dopo un timbro, Elimina timbri dal menu lo toglie. Rimuovi dal progetto mostra ⌫. Guide della destinazione disattivata per un formato senza guide. Il pannello di Importa foto… ha il pulsante "Import".
- **Difetto trovato e corretto:** la voce Elimina timbri compariva in italiano nell'interfaccia inglese (mancava la chiave senza conteggio); aggiunta in it/en.
- **Deciso e corretto:** ⌫ con il canvas a fuoco ha tolto la foto dal progetto senza conferma (foto senza modifiche da esportare), come annunciato per H-09. Dopo un parere di usabilità: Rimuovi dal progetto usa ⌘⌫ nel menu, ⌫ semplice resta solo nella pellicola (ADR-018), e ⌘⌫ si toglie mentre un campo dell'inspector ha il focus. Visto a schermo il 10 dicembre con tre foto: ⌫ con la foto a fuoco non fa nulla; ⌘⌫ nel campo Livella cancella solo il testo; ⌘⌫ con la foto a fuoco chiede conferma per una foto con modifiche non esportate; ⌫ nella pellicola toglie la foto selezionata senza modifiche; il menu mostra ⌘⌫. Limite: subito dopo aver lasciato il campo con un clic sulla foto, il primo ⌘⌫ è stato ignorato una volta (la scorciatoia torna al giro successivo); il secondo ha funzionato. È un errore dal lato sicuro. Dopo la code review: nei campi fuori dall'inspector (pannelli Esporta e Salva con nome, rinomina dal titolo) ⌘⌫, Invio ed Esc vanno al campo tramite `TextKeyForwarding`; non provato a schermo nei pannelli di sistema, che lo strumento di collaudo non comanda.
- **Corretto dopo il collaudo:** in Ritaglia con l'inspector aperto, Invio nel campo Livella confermava il valore e chiudeva anche il ritaglio senza applicare la selezione (AppKit controlla le scorciatoie Invio di menu e pulsante predefinito prima del campo). Ora, finché un campo dell'inspector ha il focus (`EditorToolState.editingText`), Applica/Annulla ritaglio perdono Invio ed Esc nel menu e nell'inspector e restano cliccabili. Visto a schermo il 10 dicembre: Invio nel campo conferma Livella, il ritaglio resta aperto con la selezione e Applica non è più evidenziato. Un clic sulla foto o sulla selezione chiude la modifica del campo e dà il focus al canvas (`focusCanvas`): visto a schermo, Applica torna predefinito e Invio applica il ritaglio con la Livella scritta; il trascinamento dell'inquadratura funziona come prima. Sulla miniatura di una foto non disponibile trascinamento e doppio clic non cambiano nulla e il progetto non risulta modificato (C-01). Cambiare Livella mantiene la selezione solo se ruotata entra ancora nel contesto; altrimenti riparte dall'inquadratura intera (comportamento esistente).
- **Non provato:** ⌘. ed Esc durante una copia da volume esterno, trascinamento di file sulla finestra, foto non disponibile (pizzico e cursore), Mostra/Nascondi pellicola senza progetto (il foglio di chiusura del progetto senza titolo non si poteva comandare), Tab tra i controlli, VoiceOver, Aumenta contrasto, due schermi di densità diversa, trackpad.

## Audit del codice: codice morto, data dei preset, test e limiti — 9 dicembre 2026

Pulizia senza cambi di comportamento né di formato del progetto (rilievi C-08, C-17…C-28): tolti `afterSuccess`, il parametro `mode` dell'import, il ramo irraggiungibile dell'export singolo, `Codable` su `FileOrigin`, `showGrid`, `EditorInspector.viewState`, `ProjectFile.snapshot(projectURL:)` e 21 chiavi di localizzazione mai lette (18 di SocialCore, `"×"`, `"Y"`, `"SocialFrame"` della UI, tutte con valore uguale alla chiave); `hasProxy` ora interno. La data di verifica dei preset è un giorno di calendario formattato nella lingua dell'utente ("November 12, 2026", "12 novembre 2026"; test). Attese e PNG di prova in `Tests/SocialFrameTests/TestSupport.swift`, con tempi uguali o più lunghi; limiti in `EditState.zoomRange`/`straightenRange`, `ImageDocument.maxFileBytes`/`maxSide`/`maxPixels`, `ImageRenderer.maxOutputSide`/`maxOutputPixels`. `swift test --enable-code-coverage`: **280 test, 0 errori** (247 SocialFrame di cui 2 saltati; 33 SocialCore). `./scripts/build-app.sh` riuscito. App reale non avviata: la data nell'inspector non è stata vista a schermo.

## Audit HIG e accessibilità: comandi nei menu, gesti, focus e annunci — 9 dicembre 2026

Toolchain locale Xcode 27.2 su macOS 27.2.1. Correzioni lato interfaccia dei rilievi H-01, H-02, H-03/C-04, H-04, H-09, H-14, H-15, A-01…A-04, C-01 (gesto) e C-03. Prove: test del model e dello stato dei menu (`MenuToolCommandsTests`, 9 test), non XCUITest: **l'app reale non è stata avviata**. Barra dei menu, tasti, focus, VoiceOver e trascinamento restano da collaudare (elenco sotto).

- **H-01:** `EditorToolState` è posseduto dal documento (`SocialFrameProject.tools`) e `EditorMenuState` ne ripubblica solo `cropping`, `cloneMode` e la presenza della sorgente, insieme ad anteprima del ritaglio, timbri, guide e copia in corso (ADR-016). Menu Immagine: Applica ritaglio (↩), Annulla ritaglio (⎋), Strumento clone, Cambia sorgente del timbro, Elimina timbri; menu Vista: Guide della destinazione. Condizioni come l'inspector più nessun progetto e Mostra originale. `applyCrop`/`cancelCrop` non agiscono fuori dal ritaglio: Invio dal menu e dal pulsante predefinito dell'inspector applicano un solo passo (test). Frecce del timbro e raggio non ripubblicano i menu (test).
- **H-02:** File › Interrompi copia ⌘.; Esc sul link della barra di stato solo fuori da Ritaglia, dove Esc annulla il ritaglio. Nessuna voce di menu ha due scorciatoie uguali.
- **H-03/C-04:** scala adattata, Dimensioni reali e doppio clic usano `@Environment(\.displayScale)` del canvas al posto di `NSScreen.main`.
- **H-04:** il trascinamento sulla finestra evidenzia il dettaglio con un bordo d'accento e accetta solo immagini (RAW compresi), cartelle e `.socialframe` (`OpenRouting.droppable`, test); senza file adatti il rilascio si rifiuta. Limiti: `dropDestination(for: URL.self)` evidenzia la destinazione per qualunque file, anche un `.txt`, e lo rifiuta solo al rilascio; nessun cursore "non consentito" prima del rilascio.
- **C-01 (gesto):** il pizzico chiama `setZoom(_:recordUndo: false)` invece di scrivere `model.edit.zoom`; pan, timbro, pizzico e doppio clic controllano `model.canEdit`; sulla miniatura di una foto non disponibile il cursore è la freccia e l'avviso con Individua… resta cliccabile. Il percorso del model è già coperto da `StaleWorkTests`; quello della vista no.
- **C-03:** il gruppo del formato attivo nella sidebar si apre anche quando cambia la piattaforma.
- **A-01:** anello d'accento attorno alla foto quando il canvas ha il focus (fuori dai pixel); anelli di canvas e pellicola pieni con Aumenta contrasto. Dal 10 dicembre 2026 quello del canvas solo con la navigazione da tastiera attiva (sopra).
- **A-02:** nel ritaglio ⇧ + frecce ingrandiscono (↑ →) o riducono (↓ ←) la selezione dell'1% attorno al centro (`CropSelectionGeometry.resized`, test); la selezione per VoiceOver ha valore (lato e centro), azione regolabile e azioni Ingrandisci/Riduci selezione; le 8 maniglie hanno nomi distinti.
- **A-03:** `AccessibilityNotification.Announcement` (macOS 14.0 nell'SDK) tramite `EditorModel.announce`, iniettabile: esito di export, Esporta tutto, import di più foto o dopo una copia (anche interrotta) ed esito di Autolivella. Mai avanzamenti; gli errori restano negli avvisi; l'import di una sola foto in un progetto vuoto non si annuncia (l'esito è la foto sul canvas). Test su import e Autolivella con l'annuncio iniettato: che VoiceOver parli davvero in una finestra AppKit non è provato; se resta muto, il ripiego è `NSAccessibility.post(element: hostWindow, notification: .announcementRequested, userInfo:)`.
- **A-04:** azione del timbro solo in modalità clone; le azioni Sposta dicono cosa spostano (inquadratura, selezione, destinazione); nel ritaglio anche Ingrandisci/Riduci selezione.
- **Minori:** ⌫ mostrato su Rimuovi dal progetto (H-09). Allarga il comportamento: prima ⌫ toglieva la foto solo con la pellicola a fuoco, ora ovunque nessun campo usi il tasto (canvas, sidebar); una foto senza modifiche non esportate si toglie senza conferma e la rimozione non si annulla. Da decidere dopo il collaudo; Mostra/Nascondi pellicola disattivata senza progetto (H-14); il pannello di Importa foto… e Apri immagini… ha il pulsante "Importa" (H-15).
- `swift test --enable-code-coverage`: **280 test, 0 errori** (246 SocialFrame di cui 2 saltati; 34 SocialCore). `./scripts/build-app.sh` riuscito.

Da provare nell'app reale:
- Con l'inspector nascosto, in Ritaglia: Invio applica, Esc annulla, le voci del menu Immagine si attivano e disattivano come i pulsanti.
- Con l'inspector aperto, in Ritaglia: scrivere nel campo Livella e premere Invio conferma il valore; va visto se applica anche il ritaglio (prima già col pulsante predefinito). Esc in un campo.
- ⌫ in un campo di testo non rimuove la foto; ⌫ con il canvas a fuoco rimuove la foto selezionata (voce di menu senza ⌘, come P/X/U).
- Durante una copia all'import: ⌘. e Esc interrompono; in Ritaglia Esc annulla solo il ritaglio.
- Strumento clone dal menu da Inquadratura: passa a Strumenti con il clone acceso; Cambia sorgente ed Elimina timbri dal menu.
- Anello di focus del canvas (Tab, clic) al 100% e adattato, con Aumenta contrasto; anello della pellicola.
- ⇧ + frecce nel ritaglio; VoiceOver: valore e regolazione della selezione, nomi delle maniglie, azioni del canvas per strumento, annunci di export, import e Autolivella.
- Trascinare sulla finestra una foto, una cartella, un `.socialframe` e un file di testo (bordo, rifiuto).
- In Ritaglia con la sidebar a fuoco Invio applica il ritaglio dal menu: accettabile? ⇧ + frecce ridimensionano senza spostare la selezione (ordine di `onKeyPress` e `onMoveCommand` non provato).
- Fuori da Ritaglia la voce Esc disattivata non trattiene l'Esc destinato a Interrompi copia; Invio nell'elenco dei Recenti del benvenuto apre ancora il progetto.
- Dimensioni reali e "Vista %" con due schermi di densità diversa; pizzico sulla miniatura di una foto non disponibile.

## Audit del codice: lavoro asincrono obsoleto, model e documento — 9 dicembre 2026

Toolchain locale Xcode 27.2 su macOS 27.2.1. Correzioni lato model e documento dei rilievi C-01, C-02, C-05, C-06, C-10, C-11 e C-13 dell'audit del codice; C-15 non riguarda `Sources/SocialFrame`. Solo test del model e del documento senza finestre, non XCUITest: **nessuna prova nell'app reale**. Ogni test nuovo è stato eseguito anche sul codice di prima e falliva, tranne `testPinchOnAnAvailablePhotoIsOneUndoStepWithinLimits`, che descrive l'API del pizzico (`setZoom(_:recordUndo: false)`) per la vista.

- **C-01:** `checkpoint()` controlla `canEdit` come gli altri comandi (ADR-020). Su una foto non disponibile la sequenza del pizzico non cambia la modifica, non segna il progetto e non svuota la cronologia della foto, che dopo il rimontaggio ha ancora il suo Ripristina. Il gesto in `EditorView.swift` scriveva ancora `model.edit.zoom`: portato su `setZoom(_:recordUndo: false)` nella voce successiva (audit HIG e accessibilità).
- **C-02:** Ripristina durante una copia all'import (copia lenta iniettata): le copie fatte non entrano nel progetto ripristinato, nessun avviso, nessuna modifica segnalata; il file in corso finisce nella cartella scelta. Interrompi resta coperto da `ImportCopyModelTests`.
- **C-05:** `SocialFrameProject.close()` chiama `EditorModel.cancelBackgroundWork()`: chiudendo durante una copia o un import non si importa più nulla nel model orfano. Un export in corso finisce.
- **C-06:** export singolo ed Esporta tutto finiti dopo Ripristina: i file restano, ma lo stato esportato non passa al progetto ripristinato e non lo segna modificato.
- **C-10:** un import che non aggiunge foto e finisce mentre se ne apre un'altra lascia `isLoading` vero fino all'apertura.
- **C-11:** una scrittura sincrona in un'altra cartella (`writeSafely`, il percorso di Duplica) calcola il percorso relativo dalla propria destinazione. Limite: provato con `writeSafely` diretto; Duplica vera (scrittura nella cartella dei salvataggi automatici e riapertura con `NSDocumentController`) non si prova nei test.
- **C-13:** smontaggio, montaggio e rinomina di una scheda con tre foto pubblicano `items` una volta per evento (prima 3, 9 e 6 volte).
- `swift test --enable-code-coverage`: **265 test, 0 errori** (235 SocialFrame di cui 2 saltati, le misure su 500 foto; 30 SocialCore). Nuovi: `StaleWorkTests` (9) e `ProjectDocumentTests.testSynchronousWriteElsewhereComputesTheRelativePathFromItsDestination`. `./scripts/build-app.sh` riuscito.

## Release 0.2.0 pubblicata — 7 dicembre 2026

DMG firmati Developer ID e notarizzati, costruiti dal commit `17e58e6` (tag `v0.2.0`, build 131) con Xcode 27.2 su macOS 27.2.1; checksum, notarizzazione e controlli di Gatekeeper in [rilascio.md](rilascio.md#release-020--7-dicembre-2026).

### Smoke test dall'installer

Computer use in background, non XCUITest. Campione: JPEG 6016×6016 generato da uno sfondo di sistema, in una cartella di prova fuori dal repository. Interfaccia in inglese.

- **arm64:** app copiata con `ditto` dal DMG con quarantena in una cartella di prova e aperta con `open`; macOS l'ha avviata con App Translocation, nessun'altra istanza in esecuzione. All'avvio la schermata di benvenuto. Il campione aperto con `open -a` sul percorso dell'app in esecuzione crea un progetto "Untitled" in Portrait Post 1080×1350. Image › Rotate 90°, Edit › Undo e Redo: canvas e miniatura aggiornati. Subito dopo Undo, Redo risultava ancora disattivato nel menu e si è attivato circa mezzo secondo dopo (i menu leggono lo stato ripubblicato al giro successivo, ADR-016); non visto come difetto. File › Export… scrive `prova-instagram-portrait.jpg`, JPEG 1080×1350 sRGB. SHA-256 dell'originale identico prima e dopo. Uscita con il foglio di sistema per il "Untitled" con foto: Delete.
- **Universale:** verificata solo con `spctl`, `codesign` e `lipo`; su Apple Silicon esegue lo stesso codice arm64.
- File di prova, export e copia dell'app cancellati dopo la prova; app di prova tolta da LaunchServices.
- Non provati: Intel o Rosetta, macOS 14 e 15, primo avvio senza rete dell'app copiata in Applicazioni, installazione in `/Applications`.

## Pellicola: solo le celle che cambiano (#47) — 7 dicembre 2026

Toolchain locale Xcode 27.2 su macOS 27.2.1. La pellicola non legge più una `ModelSlice` con tutte le celle: `FilmstripStore` (`EditorObservation.swift`) tiene un `FilmstripCellState` per foto e pubblica a parte l'elenco delle foto visibili. A ogni evento del model rilegge solo la foto attiva (e quella lasciata, cambiando foto); rilegge tutte le celle solo quando cambiano `items`, filtro o esportazione, e anche allora pubblica solo le celle diverse. Il corpo di `FilmstripView` dipende solo dall'elenco; selezione (scorrimento), focus (anello solo nella cella attiva) e menu contestuale non passano più dal genitore (ADR-016).

- **Misure su 500 foto in Release** (`SOCIALFRAME_BENCHMARK=1 swift test -c release -Xswiftc -enable-testing --filter ProjectBenchmarkTests`, `DispatchTime`, stesso progetto di #37: 500 PNG 320 × 240 con miniatura; due esecuzioni per lato). `testFilmstripWithFiveHundredPhotos` misura per evento tre configurazioni: il model da solo; più la pellicola senza vista (il lavoro del MainActor delle porzioni, letto al giro successivo del run loop); più la vista SwiftUI reale in una finestra non mostrata da 1400 × 100 punti (`layoutSubtreeIfNeeded` + `displayIfNeeded`, cioè il ricalcolo e il disegno delle celle, sempre sul main thread). Il cambio foto misura solo il primo giro, non la decodifica.

  | ms per evento | prima (#37) | dopo |
  |---|---|---|
  | trascinamento, model da solo | 0,03 | 0,01–0,03 |
  | trascinamento, + pellicola senza vista | 1,7–1,9 | 0,02–0,05 |
  | trascinamento, + vista | 1,6–1,8 | 0,07–0,08 |
  | valutazione, model da solo | 0,23–0,25 | 0,21–0,28 |
  | valutazione, + pellicola senza vista | 1,3 | 1,0–1,1 |
  | valutazione, + vista | 5,1–5,3 | 1,0–1,1 |
  | cambio foto, model da solo | 0,9–1,2 | 0,9 |
  | cambio foto, + pellicola senza vista | 2,1 | 0,8 |
  | cambio foto, + vista | 54–55 | 4,2–4,5 |
  | porzioni di ADR-016 per evento (lettura diretta) | 0,80 (pellicola 0,63) | 0,25 (pellicola 0,006) |
  | lettura completa della pellicola | 0,63 | 0,59–0,63 |

  Render, per confronto (fuori dal MainActor): un fotogramma dell'anteprima a 1400 px da 12 MP 5,9 ms. Rispetto ad ADR-016 la pellicola ora segue la stessa regola delle altre porzioni: un evento di pan non ricalcola nulla oltre la cella attiva (un ottavo di fotogramma a 120 Hz in debug con #37, ora circa 0,03 ms in Release). Resta la lettura completa (circa 0,6 ms con 500 foto) a ogni modifica di `items`: miniatura a gesto concluso, valutazione, disponibilità, cambio foto; non pubblica né ridisegna le celle invariate. I 54 ms del cambio foto di prima erano quasi tutti SwiftUI: il genitore ricostruiva ogni cella visibile (chiusure nuove a ogni corpo) e lo scorrimento animato le misurava di nuovo. Misure prese su un solo Mac, senza Instruments.
- `swift test --enable-code-coverage`: **255 test, 0 errori** (225 SocialFrame di cui 2 saltati, le misure su 500 foto che girano solo con `SOCIALFRAME_BENCHMARK=1`; 30 SocialCore), eseguito tre volte. Test del model e della vista ospitata, non XCUITest. Nuovi in `FilmstripUpdateTests`:
  - pubblicazioni di ogni cella su 6 foto: cambiando foto pubblicano solo la foto lasciata e quella scelta; valutando una foto non attiva solo quella; ruotando e trascinando solo la cella attiva (durante il gesto al più una volta e nessuna lettura completa); l'elenco delle foto visibili mai;
  - lo stato di ogni cella coincide con la lettura completa (`FilmstripValues`) dopo cambio foto, valutazione, filtro, formato, rotazione, zoom, trascinamento, fine del gesto, Annulla, foto attiva nascosta dal filtro e rimozione;
  - `FilmstripView` reale in un `NSHostingView` non mostrato, con il numero di valutazioni del corpo di ogni cella (`FilmstripCell.bodyEvaluated`, solo in debug): cambio foto, valutazione, rotazione e trascinamento ridisegnano solo le celle coinvolte.

  Provati togliendo le protezioni e rimettendole: con le celle che ripubblicano sempre falliscono il test delle pubblicazioni (5 asserzioni) e quello della vista (4); con il genitore che ripubblica a ogni evento e passa una chiusura a ogni cella (com'era prima) fallisce il test della vista (5 asserzioni). Il solo genitore che ripubblica, senza chiusure, non ridisegna le celle: SwiftUI le salta perché ricevono solo riferimenti. `testWindowInspectorAndFilmstripIgnorePanEvents` ora osserva lo store.
- `./scripts/build-app.sh` (binario con minimo 14.0 e SDK 27.2) e `xcodebuild -project SocialFrame.xcodeproj -scheme SocialFrame -configuration Release -derivedDataPath .build/xcode build`: completati.
- **App reale** (computer use in background, non XCUITest; copia del bundle con identificatore `it.socialframe.issue47`, 500 JPG 1600 × 1200 numerati aperti con `open -a`): import di 500 foto in un nuovo progetto ("Photos in project: 500 · added: 500"); clic su una cella e frecce ← → con il focus nella pellicola, 20 frecce di fila: la pellicola scorre e centra la cella attiva, bordo e anello d'accento solo su quella, "Photo 27 of 500"; scorrimento con la barra; P, ⇧X, ⇧P: badge e attenuazione sulle celle giuste e passaggio alla successiva; Image › Rotate 90°: miniatura ruotata e badge "modificata" sulla sola cella attiva, larghezza invariata; View › Filmstrip › Hide Disliked e All: la rifiutata sparisce e torna; zoom 200% e trascinamento sul canvas: a gesto concluso la cella attiva mostra la nuova inquadratura; Edit › Undo; clic su una cella lontana: cambio foto e scorrimento corretti. Nessuna differenza visibile rispetto a prima. Non misurata la fluidità a schermo (nessuna registrazione né Instruments); non provati il menu contestuale della cella (in background non si apre) e Individua….
- **Dopo la revisione, due correzioni.** (1) Né il corpo della pellicola né le celle dipendevano più dal filtro: cambiando filtro con le stesse foto visibili (Nascondi rifiutate senza rifiutate) il selettore Mostra dei menu contestuali poteva restare sul valore vecchio. Ora il filtro è nei valori di cella e lo store lo pubblica per il menu della pellicola (una ripubblicazione per cella visibile a ogni cambio di filtro, già lettura completa); il confronto con la lettura completa ha un passo con il filtro cambiato e lo stesso elenco. Il menu a schermo non è stato aperto. (2) L'import aggiunge la foto e la rende attiva nello stesso passaggio: lo scorrimento chiesto subito poteva cercare una cella non ancora nella vista. Ora parte al giro successivo. Provato nell'app reale con Aggiungi al progetto su un progetto da 500 foto: la pellicola scorre fino alla foto nuova ("Photo 501 of 501"). Suite di nuovo verde (255 test), `build-app.sh` e build Release di Xcode completate.
- **Pulizia.** Il primo collaudo era terminato con `pkill`: AppKit ha ripristinato al riavvio il progetto "Untitled" da 500 foto, salvato in automatico in `~/Library/Autosave Information`, cartella che la shell di Claude non può leggere (TCC), quindi il primo controllo dei residui non lo vedeva. Eliminato dall'app con File › Close › Delete, poi app chiusa con Quit. Tolti bundle (`lsregister -u`), preferenze, stato delle finestre e foto di prova. Non verificabili dalla shell, per lo stesso motivo: l'elenco dei Recenti del bundle di prova (`com.apple.sharedfilelist`) e l'assenza di altri file in `Autosave Information`.

## Chiusura dei progetti (#41) — 6 dicembre 2026

Toolchain locale Xcode 27.2 su macOS 27.2.1. ADR-022 accettato; nessun collaudo a schermo in questo passo (il collaudo trasversale lo fa il supervisore).

- `swift test --enable-code-coverage`: **251 test, 0 errori** (221 SocialFrame di cui 1 saltato, la misura su 500 foto; 30 SocialCore). Test del documento e del model, non XCUITest. Nuovi in `ProjectDocumentTests` (8), con l'`NSDocument` reale senza finestre: Ruota 90° e Annulla su un progetto appena salvato tolgono "Modificato", Ripristina lo rimette, dopo ⌘S è Annulla a rimetterlo e il filtro non cambia nulla; lo stesso dopo la riapertura dal file; con due foto "Modificato" sparisce solo quando foto, foto attiva e impostazioni coincidono con il file; Annulla durante un salvataggio automatico rallentato che scrive la rotazione lascia il progetto da salvare, e il salvataggio successivo scrive lo stato senza rotazione. Con il `ProjectDocument.swift` di prima della correzione tutti e quattro falliscono (6 asserzioni, la prima al primo Annulla: `onPersistentChange` chiamava sempre `.changeDone`); con la correzione passano. Dopo il collaudo a schermo altri due: foto in una cartella raggiunta tramite un collegamento simbolico, primo salvataggio con nome di un "Senza titolo", Ruota e Annulla, poi un originale rinominato e uno spostato in un'altra cartella, riapertura con la ricerca che li ritrova dal segnalibro, Ruota e Annulla; un volume rinominato (`volumeDidRename`) seguito da Ruota e Annulla. Con `referencesRefreshed` disattivato entrambi falliscono all'ultimo Annulla; con la correzione passano. Dopo il secondo collaudo (7 dicembre) altri due, che leggono il conteggio di AppKit da cui dipende "— Modificato" nel titolo (variabile privata `_differenceDueToExplicitChanges`, solo nei test, saltati se manca) e lo confrontano con la copia del documento: Ruota, salvataggio automatico completato, Annulla → titolo pulito, documento ancora da scrivere, il salvataggio automatico successivo scrive `quarterTurns` 0 (due giri, poi due modifiche scritte una per una e due Annulla, poi Ripristina); valutazione messa e tolta dopo un salvataggio automatico con la rotazione presente → titolo "Modificato", poi foto attiva cambiata e rimessa e Annulla → pulito. Con il comportamento di prima (`.changeDone` all'Annulla dopo il salvataggio automatico) falliscono 4 asserzioni sul titolo; con la correzione passano.
- `./scripts/build-app.sh` e `xcodebuild -project SocialFrame.xcodeproj -scheme SocialFrame -configuration Release -derivedDataPath .build/xcode build`: completati (bundle `it.socialframe.editor`, `vtool`: minimo 14.0, SDK 27.2). Nessun file di risorse né stringa nuova.
- **Difetto del collaudo di #38: "Modificato" dopo Annulla.** Causa: il documento chiamava `updateChangeCount(.changeDone)` a ogni modifica persistente, anche a quella di Annulla. Prima correzione: confronto della fotografia del model, senza miniature né segnalibri, con l'ultimo pacchetto letto o scritto nel file del progetto; non bastava (vedi i due collaudi sotto).
- **Collaudo a schermo del supervisore, stesso giorno: la correzione non bastava** (5 PNG, 3 in una cartella raggiunta da `/tmp`, 2 su una scheda exFAT; Salva con nome, Ruota e Annulla; poi chiusura e riapertura dai Recenti). Causa trovata con un bundle di diagnosi a identificatore distinto (`it.socialframe.editor.diag41`, `Logger` temporaneo sul campo diverso, poi tolto): dopo la riapertura la ricerca degli originali aveva ritrovato dal segnalibro un originale rinominato e spostato nei passi di T-55 (log: `url false [/private/tmp/…/c41/altrove/locale2-rinominata.png | /tmp/…/c41/foto/locale2.png] origin false`) e aveva aggiornato percorso e identità nel model senza una modifica persistente, quindi la fotografia non coincideva più con il file e ogni Annulla lasciava "Modificato". Lo stesso accade con un volume rimontato o rinominato e con l'identità riletta aprendo una foto. Correzione: il model segnala questi aggiornamenti (`onReferencesRefreshed`) e il documento li riporta nel contenuto salvato. Il caso senza riapertura (primo salvataggio con nome di un "Senza titolo", poi Ruota e Annulla) **non è stato riprodotto**: nella stessa app di diagnosi, con salvataggio automatico altrove e poi Salva con nome, "Modificato" spariva correttamente; per prudenza, alla fine di un salvataggio nel file del progetto senza una scrittura registrata e senza modifiche da salvare il riferimento diventa lo stato del model. La correzione dei riferimenti resta valida, ma non era la causa del sintomo visto a schermo (vedi sotto).
- **Secondo collaudo a schermo (7 dicembre): "— Modificato" restava anche dopo Salva, Ruota e Annulla dal menu.** Causa provata con il bundle `…diag41` usato dal supervisore con i menu reali (log in `scratchpad/diag41-menu.log`): dal menu il salvataggio automatico sul posto partiva circa 100 ms dopo Ruota (`token op=4` a 17:04:26,49 dopo Ruota a 17:04:26,36) e scriveva la rotazione prima di Annulla (17:04:26,73). All'Annulla il file conteneva la rotazione, quindi il confronto con il file dava `.changeDone`; `isDocumentEdited` tornava falso col salvataggio automatico seguente, ma il titolo segue il conteggio di AppKit dall'ultimo Salva, che il salvataggio automatico non azzera e che `.changeDone` aveva portato a 2. Misurato in un test (sonda poi tolta): Ruota → (1, 1), salvataggio automatico → (0, 1), Annulla con `.changeDone` → (1, 2); con `.changeUndone` → (−1, 0). Le prove guidate da codice non lo riproducevano perché lì il salvataggio automatico partiva dopo circa 9 s, e `performActionForItem` non esegue le azioni dei comandi SwiftUI. Correzione in ADR-022 ("Stato modificato"): secondo riferimento all'ultimo contenuto aperto o salvato e `.changeUndone` quando il model vi ritorna. Ricontrollato a schermo il 7 dicembre (collaudo trasversale sotto).
- **Difetto del collaudo di #38: progetto non ripristinato dopo `kill -9`.** Non è nel codice: `ProjectDocument.swift` è invariato da `84d4f92` (merge di #37), e #38/#39 cambiano solo cosa compare quando nulla torna (il "Senza titolo" provvisorio nella build di #39, il benvenuto in #38). Prove sul bundle di `build-app.sh` con identificatori di prova distinti (`it.socialframe.editor.restoretest41` e `…41b`, quindi stato di ripristino vuoto in partenza; nessun computer use; log di sistema con `log show`, categoria `com.apple.AppKit:StateRestoration` e `it.socialframe.editor:avvio`), progetto vuoto in una cartella temporanea:
  - Su macOS 27.2.1 lo stato delle finestre non sta più in `~/Library/Saved Application State` (la cartella di `it.socialframe.editor` non ha `windows.plist`) ma passa dal servizio `com.apple.appkit.restoration_storage`.
  - Il primo `-[NSPersistentUIManager flushAllChanges] Emptying for initial flush` arriva circa 16 s dopo l'avvio (22:22:57 → 22:23:13; 12:24:53,8 → 12:25:09,9). Le scritture successive **non** sono periodiche (corretto dopo il collaudo a schermo; prima qui c'era "circa ogni 15 s"): con `it.socialframe.editor.diag41`, progetto aperto 30 s dopo l'avvio → "writing records" 17 s dopo (15:49:56 → 15:50:13); app lasciata 2 minuti con il solo benvenuto, poi progetto aperto → scrittura 60 s dopo (17:34:35 → 17:35:35,9), nessuna nel frattempo.
  - Avvio pulito con `open -a <app> Prova.socialframe`, `kill -9` dopo 12 s, `open <app>`: `hasPersistentStateToRestore=0`, "avvio: documenti 0", quindi il benvenuto.
  - Stessa sequenza con `kill -9` dopo 25 s: `hasPersistentStateToRestore=1`, `restoreWindowWithIdentifier … className=SocialFrame.ProjectDocumentController`, "avvio: documenti 1".
  - Progetto A aperto all'avvio, dopo 25 s progetto B, `kill -9` 5 s dopo B: torna un solo documento (non verificato quale dei due; atteso A, l'unico presente all'ultima scrittura).
  - Con uno stato precedente non vuoto un `kill -9` prima della prima scrittura riporta lo stato della sessione precedente (visto con `…restoretest41`).
  - Il controllo riuscito di #37 aspettava 25 s; quello del 5 dicembre circa 15 s, non cronometrato: **supposto**, non provato, che sia caduto prima della prima scrittura. Nessuna API pubblica anticipa la scrittura; il contenuto dei progetti resta protetto dal salvataggio automatico. Non provato con un progetto con foto né con la build di `it.socialframe.editor` e il suo stato accumulato.
  - **Collaudo a schermo del supervisore, stesso giorno: ripristino fallito dopo 30 s di attesa.** App aperta da circa 40 minuti con il benvenuto, progetto aperto alle 15:13:35, `kill -9` alle 15:14:06. Dal log di sistema del processo: ultima scrittura dello stato alle 15:13:05, nessuna tra l'apertura del progetto e il `kill -9`; al riavvio `hasPersistentStateToRestore=1` ma nessun `restoreWindowWithIdentifier`, quindi "avvio: documenti 0" e il benvenuto. Stessa causa della misura sopra (scrittura circa 60 s dopo l'apertura in un'app inattiva), non il codice: nessuna API pubblica la anticipa (`invalidateRestorableState` segna lo stato, non lo scrive). Per T-53 aspettare la riga `writing records` con `/usr/bin/log stream --predicate 'category == "StateRestoration"'` dopo l'apertura del progetto, o almeno 90 s.
- **Collaudo a schermo trasversale del supervisore (7 dicembre, build con `eaf7808`, menu reali, macOS 27.2.1).** Progetto `Collaudo41` con 5 PNG: 3 in una cartella raggiunta da `/tmp`, 2 su un'immagine disco exFAT (`SCHEDA41`). Risultati:
  - **Riapertura con originali spostati:** `locale2` rinominata e spostata in un'altra cartella a progetto aperto, poi `locale3` spostata ad app chiusa; alla riapertura il segnalibro le ritrova entrambe e il pacchetto salva i nuovi percorsi.
  - **T-65:** Ruota e Annulla subito dopo l'apertura → titolo senza "— Edited"; lo stesso dopo File › Salva. Con una rotazione presente, valutazione messa e tolta dopo il salvataggio automatico → "— Edited" resta; Annulla → titolo pulito. Dopo l'uscita il file contiene la foto senza rotazione e senza valutazione. File › Ripristina a offre Ultimo salvataggio e Sfoglia tutte le versioni (non eseguiti).
  - **T-53:** `log stream` della categoria `StateRestoration`; progetto aperto, "writing records" 10 s dopo e altre scritture nei 25 s seguenti; `kill -9` circa 40 s dopo l'apertura e riavvio con `open` → `restoreWindowWithIdentifier … ProjectDocumentController` e il progetto torna con la stessa foto attiva.
  - **Scheda espulsa a progetto aperto** (giorno prima, stessa serie): "Reinsert "SCHEDA41"" con Individua…, modifiche conservate.
  - **Esporta tutto** in una cartella nuova: 5 JPEG su 5 (quattro 1080×1350, uno 1080×1080), sRGB, nomi con il formato.
  - **Originali:** `shasum -a 256` dei 5 originali identico a quello preso prima dell'import, anche per i due spostati e per quelli sulla scheda.
  - **Pacchetto:** solo `project.json` e `Thumbnails/` (5 JPEG), nessuna copia degli originali.
  - **Non collaudati a schermo:** Ripristina a › Ultimo salvataggio e Sfoglia tutte le versioni; Esporta della foto singola; macOS 14 e 15.
- **Limiti noti di ADR-022:** macOS 14 e 15 non provati (solo macOS 27.2.1, vetro e bridging della toolbar compresi); Versioni (Ripristina a › Sfoglia tutte le versioni) non provato su exFAT, FAT e volumi di rete, dove probabilmente manca, e non provato a schermo neanche su APFS; segnalibri normali, non security-scoped: con una futura sandbox vanno rivisti insieme alla cartella di copia di F-17 e ai Recenti.
- **Pulizia:** bundle tolti da LaunchServices con `lsregister -u`; restano le preferenze vuote `~/Library/Preferences/it.socialframe.editor.restoretest41.plist` (e la cache `…/C/it.socialframe.editor.restoretest41` in `/private/var/folders`), non rimovibili con i comandi permessi in questo passo. Dopo il collaudo: bundle `it.socialframe.editor.diag41` (`.build/diag41`) tolto da LaunchServices e preferenze cancellate con `defaults delete`; resta la sua cache in `/private/var/folders`. Diagnosi temporanea (`Diag41.swift`, log) tolta prima dei commit.

## Benvenuto e Recenti (#38) — 5 dicembre 2026

Toolchain locale Xcode 27.2 su macOS 27.2.1.

- `swift test --enable-code-coverage`: **227 test, 0 errori** (197 SocialFrame di cui 1 saltato, la misura su 500 foto; 30 SocialCore). Test del model e di AppKit senza finestre a schermo, non XCUITest. Nuovo `WelcomeTests` (15): decisione dell'avvio (benvenuto senza progetti e una sola volta, nessuna finestra con la preferenza disattivata, clic sul Dock che lo mostra comunque, progetti ridotti nel Dock lasciati al sistema, attesa dei progetti ripristinati, apertura fallita di un progetto ricevuto all'avvio, foto ricevute all'avvio senza benvenuto); comparsa e chiusura con un coordinatore e una finestra iniettati, anche dagli eventi `addDocument`/`removeDocument` di un `ProjectDocumentController` reale; finestra vera non mostrata (senza `.resizable`, non ripristinabile, non un pannello, 760 × 440) che spegne il progetto attivo di `ActiveProject`; righe dei Recenti come funzione pura su file temporanei veri (nome, cartella, data, file mancante, file eliminato dopo una prima lettura), `~` e testo di VoiceOver; Rimuovi dai recenti che conserva l'ordine, progetto mancante con l'avviso e la rimozione solo su scelta, rilettura solo per un file di progetto nuovo (rinomina), lettura lenta superata scartata. `FinderOpenTests` (da 13 a 9) perde i quattro test del "Senza titolo" provvisorio (tre dell'avvio e `testDockReopenWithoutWindowsCreatesAProject`), sostituiti da quelli sopra.
- `./scripts/build-app.sh` (SDK 27.2 nel binario, minimo 14.0) e `xcodebuild -project SocialFrame.xcodeproj -scheme SocialFrame -configuration Release -derivedDataPath .build/xcode build`: completati; nessun file di risorse nuovo, quindi nessun cambio al progetto Xcode.
- **App reale** (computer use in background, non XCUITest; macOS 27.2.1 in inglese, aspetto scuro):
  - Avvio a freddo senza progetti: solo il benvenuto, a dimensione fissa con il solo pulsante di chiusura. Con la preferenza disattivata nessuna finestra; la riapertura dell'app (come il clic sul Dock) mostra il benvenuto.
  - Foto aperta dal Finder: nuovo progetto e il benvenuto si chiude. Progetto salvato e chiuso: il benvenuto ricompare con la riga nome, `~/Documents`, data. Invio senza un clic iniziale apre la prima voce.
  - Finestra › Benvenuto in SocialFrame con un progetto aperto: Importa foto… e Ruota 90° spenti; un clic sul progetto li riaccende.
  - File: un solo Apri recente, con la voce e Cancella menu. Pacchetto rinominato dal Finder con il progetto aperto: benvenuto e Apri recente mostrano il nome nuovo.
  - Progetto spostato nel Cestino: AppKit lo toglie da `recentDocumentURLs`, quindi la voce sparisce da Recenti e Apri recente invece di mostrare "Non trovato". Aperto dall'elenco non ancora riletto: avviso «Impossibile trovare…» con Rimuovi dai recenti.
  - Progetto corrotto aperto ad app chiusa: errore di apertura e benvenuto. "Senza titolo" con foto, chiusura annullata: il benvenuto non compare. Uscita con Elimina: l'app termina subito (un eventuale lampo del benvenuto non è osservabile in background).
- **Non collaudato a schermo:**
  - Ripristino dopo `kill -9`: il progetto non è tornato né con questa build né con quella di `main` con #39, che apre un "Senza titolo" vuoto. Non è quindi un effetto del benvenuto; da riprovare in #41 su un avvio pulito.
  - Doppio clic e menu contestuale dei Recenti, trascinamento sul benvenuto, VoiceOver, aspetto chiaro, progetto eliminato del tutto, Salva con nome.

## Individua… e percorsi degli originali (#39) — 5 dicembre 2026

Toolchain locale Xcode 27.2 su macOS 27.2.1.

- `swift test --enable-code-coverage`: **232 test, 0 errori** (202 SocialFrame di cui 1 saltato, la misura su 500 foto; 30 SocialCore). Nuovo `LocateOriginalTests` (16), test del model e del documento, non XCUITest: pannello sostituito da `locatePicker`, cartelle temporanee come volumi con UUID simulato, date di modifica fissate a mano.
  - Confronto d'identità unico (`OriginalResolver.sameOriginal`) e la riapertura che lo usa.
  - Individua… con identità uguale (nessuna domanda, modifiche riassegnate, segnalibro nuovo, una sola modifica persistente, foto aperta), con identità diversa (domanda; Annulla non cambia nulla; Usa questo file riassegna), Usa questo file eseguito dopo la chiusura della domanda, domanda chiusa senza risposta scartata dal prossimo Individua…, foto attiva ancora in memoria dopo l'espulsione riletta dal file individuato con le sue modifiche (difetto trovato dal test e corretto: senza salvare prima lo stato dell'editor, `load` riprendeva la modifica vecchia), pannello annullato, foto disponibile senza Individua…, foto non selezionata, file già nel progetto rifiutato.
  - Risultati obsoleti: foto rimossa o tornata disponibile con il pannello aperto, progetto riaperto con la domanda aperta.
  - Persistenza con il documento reale: Individua… segna il progetto modificato, `project.json` ha percorsi, volume e un segnalibro che risolve al file individuato; riaperto con la scheda reinserita il progetto resta sul file individuato e non risulta modificato.
  - Percorsi con il documento reale: Sposta in (`move(to:)`) in una sottocartella, Rinomina e Salva con nome in un'altra cartella ricalcolano il percorso relativo alla scrittura; segnalibro e percorso assoluto invariati.
  - Casi alla riapertura: progetto e foto copiati su un altro volume con gli originali spariti (trovati dal percorso relativo), altra scheda con gli stessi nomi ("file diverso", Individua… chiede conferma), originale modificato al suo posto (disponibile con l'avviso).
- Il percorso relativo dopo Sposta in, Rinomina e Salva con nome era già corretto con #37 (destinazione presa in `canAsynchronouslyWrite`): #39 aggiunge solo i test.
- `./scripts/build-app.sh` e `xcodebuild -project SocialFrame.xcodeproj -scheme SocialFrame -configuration Release -derivedDataPath .build/xcode build`: completati. Nessun file di risorse nuovo (solo righe in `Localizable.strings` it/en).
- **App reale** (computer use, non XCUITest; macOS 27.2.1 in inglese, immagine disco exFAT come scheda, T-62): dopo l'espulsione il canvas mostra l'avviso con Individua…; il pannello è un foglio della finestra del progetto con il titolo che nomina la foto. Una copia identica dell'originale in un'altra cartella: nessuna domanda, foto modificabile con la sua rotazione. Individua… dal menu contestuale della pellicola su un file diverso: "Usa questo file?" compare subito dopo la chiusura del pannello; Esc non cambia nulla e Individua… si può ripetere; Usa questo file riassegna la foto, che torna modificabile.
- **Non collaudato a schermo:** persistenza dopo la riapertura del progetto (T-63), percorsi dopo Sposta in, Rinomina e Salva con nome, copia su un altro volume e seconda scheda con gli stessi nomi (T-64), voce del menu Immagine. Coperti solo dai test sopra. Limite atteso con exFAT: la data di modifica ha una granularità di 10 ms, quindi una foto copiata da APFS a exFAT può risultare "file diverso"; per il caso "copia su un altro volume" si copia dalla scheda exFAT verso APFS.

## Finestre dei progetti, menu, instradamento e originali (#37) — 5 dicembre 2026

Toolchain locale Xcode 27.2 su macOS 27.2.1 (26B131).

- `swift test --enable-code-coverage`: **216 test, 0 errori** dopo le correzioni del collaudo (186 SocialFrame di cui 1 saltato, la misura su 500 foto che gira solo con `SOCIALFRAME_BENCHMARK=1`; 30 SocialCore). Test del model e del documento, non XCUITest. Nuovi o riscritti:
  - `MultiProjectTests` (14): ricerca degli originali con un file system simulato (volume assente con il nome dal segnalibro, file diverso, file cambiato al suo posto, segnalibro scaduto o spostato rigenerato, percorso relativo prima dell'assoluto); segnalibro reale che segue un file spostato; riapertura nel model che applica gli esiti senza segnare modifiche e scarta la ricerca lenta di un'apertura precedente; `ActiveProject` con due finestre reali (non mostrate) e una finestra che non è un progetto; abilitazione dei comandi documento; titolo della finestra = nome del progetto, mai la foto; progetto vuoto mai modificato; export che non sovrascrive gli originali di un altro progetto; un solo `VolumeMonitor` per due progetti; lettura fuori dal main thread consegnata al model.
  - `FinderOpenTests` (13, riscritto; 4 aggiunti dopo il collaudo per avvio e cascata): divisione pura progetti/foto, un solo nuovo progetto per i file del Finder, destinatario letto prima di aprire i progetti, solo progetti senza progetto vuoto, domanda Aggiungi/Nuovo progetto, trascinamento sulla finestra, `expand` che non entra nei pacchetti, clic sul Dock senza finestre.
  - `ImportCopyTests`: Nuovo progetto con e senza copia, copia annullata o interrotta nel nuovo progetto con il progetto di partenza identico.
  - Rivisti per la rimozione di Sostituisci e dell'avviso di uscita: `PhotoSetModelTests`, `PhotoRatingTests`, `VolumeAvailabilityTests`, `UXRegressionTests`, `EditorShellTests`.
- `./scripts/build-app.sh` e `xcodebuild -project SocialFrame.xcodeproj -scheme SocialFrame -configuration Release -derivedDataPath .build/xcode build`: completati. `InfoPlist.strings` it/en è nelle cartelle `.lproj` del bundle di `build-app.sh` e nei gruppi varianti del progetto Xcode; dopo `lsregister -f` LaunchServices registra per `it.socialframe.project` la descrizione "SocialFrame Project" (en) / "Progetto SocialFrame" (it). `mdls` su un pacchetto in `/private/tmp` riporta "Folder" perché Spotlight non indicizza quella cartella: il nome nel Finder non è stato visto.
- **Misure su 500 foto** (`SOCIALFRAME_BENCHMARK=1 swift test --filter ProjectBenchmarkTests`, build di debug, `DispatchTime`, 500 PNG 320 × 240 con miniatura, segnalibro, identità e un timbro clone; pacchetto 2,4 MB). Due esecuzioni:
  - Fuori dal MainActor: codifica del pacchetto 61–62 ms, scrittura 81–83 ms; lettura `FileWrapper` 55–184 ms (cache del disco), decodifica JSON 31–55 ms, JSON + miniature 95–115 ms; risoluzione dei segnalibri 14 ms, lettura delle identità 25 ms.
  - Sul MainActor: `restore(from:)` 19–23 ms (una volta all'apertura), fotografia per il salvataggio 0,5 ms, porzioni di ADR-016 ricalcolate a ogni evento del model 1,5 ms, di cui pellicola 1,1 ms.
  - Render, per confronto (fuori dal MainActor nell'app): un fotogramma dell'anteprima a 1400 px da una foto di 12 MP con raddrizzamento 6,8 ms (media di 10, dopo un primo render di riscaldamento). Una sola esecuzione.
  - Conseguenze: lettura e decodifica (150–300 ms) sul MainActor avrebbero bloccato tutte le finestre all'apertura, da qui `canConcurrentlyReadDocuments` vero; la ricerca degli originali (circa 40 ms) è fuori dal MainActor; il salvataggio automatico durante il pan costa 0,5 ms di MainActor. Rispetto ad ADR-016, che esclude toolbar e menu dagli eventi di pan, resta la porzione della pellicola: con 500 foto rifà 500 celle a ogni evento (circa 1,1 ms in debug, un ottavo del fotogramma a 120 Hz). Non è cambiata con #37; se servisse, la cella si potrebbe aggiornare solo per la foto attiva. Instruments non usato.
- **App reale, collaudo del supervisore** (macOS 27.2.1, sistema in inglese, 5 dicembre 2026; non XCUITest). Verificati:
  - titolo "Senza titolo" e sottotitolo con foto e formato;
  - menu File: Nuovo progetto, Apri…, Chiudi, Salva…, Duplica, Salva con nome…, Rinomina…, Sposta in…, Ripristina a, Esporta…, Esporta tutto…;
  - Salva con nome in una cartella: pacchetto con il solo JSON e 3 miniature, percorsi relativi;
  - Chiudi di un progetto con nome senza domande;
  - riapertura dal Finder (`open`): foto attiva, formato e raddrizzamento come salvati, PNG esportati identici, Annulla disattivato;
  - due e tre progetti: Ruota 90° applicato solo alla finestra principale;
  - una foto aperta in un progetto vuoto si importa senza domande; in un progetto con foto compare Aggiungi al progetto / Nuovo progetto / Annulla, e Nuovo progetto lascia intatto il progetto di partenza;
  - chiusura di un "Senza titolo" con foto e ⌘Q: foglio di sistema Elimina/Annulla/Salva; Annulla annulla l'uscita;
  - salvataggio automatico su disco dopo circa 15 s;
  - `kill -9` dopo il salvataggio automatico: progetti con nome e senza titolo ripristinati con le loro modifiche;
  - scheda exFAT simulata: foglio di copia con Aggiungi al progetto / Nuovo progetto, espulsione segnalata, riapertura del progetto senza scheda con "Reinserisci «SCHEDA37»" e la miniatura salvata, e reinserendola la foto torna modificabile;
  - uscita con ⌘Q senza perdite.
- **Non verificati nell'app reale:** Sfoglia tutte le versioni e ripristino di una versione; Salva con nome dopo l'espulsione del volume del progetto; cambio di finestra con un foglio aperto e chiusura del progetto attivo; vetro su macOS 14/15.
- **Difetti trovati dal collaudo e corretti:**
  - Dopo `kill -9` tornavano i due progetti più un terzo "Senza titolo" vuoto. Causa, vista con un `Logger` temporaneo: un progetto con file, ripristinato (`reopenDocument`) o aperto dal Finder (`openDocument`, senza passare da `application(_:open:)`), entra in `documents` solo a lettura concorrente finita, dopo la decisione dell'avvio; un "Senza titolo" ripristinato entra subito. Ora `ProjectDocumentController` conta le aperture in corso e l'avvio decide solo dopo il ripristino e senza aperture in corso. Ricontrollato nel bundle di `build-app.sh`: aperto un progetto con nome, atteso 25 s, `kill -9` e riavvio; la decisione arriva dopo la riapertura con 2 documenti e nessun progetto in più. Nuovi test in `FinderOpenTests` (attesa delle aperture, apertura fallita senza progetti, una sola decisione).
  - Finestre sovrapposte (tre progetti tutti a x 61, y 162): `shouldCascadeWindows` vale solo per finestre da nib. Ora ogni finestra nuova scende a cascata dalla finestra di progetto visibile più in alto (test con finestre reali non mostrate). Cascata non riguardata a schermo dopo la correzione.
  - Nota dell'inspector ("Le modifiche restano in memoria finché non sostituisci il set o esci dall'app") superata da F-18: ora "Gli originali restano intatti. Le modifiche si salvano nel progetto." (en "Your originals stay intact. Changes are saved in the project.").
  - Etichette con "set" visibili all'utente portate a "progetto", it/en: Rimuovi dal progetto (Remove from Project, menu Immagine e menu contestuale della pellicola), conferma "Rimuovere la foto dal progetto?", stato "Foto nel progetto: %d · aggiunte: %d", "Le foto scelte sono già nel progetto." e l'aiuto della copia interrotta "Le foto già copiate entrano nel progetto…".
- Osservato nei test con finestre reali non mostrate: il minimo del contenuto della finestra è 1020 × 732, perché all'altezza minima di 680 del frame SwiftUI (`sizingOptions = [.minSize]`) AppKit aggiunge la toolbar unificata sopra il contenuto (`fullSizeContentView`). AppKit abilita Ripristina a › Ultimo salvataggio anche subito dopo un salvataggio senza modifiche in sospeso; i menu seguono la sua convalida.

## Documento del progetto senza finestre (#43) — 4 dicembre 2026

Toolchain locale Xcode 27.2 su macOS 27.2.1. Nessun cambiamento visibile: nessun percorso dell'app crea o apre ancora un progetto.

- `swift test --enable-code-coverage`: **189 test superati** (159 SocialFrame, 30 SocialCore). Nuovo `ProjectDocumentTests` (8, con l'`NSDocument` reale senza finestre, non XCUITest): Salva e riapertura con `init(contentsOf:ofType:)` (pacchetto con solo JSON e miniature, percorso relativo dalla cartella del progetto e non da quella temporanea della scrittura sicura, nessuna modifica alla riapertura, ⌘Z disattivato); errore dello scrittore iniettato a metà scrittura con il pacchetto precedente intatto e la modifica ancora da salvare; versione futura e JSON corrotto rifiutati con il messaggio di `ProjectFileError`, file e data invariati; modifica durante una scrittura rallentata (fuori dal main thread) non scritta e ancora da salvare, poi salvata; scrittura sincrona sul MainActor come Duplica, Salva con nome in un'altra cartella e salvataggio automatico sul posto con lo stato corrente; scrittura fuori dal main thread senza fotografia rifiutata; `isDocumentEdited` da una modifica, non dal filtro né dal pan in corso; `Resources/Info.plist` con tipo esportato, `LSTypeIsPackage` e `NSDocumentClass` che `NSClassFromString` risolve in `SocialFrameProject`.
- Ordine delle chiamate di `NSDocument` osservato con una stampa temporanea nei test (poi tolta): `save(to:)` → `changeCountToken` → `canAsynchronouslyWrite` (main thread) → scrittura (altro thread) per salvataggio, Salva con nome e salvataggio automatico; `writeSafely` diretto scrive sul main thread senza `canAsynchronouslyWrite`. Unica eccezione vista: dopo l'errore `fileWriteOutOfSpace` iniettato AppKit ritenta la scrittura (`_silentlyRecoverableVariantOfDiskFullError:resaver:`) richiamando solo `canAsynchronouslyWrite`, senza un nuovo contatore: la fotografia è più recente del contatore, quindi il tentativo scrive anche modifiche successive, che restano comunque da salvare (nessuna perdita). È l'ordine su cui ADR-022 basa la fotografia.
- `./scripts/build-app.sh` e `xcodebuild -project SocialFrame.xcodeproj -scheme SocialFrame -configuration Release -derivedDataPath .build/xcode build`: completati. In entrambi i bundle `plutil -extract` mostra `CFBundleDocumentTypes` (Editor, `NSDocumentClass` = `SocialFrameProject`) e `UTExportedTypeDeclarations` (`it.socialframe.project`, `socialframe`, `com.apple.package`); `nm` trova `_OBJC_CLASS_$_SocialFrameProject` in entrambi gli eseguibili, anche se nessun codice dell'app la nomina; `lsregister -dump` mostra il tipo esportato e attivo per i due bundle. Bundle tolti da LaunchServices con `lsregister -u` dopo la prova.
- Non verificati: `NSDocumentController.shared.documentClassNames` nell'app in esecuzione (l'aggancio di `lldb` al processo è rimasto in attesa di autorizzazione; il prototipo #42 l'aveva verificato con lo stesso meccanismo `@objc` + plist); `UTType(filenameExtension: "socialframe")` da uno script resta dinamico anche con il tipo attivo in LaunchServices (non indagato); Duplica, Versioni e Ripristina reali (simulati con `writeSafely` sul MainActor); salvataggio automatico a tempo e dialoghi; macOS 14 e 15. Il bundle di `build-app.sh` si avvia e resta aperto (5 s, poi chiuso); finestre non ispezionate.
- Effetto collaterale noto: l'app ora dichiara di gestire i `.socialframe`. Un pacchetto aperto dal Finder arriva ancora a `application(_:open:)` e verrebbe trattato come una cartella di immagini; l'instradamento è dei passi successivi (#37). L'app non crea ancora pacchetti.

## Formato del progetto e model (#36) — 4 dicembre 2026

Toolchain locale Xcode 27.2 su macOS 27.2.1. Nessun cambiamento visibile: l'app non salva ancora progetti.

- `swift test --enable-code-coverage`: **181 test superati** (151 SocialFrame, 30 SocialCore). Nuovi: `ProjectFileTests` (18: fixture v1 scritta a mano in `Tests/SocialFrameTests/Fixtures/v1.socialframe` confrontata con valori scritti nel test, andata e ritorno, chiavi dello schema, contenuto del pacchetto, chiavi sconosciute, campi mancanti, valori sconosciuti, versione futura e JSON corrotto con file intatto, migrazioni pure, preset per id e fuori catalogo, miniatura mancante o illeggibile, miniatura JPEG su bianco, segnalibro reale e date esatte, percorso relativo) e `ProjectModelTests` (15, modello, non XCUITest: andata e ritorno di un set con modifiche, valutazioni ed export; fotografia senza `stashActive`; foto attiva filtrata; `onPersistentChange` per import, comandi di modifica, ritaglio, Autolivella, annulla/ripristina, preset, valutazione, selezione, impostazioni, export e rimozione, e non per pan e slider in corso, gesto senza effetto, filtro, stato di vista, ritaglio annullato, espulsione e miniature). I gesti ripetono le sequenze delle viste chiamando il model.
- La fixture si legge dai sorgenti (`#filePath`, `exclude` in `Package.swift`): come risorsa del target di test avrebbe cambiato il `Bundle.module` che `EditorShellTests` e `PhotoRatingTests` usano per le stringhe della libreria.
- `./scripts/build-app.sh`: completato. Il bundle si avvia e resta aperto (processo attivo dopo 6 s, chiuso con `kill`); finestre non ispezionate (accesso assistivo non concesso), nessun collaudo dell'interfaccia: il passo non tocca le viste.
- Non verificati: costo di `projectSnapshot()` con centinaia di foto (solo copie di valori, non misurato); segnalibri su volumi esterni e di rete; lettura di un pacchetto copiato su un altro Mac (risoluzione in #37).

## Copia facoltativa all'import (#32) — 3 dicembre 2026

Toolchain locale Xcode 27.2 su macOS 27.2.1.

- `swift test --enable-code-coverage`: **148 test superati** (118 SocialFrame, 30 SocialCore). Nuovi: `CopyPlanTests` (6: regola del volume esterno, piano con riuso e suffissi, omonimi senza maiuscole, nessuna sostituzione e nessun file parziale) e `ImportCopyModelTests` (12, modello, non XCUITest: una cartella fa da scheda, l'ambiente d'import la dichiara esterna e la cartella di destinazione è iniettata).
- `./scripts/build-app.sh`: completato.
- **App reale** (computer use in background, non XCUITest): immagine disco exFAT `SD32` con tre JPEG in `DCIM`, aperta con `open -a`. Foglio con spunta selezionata e Importa; pannello "Copia qui" sull'ultima cartella; tre file copiati con stessi nomi e date, nessun file `._` né `.partial`; set con le copie. `hdiutil detach -force`: nessun badge, le foto restano modificabili. Riattaccata e riaperta con il set aperto: foglio con Annulla / Sostituisci il set / Aggiungi al set; Aggiungi con copia nella stessa cartella: nessuna nuova copia, "Le foto scelte sono già nel set." Set con una foto ruotata, riaperta la scheda: Sostituisci il set → conferma di sostituzione → Scarta modifiche e apri → pannello → tre copie nel set (parte di T-45, T-46 e T-47; la cartella nuova creata dal pannello non è stata provata). Annullare il pannello non importa nulla e non salva la cartella.
- Corretto durante la prova sull'app reale: dopo Importa il pannello della cartella non compariva (aperto sulla finestra del foglio che si stava chiudendo) e l'import restava sospeso. Ora la scelta parte dall'`onDismiss` del foglio e il pannello si attacca alla finestra principale (ADR-021). I test model non potevano rilevarlo.
- Non provati sull'app reale: scheda SD reale e SSD esterno; Interrompi copia (copia troppo rapida con file piccoli; coperto da test model con una copia lenta); spazio insufficiente, cartella sullo stesso disco e file oltre 512 MB (test model); "Esporta e apri…" seguito dalla copia (i suoi pannelli d'export usano ancora `keyWindow`); espulsione durante la copia (T-49); VoiceOver sul foglio; macOS 14/15.

## Foto non disponibili dopo l'espulsione della scheda (#31) — 3 dicembre 2026

Toolchain locale Xcode 27.2 su macOS 27.2.1.

- `swift test --enable-code-coverage`: **130 test superati** (100 SocialFrame, 30 SocialCore). Nuovi: `VolumeAvailabilityTests` (19, modello, non XCUITest: una cartella temporanea fa da scheda con uno UUID di volume simulato e gli eventi di montaggio si chiamano sul model) e `ReadingOptionsTests` (2).
- `./scripts/build-app.sh`: completato.
- **App reale** (computer use in background, non XCUITest): immagine disco exFAT da 64 MB `SDTEST` con tre JPEG in `DCIM/100TEST`, aperti con `open -a`. Livella +0,2° sulla seconda foto, ritorno alla prima. `hdiutil detach -force`: nessun crash; le tre celle mostrano il badge, la barra di stato dice che la foto aperta resta modificabile. Selezionata la seconda: miniatura con "Reinsert “SDTEST” to edit this photo.", controlli di modifica disattivati, Livella 0,2 conservato. `hdiutil attach` dello stesso file: badge spariti, la foto selezionata si riapre con la sua modifica e i controlli riattivati (T-38, T-39, T-40 allo stesso percorso, parte di T-44).
- Corretto dopo la revisione: con sole foto non disponibili da proteggere "Esporta e apri…" è disattivato (prima chiudeva la conferma senza fare nulla e l'import restava in sospeso); un errore di lettura di un'altra foto non svuota più l'editor quando è selezionata una foto non disponibile. Coperti da test model, non provati sull'app reale.
- Non provati: scheda SD reale (lettore integrato o USB) e scheda tolta fisicamente; rimontaggio come `NOME 1` e rinomina nel Finder sull'app reale (coperti dai test model); un'altra scheda con gli stessi nomi (T-41); Esporta tutto ed "Esporta e apri…" sull'app reale (T-42, coperti in parte dai test model); VoiceOver sul badge; macOS 14/15. Il SIGBUS con lettura mappata è documentato dalla prova dell'analisi, non da un test automatico.

## Release 0.1.0 pubblicata (#19) — 3 dicembre 2026

DMG firmati Developer ID e notarizzati, costruiti dal commit `c4c1138` (tag `v0.1.0`) con Xcode 27.2 su macOS 27.2.1; checksum, notarizzazione e controlli di Gatekeeper in [rilascio.md](rilascio.md#release-010--3-dicembre-2026).

### Smoke test dall'installer

Computer use in background, non XCUITest. Campione: JPEG 3000×3000 generato da uno sfondo di sistema, in una cartella di prova fuori dal repository. Lingua di sistema inglese, quindi interfaccia in inglese.

- **Universale:** app copiata dal DMG con quarantena e aperta con `open`. macOS l'ha avviata con App Translocation, nessun'altra istanza in esecuzione. File › Open Images… (pannello guidato con Vai alla cartella a schermo intero, perché ⇧⌘G non arriva in background) apre il campione in Portrait Post 1080×1350. Image › Rotate 90° e due volte Increase Zoom (100 → 102%): canvas e miniatura aggiornati. Tre Edit › Undo tornano allo stato iniziale (100%, nessuna rotazione, Reset Zoom disattivato); tre Redo riapplicano rotazione e zoom 102%. File › Export… scrive `campione-instagram-portrait.jpg`, JPEG 1080×1350 sRGB, uguale al canvas ruotato. Originale invariato (data di modifica precedente all'export).
- **arm64:** app copiata dal DMG con quarantena; macOS ha mostrato l'avviso standard per le app scaricate da Internet, confermato dall'utente con Apri; finestra principale aperta, poi chiusa. Il flusso apri/modifica/esporta non è stato ripetuto: su Apple Silicon le due varianti eseguono lo stesso codice arm64.
- Durante la prova `open -b it.socialframe.editor` ha avviato una vecchia build di sviluppo di un altro worktree invece dell'istanza in esecuzione; chiusa subito, senza lavoro dell'utente. Per aprire un file nell'app di prova usare il pannello, non l'identificatore.
- Non provati: Intel o Rosetta, macOS 14, primo avvio senza rete dell'app copiata in Applicazioni, installazione in `/Applications` (non sovrascritta).

## Release 0.1.0: prova dei pacchetti (#19) — 3 dicembre 2026

Toolchain locale **Xcode 27.2 (27B52)**, SDK 27.2; la CI fissa la 27.1. Stato: `main` a `54e0b19` (#10–#17) più le modifiche di release.

- `swift test --enable-code-coverage`: **109 test superati** (81 SocialFrame, 28 SocialCore).
- `./scripts/release.sh 0.1.0 --unsigned`: due DMG (universale `x86_64 arm64`, arm64 solo `arm64`), `minos 14.0`, `sdk 27.2`, versione 0.1.0, risorse identiche, nessun bundle di test, collegamento ad Applicazioni. Dimensioni e dettagli in [rilascio.md](rilascio.md#verifica-dopo-il-progetto-xcode-17--3-dicembre-2026).
- `release.sh` ora rifiuta il percorso firmato con un albero non pulito, stampa commit e toolchain e propone il tag sul commit esplicito; le note si scrivono in un file (`--notes-file`).
- Non ancora eseguiti: firma Developer ID, notarizzazione, `spctl`, collaudo dell'app dai DMG. Non provati: avvio su Intel o con Rosetta, macOS 14.

## Progetto Xcode (#17) — 3 dicembre 2026

Modifiche: `SocialFrame` diventa libreria (prodotto `SocialFrameKit`); `@main` in `App/SocialFrameMain.swift` (target `SocialFrameApp`, prodotto eseguibile `SocialFrame`); `SocialFrame.xcodeproj` con un target app e schema condiviso; step CI di build del progetto (ADR-019). Nessun cambiamento di comportamento dell'app.

Toolchain locale: **Xcode 27.2 (27B52)**, non la 27.1 fissata in CI; l'esito sul runner 27.1 è nei check della PR.

- `swift test --enable-code-coverage`: **109 test superati** (81 SocialFrame, 28 SocialCore), 4 nuovi in `XcodeProjectTests`. Controprove: aggiungendo `Sources/SocialFrame/Resources/fr.lproj` falliscono il controllo delle lingue del progetto e quello di `CFBundleLocalizations`; con `PRODUCT_MODULE_NAME = SocialFrame` fallisce il controllo del nome del modulo. Ripristinati entrambi.
- `./scripts/build-app.sh` invariato e riuscito, anche universale (`SOCIALFRAME_UNIVERSAL=1`, quello di `release.sh`: `x86_64 arm64`): `sdk 27.2`, risorse `AppIcon.icns`, due bundle SwiftPM, `en.lproj`, `it.lproj`.
- `xcodebuild -scheme SocialFrame` Debug e Release (universale `x86_64 arm64`) riusciti: `minos 14.0`, `sdk 27.2` senza `vtool`; `Contents/Resources` con icona, `it.lproj`/`en.lproj`, `SocialFrame_SocialCore.bundle` e `SocialFrame_SocialFrame.bundle`, nessun bundle di test; firma ad hoc, identificatore `it.socialframe.editor`. `xcodebuild test` con lo schema esegue i test del package (provati `XcodeProjectTests` e `AutoLevelTests`).
- App Release costruita da Xcode avviata (computer use in background, non XCUITest; una sola istanza, verificato con `pgrep`): con la lingua di sistema inglese interfaccia in inglese; con `-AppleLanguages (it)` sidebar, inspector, stato vuoto e menu (File, Modifica, Vista, Immagine, Finestra, Aiuto) in italiano; barra della finestra con lo stile di sistema di macOS 26+.
- `SocialFrame.xcodeproj` aperto in Xcode 27.2: il progetto non viene riscritto (`git status` pulito); Xcode crea solo dati utente ignorati (`xcuserdata`). Lo schema del progetto e quello generato per l'eseguibile SwiftPM si chiamano entrambi SocialFrame: per Run va scelto quello del progetto (T-35).
- Le modifiche non committate di `scripts/release.sh` nel checkout principale (lette, non toccate) usano solo l'output universale di `build-app.sh` e `lipo`: non dipendono dai nomi dei target cambiati qui.
- Non provati: apertura in Xcode 27.1, anteprime SwiftUI nel canvas di Xcode, Instruments sul target Xcode, avvio dell'app Xcode su macOS 14 o Intel. Apri/modifica/annulla/esporta non ripetuti sull'app Xcode: il codice dell'app è lo stesso della build SwiftPM.

## Valutazione delle foto (#16) — 3 dicembre 2026

Modifiche: `PhotoRating` in `PhotoItem.rating`, fuori da snapshot, cronologia e `PhotoStatus`; `EditorModel.setRating`, `filmstripFilter`, `visibleItems`, navigazione e rimozione sulle foto visibili; `ExportPlan.included` (Esporta tutto salta le "Non mi piace"); modifiche delle rifiutate non protette dalle conferme; interruttori Mi piace / Non mi piace in toolbar, voci del menu Immagine con P / X / U e ⇧P / ⇧X, Vista › Pellicola (filtro), menu contestuale della cella, `onKeyPress` su canvas e pellicola, miniatura rifiutata attenuata con badge (ADR-018).

`swift test --enable-code-coverage`: **105 test superati** (77 SocialFrame, 28 SocialCore), 14 nuovi in `PhotoRatingTests` (model, non XCUITest): valutazione per foto che sopravvive al cambio foto; valutare non svuota Ripristina e non cambia modifica, stato o avviso di uscita; Esporta tutto salta la rifiutata, non segnala il suo nome come conflitto, la indica nel riepilogo e si disabilita con tutte rifiutate; Esporta… singolo esporta una rifiutata; modifiche di una rifiutata senza conferma di rimozione; filtro che nasconde la foto attiva (successiva visibile, precedente all'ultima, nessuno spostamento senza foto visibili); ⇧X con il filtro avanza di un solo passo; valutazione ignorata mentre si apre un'altra foto; `FilmstripValues`/`ShellValues` cambiano con valutazione e filtro (ADR-016); opacità con Aumenta contrasto e valore VoiceOver; plurali it/en. `./scripts/build-app.sh` riuscito (`sdk 27.2`).

Prove dei tasti senza modificatori (eseguibili di prova, non nel repository): con `NSMenuItem` "p" senza modificatori e `NSTextField` con il focus, `NSApp.sendEvent` di "p" inserisce la lettera e non attiva la voce. Ripetuta con una app SwiftUI minima (`CommandMenu`, `.keyboardShortcut("p", modifiers: [])` e `.shift`, `TextField` con il field editor come primo risponditore): il campo riceve "pP", nessuna voce scatta; senza campo con il focus la voce scatta. Un primo tentativo senza field editor attivo era inconcludente ed è stato scartato.

### Collaudo dell'app reale

Copia `it.socialframe.perf.after` di questa build (processo verificato con `ps`: un'istanza del worktree di #15 ancora aperta con lo stesso bundle id è stata chiusa prima, con il consenso dell'utente), lingua di sistema inglese, tema chiaro. Quattro JPG ricavati da `output/fixtures`, aperti insieme. Azioni con computer use in background; non è un XCUITest.

- Toolbar: interruttori pollice su/giù nel gruppo esistente (tre gruppi), esposti come `AXToggle` "Like"/"Dislike". Like sulla foto 1: badge blu in basso a sinistra della miniatura.
- Menu Image: Like, Dislike, Clear Rating, Like and Go to Next, Dislike and Go to Next, tra Next Photo e Remove from Set.
- ⇧X con il focus sul canvas: foto 2 attenuata con badge rosso, editor sulla foto 3.
- View › Filmstrip › Hide Disliked con la foto 2 attiva: la cella sparisce, l'editor passa alla foto 3; con All torna.
- File › Export All…: il pannello dice "Export 3 photos, each with its own social format. 1 disliked photo skipped."; annullato.
- Image › Rotate 90°, Edit › Undo, poi Dislike attivato e disattivato in toolbar, poi Edit › Redo: la rotazione torna, quindi la valutazione non ha svuotato Ripristina. Disattivare Dislike toglie la valutazione (la foto era Like: ora nessuna).
- Un import con un filtro attivo riporta il filtro a Tutte (test del model `testImportResetsTheFilterSoTheNewPhotoIsVisible`).
- Corretto durante il collaudo: il filtro Mi piace in inglese diceva "Like" come il comando; ora "Liked" (chiave `Mi piace (filtro)`).

Seconda parte, con controllo a schermo intero approvato dall'utente, sulla copia reinstallata con la build finale (una sola istanza, verificato con `ps`):

- T-30: nel campo Raddrizza "pPux" viene scritto per intero e nessuna foto cambia valutazione; ⌘A e ⌘X tagliano il testo. Nel nome del pannello Esporta "singola-pxu-PXU.jpg" viene scritto per intero e la valutazione della foto attiva resta invariata.
- Menu contestuale della cella 2 (foto non attiva): Like, Dislike, Clear Rating (disattivato senza valutazione), Show ›, Remove from Set. Dislike la segna senza aprirla.
- Esporta tutto (⌥⇧⌘E) in una cartella con `horizon-plus8-before-instagram-portrait.jpg` già presente (contenuto "old") e quella foto rifiutata: nessuna domanda sui conflitti, tre file 1080 × 1350, il file "old" intatto, barra di stato "Exported 3 of 3 photos to tutto · 1 disliked photo skipped.", badge "esportata" sulle tre foto.
- Esporta… (⇧⌘E) della foto rifiutata attiva: file scritto, la foto resta "Non mi piace" e prende anche il badge "esportata".
- Finestra alla larghezza minima (1020): titolo troncato con i puntini, selettore dello strumento, cinque pulsanti del gruppo e Esporta visibili, nessun overflow.

Non verificati: VoiceOver reale (solo albero di accessibilità), Aumenta contrasto e tema scuro a schermo, lingua italiana a schermo, macOS 14/15.

## Mostra originale (#15) — 2 dicembre 2026

Modifiche: `ImageRenderer.renderOriginal` (originale intero orientato, senza modifiche, entro 1400 px, proxy quando basta); `EditorModel.prepareOriginalPreview`/`originalPreview` fuori dal MainActor, una volta per documento, risultati obsoleti scartati; `EditorViewState.showsOriginal`, chiuso cambiando strumento (`didSet` di `tool`), foto o formato; interruttore in toolbar, Vista › Mostra originale (⇧⌘O), etichetta "Originale" sul canvas, barra di stato "Originale · L × A px"; comandi di modifica, scala della vista e sezioni di modifica dell'inspector disattivati mentre è visibile (ADR-017).

`swift test --enable-code-coverage`: **91 test superati**, 7 nuovi. `OriginalRenderTests`: originale intero 4:3 senza ingrandimento e bordi visibili, EXIF 6 applicato (verticale, metà sinistra in alto), proxy usato a 1400 px e originale a piena risoluzione. `ShowOriginalTests` (model, non XCUITest): con formato 4:5, zoom, livella, quarto di giro e timbro, attivare e disattivare lascia `edit`, preset, `canUndo`/`canRedo`, stato della foto e byte dell'export PNG identici; l'originale resta 400×300 con rosso a sinistra e blu a destra; l'originale della foto precedente non compare dopo il cambio foto; cambiare strumento lo chiude, riscegliere lo stesso no. `./scripts/build-app.sh` riuscito.

### Collaudo dell'app reale

Copia `it.socialframe.perf.after` con questa build (processo verificato con `ps` nel worktree della issue), lingua di sistema inglese, tema chiaro, sfondo nero. `DSCF0898.JPG` 6240×4160 con orientamento EXIF verticale (4160×6240 a schermo, percorso con proxy), poi `DSCF0910-2.JPG` 6240×4160 orizzontale aggiunta al set. Azioni con computer use in background (pulsanti, menu, tasti); non è un XCUITest.

- Modifiche: Post verticale, zoom 105%, livella 0,3°, Ruota 90°. Interruttore Show Original in toolbar: foto intera verticale 2:3, dritta e senza ritaglio, etichetta "Original" in alto a sinistra, barra di stato "Original · 4160 × 6240 px"; inspector e Ruota 90° disattivati.
- Con l'originale visibile: trascinamento sul canvas senza effetto; Edit › Undo, Image › Rotate 90°, Reset Edits, Auto Straighten e View › Zoom In disattivati (il menu rifiuta la voce).
- View › Show Original lo chiude: torna lo stesso risultato ruotato, con la stessa inquadratura.
- Chiusura: Image › Crop apre Ritaglia e chiude l'originale; attivato durante Ritaglia nasconde la selezione, che torna identica disattivandolo; scegliere Square Post in sidebar lo chiude; aggiungere una foto al set (Add to Set) e Image › Previous Photo lo chiudono, e la foto 1 conserva le sue modifiche.
- ⇧⌘O lo apre e lo chiude, con il focus sia nella sidebar sia sul canvas; nessun conflitto osservato con i menu di sistema.
- Foto orizzontale: originale 3:2 e "Original · 6240 × 4160 px"; tornando alla foto 1 l'originale è di nuovo quello verticale, mai quello della foto precedente.
- Dopo la chiusura Edit › Undo ripristina il formato precedente (Portrait Post): vedere l'originale non ha aggiunto passi alla cronologia.
- Accessibilità: l'interruttore è esposto come `AXToggle` "Show Original"; il canvas, con l'originale visibile, come elemento "Original".

Non verificati: VoiceOver reale (solo albero di accessibilità), confronto dei byte di export prima e dopo nell'app (coperto dal test del model, il pannello di salvataggio richiede il controllo a schermo intero), toolbar alla larghezza minima, tema scuro, lingua italiana a schermo, macOS 14/15.

## Sfondo del canvas dal menu contestuale (#12) — 1 dicembre 2026

Modifiche: `CanvasBackground` raccoglie valori salvati (`white`, `gray`, `black`), titoli e colori; `CanvasBackgroundPicker` è lo stesso selettore in Vista › Sfondo e nel menu contestuale del canvas (stile inline). Entrambi scrivono la preferenza `canvasBackground`, con i valori delle versioni precedenti.

`swift test --enable-code-coverage`: 84 test superati, 3 nuovi in `CanvasBackgroundTests` (valori salvati invariati, rilettura della scelta con ripiego sul grigio, titoli e colori distinti). Sono test della preferenza, non XCUITest. `./scripts/build-app.sh` riuscito.

### Collaudo dell'app reale

Copia `it.socialframe.perf.after` con questa build, lingua di sistema inglese, tema scuro, `socialframe-ritaglio-check.jpg` 1080×1350, Post verticale. Clic destro e menu con controllo a schermo intero di computer use; non è un XCUITest.

- Clic destro sullo sfondo accanto alla foto: menu con intestazione Background e White, Gray (spuntato), Black. Black: lo sfondo diventa nero.
- Clic destro sulla foto: stesso menu, Black spuntato. White: sfondo bianco; View › Background mostra White spuntato.
- View › Background › Black, poi clic destro sullo sfondo: Black spuntato. Le due vie leggono e scrivono la stessa scelta.
- Con il menu contestuale il trascinamento sulla foto sposta ancora l'inquadratura (zoom 103%).
- File ▸ Export… con sfondo nero in `~/Documents/socialframe-sfondo-check.jpg`: `sips` **1080×1350, sRGB IEC61966-2.1**; luminanza media dei quattro bordi tra 53 e 150 su 255, quindi nessuna banda di sfondo nell'immagine.
- SocialFrame ▸ Quit e riapertura: lo sfondo resta nero (`defaults read … canvasBackground` = `black`).

Non verificati: tema chiaro, lingua italiana a schermo (le chiavi Sfondo/Bianco/Grigio/Nero esistevano già in entrambe le `Localizable.strings`), VoiceOver sul menu contestuale, clic destro durante Ritaglia e Strumenti, macOS 14/15.

## Ritaglio: griglia nella selezione, solo in Ritaglia, selezione spostabile (#10, #13, #14) — 29 novembre 2026

Modifiche: `CompositionGrid.lines(in:)` porta le linee dentro la selezione; `CropOverlay` le disegna con lo stile di F-10 sopra il contesto e accetta il trascinamento interno, che sposta la selezione con `CropSelectionGeometry.moved` (clamp nel contesto, che non ha bordi vuoti). Le frecce e le azioni accessibili del canvas spostano la selezione dell'1% durante il ritaglio. La griglia non è più disegnata sul canvas negli altri strumenti (`EditorViewState.showsCompositionGrid`); il selettore e l'opacità sono nella sezione Ritaglia dell'inspector, il menu è Vista › Griglia del ritaglio. La sezione Guide resta solo per i formati con guide della destinazione.

### Automatici e build

`swift test --enable-code-coverage`: **81 test passati**. Nuovi in `CropInteractionTests`: linee della griglia nelle coordinate della selezione (terzi, diagonali, nessun punto fuori); spostamento con clamp e dimensione invariata; griglia visibile solo con Ritaglia; selezione spostata fino al bordo con le frecce → Applica cambia il pan e non lo zoom, un solo annulla torna all'inquadratura precedente e ripristina riapplica; selezione tutta a destra simmetrica a quella tutta a sinistra; Annulla scarta lo spostamento. `./scripts/build-app.sh` riuscito.

### App reale

Copia `it.socialframe.perf.after` con questa build, `DSCF0898.JPG` 6240×4160, Post verticale, zoom 207%. Azioni con computer use in background; non è un XCUITest.

- Inquadratura: nessuna griglia con Regola dei terzi scelta; nessuna sezione Guide per Post verticale.
- Ritaglia: griglia dei terzi solo dentro la selezione; nella sezione Ritaglia dell'inspector selettore Griglia, Opacità griglia e l'indicazione per spostare.
- Trascinamento dentro la selezione verso l'alto a sinistra: la selezione segue e si ferma al bordo sinistro del contesto; la griglia la segue.
- Maniglia in basso a destra trascinata verso l'esterno: la selezione si allarga a rapporto fisso, griglia ridisegnata.
- Clic sul canvas fuori dalla selezione e cinque volte freccia destra: la selezione si sposta di circa il 5% della larghezza del contesto.
- Applica: zoom 168%, l'inquadratura corrisponde all'area selezionata, ritorno a Inquadratura senza griglia. Modifica ▸ Annulla una volta: 207% e inquadratura precedente. Ripristina riapplica.
- Di nuovo Ritaglia, selezione trascinata, Esc: torna a Inquadratura con l'inquadratura invariata.
- File ▸ Export… in `~/Documents/socialframe-ritaglio-check.jpg`: `sips` **1080×1350, sRGB IEC61966-2.1**; l'immagine riproduce l'inquadratura spostata e non contiene linee di griglia.
- Inquadratura con Immagine profilo (320×320): cerchio tratteggiato della destinazione visibile, nessuna griglia di composizione; l'inspector mostra la sezione Guide con il solo interruttore Guide della destinazione, che nasconde e ripristina il cerchio.

Non verificati: guide del banner YouTube, cursori a mano e di ridimensionamento a schermo (i cursori non compaiono negli screenshot in background), maniglie di lato, VoiceOver sull'area della selezione.

## Prestazioni: trascinamento e cambio foto (#11, ADR-016) — 29 novembre 2026

### Metodo

- Copie isolate della build release: `SocialFramePerf` "prima" (`main` più i soli punti di interesse, ID `it.socialframe.perf.before`) e "dopo" (ID `it.socialframe.perf.after`). Sessione dell'utente non toccata.
- Foto della scheda SD Fujifilm copiate in locale: `DSCF0898`/`DSCF0899`, JPG e RAF, 6240×4160 (26 MP). Set di quattro foto, formato Post verticale 1080×1350.
- Instruments 27.2 da riga di comando (`xctrace record --attach`): template **Time Profiler** per i confronti (campioni da 1 ms, solo thread in esecuzione), template **SwiftUI** per contare aggiornamenti delle viste e hitch. Il template SwiftUI aggiunge molto lavoro proprio (tabella degli aggiornamenti da 2,6 GB), quindi i tempi del main thread si confrontano solo tra tracce Time Profiler.
- Punti di interesse aggiunti al model (`editorSignposter`, categoria Points of Interest): `Pan` per ogni evento di trascinamento, `Fotogramma` per ogni anteprima mostrata, `Miniatura`, `Selezione foto`, `Anteprima vuota`/`Segnaposto`, `Reset vista`, `Scala adattata` e l'intervallo `Rendering`. Restano nel codice: senza registrazione costano quasi nulla.
- Trascinamento: sei trascinamenti sintetici da 20 punti sul canvas (computer use, finestra in background), zoom 229% impostato dallo slider via accessibilità e ricontrollato dopo ogni registrazione. Gli eventi effettivamente consegnati dipendono da quanto il main thread è libero: sono parte della misura.
- Script di analisi in `.build/perf/` (non versionati): `measure.sh`, `profile.py`, `callees.py`, `frames.py`, `switch.py`.

### Prima

| Misura | JPG 26 MP | RAF 26 MP |
| --- | --- | --- |
| Eventi di pan → fotogrammi mostrati | 30 → 18 | 33 → 20 |
| Main thread occupato nella finestra del trascinamento | 4.933 ms su 5.646 (87%) | 4.929 ms su 5.517 (89%) |
| `NSWindow layoutIfNeeded` | 1.375 ms | 1.341 ms |
| `updateConstraintsIfNeeded` (vincoli della finestra) | 475 ms | 493 ms |
| `ToolbarBridge.makeStorage` (toolbar ricostruita) | 97 ms | 96 ms |
| Rendering dell'anteprima (tutti i thread) | ~25 ms | ~32 ms |
| Hitch (template SwiftUI) | 44, totale 5,4 s, max 392 ms | 29, totale 3,7 s, max 408 ms |

Con il template SwiftUI, nello stesso trascinamento JPG, `EditorView.body` veniva rivalutato 125 volte per 28 eventi e ogni volta SwiftUI riconfrontava inspector (1.084 aggiornamenti degli slider, 542 dei campi di testo), selettore della toolbar e celle del `Form`. A riposo con la foto aperta il main thread non registra campioni in 6 s: nessun ciclo spontaneo.

Cambio foto (Time Profiler, JPG→JPG, RAF, RAF→JPG): il canvas restava vuoto (`ContentUnavailableView`) 273–323 ms a ogni cambio, con il main thread occupato il 98% di quel tempo. La decodifica richiede 0,28–0,6 s per i JPG e 1,7–3,5 s per i RAF; durante la decodifica restava l'immagine precedente. Per ogni cambio 1–2 `resetView` e una riscrittura di `fittedViewScale`, conseguenza del canvas che spariva e ricompariva.

### Ipotesi della issue

1. **`EditorView` osserva l'intero model — confermata, ma la causa principale era sopra:** `SocialFrameApp` teneva il model come `@StateObject`, quindi la scena stessa si ricalcolava a ogni modifica e ricreava `EditorView` (`Self._printChanges()`: "`@self changed`" 10 volte in un solo trascinamento). Separare solo le viste non ha cambiato la misura (4.590 ms su 5.117, toolbar ancora ricostruita); togliere l'osservazione della scena sì.
2. **Miniatura a ogni fotogramma — confermata, costo piccolo:** calcolata per ogni fotogramma (circa 1,5 ms fuori dal MainActor, 31 ms in tutto) e assegnata a ogni revisione stabile, ripubblicando `items` e la pellicola. Il numero di assegnazioni dipendeva da quanto era congestionato il main thread.
3. **`renderer.panned` sul MainActor — respinta:** circa 1 ms in tutto il trascinamento.
4. **`onChange(of: model.edit)` — minore:** circa 140 ms inclusivi, soprattutto per il ricalcolo che innescava.
5. **`preview = nil` al cambio foto — confermata:** 273–323 ms di canvas vuoto per cambio.
6. **`resetView`/`fittedViewScale` — confermata come effetto della 5:** 1–2 reset e una scrittura di scala per cambio, di costo trascurabile (~20 ms).
7. **Celle della pellicola 1:1 → larghezza della miniatura — non riprodotta:** l'import aggiunge le foto al set già con la miniatura; il segnaposto compare solo se la miniatura non si genera. La larghezza dipendeva comunque dalla miniatura e cambiava con il formato: ora è fissata dal formato della foto.
8. **Sviluppo RAF a ogni selezione — confermato (1,7–3,5 s):** non modificato (ADR-015); ora durante la decodifica e fino al primo fotogramma il canvas non si svuota.

### Correzioni (ADR-016)

L'app possiede il model senza osservarlo; radice, inspector, pellicola e barra di stato leggono porzioni `Equatable` del model che pubblicano solo quando cambiano; solo il canvas osserva ogni evento. Miniatura generata solo a gesto concluso; al cambio foto il canvas mostra la miniatura della foto scelta finché arriva il primo fotogramma; celle della pellicola a larghezza fissa. Nessun debounce né fotogramma cancellato (ADR-008). Provata e scartata un'alternativa: canvas in un `NSHostingView` separato, nessuna differenza misurabile (968 contro 975 ms) dopo la correzione principale.

### Dopo

| Misura | JPG 26 MP | RAF 26 MP |
| --- | --- | --- |
| Eventi di pan → fotogrammi mostrati | 119 → 117 | 80 → 79 (quattro trascinamenti: lo schermo si è bloccato durante la registrazione) |
| Main thread occupato | 968 ms su 4.695 (21%) | 620 ms su 3.102 (20%) |
| `NSWindow layoutIfNeeded` | 399 ms | 252 ms |
| `updateConstraintsIfNeeded` | 30 ms | 24 ms |
| `ToolbarBridge.makeStorage` | nessun campione | nessun campione |
| `EditorView.body` (radice) | nessun campione | nessun campione |
| Miniature assegnate | 6, una per trascinamento | 4, una per trascinamento |
| Hitch (template SwiftUI, RAF, sei trascinamenti) | — | 56, totale 529 ms, max 17 ms |

Cambio foto dopo la correzione (Time Profiler, JPG→RAF, RAF→JPG, JPG→RAF): nessun evento `Anteprima vuota`; dalla fine della decodifica il canvas mostra la miniatura della foto scelta per 214–243 ms, poi il primo fotogramma (prima: canvas vuoto per 273–323 ms). Quel tempo è un costo unico del cambio foto, non per evento: il main thread è occupato dall'aggiornamento dell'interfaccia per il nuovo stato (circa 110 ms di transazione SwiftUI, più toolbar e commit), mentre il rendering dura pochi millisecondi. Durante la decodifica RAF (1,0–1,3 s) resta visibile l'immagine precedente, come prima. Per cambio 2 `resetView` e nessuna riscrittura di `fittedViewScale`.

Il numero di eventi è quadruplicato perché il main thread, libero, riceve tutti gli eventi del trascinamento sintetico invece di accorparli. Il lavoro rimasto per fotogramma è soprattutto layout e commit del canvas (circa 8 ms per evento); restano piccole quote di `ScrollView` (~27 ms) e unione delle preferenze della toolbar (~11 ms) sull'intero trascinamento. La riga RAF "prima" del template SwiftUI è a zoom 100% (proxy), non 229%: confrontare i RAF solo sulle righe Time Profiler.

### App reale

Copia `it.socialframe.perf.after`, build finale, set di quattro foto (due JPG e due RAF da 26 MP), interfaccia in inglese. Azioni tramite computer use in background; non è un XCUITest.

- Trascinamento a 229%: l'inquadratura segue; a gesto concluso la cella attiva della pellicola mostra la nuova inquadratura e il badge "modificata".
- Modifica ▸ Annulla due volte: inquadratura e zoom tornano al 100%, il campo dell'inspector segue; Ripristina riporta 229% e la miniatura.
- Sidebar ▸ Square Post: sottotitolo "Square Post · 1080 × 1080", canvas quadrato, cella della pellicola da 63 a 76 pt.
- Ritaglia: contesto allargato, maniglia in basso a destra trascinata, Applica → zoom 183% con l'area scelta, ritorno a Inquadratura. La griglia resta sull'intera tela e non segue il rettangolo: difetto noto #10, non toccato qui.
- Strumenti ▸ Clone: sorgente e timbro con clic sulla foto, cerchio del raggio visibile, "Delete Stamps (1)".
- File ▸ Export… nel pannello nativo: `~/Documents/socialframe-issue11-check.jpg`, `sips` **1080×1080, sRGB IEC61966-2.1**; badge "esportata" nella pellicola.
- Immagine ▸ Ruota 90° (timbri azzerati) e Immagine ▸ Rimuovi dal set: compare la conferma per modifiche non esportate; Annulla la chiude.
- Con il set aperto, `open -a` con un altro JPG e un file non immagine: compare la domanda Aggiungi al set / Sostituisci il set / Annulla. Aggiungi al set porta il set a cinque foto e apre la nuova; l'avviso riporta "1 file not imported: rotto.jpg: Unable to read the image." e si chiude con OK.
- File ▸ Export All… (pannello scelto con controllo a schermo intero, concesso dall'utente per questo passo) nella cartella di prova `~/Documents/socialframe-issue11-tutte`, che conteneva già `DSCF0898-instagram-portrait.jpg`: una sola domanda "A file already exists in the folder."; Keep Both esporta 5 foto ("Exported 5 of 5 photos…"), il file preesistente resta identico (`cmp`), la copia in conflitto riceve `-2` e il RAF con lo stesso nome base `-3`. `sips`: 1080×1350 o 1080×1080 secondo il formato di ogni foto, tutte sRGB; badge "esportata" su tutte le celle.

Non provati: trascinamento di file sul canvas, avvio di Autolivella durante una modifica, VoiceOver.

### Automatici e build

`swift test --enable-code-coverage`: **76 test passati** (51 app/model, 25 core; nessun XCUITest). Nuovi test in `ObservationRegressionTests`: nessuna pubblicazione di `items` durante un trascinamento e una sola a gesto concluso; miniatura aggiornata anche da una modifica discreta; `preview` mai `nil` cambiando foto, con la miniatura della foto scelta come primo fotogramma; porzioni di finestra e inspector senza pubblicazioni durante il pan (pellicola al più una, per il passaggio a "modificata"), inspector che segue lo zoom; larghezza della cella dal formato; lo spostamento della vista al 100% (Spazio + trascinamento) non pubblica più `EditorViewState`, osservato da finestra e menu, ma solo `ViewOffset`, osservato dal canvas (verifica strutturale: con computer use in background non si può tenere premuto Spazio, nessuna misura Instruments). Verificato che i test falliscono reintroducendo `preview = nil` e la miniatura durante il gesto. `./scripts/build-app.sh` riuscito, binario con `sdk 27.2`.

### Limiti

- Trascinamenti sintetici in background, non trackpad fisico; nessuna misura della latenza evento→fotogramma.
- Lo slider dello zoom trascinato in background tornava al 100% circa mezzo secondo dopo: il ciclo di tracking di `ResetSlider` non riceve gli eventi `leftMouseDragged` sintetici e registra un clic singolo nel punto di pressione, applicato dopo l'intervallo di doppio clic. Per le misure lo zoom è stato impostato via accessibilità. Non provato con il mouse fisico: da ricontrollare.
- Non misurati: trascinamento continuo degli slider dell'inspector (segnalazione in questa pagina, sezione "Riscontro utente"), set grandi (50–100 foto: `FilmstripValues` ricalcola tutte le celle a ogni modifica, solo pubblicazione condizionata), import iniziale.
- Nessun test protegge la scelta decisiva (`@State` invece di `@StateObject` in `SocialFrameApp`): tornare a `@StateObject` non fa fallire la suite; la protezione è la misura e ADR-016.

## Pacchetti universale e Apple Silicon — 22 novembre 2026

`swift test --enable-code-coverage`: **70 test passati**. `./scripts/release.sh 0.2.0 --unsigned` compila con `build-app.sh` e genera due DMG, montati in sola lettura per verificare architetture, versione/build, firma ad hoc, risorse e collegamento ad Applicazioni. Il pacchetto universale contiene arm64 + x86_64; quello dedicato contiene soltanto arm64. Dettagli e dimensioni in [rilascio.md](rilascio.md#verifica-delle-due-varianti--22-novembre-2026).

Nessun nuovo collaudo UI, Intel/Rosetta o macOS minimo. Firma Developer ID, notarizzazione e ticket non eseguiti: manca il certificato Developer ID Application. Prima della pubblicazione restano le verifiche sui pacchetti finali indicate nella procedura di rilascio.

## Set di foto e pellicola (ADR-014) — 18 novembre 2026

Implementati F-11…F-13: `PhotoItem`/`ExportPlan`/`PhotoImport` in `Sources/SocialFrame/PhotoSet.swift`, pellicola in `Filmstrip.swift`, set e Esporta tutto in `EditorModel`, comandi in `EditorCommands`, avviso d'uscita in `SocialFrameApp`. Requisiti e analisi in `docs/analisi-set-foto.md`.

### Automatici e build — 18 novembre 2026

- Patch del ramo cloud applicata senza conflitti su `main` (`91a8f10`). Prima compilazione su macOS (Swift 6.4, SDK MacOSX27.0): `swift build --build-tests` e `./scripts/build-app.sh` riusciti al primo tentativo, **nessun errore e nessun avviso** (build pulita dei target `SocialFrame` e `SocialFrameTests`). Nessuna delle correzioni previste (closure `Task.detached`, inferenza delle tuple in `exportAll`, `Sendable`, `Button(_:systemImage:role:)` su macOS 14, `NSApplicationDelegateAdaptor` con delegate `@MainActor`) è stata necessaria.
- `swift test --enable-code-coverage`: **63 test passati**, zero errori (62 del ramo, inclusi i 12 di `PhotoSetModelTests`, più il nuovo `EditorShellTests.testSetCountsUseSingularForOneItem`). `vtool -show-build`: `minos 14.0`, `sdk 27.0`.
- I test model restano tali: non sono XCUITest.

### App reale — 18 novembre 2026

`.build/SocialFrame.app` (build release dello script, `it.socialframe.editor`), nessuna sessione utente aperta. Lingua di sistema inglese: menu e dialoghi provati in `en`. Campioni sintetici PNG in `.build/qa` (non versionati): `set5/foto-1…5.png` (1600×1067 e 1067×1600 alternati), `cartella/` con `a/b/c.png` 1200×900, sottocartella `sotto/`, `note.txt` e symlink `link-foto-1.png` → `set5/foto-1.png`; cartella `export/` con un file preesistente `foto-2-instagram-portrait.jpg`. Pannelli Apri/Esporta guidati con Vai alla cartella; trascinamento dal Finder.

| Scenario | Azioni | Esito |
|---|---|---|
| T-17 | Apri immagini… con 5 file selezionati; poi la cartella `cartella` | 5 miniature del risultato ritagliato, prima foto attiva, "Photo 1 of 5". Dalla cartella +3 (ordine a, b, c), sottocartella e `.txt` ignorati, prima foto nuova attiva, "Photo 6 of 8". **Superato.** |
| T-18 | Symlink a `foto-1` nella cartella; trascinamento di a/b/c già presenti → Aggiungi | Symlink non aggiunto; secondo trascinamento: "The chosen photos are already in the set.", nessun doppione. **Superato.** |
| T-19 | Foto 1: Square, zoom 102 %, raddrizza 0,1°; ⌘→⌘→ alla 3, zoom 101 %; ⌘←⌘← | Foto 1 intatta (preset, zoom, angolo, badge); foto 3 con modifica propria. Quattro ⌘Z sulla foto 1 tornano a Portrait/100/0 e tolgono il badge, la foto 3 resta modificata; quattro ⇧⌘Z ripristinano. **Superato.** |
| T-20 | ⌘→ ripetuto a ~0,8 s | Si apre l'ultima foto richiesta. Selezione più rapida del decode coperta solo dal test model `testRapidSelectionShowsOnlyTheLastRequestedPhoto`. **Parziale.** |
| T-21 | Apri con set aperto; trascinamento con set aperto | Dialogo Add to Set / Replace Set / Cancel sia dal pannello sia dal trascinamento; Aggiungi conserva il set. Sostituisci con modifiche non esportate e import di soli file illeggibili: **solo test model**. |
| T-22 | Modifica → Esporta tutto → nuova modifica → ⌘Z | Badge arancione → verde → arancione → verde. **Superato.** |
| T-23 | Canc su foto esportata; Canc su foto modificata | Nessuna domanda sulla prima, selezionata la vicina; sulla seconda "Remove the photo from the set?" → Remove, selezionata la vicina. File su disco invariati. Rimozione dell'ultima foto: solo test model. **Superato** (tranne ultima foto). |
| T-24 | ⌘← su foto 1; ← con focus nella pellicola; ← sul canvas; Vista › Hide/Show Filmstrip | ⌘← fermo al bordo; ← nella pellicola cambia foto; ← sul canvas sposta l'inquadratura e la foto resta; pellicola nascosta/mostrata, "Photo n of m" resta nella barra di stato. **Superato.** |
| T-25 | Esporta tutto (⌥⇧⌘E) in `export/` con 1 conflitto → Keep Both; ripetuto con 8 conflitti → Replace | Una sola domanda. Keep Both: file preesistente intatto, nuova copia `foto-2-instagram-portrait-2.jpg`. Replace: sovrascritti gli 8 nomi base, `-2` intatto. Ogni JPEG con le dimensioni del preset della sua foto (`foto-1-instagram-square.jpg` 1080×1080, le altre 1080×1350); "Exported 8 of 8 photos to export"; tutti i badge "esportata". **Superato.** |
| T-26 | — | Nome di export coincidente con un originale del set: **solo test model** (`testExportAllNeverOverwritesAnOriginalOfTheSet`, `testExportPlanAddsSuffixesAndNeverTargetsOriginals`). Data di modifica degli originali in `set5/` e `cartella/` invariata dopo export e rimozioni. |
| T-27 | ⌘Q con foto modificate → Cancel / Invio / Quit; ⌘Q senza modifiche non esportate | Avviso "Quit without exporting?"; Cancel e Invio lasciano app e set; Quit chiude. Senza modifiche non esportate l'app esce subito. **Superato.** |

Quality gate `macos-swiftui-pro`:

- **Tema scuro e chiaro:** scuro con il tema di sistema; chiaro avviando il bundle con `-NSRequiresAquaSystemAppearance YES` (solo argomento di avvio, preferenze dell'utente non toccate). Pellicola, badge, anello di selezione e dialoghi leggibili in entrambi.
- **Finestra minima:** ridotta a 1020×680 punti di contenuto con pellicola visibile: canvas, 6 miniature e barra di stato ("Photo 2 of 6 · View 74% · sRGB") restano interi.
- **Accessibilità:** albero AX con un `AXButton` per miniatura ed etichetta = nome del file. Valore di stato ("Edited, not exported"/"Exported"/"No changes") e tratto selezionato verificati solo nel codice: lettura AX da script negata (osascript senza accesso Accessibilità) e VoiceOver non avviato. **Non provato con VoiceOver.**
- **Riduci movimento:** non attivato per non cambiare le preferenze di sistema. Verificato nel codice: `FilmstripView` scorre senza animazione con `accessibilityReduceMotion`, e la `transaction` di `EditorView` disattiva le animazioni. **Non provato a schermo.**

### Difetti trovati e corretti

- **"1 files already exist in the folder."** I conteggi del set non avevano il singolare (anche "1 file non importati", "Export 1 photos", "Exported 1 of 1 photos"). Aggiunti `Localizable.stringsdict` in `it` ed `en` con regole plurali per le chiavi coinvolte; le voci di `Localizable.strings` restano come ripiego e per il test delle chiavi. Nuovo test `testSetCountsUseSingularForOneItem`. Verificato nell'app: "A file already exists in the folder."
- **Avviso di uscita con Esci predefinito.** Invio sceglieva l'azione che scarta il set. Ora Esci è distruttivo (rosso) e senza tasto Invio, Annulla è il pulsante predefinito (HIG). Verificato: Invio annulla.
- **Anello di focus della pellicola sotto l'inspector.** Con l'inspector flottante di macOS 26 la vista di scorrimento si estende sotto il pannello e l'anello di sistema lo attraversava. La pellicola è ora ritagliata come il canvas, l'anello di sistema è disattivato e il focus si mostra con un secondo bordo d'accento sulla miniatura selezionata, solo mentre la pellicola ha il focus. Verificato in chiaro: compare al clic sulla miniatura e scompare quando il focus passa al canvas.

### Limiti

- Il primo clic su una finestra inattiva la attiva soltanto: la pellicola prende il focus dal clic successivo (comportamento di sistema).
- Nel trascinamento dal Finder l'ordine è quello del pasteboard (b, a, c nella prova), non alfabetico; l'ordinamento del Finder vale per le cartelle.
- ~~Aprire più file dal Finder con "Apri con" invia un URL alla volta; dal secondo file compare la domanda Aggiungi/Sostituisci.~~ Risolto con la scena `Window` unica: i file arrivano tutti insieme a `AppDelegate.application(_:open:)` (vedi “Unione con il set di foto” sotto).
- Non provati nell'app: Sostituisci con modifiche non esportate, import di soli file illeggibili, rimozione dell'ultima foto, export nella cartella degli originali con nome coincidente, selezione più veloce del decode, VoiceOver e Riduci movimento a schermo. Coperti dai test model indicati sopra, tranne VoiceOver e Riduci movimento.

## Shell HIG (ADR-013) — 12 novembre 2026

Shell riscritta secondo la skill `macos-swiftui-pro`: titolo = nome del file, preset nel sottotitolo, toolbar di sistema (selettore segmentato; Ruota 90° e inspector; spaziatore fisso; Esporta prominente), sidebar `List` con `Section(isExpanded:)` e simboli del rapporto, inspector `Form` raggruppato, comandi vista e strumenti nei menu Vista e Immagine, barra di stato solo testuale. Le voci successive sulla shell (da "Liquid Glass" a "Controlli vista nella barra inferiore") sono resoconti storici della shell superata.

### Automatici e build

- `swift test --enable-code-coverage`: **50 test passati** (22 core, 28 SocialFrame; il 17 novembre, dopo la correzione del ritaglio), zero errori; log in `.build/shell-tests.log`. `./scripts/build-app.sh`: build release riuscita, bundle firmato ad hoc. Nessun avviso con `-warn-long-expression-type-checking=150` e `-warn-long-function-bodies=300`, usati come indizio per il limite del type checker. Toolchain locale Swift 6.4 / SDK MacOSX27.0, la stessa fissata dalla CI (Xcode 27.1, `docs/ci.md`): il ramo `#if compiler(>=6.2)` è quello compilato sia qui sia in CI. Il ramo per toolchain precedenti a Swift 6.2 non è compilato da nessun controllo.
- Nuovi test in `EditorShellTests`: passi della scala vista con limiti 10–400% e Adatta che azzera l'offset; simboli della sidebar coerenti col rapporto ed esistenti nel sistema; titolo finestra = file aperto (mai "SocialFrame") e sottotitolo con formato e pixel; ogni chiave passata a `L10n.text`/`L10n.format` presente in `it` ed `en`. Sono test del model e delle risorse, non XCUITest.
- `plutil -lint` riuscito sulle due risorse UI; parità chiavi/argomenti it/en coperta dal test esistente. Rimosse le chiavi rimaste senza uso con la vecchia shell.
- Identificatori accessibili rimossi con i rispettivi controlli: `open-image`, `undo-image`, `redo-image`, `view-zoom` (nessun test li usava). `editor-mode` è ora sul `Picker` segmentato.

### App reale

Copie isolate `.build/SocialFrameHIGShell.app` (`it.socialframe.higshell`, tema di sistema) e `.build/SocialFrameHIGShellLight.app` (`it.socialframe.higshelllight`, `NSRequiresAquaSystemAppearance` solo nella copia, per il tema chiaro con sistema in scuro), firma ad hoc, avviate dall'eseguibile con `-AppleLanguages` senza toccare le sessioni aperte dell'utente né le sue preferenze.

**Liquid Glass assente nelle build SwiftPM (13 novembre 2026).** Gli screenshot reali mostravano toolbar, sidebar e inspector con il design precedente a macOS 26. Causa: `swift build` (anche nelle copie precedenti, per esempio `SocialFrameGlassAudit.app`) registra in `LC_BUILD_VERSION` `sdk 14.0`, cioè il deployment target, invece dell'SDK usato (27.0); un binario compilato con `swiftc` sulla stessa macchina registra `sdk 27.0`. AppKit tratta quindi l'app come collegata prima di macOS 26 e ne disattiva il design di sistema. Correzione in `scripts/build-app.sh`: dopo la copia dell'eseguibile, `vtool -set-build-version macos <LSMinimumSystemVersion> <xcrun --show-sdk-version> -replace`, poi firma. Verificato con `vtool -show-build`: `minos 14.0`, `sdk 27.0`; `codesign --verify --strict` riuscito. Le build `swift build`/`swift test` senza lo script restano con `sdk 14.0` e non mostrano il vetro di sistema.

Osservato a schermo prima della correzione SDK (Retina 1020×732, it/en, tema scuro di sistema, finestra attiva): titolo "Nessuna foto"/"No Photo", selettore segmentato al centro, inspector in `Form` raggruppato senza etichette doppie e con etichetta "Opacità griglia", barra di stato solo testuale. Corretti due difetti: con tutti i gruppi chiusi la selezione della sidebar non era visibile (ora all'avvio si apre il gruppo del formato attivo) e in inglese l'inspector mostrava "1.080 × 1.350 px" con i separatori di locale (ora pixel senza separatore delle migliaia anche in barra di stato e messaggio di export).

**Screenshot con il vetro di sistema (13 novembre 2026, dopo la correzione SDK).** Tema chiaro (sistema in chiaro; `-AppleInterfaceStyle`/`-NSAppearanceName` non forzano lo scuro), italiano e inglese, 1020×732 e dimensione iniziale 1280×820. Senza Accessibilità la foto è stata aperta con un aggancio temporaneo (`SF_PROBE_OPEN`/`SF_PROBE_TOOL` in `SocialFrameApp`, rimosso subito dopo e assente dal codice finale) che chiamava `model.open` e impostava lo strumento: le schermate mostrano gli stati Inquadratura, Ritaglia e Strumenti con `horizon-level.png` caricato, non un'interazione dell'utente.

- Toolbar: con l'inspector dopo Esporta il pulsante prominente formava una capsula propria, quindi i gruppi erano quattro. Ora Ruota 90° e inspector condividono una capsula, Esporta (blu, `.glassProminent`) è da solo sul bordo trailing: tre gruppi con il selettore. Nessun vetro doppio sul pulsante prominente.
- Titolo e sottotitolo: con la piattaforma il sottotitolo era troncato anche a 1280 pt. Ora "Post verticale · 1080 × 1350" è intero alla dimensione iniziale 1280×820; alla minima 1020 il sistema lo tronca ("Post verticale · 1080 × 13…"), con formato e pixel completi nell'inspector.
- Sidebar con vetro di sistema, icone del rapporto colorate con l'accento e selezione persistente; inspector raggruppato con vetro sobrio; ritaglio con Annulla/Applica di sistema (Applica pulsante predefinito); timbro clone come interruttore; barra di stato "Originale caricato · 1024 × 768 px · Vista 77% · sRGB".

**Collaudo interattivo parziale (16 novembre 2026).** Copia isolata `.build/SocialFrameUITest.app` (`it.socialframe.uitest`, firma ad hoc), avviata dall'eseguibile con `-AppleLanguages '(it)'`, Accessibilità concessa. Eseguito nell'app reale, in italiano:

- pannello Apri con `Tests/SocialCoreTests/Fixtures/horizon-level.png`: la foto si carica e il titolo della finestra diventa il nome del file;
- abilitazione delle voci dei menu senza documento e con il documento aperto; nel menu Vista compare una sola voce per la barra laterale (il dubbio sul duplicato dopo `SidebarCommands` è chiuso);
- ⌃⌘I nasconde e mostra l'inspector e il titolo della voce di menu si aggiorna;
- in Ritaglia compaiono le 8 maniglie e i pulsanti Annulla/Applica.

**Correzione "Inspector Hide".** `InspectorCommands` aggiungeva al menu Vista la voce di sistema "Inspector Hide", non tradotta in italiano. Sostituita da un comando proprio in `EditorCommands`, "Mostra inspector"/"Nascondi inspector" (it/en) con la stessa scorciatoia ⌃⌘I; la visibilità dell'inspector è ora `EditorViewState.inspectorVisible`, letta dalla finestra, dalla toolbar e dal menu. Verificato a schermo come sopra.

**Collaudo con computer use (17 novembre 2026).** Stessa copia `.build/SocialFrameUITest.app`, campione `horizon-level.png` (1024×768), preset Post verticale 1080×1350, finestra 1280×820. Trascinamenti con eventi reali del mouse sulle maniglie.

- **Maniglie del ritaglio (it/en): nessun difetto.** Trascinando la maniglia in alto a sinistra e quella in basso a destra il rettangolo si ridimensiona e l'app resta in Ritaglia. Il ritorno in Inquadratura del 16 novembre non si è riprodotto: era causato dagli eventi simulati, non dall'app.
- **Applica → annulla/ripristina (it/en).** Applica porta il campo Zoom a 123% (lato selezionato 0,81 del riquadro, rapporto atteso 1,23); Modifica › Annulla (⌘Z) lo riporta a 100%, Ripristina (⇧⌘Z) a 123%. Riaprendo Ritaglia la selezione parte dall'inquadratura corrente dentro il contesto più ampio.
- **Invio/Esc.** Esc annulla (Zoom invariato), Invio applica (Zoom 123% → 143%), anche con il focus nel campo numerico Livella dell'inspector (Esc annulla, Invio applica: 143% → 165%). ⌘2 apre Ritaglia.
- **Esporta (⇧⌘E)**, pannello nativo, dopo un ritaglio: `uitest-it.jpg` e `uitest-en.jpg` risultano 1080×1350, profilo `sRGB IEC61966-2.1` (`sips`). Il pannello parte dalla cartella della foto; per salvare fuori dalla cartella nascosta `.worktrees` la foto è stata aperta da una copia in una cartella temporanea. Prima della sostituzione compare la conferma "Esportare le modifiche prima di aprire un'altra immagine?".
- **Inglese** (`-AppleLanguages '(en)'`): toolbar Composition/Crop/Tools, inspector, Cancel/Apply, menu View, pannelli Open/Save in inglese; nessuna chiave italiana visibile.
- **Dimensione minima**: trascinando l'angolo la finestra si ferma a **1020×732**, non 1020×680. A questa dimensione titolo e sottotitolo ("horizon-level.png", "Portrait Post · 1080 × 1350") sono interi in inglese, il ritaglio mostra maniglie e Cancel/Apply, l'inspector scorre.
- **Difetto trovato e corretto — Livella durante il ritaglio.** Dopo aver trascinato una maniglia, un passo di Livella (+0,1°) scartava il rettangolo trascinato e mostrava il riquadro intero senza contesto attorno. Cause: `onChange(of: model.edit)` ricreava il ritaglio dall'inquadratura corrente; con un angolo diverso da zero `ImageRenderer.cropContext` ripiegava quasi sempre su "nessun contesto" (sul campione a 0,1° in 350–408 posizioni di pan su 441, a 0° mai), perché la vista più ampia veniva centrata sull'inquadratura e poi spostata dal limite del pan, calcolato sul riquadro di ingombro ruotato. Correzione: per ogni zoom, dal più ampio, `cropContext` prova prima la vista centrata e limitata (il comportamento precedente, esatto quando contiene la selezione) e, se la selezione ne esce, l'inquadratura ingrandita attorno a punti fissi dal centro verso gli angoli, accettando solo viste che il limite non sposta (contro un bordo, con rotazione, l'unico ingrandimento valido è attorno all'angolo che tocca il bordo); quando cambia solo la rotazione la vista passa a `EditorModel.beginCrop(keeping:)` l'inquadratura della selezione trascinata, riportata nel nuovo contesto (spostata dentro se ne esce entro lo 0,5%). Test: `testCropContextStaysWiderWithSmallStraightenAgainstEdges` (0,1°/1°/5°, pan contro ciascun bordo, contesto più ampio e ritorno esatto all'inquadratura; per inquadrature interne il contesto resta a zoom 1 anche a 0°) e `testStraightenDuringCropKeepsDraggedSelection`. Verificato nell'app ricompilata con la versione finale: selezione trascinata, Livella 0,1° e 0,2°: rettangolo e contesto restano, Invio applica Zoom 148% con l'orizzonte nella stessa posizione del rettangolo trascinato. Annulla esce dal ritaglio ma, come prima, non annulla il passo di Livella (si annulla con ⌘Z).
- **Da controllare**: il menu letto via accessibilità senza aprirlo riporta "Mostra barra laterale"/"Show Sidebar" con la barra laterale visibile (il pulsante in toolbar dice correttamente "Nascondi barra laterale"); può essere un titolo aggiornato solo all'apertura del menu. Il comando Annulla del menu Modifica si chiama "Annulla", non "Annulla modifica".

Non sono stati provati con la UI: slider trascinati con continuità, VoiceOver, flusso completo da tastiera (Tab tra i controlli), tema scuro, Riduci trasparenza/movimento (preferenze di sistema non modificate).

### Quality gate della skill

- Verificati nel codice: nessun `glassEffect`, `sharedBackgroundVisibility` o `.glass` sui comandi; tre gruppi in toolbar; una sola azione prominente trailing; ogni elemento della toolbar anche nei menu con stessa disabilitazione; titolo/sottotitolo; nessuna intestazione nel canvas e nessun controllo nella barra inferiore; `List` + `Label`; `Form` `.grouped` con un'etichetta per ogni controllo; ramo macOS 14/15 completo (stili `.borderedProminent` e gruppi senza spaziatore).
- Verificati a schermo: livelli (vetro solo su toolbar, sidebar e inspector; foto senza effetti), tre gruppi in toolbar, unica azione prominente trailing senza vetro doppio, titolo/sottotitolo, sidebar, inspector, tema chiaro, italiano e inglese, larghezza minima e dimensione iniziale.
- **Verificati nell'app reale (16 novembre 2026)**: pannello Apri e titolo, abilitazione dei menu, una sola voce barra laterale nel menu Vista, ⌃⌘I con titolo aggiornato, 8 maniglie del ritaglio.
- **Verificati nell'app reale (17 novembre 2026)**: trascinamento delle maniglie; ritaglio applicato → ⌘Z/⇧⌘Z con il campo Zoom; Invio/Esc del ritaglio, anche con il focus nel campo Livella; Esporta (⇧⌘E) con file 1080×1350 sRGB; inglese; dimensione minima (1020×732).
- **Aperti**: Autolivella durante il ritaglio (stesso percorso di Livella, non provato a schermo); altezza minima 732 invece dei 680 di ADR-013; titolo della voce barra laterale nel menu Vista; tema scuro con il vetro (solo screenshot precedenti alla correzione SDK); Riduci trasparenza, Aumenta contrasto, Mostra bordi, Riduci movimento; VoiceOver; flusso completo da tastiera; scorciatoia ⌘+ su layout di tastiera USA (dichiarata come "+").

### Audit `macos-ui-audit` — rilievi rimasti

Sugli screenshot con il vetro (Inquadratura 1280×820 e 1020×732, Ritaglia, Strumenti; chiaro, it/en). Nessun rilievo critico o alto: gli anti-pattern della tabella in `editor-shell.md` non compaiono più.

- **Media — Sottotitolo troncato alla larghezza minima.** A 1020 pt il selettore centrale lascia circa 135 pt a titolo e sottotitolo. Regola: [Toolbars](https://developer.apple.com/design/human-interface-guidelines/toolbars), non progettare layout che vanno in overflow di default. Opzioni: larghezza minima intorno a 1120 pt oppure accettare il troncamento di sistema (dati completi nell'inspector).
- **Media — Righe Zoom/Livella composte a mano.** Campo, unità, reset e −/+ su due righe; i pulsanti −/+ hanno larghezze diverse. Regola: Adopting Liquid Glass, liste e form con controlli di sistema; giudizio in parte di gusto. Correzione: `LabeledContent` con `TextField` e `Stepper`, slider sotto, reset con doppio clic sullo slider (già presente) o menu contestuale.
- **Bassa — Due controlli colorati durante il ritaglio.** Applica (pulsante predefinito) ed Esporta (prominente) sono entrambi blu. Regola: [Color](https://developer.apple.com/design/human-interface-guidelines/color), colorare solo l'azione primaria. Accettabile perché Applica è l'azione predefinita del contesto modale del ritaglio.
- **Bassa — Icona personalizzata dello strumento clone.** `CloneToolIcon` appare grigia accanto a simboli SF. Regola: [Sidebars](https://developer.apple.com/design/human-interface-guidelines/sidebars)/[Menus](https://developer.apple.com/design/human-interface-guidelines/menus), simboli familiari. Scelta di prodotto documentata nei requisiti; nessun simbolo SF equivalente al timbro clone.
- **Non verificabile dagli screenshot:** tema scuro con il vetro, Riduci trasparenza, Aumenta contrasto, Mostra bordi, Riduci movimento, VoiceOver, focus da tastiera, contenuto dei menu Vista e Immagine.

## Liquid Glass — 12 novembre 2026 (storico, superato da ADR-013)

Shell aggiornata con toolbar unificata e tre capsule per zoom, modalità e comandi; selezione delle modalità arrotondata, gruppo inferiore per controlli vista e pulsanti d’azione glass nativi. Sidebar di sistema; inspector con fondo semantico opaco. Il titolo della finestra rimane SocialFrame ma non occupa la toolbar sui sistemi che consentono di rimuoverne il solo elemento visivo.

`swift test --enable-code-coverage`: **44 test passati**, zero errori; `./scripts/build-app.sh`: release riuscita, target minimo macOS 14 invariato. Log `/tmp/socialframe-glass-tests.log`, `/tmp/socialframe-glass-build.log`. Nessun test duplicativo per la sola resa dei materiali. Nuove API glass protette da availability macOS 26 e guardia compilatore Swift 6.2; fallback material/bordered sui sistemi precedenti. Fallback e Riduci trasparenza verificati nel codice, non su un secondo sistema o cambiando le preferenze dell’utente.

UI reale nelle copie isolate `.build/SocialFrameGlassReview.app` e `.build/SocialFrameGlassFinal.app` (`it.socialframe.glassreview`, `it.socialframe.glassfinal`), Retina/inglese/tema scuro. Nessuna sessione preesistente modificata. Nella prima copia è stato individuato un problema di nomi AX ereditati dal gruppo toolbar: risolto con etichette esplicite. Nella copia finale osservati nomi distinti Open, Undo, Redo, Rotate 90°, Export e nome finestra SocialFrame.

Campione `horizon-level.png`, 1024×768: apertura tramite pannello riuscita; attivata Crop, osservate maniglie e capsule glass; trascinata la maniglia superiore sinistra e applicato il ritaglio (zoom circa 112%); Undo torna a 100%. Export dalla capsula toolbar completato tramite pannello nativo in `.build/liquid-glass-review.jpg`; stato di successo osservato, file controllato con `sips`: **1080×1350, sRGB IEC61966-2.1**. La barra inferiore si dispone su due righe quando il messaggio di export è lungo, mantenendo i controlli leggibili.

Restano da provare tema chiaro, Riduci trasparenza/Riduci movimento a schermo, VoiceOver completo, navigazione completa da tastiera, macOS 14/15 e toolchain precedente. Le transizioni rispettano la policy Riduci movimento esistente; nessun valore di FPS o fluidità è certificato. I materiali UI non modificano i pixel esportati.

## Schede e toolbar ispirate a Foto — 12 novembre 2026

Questa revisione supera la precedente collocazione di crop/rotazione come pulsanti dell’inspector. Ora le modalità Inquadratura/Ritaglia/Strumenti sono nella toolbar; lo slider della vista è in alto a sinistra e Ruota 90° è una sola icona a destra. Sfondo/Adatta/100% restano sotto l’immagine. La scheda Ritaglia ha controlli contestuali e nasconde lo slider della vista; la scheda Strumenti ospita il clone on/off.

`swift test --enable-code-coverage`: **44 test passati**, nessun errore; `./scripts/build-app.sh`: release riuscita. Log `/tmp/socialframe-tabs-tests.log` e `/tmp/socialframe-tabs-build.log`. Parità delle nuove risorse IT/EN inclusa nella suite.

Collaudo reale in `.build/SocialFrameTabsReview.app` (`it.socialframe.tabsreview`), Retina/inglese/tema scuro, fixture `horizon-level.png`:

- Selezionata Crop nella barra: maniglie e Apply/Cancel compaiono, inspector dedicato, slider della vista nascosto e Fit/100% disabilitati mentre il crop è provvisorio.
- Passaggio a Tools: maniglie rimosse, clone inizialmente off; attivato il clone e verificati contorno e istruzioni. Tornando a Composition, il clone si disattiva e l’inspector mostra le regolazioni geometriche.
- Trascinato lo slider superiore della vista fino a circa 225%: zoom di composizione ancora 100%, Undo disabilitato. Fit torna alla scala adattata di circa 74%.
- Clic sull’icona Rotate 90°: orizzonte ruotato visibilmente e Undo abilitato. ⌘Z annulla la rotazione e disabilita nuovamente Undo.

Nessun nuovo export in questo ciclo di riordino UI. Restano da provare toolbar in overflow alla finestra minima, VoiceOver completo, monitor multipli e tutti i limiti elencati nei resoconti precedenti. Il crop resta vincolato al preset; non sono stati introdotti i rapporti liberi, filtri o correzioni prospettiche presenti nell’app di riferimento.

## Icona ritaglio e pulsante clone — 12 novembre 2026

Ritaglia ora è un pulsante con simbolo SF `crop`, tooltip, nome accessibile e stato selezionato durante il ritaglio. Clone usa un unico toggle in stile pulsante, con icona e testo, che sostituisce titolo duplicato e checkbox.

`swift test --enable-code-coverage`: **44 test passati**; `./scripts/build-app.sh`: release riuscita. Log `/tmp/socialframe-tools-tests.log`, `/tmp/socialframe-tools-build.log`. Nessun nuovo test per la sola presentazione.

UI reale nella copia isolata `.build/SocialFrameToolReview.app` (`it.socialframe.toolreview`), inglese/Retina/tema scuro: aperta `horizon-level.png`; clic sull’icona Crop mostra otto maniglie, Apply/Cancel e stato AX selezionato. Cancel ritorna all’editor. Primo clic Clone Tool: pulsante blu e valore AX on, compaiono istruzioni e raggio; secondo clic: valore off, controlli e contorno del timbro scompaiono. Undo resta disabilitato, perché attivare/disattivare strumenti non modifica l’immagine. Nessun nuovo export o test VoiceOver completo in questo ciclo; restano validi i limiti riportati sotto.

## Controlli vista nella barra inferiore — 12 novembre 2026

Sfondo, Adatta e 100% spostati dall’inspector alla barra sotto la foto, insieme allo stato dell’operazione e sRGB. Layout adattivo su due righe quando il messaggio e i controlli non entrano affiancati. Ritaglia resta nell’inspector.

Rieseguiti `swift test --enable-code-coverage` (**44 test passati**) e `./scripts/build-app.sh` (release riuscita). Log `/tmp/socialframe-status-tests.log` e `/tmp/socialframe-status-build.log`. Nessun nuovo test per il solo spostamento dei controlli.

UI reale nella copia isolata `.build/SocialFrameStatusReview.app` (`it.socialframe.statusreview`), inglese/Retina/tema scuro: aperta fixture `horizon-level.png`; osservati i tre controlli nella barra, 100% ingrandisce la vista senza cambiare il campo Zoom, Adatta ripristina l’immagine intera; selezionato White e sfondo bianco osservato. Nessuna nuova modifica geometrica: Undo resta disabilitato. Non ripetuto l’export per questa modifica di sola presentazione; il pannello ed export del ciclo precedente restano documentati sotto. Layout a due righe verificato nel codice, non in una nuova prova di ridimensionamento.

## Editor, ritaglio e inglese — 12 novembre 2026

Lavoro isolato in `.worktrees/editor-upgrade`, branch `feat/editor-upgrade`, base `c162d69`. Nessuna modifica ai sorgenti del checkout principale.

`swift test --enable-code-coverage`: **44 test passati**, zero errori (23 app/model/presentazione e 21 core; nessun XCUITest). Sei nuovi test coprono crop decentrato sui pixel con quattro rotazioni e livellamento, selezioni invalide, ricostruzione dal contesto allargato, nitidezza, undo/clone/cancel e parità chiavi/placeholder inglesi. `./scripts/build-app.sh`: release riuscita, bundle `.build/SocialFrame.app` firmato ad hoc. Log della sessione: `/tmp/socialframe-tests.log`, `/tmp/socialframe-build.log`. Risorse inglesi e Info.plist passano `plutil -lint`.

Collaudo reale tramite copie isolate `SocialFrameEditorReview.app` e `SocialFrameEditorFinal.app`, con identificatori distinti. Sessioni preesistenti non toccate. Campione del repository `horizon-level.png`, 1024×768. Ambiente osservato: Apple Silicon, Retina, tema scuro, app inglese e numeri con locale italiana.

- Accordion inizialmente chiusi; Instagram aperto e preset corrente evidenziato.
- Maniglia superiore sinistra trascinata verso l’interno; oscuramento esterno e proporzioni conservate. Applica porta zoom a circa 116%; Undo torna a 100%.
- Doppio clic foto modifica la vista; zoom di composizione invariato a 100%.
- Il primo collaudo ha rilevato reset del model con indicatore slider fuori sincronia. Corretto il tracking AppKit; sulla build finale doppio clic da 101% riporta campo a 100% e slider a 1. Undo torna direttamente a 101% senza valore intermedio.
- Sfondi White e Black selezionati; Black osservato a schermo. Gray è il default. Screen Sharpening selezionato su Low.
- Export completato nel pannello nativo: `.build/editor-upgrade-review.jpg`. Stato finale di successo e controllo indipendente `sips`: **1080×1350, sRGB IEC61966-2.1**.
- Pulsanti geometrici con larghezza/stile uniformi e unità zoom percentuale separata dal reset. Corretta la traduzione Undo, distinta da Cancel dei dialoghi.

Limiti: non certificati VoiceOver completo, tutti gli otto handle via UI, cursori in ogni transizione, Spazio+drag su monitor multipli, trackpad fisico, Riduci movimento, tema chiaro, macOS 14/Intel e foto Fujifilm ad alta risoluzione. Italiano verificato nelle risorse e nei placeholder, senza un nuovo giro UI completo in italiano. Clone verificato nei nuovi scenari model; il suo intero flusso UI non è stato ripetuto. Nessuna misura FPS/latency: la precedente segnalazione di fluidità resta aperta. I campioni sintetici non sostituiscono la valutazione della nitidezza su fotografie reali.

Data: 12 novembre 2026. Ambiente locale: Apple Silicon, macOS 27.2.1, Xcode 27.1 / Swift 6.4. Deployment target macOS 14. Il funzionamento sul minimo macOS 14 e su Intel richiede verifica separata.

## Automatici

`swift test --enable-code-coverage`: **14 test passati, zero errori** (8 SocialCore, 6 EditorModel).

- Catalogo: 27 preset, ID unici, tutte le cinque piattaforme.
- Ogni preset esportato sia in JPEG sia in PNG: formato effettivo, dimensioni decodificate e profilo colore.
- Otto orientamenti EXIF: dimensioni e posizioni dei pixel.
- Rotazione, livellamento e pan estremo: campione uniforme rimane uniforme ai quattro angoli; il fondo bianco non maschera buchi nel crop.
- Anteprima ridotta, timbro clone e spostamento sotto rotazione.
- Import corrotto, parametri invalidi, protezione dell’originale anche via hard link; dati sorgente invariati.
- Undo/redo, nuovo ramo di cronologia, reset, preset e ripristino dei timbri invalidati.
- Scenario asincrono completo: import, anteprima, modifica, export e successivo import fallito che conserva la foto già aperta.

I test generano fixture sintetiche deterministiche. Non costituiscono prova di ogni decoder disponibile in ImageIO né copertura completa dell’interfaccia. GitHub Actions configura gli stessi test e la build su macOS; l’esecuzione remota non è stata avviata in questa sessione.

## Manuali eseguiti nell’app

- Avvio del bundle `.app`, sidebar preset, inspector e toolbar nativi.
- Apertura di PNG tramite selettore; anteprima con griglia e dimensioni sorgente corrette.
- Rotazione di 90°, abilitazione del clone, selezione sorgente e applicazione di un timbro.
- ⌘Z rimuove il timbro e abilita ripristina.
- Salvataggio JPEG da dialogo: feedback `Esportato socialframe-gui-smoke.jpg · 1080 × 1350 px`; controllo indipendente delle dimensioni con ImageIO/sips.
- Icona B generata, scelta dall’utente e inclusa come `.icns` nel bundle.

Durante il collaudo sono stati sostituiti i dialoghi sincroni con dialoghi asincroni collegati alla finestra visibile ed è stata esplicitata la selezione dei file. È stata corretta una duplicazione dell’elemento accessibile nell’anteprima con il marcatore clone.

## Da verificare prima di una release pubblica

- Sessioni estese con JPEG Fujifilm reali da 40,2/102 MP; limiti 120 MP/512 MB sono implementati ma non provati con ogni modello di fotocamera.
- Gesto a pizzico e trascinamento fisico su trackpad, trascinamento da Finder, navigazione da tastiera, VoiceOver completo, dark mode e diverse dimensioni display.
- HEIC, TIFF e specifici RAW su ciascuna versione macOS supportata; il supporto dipende da ImageIO.
- Caricamento reale su tutti i social e verifica dei limiti in byte: l’app controlla dimensioni/formato, non impone ancora un limite di peso specifico per destinazione. JPEG a qualità inferiore può essere necessario. PNG e JPEG non possono garantire assenza di ricompressione.
- Firma Developer ID, hardened runtime e notarizzazione: fatte per la release 0.1.0 (sezione in cima); il bundle locale di sviluppo resta firmato ad hoc. Restano da provare Intel/Rosetta e macOS 14.
- UI end-to-end automatizzata con XCUITest: questa versione automatizza motore e scenari del model, con collaudo UI manuale separato.

## Aggiornamento animazioni

Build e 14 test automatici superati dopo l’introduzione delle transizioni. Collaudo UI: import campione PNG, selezione preset 3:4, apertura controlli clone, disattivazione griglia, passaggio JPEG→PNG, annullamento del cambio preset ed export `animation-smoke.png` 1080×1350. Le animazioni sono limitate alla presentazione; nessun cambiamento alla pipeline immagini. “Riduci movimento” è gestito tramite ambiente e transazione SwiftUI; la preferenza di sistema non è stata cambiata durante il collaudo e la temporizzazione delle animazioni non è misurata da un test automatico.

## Correzione anteprima continua

15 test passati (8 core, 7 model), build release riuscita. Nuovo test: 80 variazioni di zoom e livellamento a intervalli di 8 ms; verifica più fotogrammi già a metà del flusso, prima che lo slider si fermi, e confronto dei pixel finali con il renderer. Copre la regressione del precedente debounce di 35 ms.

Tentato collaudo UI su copia con bundle ID separato per preservare la sessione aperta dell’utente: avvio riuscito, ma selettore del campione PNG rimasto disabilitato. Copia chiusa; non dichiarare verificato il trascinamento fisico degli slider in questa sessione. La verifica continua e dei pixel finali è automatizzata a livello del model; nessuna misura FPS su originali Fujifilm reali.

### Riscontro utente dopo la correzione

L’utente segnala che l’interazione con zoom e livellamento non appare ancora reattiva. La correzione elimina il debounce e il test dimostra la produzione di fotogrammi durante un flusso di modifiche al model, ma non verifica la fluidità del trascinamento nel run loop AppKit né le prestazioni sulle foto reali. Il problema di reattività resta aperto e richiede una verifica durante il tracking effettivo degli slider; non considerarlo risolto sulla sola base dei test passati.

## Autolivellamento e griglie — verifica finale

**29 test passati** (16 core, 13 UI/model/geometria), zero errori. Build release riuscita. I test coprono conversione del verso, soglia di confidenza, immagine uniforme senza orizzonte, una sola operazione di undo che ripristina anche i timbri, risultati asincroni invalidati da nuove modifiche e geometrie normalizzate di tutte le griglie.

Su richiesta dell’utente, aggiunta una fixture con orizzonte noto e varianti a ±8°. Il test iniziale ha rilevato una rotazione nel verso errato; la conversione delle coordinate e il successivo raffinamento sono stati corretti sulla base dei pixel, senza allargare la tolleranza del test. La sola stima Vision lasciava circa 2° di residuo. Il risultato finale misura 0° nei due scenari con angolo già nello stato; aprendo invece i file storti come nuovi originali misura circa 0,11° e 0°. Tolleranza di accettazione 1,5°; misure limitate dalla risoluzione. Artefatti prima/dopo in `output/fixtures/`.

Collaudo UI su copia separata: import del campione, menu con sei scelte, visualizzazione della griglia fitta e regolatore visibilità; Autolivella su immagine senza riferimento restituisce il messaggio previsto. Import del file `horizon-plus8-before.png`, comando Autolivella: angolo applicato circa −8,0°, orizzonte visivamente orizzontale anche nel preset verticale. Verificato a schermo con griglia dei terzi. L’undo del nuovo comando è verificato automaticamente; il collaudo export tramite dialogo non è stato completato in questa sessione (annullato il dialogo di prova), mentre pipeline ed export restano coperti dai test.

Restano necessari campioni fotografici reali con orizzonti irregolari, verticali dominanti, architettura e scarso contrasto. La confidenza Vision da sola non garantisce che l’orizzonte scelto sia quello desiderato; la correzione resta verificabile e annullabile.

## Correzioni audit UX/UI e testi — 12 novembre 2026

Piano in `piano-correzioni-ux.md`. Correzioni implementate e sottoposte a un nuovo agent per revisione indipendente dei sorgenti. Applicati tutti i cinque rilievi della revisione: blocco editing durante import anche nel model, contorno clone coerente passando alla tastiera/coordinate, pan nullo senza invalidazione dei timbri, reset sorgente clone alla nuova generazione del documento anche sullo stesso URL, copia di tutte le risorse linguistiche nel bundle. Al ricontrollo aggiunta anche una guardia nei callback di gesti già iniziati prima dell'import. La revisione dell'agent è statica, non un collaudo UI.

### Automatici e build

`swift test --enable-code-coverage`: **38 test passati**, zero errori (17 core, 21 model/geometria/UI di presentazione; nessun XCUITest). Log dell'ultima esecuzione in `.build/ux-final-tests.log`. `./scripts/build-app.sh`: build release finale riuscita; bundle `.build/SocialFrame.app` firmato ad hoc.

I nove nuovi test coprono: messaggio distinto per un PNG lungo 40.000×1 px sotto 120 MP; annullamento della sostituzione e conservazione della cronologia dopo un import fallito; snapshot effettivamente esportato rispetto alle modifiche successive; regolazioni numeriche con limiti, invalidazione e undo; pan tramite helper anche con rotazione; separazione griglia/guide; classificazione delle fonti; azioni bloccate durante import; pan senza movimento che conserva timbri e undo; nuova generazione riaprendo lo stesso URL. Alcuni scenari sono accorpati in un unico test.

`plutil -lint` riuscito sulle due risorse italiane `.strings` e sull'Info.plist. Verificata la presenza di `SocialFrame_SocialFrame.bundle` e `SocialFrame_SocialCore.bundle` nell'app, con risorse italiane; lingua di sviluppo e lingue supportate coerenti (`it`). Non è stata aggiunta né collaudata una seconda traduzione.

### App reale

Usate due copie isolate, `.build/SocialFrameUXReview.app` (`it.socialframe.uxreview`) e `.build/SocialFrameUXFinal.app` (`it.socialframe.uxfinal`), con nome riconoscibile e firma ad hoc. La sessione dell'app principale non è stata modificata. Campione: `Tests/SocialCoreTests/Fixtures/horizon-level.png`, 1024×768 px.

- Menu “Modifica”, “Vista”, “Finestra”, “Aiuto”, comando “Nascondi barra laterale” e pannelli “Apri”/“Salva” osservati in italiano. Il campo di ricerca nativo mantiene la propria etichetta AX di sistema “Search”.
- Apertura del PNG riuscita tramite pannello collegato alla finestra; il precedente limite del pulsante Apri disabilitato non si è ripresentato selezionando esplicitamente il file.
- Valore Livella digitato **0,3°**, slider coerente; Annulla riporta a 0°, Ripristina torna a 0,3°. Ripetuto nella build finale.
- Nella prima copia: attivazione clone, apertura “Posizione del timbro”, sorgente scelta con il pulsante, destinazione X impostata a 70%, applicazione senza clic sul canvas: compare “Elimina timbri (1)”. Etichette dei campi distinguono sorgente/destinazione e asse. Le azioni AX del canvas sono presenti; questo non certifica VoiceOver completo.
- Esportazione dalla prima copia completata nel pannello: `.build/ux-review-smoke.jpg`. Stato “Esportato … · 1080 × 1350 px”; controllo indipendente `sips`: **1080×1350, sRGB IEC61966-2.1**.
- Nell'inspector, impostazioni essenziali e comando Esporta restano visibili fuori dall'area scorrevole alla dimensione di finestra osservata. Fonti e dettagli esportazione sono espandibili.
- Nella build finale, tentativo di riaprire il campione dopo la modifica: compare la conferma con “Esporta e apri…”, “Scarta modifiche e apri”, “Annulla”. Annulla conserva foto e valore 0,3°.

Il secondo tentativo di completare “Esporta e apri” è stato interrotto dal cambio di sessione: alla ripresa la copia finale conteneva una diversa foto dell'utente. Nessuna ulteriore azione è stata inviata a quella sessione per preservarla. **Il ramo completo Esporta e apri attraverso entrambi i pannelli non è dichiarato verificato nella UI.** Export e protezione degli snapshot sono coperti dai test del model e dall'export UI precedente; la continuazione tra i due documenti richiede ancora un collaudo UI dedicato.

Restano da provare VoiceOver completo, navigazione esclusivamente da tastiera lungo l'intero flusso, il contorno clone nel passaggio puntatore→tastiera sulla build finale, guide YouTube con griglia disattivata a schermo, trackpad fisico e trascinamento continuo degli slider con una foto Fujifilm rappresentativa. Nessuna nuova misura di fluidità/FPS: il problema di reattività segnalato precedentemente resta aperto. Nessuna verifica aggiuntiva su macOS 14, Intel, dark mode o Riduci movimento.

## Compatibilità del compilatore CI — PR #1

Il runner `macos-15` con Xcode 16.4 interrompeva la compilazione di `HorizonRefinement.swift` prima dei test: la chiamata `pow` nel calcolo RMS era ambigua tra `CGFloat` e `Double`. La toolchain locale Xcode 27.1 non segnalava l'ambiguità. Il fit ora usa accumuli e coordinate convertiti esplicitamente in `Double`; i quadrati di varianza e residui usano moltiplicazione. Soglie, campionamento e algoritmo non sono stati cambiati. Anche `./scripts/build-app.sh` è riuscito dopo la correzione.

Rieseguiti `swift test --filter HorizonScenarioTests` e `swift test --enable-code-coverage`: tre scenari orizzonte e tutti i **38 test** passati. Residui: 0° nei due scenari con ±8° nello stato; circa 0,112° e 0° importando i campioni già inclinati. Stesse misure precedenti, tolleranza invariata a 1,5°. Campioni generati in `/private/tmp/socialframe-ci.rvpFk9`, senza sovrascrivere gli artefatti versionati; ispezionata visivamente la coppia +8° prima/dopo import, con orizzonte finale orizzontale. Nessun nuovo collaudo dell'interazione: questa correzione riguarda la risoluzione dei tipi nel calcolo numerico. L'esito remoto è consultabile nei check della PR.

### Secondo errore di compilazione: canvas SwiftUI

Con il fit numerico compilato, entrambi i job successivi sono arrivati a `EditorView.canvas`, fermandosi sul limite del type checker di Xcode 16.4. Il canvas è stato scomposto in viste opache per livelli, guide, decorazione, interazioni e accessibilità; anche i tre gesti sono definiti separatamente. Nessun uso di `AnyView`; coordinate, ordine dei modificatori, stato e azioni rimangono quelli precedenti. Le conversioni `CGFloat` del diametro del timbro sono esplicite.

Verifiche locali dopo il refactoring: **38 test passati**, `swift test --enable-code-coverage`, build release `./scripts/build-app.sh` e `git diff --check` riusciti. Non è installata localmente la toolchain Xcode 16.4: la conferma con quella versione richiede il check remoto.

Collaudo su nuova copia isolata `.build/SocialFrameCICanvas.app`, ID `it.socialframe.cicanvas`, senza modificare la sessione `SocialFrame UX Final` dell'utente. Aperto `horizon-level.png` 1024×768; zoom digitato a 2×, spostamento tramite azione accessibile del canvas e due undo distinti fino a 1×; clone attivato, scelta sorgente, spostamento destinazione e applicazione tramite azioni accessibili, con contatore di un timbro. Export dal dialogo completato in `.build/ci-canvas-smoke.jpg`, stato 1080×1350 px. Restano i limiti già elencati per trackpad fisico, fluidità, VoiceOver completo e macOS minimo; questa prova non è un XCUITest.

## Blocco all'apertura di più foto dalla scheda SD

Segnalazione: dopo la nuova shell (cb7cf1c) l'app si bloccava aprendo più foto dalla scheda SD Fujifilm (exFAT, JPG 4160×6240 e RAF). Il motore non è la causa: misurati circa 0,1–0,2 s per decodificare un JPG da 17 MB e 0,8 s per un RAF, con il main thread mai fermo oltre 130 ms nel test del model.

Causa riprodotta nell'app reale aprendo più file insieme (`open -a … file…`, equivalente a Apri con / trascinamento sull'icona nel Dock): `WindowGroup` creava una finestra per ogni file, tutte sullo stesso `EditorModel`/`EditorViewState`, ripristinate anche al riavvio. Con 20 file: 4+ finestre, CPU ~50% per oltre 20 s, campione del main thread occupato per circa il 90% in aggiornamenti del grafo SwiftUI e layout delle finestre; con una modifica non esportata, una finestra di conferma per finestra, sovrapposte. Inoltre `importTask?.cancel()` non fermava la decodifica in `Task.detached`: ogni richiesta leggeva l'intero file.

Correzione: scena `Window` unica; un solo worker di import che decodifica l'ultima richiesta (come l'anteprima, ADR-008), scarta i risultati e gli errori già superati. Test `ImportBurstTests`: 20 aperture consecutive producono al più 2 decodifiche, mostrano solo l'ultimo file e nessun errore di un file sostituito.

Collaudo nella build `.build/SocialFrame.app` con 20 file della scheda: una sola finestra, CPU a riposo entro ~2 s; con modifica pendente una sola conferma, “Scarta modifiche e apri” carica la nuova foto. Con la scena `Window`, SwiftUI consegna a `onOpenURL` un solo URL per apertura multipla: si apre una foto, le altre sono ignorate. Non provato il trascinamento diretto di più file sul canvas (usa già solo il primo URL) né il pannello Apri, che non consente selezione multipla. Non è un XCUITest.

## Reattività del trascinamento della foto

Segnalazione: trascinando la foto l'inquadratura segue in ritardo e accanto a “Originale caricato” lampeggia l'indicatore di attività.

Misure (JPG Fujifilm 4160×6240 dalla scheda SD, zoom 200%, copia isolata `.build/SocialFramePerf.app`, ID `it.socialframe.perf`, trascinamenti sintetici con computer use e `sample`):

- Il rendering non è il collo di bottiglia per i JPG: nel model 120 eventi di pan a 120 Hz producono 120 fotogrammi; un fotogramma 1400 px costa circa 1,6–3 ms.
- Il main thread era occupato quasi sempre (76 campioni liberi su 3857). L'indicatore nella barra di stato compariva e scompariva a ogni fotogramma, cambiando l'altezza del canvas (739↔742 pt), quindi `fitScale`, `viewState` e il layout dell'intera finestra (`NSDisplayCycleFlush` 1199 campioni).
- `EditorCommands` osservava l'intero `EditorModel`: ogni evento ricostruiva scena e barra dei menu.

Correzioni: posto fisso per l'indicatore; `isRendering` non è più pubblicato e l'indicatore (`showsRenderProgress`) compare solo per rendering oltre 200 ms; i menu leggono `EditorMenuState`, che pubblica solo quando cambiano i valori che usano. Dopo: 2157 campioni liberi su 4575 nella stessa sequenza, layout 272 campioni. Test `PanResponsivenessTests`: nessun lampeggio dell'indicatore con rendering veloci; i menu non pubblicano a ogni evento ma seguono annulla/ripristina.

Limiti: la latenza evento→fotogramma con i trascinamenti sintetici (5–10 eventi) è troppo rumorosa per un confronto (~135 ms mediana in entrambe le build) e non è un dato di trackpad fisico. Resta il ricalcolo di `EditorView` a ogni modifica del model (circa 420 campioni), che richiede di separare canvas, sidebar e inspector. La build con la filmstrip in uso dall'utente non è stata misurata.

RAF (stesso scatto, 6240×4160): ogni fotogramma ricompone il RAW, circa 760 ms. Misurate le alternative: `kCGImageSourceShouldCacheImmediately` 500 ms (inutile); proxy 2048 px 2 ms (1 s di preparazione, qualità limitata oltre circa 1,5× di zoom); RAW sviluppato una volta in bitmap a piena risoluzione 12 ms (1,1 s e 103 MB all'import). Implementate entrambe (ADR-015). Con lo stesso RAF, trascinamento simulato a 120 Hz nel model (build release): 120 fotogrammi su 120 eventi sia a zoom 1 (proxy) sia a zoom 3 (originale sviluppato), contro circa 15 prima. Import: JPG 0,12–0,15 s, RAF 2–3,3 s (sviluppo 1,1 s, proxy 0,24 s). Test `PreviewProxyTests`: proxy solo oltre 3072 px, stessa inquadratura dell'originale (differenza media sotto 1,5 livelli su un gradiente), originale oltre la densità del proxy (byte identici), export identico all'originale e diverso dal proxy su un campione a righe di un pixel.

Collaudo nella copia isolata con `DSCF0898.RAF` e `DSCF0899.RAF`: anteprima corretta all'apertura, sostituzione senza conferma quando non ci sono modifiche. In un primo avvio la stessa copia ha mostrato per un istante una fascia bianca irregolare in basso e una modifica non esportata che nessuna azione di collaudo aveva prodotto; tre riaperture pulite e il controllo dei pixel nel model (nessuna fascia, nessuna modifica dopo l'import) non l'hanno riprodotta. Tre ulteriori avvii con la stessa sequenza dello script (build, avvio diretto del binario, `open -a` con il RAF) sono risultati puliti. La causa non è stata identificata; la finestra di collaudo compare davanti sullo schermo dell'utente e un clic involontario è possibile ma non dimostrato. Da ricontrollare se ricompare.

Nella stessa copia, con `DSCF0898.RAF`: zoom 200%, trascinamento, Modifica ▸ Annulla dalla barra dei menu riporta l'inquadratura precedente (comandi guidati da `EditorMenuState`). Export dal pannello File ▸ Esporta… in `~/Documents/socialframe-raf-export-check.jpg`: controllo `sips` **1080×1350, sRGB IEC61966-2.1**, stato “Esportato …”. Confronto export RAF prima/dopo in ADR-015. Non verificati: trackpad fisico, memoria con più RAF aperti in sequenza.

### Unione con il set di foto (ADR-014) — 20 novembre 2026

Il set di foto è arrivato su `main` mentre questi rami erano aperti. Nell'unione:

- Resta la scena `Window` unica (con `WindowGroup` ogni file aperto dal Finder creava una finestra sullo stesso model). Su `Window`, `onOpenURL` riceve solo il primo file: le aperture dal Finder passano ora per `AppDelegate.application(_:open:)`, che consegna tutti i file al set in un solo import e li conserva se arrivano prima che la finestra colleghi il model. Test `FinderOpenTests`.
- Il worker di import a foto singola e `ImportBurstTests` sono stati sostituiti dall'import del set di `main`; il resto della correzione del blocco (finestra unica) rimane.
- `EditorMenuState` copre anche Esporta tutto, Foto precedente/successiva e Rimuovi dal set.
- Le miniature del set aprono i file con `preparesForEditing: false`: nessuno sviluppo RAW né proxy per foto che non entrano nell'editor.

Collaudo nella copia isolata `it.socialframe.perf` con la scheda SD: `open -a` con quattro file (JPG e RAF) apre una sola finestra con un set di quattro foto nell'ordine (“Foto nel set: 4 · aggiunte: 4”), miniatura RAF presente; selezione del RAF dalla pellicola; Immagine ▸ Foto successiva dal menu passa alla foto 3 di 4; con il set aperto, `open -a` con altri due file mostra una sola domanda Aggiungi/Sostituisci e Aggiungi porta il set a sei foto. Suite completa: 70 test. Non ripetuti dopo l'unione: trascinamento sintetico con `sample` ed export RAF dal pannello.

## Cursore del canvas durante l'import e nel ritaglio (#53) — 8 dicembre 2026

Causa riprodotta tracciando `-[NSCursor set]` in una copia isolata (`it.socialframe.editor.cursortest`, macOS 27.2.1): durante un import AppKit richiama `NSHostingView.cursorUpdate` circa ogni 25 ms anche a mouse fermo e rimette la freccia, perché il cursore del canvas era imposto con `NSCursor.set()` e SwiftUI non lo conosceva. Con `pointerStyle` lo stesso richiamo riapplica il cursore dichiarato.

Dopo la correzione, con JPEG sintetici 6000×4000 e il cursore realmente mostrato dal sistema (`NSCursor.currentSystem`): mano stabile durante un import di 150 foto; Composizione mano aperta/chiusa; timbro clone mirino; Ritaglia mano dentro (chiusa spostando la selezione), ridimensionamento verticale, orizzontale e diagonale su lati e angoli, freccia fuori; trascinando il lato sinistro la selezione si ridimensiona. Il tracciamento è stato rimosso. Suite `swift test` e `build-app.sh` superati.

Limiti: movimenti sintetici con computer use, non un mouse o trackpad fisico; nessun test automatico, perché il cursore dipende da AppKit; macOS 14 non provato, usa ancora `NSCursor.set()` e può sfarfallare. Non provati il ritaglio durante un import, lo Spazio+trascinamento al 100% né l'export dopo il ridimensionamento dai lati (geometria invariata rispetto alle maniglie centrali).

## Invarianti di export e piccole correzioni del motore (audit C-07, C-09, C-15, C-16, C-29) — 9 dicembre 2026

- **PNG esportato era RGBA** (evidenza: il test `testExportedPNGHasNoAlphaChannel` falliva con tipo di colore PNG 6 prima della correzione). `ImageRenderer.export` ora toglie il canale alpha dal risultato di `render` (già appiattito su bianco) prima di codificare: PNG RGB opaco (tipo 2) in sRGB con profilo ICC; il JPEG non cambia.
- Nuovi `ExportInvariantTests`: sorgente con trasparenza piena e al 50 % esportato su bianco in PNG e JPEG (pixel letti dal file); nessun EXIF, GPS o TIFF dell'originale nel file esportato (dizionari di ImageIO e ricerca delle stringhe nei byte, con precondizione che il sorgente li contenga davvero); limite dei 512 MB che ignora una dimensione di file sconosciuta (`ImageDocument.exceedsFileLimit`, C-15).
- C-09: `HorizonRefinement` e `HorizonScenarioTests` creano il `CGContext` dentro `withUnsafeMutableBytes` (il puntatore non esce più dalla chiamata); `HorizonScenarioTests` invariati nei valori (±8°: residuo 0,0° / 0,1°).
- C-29: `EditState.rotationRadians` sostituisce la formula ripetuta quattro volte; la matematica di scala e limiti di `render` e `panned` resta duplicata di proposito.
- C-07: chiave "Esportate %d foto su %d in %@" aggiunta al `Localizable.stringsdict` italiano (plurale accordato al primo argomento: "Esportata 1 foto su 5"); `ExportSummaryLocalizationTests` verifica anche la parità delle chiavi tra it ed en.
- Limiti: nessuna fixture RAW, quindi il percorso RAW (sviluppo in Display P3 e export) non è coperto da questi test; metadati verificati su JPEG e PNG sintetici, non su file di fotocamere reali; il limite di 512 MB con dimensione assente è provato sul predicato, non su un volume di rete reale.
