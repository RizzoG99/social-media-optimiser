# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

@AGENTS.md

Le regole di contributo stanno in `AGENTS.md` (importato sopra) e non vanno ripetute qui. Questo file aggiunge comandi e architettura trasversale. Documentazione, commenti e UI sono in italiano.

## Comandi

```sh
swift test --enable-code-coverage          # suite completa (richiesta per cambi di codice)
./scripts/build-app.sh                     # build release → .build/SocialFrame.app, firmata ad hoc
open .build/SocialFrame.app                # un'istanza già aperta non carica il nuovo binario
xed SocialFrame.xcodeproj                  # Xcode: Run, debug, anteprime, Instruments; ⌘U esegue i test del package
xcodebuild -project SocialFrame.xcodeproj -scheme SocialFrame -configuration Release -derivedDataPath .build/xcode build
./scripts/release.sh 0.2.0                 # DMG universale firmato Developer ID e notarizzato (docs/rilascio.md)
swift test list                            # identificatori dei test
swift test --filter HorizonScenarioTests   # una classe
swift test --filter SocialFrameTests.EditorModelTests/testCropUndoRedoAndNewEditInvalidatesRedo  # un metodo
```

- `SOCIALFRAME_FIXTURE_OUTPUT=<dir> swift test --filter HorizonScenarioTests` scrive campioni prima/dopo dell'autolivellamento in una cartella a scelta, senza toccare quelli versionati in `output/fixtures/`.
- Nessun linter configurato. Nessuna dipendenza esterna.
- `build-app.sh` riscrive con `vtool -set-build-version` la versione SDK nel binario: SwiftPM vi registra il deployment target (`sdk 14.0`) e AppKit disattiverebbe il design di sistema di macOS 26+. Le app avviate da `swift build`/`swift run` non mostrano quindi il vetro di sistema; controllare con `xcrun vtool -show-build .build/SocialFrame.app/Contents/MacOS/SocialFrame`.
- `SocialFrame.xcodeproj` (ADR-019) costruisce la stessa app da Xcode con SDK reale, senza `vtool`; la release resta su `build-app.sh`. Una nuova lingua UI va aggiunta anche ai gruppi varianti del progetto e a `CFBundleLocalizations` (`XcodeProjectTests` lo controlla).
- Nel sandbox di Claude Code, `swift build`/`swift test` falliscono con `sandbox-exec: sandbox_apply: Operation not permitted` (SwiftPM avvia un proprio sandbox per il manifest): vanno eseguiti fuori dal sandbox.
- La CI (`.github/workflows/ci.yml`) fissa Xcode 27.1 build 27A9275 via `DEVELOPER_DIR` e fallisce se la versione differisce. Cambiare toolchain significa aggiornare insieme workflow e `docs/ci.md`.

## Architettura

Tre target SwiftPM: `SocialCore` (libreria, motore immagini senza UI), `SocialFrame` (libreria SwiftUI, prodotto `SocialFrameKit`) e `SocialFrameApp` (`App/SocialFrameMain.swift`, solo `@main`; prodotto eseguibile `SocialFrame`). Lo stesso punto d'ingresso è l'unico sorgente del target app di `SocialFrame.xcodeproj` (ADR-019). I test di `SocialFrameTests` importano la libreria e lavorano su `EditorModel`, non su XCUITest.

### Motore (`Sources/SocialCore`)

- `ImageDocument` (`ImagePipeline.swift`) controlla peso del file, megapixel e lato massimo **prima** del decode, poi applica l'orientamento EXIF una sola volta nel `CIImage` interno. Tutto il resto lavora sull'immagine già orientata. I RAW vengono sviluppati una volta all'import; oltre 3072 px si prepara anche un proxy con la stessa estensione dell'originale, usato dall'anteprima solo quando basta alla densità richiesta (`render(..., allowProxy:)`, ADR-015). L'export non lo usa mai.
- `ImageRenderer.render(document:preset:edit:maxPixelSize:)` è l'unico percorso geometrico: l'anteprima lo chiama con `maxPixelSize: 1400`, l'export a piena risoluzione. Scala minima di riempimento, rotazione (quarti + raddrizzamento, antiorari), clamp del pan e timbri clone sono calcolati qui. `panned(...)` converte uno spostamento in coordinate schermo nel pan in coordinate sorgente con gli stessi limiti. Le due funzioni duplicano la matematica di scala/limiti: modificarle insieme.
- `EditState` è l'intera modifica non distruttiva (pan, zoom, raddrizzamento, quarti di giro, `cloneStrokes`). `Preset.all` è il catalogo delle dimensioni.
- `AutoLevelEstimator` (`AutoLevel.swift`) esegue `VNDetectHorizonRequest` su un render ridotto senza timbri; `HorizonRefinement` corregge il residuo su un bordo dominante. Soglie e motivazioni in ADR-009.

### App (`Sources/SocialFrame`)

- `EditorModel` (`@MainActor`) è lo stato dell'editor. Undo/redo **non** usa `UndoManager`: è uno stack personalizzato di `Snapshot(edit, preset)` (max 100), con `checkpoint()` prima di ogni modifica annullabile. `applyGeometry` azzera i timbri solo se la geometria cambia davvero. `preservedSnapshot` indica cosa è già stato importato/esportato e decide se chiedere conferma prima di sostituire la foto.
- Risultati asincroni obsoleti si scartano confrontando il contatore `revision` e l'identità del documento (`self.document === document`); `documentGeneration` distingue le riaperture dello stesso URL.
- L'anteprima (`requestPreview`) è un unico worker che consuma lo stato più recente finché `revision` non si stabilizza (ADR-008). Non introdurre debounce né cancellazione dei frame.
- **Set di foto (ADR-014):** `EditorModel.items` è un array di `PhotoItem` (`PhotoSet.swift`) con modifica, preset, cronologia e snapshot esportato per foto. La foto attiva vive nelle proprietà dell'editor; `activate` salva lo stato della foto lasciata (`stashActive`) e ripristina quella scelta dopo la decodifica. Solo la foto attiva è decodificata; le altre hanno una miniatura, quella attiva deriva dall'ultimo fotogramma ma solo a gesto concluso (`beginInteraction`/`endInteraction`, ADR-016). Cambiando foto `preview` non torna mai `nil`: resta la miniatura finché arriva il primo fotogramma. `open(_:)` con il set aperto chiede Aggiungi/Sostituisci; `ExportPlan` calcola nomi e conflitti di Esporta tutto senza I/O. `FilmstripView` (`Filmstrip.swift`) mostra il set. La valutazione (`PhotoRating`, ADR-018) vive solo in `PhotoItem.rating`, fuori da snapshot e cronologia; il filtro della pellicola (`filmstripFilter`) decide `visibleItems` e la navigazione.
- **Foto non disponibili (F-16, ADR-020):** `PhotoItem` ha `origin` (`FileOrigin`: volume, UUID, percorso relativo, dimensione e data) e `availability`, fuori da snapshot e cronologia come la valutazione. `VolumeMonitor` (`PhotoAvailability.swift`, posseduto dall'`AppDelegate`) inoltra montaggio, smontaggio e rinomina a `volumeDidMount/Unmount/Rename`. Una foto non disponibile si seleziona senza documento: ogni comando di modifica del model controlla `canEdit`, non solo la UI. `ImageDocument.readingOptions` mappa i file solo da un disco interno fisso.
- **Copia all'import (F-17, ADR-021):** se un file scelto sta su un volume esterno (`ImportCopy.swift`: `VolumeInfo`, `CopyPlan`, `ImportEnvironment` iniettato nell'`init`), `open(_:)` mostra `ExternalImportSheet` al posto di Aggiungi/Sostituisci. Il pulsante chiama `chooseExternalImport`, la scelta parte dall'`onDismiss` (`externalImportSheetDidClose`): un foglio aperto mentre un altro si chiude viene scartato da AppKit. `copyImport` copia senza mai sostituire e poi chiama `startImport` con le copie.
- **Formato del progetto (#36, ADR-022 in proposta):** `ProjectFile.swift` contiene la fotografia di valori (`ProjectSnapshot`, `PhotoSnapshot`, `ProjectSettings`), lo schema JSON con DTO e `CodingKeys` scritti a mano (`ProjectFile`, `PhotoRecord`, `EditRecord`, `SourceRecord`…), le migrazioni (`ProjectMigration`), le miniature (`ProjectThumbnail`) e il pacchetto `.socialframe` come `FileWrapper` (`ProjectPackage`). `EditorModel.projectSnapshot()` legge la foto attiva dalle proprietà dell'editor senza `stashActive`; `restore(from:)` non segnala modifiche; `onPersistentChange` (iniettata) scatta per i cambiamenti salvati, durante un gesto solo a `endInteraction`, e mai per filtro, vista, disponibilità o miniature. `PhotoItem` tiene miniatura JPEG e segnalibro già pronti dall'import. L'app non crea né apre ancora progetti: finestre e instradamento sono i passi successivi di #33.
- **Documento (#43, ADR-022 in proposta):** `SocialFrameProject: NSDocument` (`ProjectDocument.swift`, `@objc(SocialFrameProject)`, `NSDocumentClass` e tipo esportato `it.socialframe.project` in `Resources/Info.plist`) possiede il model senza `UndoManager`: `onPersistentChange` → `updateChangeCount(.changeDone)`. Ogni scrittura prende una fotografia nuova sul MainActor (`canAsynchronouslyWrite` per le asincrone, la scrittura stessa per quelle sincrone come Duplica) e la consuma; codifica e scrittura fuori, dopo `unblockUserInteraction()`. Lettura sul MainActor (`canConcurrentlyReadDocuments` falso), decodifica prima di `restore(from:)`. Lo scrittore del pacchetto (`packageWriter`) è iniettabile per i test.
- Lo stimatore dell'orizzonte e il lettore della provenienza dei file sono iniettati nell'`init` di `EditorModel`: i test li sostituiscono per provare concorrenza e undo senza Vision.
- **Osservazione (ADR-016):** `SocialFrameApp` possiede il model con `@State`, senza osservarlo. In `EditorView.swift` la radice (toolbar, sidebar `List`, dialoghi, shell HIG di ADR-013), `EditorInspector` (`Form`), `EditorStatusBar` e `FilmstripView` leggono una `ModelSlice` di valori `Equatable` (`EditorObservation.swift`) che pubblica solo quando cambiano; solo `EditorCanvas` (foto, gesti, guide, ritaglio) osserva il model a ogni evento. Una proprietà nuova letta da queste viste va aggiunta alla loro porzione. Ritaglio e clone condivisi tra canvas e inspector stanno in `EditorToolState`. `CompositionGrid` è geometria normalizzata di sola presentazione, mai esportata.
- `EditorViewState` è lo stato di presentazione condiviso tra finestra e menu (strumento attivo, scala/offset della vista, visibilità dell'inspector, Mostra originale di ADR-017): posseduto dall'app come `EditorModel`, non entra in `EditState`, cronologia o export. Gli effetti del cambio di strumento stanno negli `onChange` di `EditorView`, così menu e toolbar seguono lo stesso percorso.
- `EditorCommands` porta nei menu File/Modifica/Vista/Immagine ogni comando della toolbar, con le stesse condizioni di disabilitazione. `EditorControls` raccoglie i controlli AppKit/SwiftUI riusabili: `ResettableSlider` (doppio clic per azzerare), `CanvasPointer`, `CloneToolIcon` e `CropOverlay` (8 maniglie, rettangolo normalizzato con origine in alto a sinistra). `GlassChrome` contiene solo le API macOS 26+, dietro `#available` e `#if compiler(>=6.2)`.

### Dati legati che vanno aggiornati insieme

- **Preset:** dimensioni in `Preset.swift`, stato della specifica e URL fonte in `PresetInfo.swift`, guide/data in `EditorView.swift`, catalogo e fonti in `docs/preset-e-fonti.md`.
- **Formato del progetto:** ogni proprietà nuova di `EditState`, `CloneStroke`, `Preset`, `FileOrigin`, `PhotoItem` o delle impostazioni del lavoro va aggiunta insieme al DTO in `ProjectFile.swift` (record, `CodingKeys`, mappatura, valore iniziale per i file che non la hanno), alla fixture `Tests/SocialFrameTests/Fixtures/v1.socialframe` (o a una v2 con migrazione) e ad ADR-022. Un rinomino nel motore non deve cambiare le chiavi JSON.
- **Localizzazione:** due `Localizable.strings` (`Sources/SocialCore/Resources/it.lproj` per gli errori, `Sources/SocialFrame/Resources/it.lproj` per la UI). I conteggi della UI hanno anche le regole plurali in `Localizable.stringsdict` (stesse chiavi, `.strings` resta il ripiego). `L10n` legge `Bundle.module`; le etichette SwiftUI letterali leggono il bundle principale e si risolvono solo nel `.app`, perché `build-app.sh` vi copia le cartelle `.lproj` (nel progetto Xcode sono risorse del target app). Dettagli in `docs/localizzazione.md`.

## Documentazione e procedure

- `docs/adr.md` motiva le scelte (ADR-001…022); `docs/requisiti-prodotto.md` definisce i requisiti F-xx; `docs/scenari-test.md` gli scenari T-xx; `docs/verifica.md` registra le verifiche eseguite e i limiti; `docs/analisi-set-foto.md` raccoglie requisiti e analisi del set di foto. `docs/rilascio.md` descrive firma, notarizzazione e pubblicazione su GitHub Releases.
- Le procedure di progetto stanno in `.agents/skills/*/SKILL.md`; `.claude/skills` e `.codex/skills` contengono solo symlink verso di esse. Leggere direttamente il file pertinente quando il compito riguarda pipeline immagini, interazione macOS, shell SwiftUI/HIG, audit UI o manutenzione dei preset.
