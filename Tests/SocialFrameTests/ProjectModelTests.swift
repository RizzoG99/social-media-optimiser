import XCTest
import AppKit
import SocialCore
@testable import SocialFrame

/// Progetto nel model (#36): fotografia di valori, `restore(from:)` e `onPersistentChange`. Test
/// del modello, non XCUITest: i gesti ripetono le sequenze delle viste (`beginInteraction`,
/// `checkpoint`, eventi, `endInteraction`) chiamando il model.
@MainActor
final class ProjectModelTests: XCTestCase {
    private var folder: URL!
    private var changes = 0

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("project-model-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        changes = 0
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
    }

    @discardableResult
    private func sample(_ name: String, width: Int = 40, height: Int = 30) throws -> URL {
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let url = folder.appendingPathComponent(name)
        try bitmap.representation(using: .png, properties: [:])!.write(to: url)
        return url
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<500 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("Timed out waiting for asynchronous operation")
    }

    private func settled(_ model: EditorModel) async throws {
        try await waitUntil { !model.isLoading && !model.isImporting && !model.isExporting }
        // Lascia finire anteprima e miniatura: non devono segnalare nulla.
        try await Task.sleep(for: .milliseconds(50))
    }

    /// Model con il contatore di `onPersistentChange` e una cartella che fa da volume.
    private func makeModel() -> EditorModel {
        // Radice come le restituisce il sistema: URL di cartella.
        let volume = URL(fileURLWithPath: folder.path, isDirectory: true)
        return EditorModel(readOrigin: { FileOrigin.make(url: $0, volumeURL: volume, volumeUUID: "TEST-VOLUME", volumeName: "SCHEDA") },
                           onPersistentChange: { [unowned self] in self.changes += 1 })
    }

    private func loadedSet(_ names: [String]) async throws -> (EditorModel, [URL]) {
        let urls = try names.map { try sample($0) }
        let model = makeModel()
        model.open(urls)
        try await settled(model)
        return (model, urls)
    }

    /// Esegue `action` e restituisce quante volte il model ha segnalato un cambiamento.
    private func count(_ model: EditorModel, _ action: () async throws -> Void) async throws -> Int {
        try await settled(model)
        changes = 0
        try await action()
        return changes
    }

    private func roundTrip(_ model: EditorModel) throws -> ProjectContents {
        let url = folder.appendingPathComponent("Progetto-\(UUID().uuidString).socialframe")
        try ProjectPackage.write(model.projectSnapshot(), to: url)
        return try ProjectPackage.read(url)
    }

    // MARK: - Andata e ritorno

    func testRoundTripRestoresTheWholeSetWithEmptyHistory() async throws {
        let (model, urls) = try await loadedSet(["a.png", "b.png", "c.png"])
        let ids = model.items.map(\.id)
        model.rotate()
        model.addClone(source: CGPoint(x: 0.2, y: 0.2), target: CGPoint(x: 0.7, y: 0.6), radius: 0.05)
        model.setSharpening(.high)
        model.setRating(.liked)
        model.select(ids[2])
        try await settled(model)
        model.selectPreset(Preset.all[3])
        model.export(to: folder.appendingPathComponent("esportata.jpg"))
        try await settled(model)
        model.select(ids[1])
        try await settled(model)
        model.setStraighten(3)
        model.setRating(.rejected)
        model.png = true
        model.gridStyle = .diagonals
        model.gridOpacity = 0.4
        model.showDestinationGuides = false
        model.jpegQuality = 0.8
        try await settled(model)
        let saved = model.projectSnapshot()
        let statuses = model.items.map(model.photoStatus(of:))
        XCTAssertEqual(statuses, [.edited, .edited, .exported])

        let restored = makeModel()
        changes = 0
        let contents = try roundTrip(model)
        restored.restore(from: contents)
        XCTAssertEqual(restored.projectSnapshot(), saved, "Valori identici subito, prima della decodifica")
        try await settled(restored)
        XCTAssertEqual(changes, 0, "Aprire un progetto non è una modifica")
        XCTAssertEqual(restored.items.map(\.id), ids)
        XCTAssertEqual(restored.items.map(\.url), urls)
        XCTAssertEqual(restored.selectedItemID, ids[1])
        XCTAssertNotNil(restored.document)
        XCTAssertEqual(restored.edit.straightenDegrees, 3)
        XCTAssertEqual(restored.items.map(restored.photoStatus(of:)), statuses)
        XCTAssertEqual(restored.items.map(\.rating), [.liked, .rejected, .none])
        XCTAssertTrue(restored.items.allSatisfy { $0.thumbnail != nil })
        XCTAssertFalse(restored.canUndo)
        XCTAssertFalse(restored.canRedo)
        XCTAssertEqual(restored.projectSettings, ProjectSettings(png: true, jpegQuality: 0.8, gridStyle: .diagonals,
                                                                 gridOpacity: 0.4, showDestinationGuides: false))
        var withoutThumbnails = restored.projectSnapshot(), expected = saved
        for index in expected.photos.indices {
            withoutThumbnails.photos[index].thumbnailJPEG = nil; expected.photos[index].thumbnailJPEG = nil
        }
        XCTAssertEqual(withoutThumbnails, expected)

        // Le foto non attive conservano modifica e cronologia vuota anche quando si selezionano.
        restored.select(ids[0])
        try await settled(restored)
        XCTAssertEqual(restored.edit.quarterTurns, 1)
        XCTAssertEqual(restored.edit.cloneStrokes.count, 1)
        XCTAssertEqual(restored.edit.outputSharpening, .high)
        XCTAssertFalse(restored.canUndo)
    }

    func testSnapshotReadsTheActivePhotoWithoutStashingIt() async throws {
        let (model, _) = try await loadedSet(["a.png", "b.png"])
        model.rotate()
        let snapshot = model.projectSnapshot()
        XCTAssertEqual(snapshot.photos[0].current.edit.quarterTurns, 1)
        XCTAssertEqual(model.items[0].edit.quarterTurns, 0, "La fotografia non scrive nel set (nessun stashActive)")
        XCTAssertEqual(snapshot.activePhotoID, model.items[0].id)
        XCTAssertNotNil(snapshot.photos[0].thumbnailJPEG, "Miniatura già codificata all'import")
        XCTAssertNotNil(snapshot.photos[0].bookmark, "Segnalibro già creato all'import")
    }

    /// La foto attiva si salva anche se il filtro della pellicola la nasconde; il filtro no.
    func testActivePhotoIsSavedEvenWhenTheFilterHidesIt() async throws {
        let (model, _) = try await loadedSet(["a.png", "b.png"])
        let active = try XCTUnwrap(model.selectedItemID)
        model.filmstripFilter = .liked
        XCTAssertEqual(model.selectedItemID, active, "Nessuna foto visibile: la selezione resta")
        XCTAssertTrue(model.visibleItems.isEmpty)
        let contents = try roundTrip(model)
        XCTAssertEqual(contents.snapshot.activePhotoID, active)
        let restored = makeModel()
        restored.restore(from: contents)
        XCTAssertEqual(restored.selectedItemID, active)
        XCTAssertEqual(restored.filmstripFilter, .all, "Il filtro non si salva")
    }

    func testRestoreReplacesTheSetAndKeepsMissingOriginalsUnavailable() async throws {
        let (model, _) = try await loadedSet(["a.png", "b.png"])
        model.rotate()
        let contents = try roundTrip(model)
        try FileManager.default.removeItem(at: model.items[0].url)

        let (other, _) = try await loadedSet(["x.png"])
        other.setRating(.liked)
        other.rotate()
        changes = 0
        other.restore(from: contents)
        try await settled(other)
        XCTAssertEqual(changes, 0)
        XCTAssertEqual(other.items.map(\.id), model.items.map(\.id))
        XCTAssertNil(other.document, "Originale mancante: foto non disponibile (F-16)")
        XCTAssertEqual(other.items[0].availability, .missing)
        XCTAssertEqual(other.edit.quarterTurns, 1, "La modifica salvata resta")
        XCTAssertNotNil(other.preview, "Sul canvas la miniatura salvata")
        XCTAssertFalse(other.canUndo)
    }

    func testRestoringAnEmptyProjectClearsTheEditor() async throws {
        let (model, _) = try await loadedSet(["a.png"])
        changes = 0
        model.restore(from: ProjectContents(snapshot: ProjectSnapshot()))
        XCTAssertTrue(model.items.isEmpty)
        XCTAssertNil(model.document)
        XCTAssertNil(model.selectedItemID)
        XCTAssertEqual(changes, 0)
    }

    // MARK: - onPersistentChange: quando scatta

    func testFirstImportAndAddingPhotosReportChanges() async throws {
        let urls = try ["a.png", "b.png"].map { try sample($0) }
        let model = makeModel()
        model.open(urls)
        try await settled(model)
        XCTAssertGreaterThan(changes, 0, "Prima importazione")

        let extra = try sample("c.png")
        let added = try await count(model) {
            model.open([extra])
            model.addPendingImport()
            try await settled(model)
        }
        XCTAssertGreaterThan(added, 0, "Aggiungere cambia l'ordine del set")
    }

    func testEveryEditCommandReportsAChange() async throws {
        let (model, _) = try await loadedSet(["a.png", "b.png"])
        let commands: [(String, () -> Void)] = [
            ("ruota", { model.rotate() }),
            ("timbro", { model.addClone(source: CGPoint(x: 0.2, y: 0.2), target: CGPoint(x: 0.6, y: 0.6), radius: 0.05) }),
            ("elimina timbri", { model.checkpoint(); model.clearCloneStrokes() }),
            ("nitidezza", { model.setSharpening(.standard) }),
            ("zoom", { model.setZoom(2) }),
            ("livella", { model.setStraighten(4) }),
            ("sposta con le frecce", { model.nudge(horizontal: 0.01, vertical: 0) }),
            ("ripristina", { model.reset() }),
            ("preset", { model.selectPreset(Preset.all[5]) })
        ]
        for (name, command) in commands {
            let reported = try await count(model) { command() }
            XCTAssertGreaterThan(reported, 0, name)
        }
        let undone = try await count(model) { model.undo() }
        XCTAssertGreaterThan(undone, 0, "Annulla")
        let redone = try await count(model) { model.redo() }
        XCTAssertGreaterThan(redone, 0, "Ripristina")
    }

    func testCropAndAutoLevelReportAChange() async throws {
        let model = EditorModel(estimateLevel: { _, _, _ in AutoLevelSuggestion(straightenDegrees: 2, confidence: 0.9) },
                                onPersistentChange: { [unowned self] in self.changes += 1 })
        model.open([try sample("a.png", width: 80, height: 60)])
        try await settled(model)
        let cropped = try await count(model) {
            model.beginCrop()
            model.applyCrop(CGRect(x: 0.1, y: 0.1, width: 0.5, height: 0.5))
        }
        XCTAssertGreaterThan(cropped, 0, "Ritaglio applicato")
        let leveled = try await count(model) {
            model.autoLevel()
            try await waitUntil { !model.isAutoLeveling }
        }
        XCTAssertGreaterThan(leveled, 0, "Autolivella")
    }

    func testRatingSelectionRemovalAndSettingsReportChanges() async throws {
        let (model, _) = try await loadedSet(["a.png", "b.png", "c.png"])
        let ids = model.items.map(\.id)
        let rated = try await count(model) { model.setRating(.liked) }
        XCTAssertEqual(rated, 1, "Valutazione")
        let ratedOther = try await count(model) { model.setRating(.rejected, for: ids[2]) }
        XCTAssertEqual(ratedOther, 1, "Valutazione dalla pellicola")
        let same = try await count(model) { model.setRating(.liked) }
        XCTAssertEqual(same, 0, "Stessa valutazione: nessun cambiamento")

        let selected = try await count(model) { model.select(ids[1]); try await settled(model) }
        XCTAssertGreaterThan(selected, 0, "Selezione")

        let settings: [(String, () -> Void)] = [
            ("formato", { model.png = true }), ("qualità", { model.jpegQuality = 0.7 }),
            ("griglia", { model.gridStyle = .center }), ("opacità", { model.gridOpacity = 0.3 }),
            ("guide", { model.showDestinationGuides = false })
        ]
        for (name, change) in settings {
            let reported = try await count(model) { change() }
            XCTAssertEqual(reported, 1, name)
        }
        let unchanged = try await count(model) { model.png = true; model.gridStyle = .center }
        XCTAssertEqual(unchanged, 0, "Stesso valore")

        let removed = try await count(model) { model.remove(ids[0]); try await settled(model) }
        XCTAssertGreaterThan(removed, 0, "Rimozione")
        let lastTwo = try await count(model) {
            model.remove(ids[1]); try await settled(model)
            model.remove(ids[2]); try await settled(model)
        }
        XCTAssertGreaterThanOrEqual(lastTwo, 2, "Rimozione fino all'ultima foto")
        XCTAssertTrue(model.items.isEmpty)
    }

    func testCompletedExportsReportAChange() async throws {
        let (model, _) = try await loadedSet(["a.png", "b.png"])
        model.rotate()
        let single = try await count(model) {
            model.export(to: folder.appendingPathComponent("uno.jpg"))
            try await settled(model)
        }
        XCTAssertEqual(single, 1, "Export completato: badge esportata")
        let exportFolder = folder.appendingPathComponent("export")
        try FileManager.default.createDirectory(at: exportFolder, withIntermediateDirectories: true)
        let all = try await count(model) {
            model.exportAll(to: exportFolder)
            try await settled(model)
        }
        XCTAssertEqual(all, 2, "Una per foto esportata")
    }

    // MARK: - onPersistentChange: quando non scatta

    /// Pan e pizzico come nelle viste: nulla durante il gesto, una sola segnalazione alla fine.
    func testGesturesReportOnlyWhenTheyEndWithAChange() async throws {
        let (model, _) = try await loadedSet(["a.png"])
        model.setZoom(2)
        try await settled(model)
        changes = 0
        model.beginInteraction(); model.checkpoint(); model.clearCloneStrokes()
        let origin = model.edit
        for step in 1...10 { model.pan(from: origin, translationX: 0.01 * Double(step), translationY: 0) }
        XCTAssertNotEqual(model.edit, origin)
        XCTAssertEqual(changes, 0, "Pan in corso")
        model.endInteraction()
        XCTAssertEqual(changes, 1, "Fine del gesto")

        let pinched = try await count(model) {
            model.beginInteraction(); model.checkpoint(); model.clearCloneStrokes()
            for value in [2.2, 2.5, 3.0] { model.edit.zoom = value }
            XCTAssertEqual(self.changes, 0, "Pizzico in corso")
            model.endInteraction()
        }
        XCTAssertEqual(pinched, 1)

        // Slider come `ResettableSlider`: inizio, primo valore con checkpoint, poi senza.
        let slid = try await count(model) {
            model.beginInteraction()
            model.setStraighten(1)
            for value in [2.0, 3.0, 4.0] { model.setStraighten(value, recordUndo: false) }
            XCTAssertEqual(self.changes, 0, "Slider in corso")
            model.endInteraction()
        }
        XCTAssertEqual(slid, 1)

        let still = try await count(model) {
            model.beginInteraction(); model.checkpoint(); model.clearCloneStrokes()
            model.pan(from: model.edit, translationX: 0, translationY: 0)
            model.endInteraction()
        }
        XCTAssertEqual(still, 0, "Gesto senza effetto")
    }

    /// Un gesto interrotto dal cambio di foto ha cambiato la foto lasciata: si segnala.
    func testGestureInterruptedBySelectionStillReports() async throws {
        let (model, _) = try await loadedSet(["a.png", "b.png"])
        model.setZoom(2)
        try await settled(model)
        let reported = try await count(model) {
            model.beginInteraction(); model.checkpoint()
            model.pan(from: model.edit, translationX: 0.05, translationY: 0)
            model.select(model.items[1].id)
            try await settled(model)
        }
        XCTAssertGreaterThan(reported, 0)
        XCTAssertFalse(model.isInteracting)
    }

    func testFilterViewStateAvailabilityAndThumbnailsDoNotReport() async throws {
        let (model, _) = try await loadedSet(["a.png", "b.png"])
        let viewState = EditorViewState()
        let silent: [(String, () -> Void)] = [
            ("filtro", { model.filmstripFilter = .hideRejected }),
            ("filtro di nuovo", { model.filmstripFilter = .all }),
            ("strumento", { viewState.tool = .crop }),
            ("Mostra originale", { viewState.showsOriginal = true; model.prepareOriginalPreview() }),
            ("vista al 100%", { viewState.viewAt100 = true; model.fullResolutionPreview = true }),
            ("ritaglio aperto e annullato", { model.beginCrop(); model.cancelCrop() }),
            ("checkpoint senza modifica", { model.checkpoint() }),
            ("scheda espulsa", { model.volumeDidUnmount(at: self.folder) }),
            ("scheda reinserita", { model.volumeDidMount(at: self.folder) })
        ]
        for (name, action) in silent {
            let reported = try await count(model) { action(); try await settled(model) }
            XCTAssertEqual(reported, 0, name)
        }
        XCTAssertEqual(model.items.map(\.availability), [.available, .available])
    }

    func testEditReportsOnceEvenAfterThumbnailRefresh() async throws {
        let (model, _) = try await loadedSet(["a.png"])
        let before = model.items[0].thumbnail
        let reported = try await count(model) {
            model.rotate()
            try await waitUntil { model.items[0].thumbnail !== before }
            try await settled(model)
        }
        XCTAssertEqual(reported, 1, "La miniatura aggiornata non è un altro cambiamento")
    }

    /// Scelta da confermare: se il filtro nasconde la foto attiva e la selezione passa a un'altra
    /// foto, cambia la foto attiva salvata e si segnala.
    func testFilterThatMovesTheSelectionReportsTheNewActivePhoto() async throws {
        let (model, _) = try await loadedSet(["a.png", "b.png"])
        model.setRating(.liked, for: model.items[1].id)
        let reported = try await count(model) {
            model.filmstripFilter = .liked
            try await settled(model)
        }
        XCTAssertEqual(model.selectedItemID, model.items[1].id)
        XCTAssertGreaterThan(reported, 0)
    }
}
