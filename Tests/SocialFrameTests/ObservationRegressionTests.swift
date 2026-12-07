import XCTest
import Combine
import AppKit
import SocialCore
@testable import SocialFrame

/// Regressioni di #11 (ADR-016): durante un trascinamento solo il canvas segue ogni evento;
/// finestra, inspector e pellicola non si ricalcolano, la miniatura arriva a gesto concluso e
/// cambiando foto il canvas non torna mai vuoto. Sono test del model, non XCUITest: le misure
/// nell'app reale sono in `docs/verifica.md`.
@MainActor
final class ObservationRegressionTests: XCTestCase {
    private func fixture(width: Int, height: Int, gray: Int32) throws -> URL {
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
                                      samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                      bytesPerRow: 0, bitsPerPixel: 0)!
        memset(bitmap.bitmapData!, gray, bitmap.bytesPerRow * height)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
        try bitmap.representation(using: .png, properties: [:])!.write(to: url)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    private func waitUntil(_ condition: () -> Bool, timeout: Duration = .seconds(5)) async throws {
        let deadline = ContinuousClock.now + timeout
        while !condition() {
            guard ContinuousClock.now < deadline else { return XCTFail("Condizione non raggiunta in tempo") }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    private func loadedModel(files: Int = 1) async throws -> EditorModel {
        let urls = try (0..<files).map { try fixture(width: 400, height: 300, gray: Int32(80 + $0 * 60)) }
        let model = EditorModel()
        model.open(urls)
        try await waitUntil {
            model.items.count == files && !model.isImporting && !model.isLoading && model.preview != nil && !model.isRendering
        }
        // Lascia completare la miniatura dell'ultimo fotogramma.
        try await Task.sleep(for: .milliseconds(100))
        model.setZoom(2)
        try await waitUntil { !model.isRendering }
        try await Task.sleep(for: .milliseconds(100))
        return model
    }

    /// Trascinamento come quello del canvas: inizio e fine del gesto, eventi ogni 8 ms.
    private func drag(_ model: EditorModel, events: Int = 60, endsGesture: Bool = true) async throws {
        model.beginInteraction()
        model.checkpoint()
        let origin = model.edit
        for step in 1...events {
            model.pan(from: origin, translationX: Double(step) * 0.003, translationY: 0)
            try await Task.sleep(for: .milliseconds(8))
        }
        try await waitUntil { !model.isRendering }
        if endsGesture { model.endInteraction() }
    }

    func testFilmstripThumbnailIsPublishedOnceAfterTheGestureEnds() async throws {
        let model = try await loadedModel()
        var itemPublications = 0
        let observation = model.$items.dropFirst().sink { _ in itemPublications += 1 }
        defer { observation.cancel() }
        var frames = 0
        let frameObservation = model.$preview.dropFirst().sink { _ in frames += 1 }
        defer { frameObservation.cancel() }
        let thumbnailBefore = model.items[0].thumbnail

        try await drag(model, endsGesture: false)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertGreaterThan(frames, 5, "Il trascinamento deve continuare a produrre fotogrammi intermedi (ADR-008)")
        XCTAssertEqual(itemPublications, 0, "La pellicola non deve ripubblicarsi durante il gesto")

        model.endInteraction()
        try await waitUntil { itemPublications > 0 }
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(itemPublications, 1, "Una sola miniatura a gesto concluso")
        XCTAssertFalse(model.items[0].thumbnail === thumbnailBefore, "La miniatura segue l'inquadratura finale")
    }

    func testDiscreteEditUpdatesThumbnailWithoutAGesture() async throws {
        let model = try await loadedModel()
        var itemPublications = 0
        let observation = model.$items.dropFirst().sink { _ in itemPublications += 1 }
        defer { observation.cancel() }
        model.rotate()
        try await waitUntil { itemPublications > 0 }
        XCTAssertEqual(itemPublications, 1)
    }

    func testPreviewIsNeverEmptiedWhenSwitchingPhotos() async throws {
        let model = try await loadedModel(files: 2)
        let second = model.items[1]
        XCTAssertNotNil(second.thumbnail, "Le foto del set hanno una miniatura dall'import")
        var emptied = 0
        var shown: [NSImage?] = []
        let observation = model.$preview.dropFirst().sink { image in
            if image == nil { emptied += 1 }
            shown.append(image)
        }
        defer { observation.cancel() }

        model.select(second.id)
        try await waitUntil { model.selectedItemID == second.id && !model.isLoading && !model.isRendering }
        try await Task.sleep(for: .milliseconds(100))

        XCTAssertEqual(emptied, 0, "Il canvas non deve mai mostrare lo stato vuoto cambiando foto")
        XCTAssertTrue(shown.first.flatMap { $0 } === second.thumbnail,
                      "Fino al primo fotogramma si vede la miniatura della foto scelta")
        XCTAssertFalse(model.preview === second.thumbnail, "Poi arriva il fotogramma a piena risoluzione")
    }

    func testWindowInspectorAndFilmstripIgnorePanEvents() async throws {
        let model = try await loadedModel(files: 2)
        let shell = ModelSlice(model: model, read: ShellValues.init)
        let inspector = ModelSlice(model: model, read: InspectorValues.init)
        let filmstrip = FilmstripStore(model: model)
        try await Task.sleep(for: .milliseconds(50))
        var counts = (shell: 0, inspector: 0, filmstrip: 0)
        let observations = [
            shell.$values.dropFirst().sink { _ in counts.shell += 1 },
            inspector.$values.dropFirst().sink { _ in counts.inspector += 1 },
            filmstrip.$ids.dropFirst().sink { _ in counts.filmstrip += 1 },
        ] + filmstrip.ids.map { filmstrip.cell($0).$values.dropFirst().sink { _ in counts.filmstrip += 1 } }
        defer { observations.forEach { $0.cancel() } }

        try await drag(model, endsGesture: false)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(counts.shell, 0, "Titolo, toolbar, sidebar e dialoghi non cambiano durante il pan")
        XCTAssertEqual(counts.inspector, 0, "Il pan non cambia nessun controllo dell'inspector")
        // La foto attiva passa da "nessuna modifica" a "modificata" una sola volta.
        XCTAssertLessThanOrEqual(counts.filmstrip, 1, "Pubblicazioni della pellicola durante il pan: \(counts.filmstrip)")

        model.setZoom(3)
        try await waitUntil { counts.inspector > 0 }
        XCTAssertGreaterThan(counts.inspector, 0, "L'inspector segue comunque lo zoom")
    }

    /// Spazio + trascinamento al 100% sposta la vista a ogni evento: finestra e menu osservano
    /// `EditorViewState` e non devono ricalcolarsi; si aggiorna solo il canvas.
    func testViewOffsetDragDoesNotPublishTheSharedViewState() {
        let view = EditorViewState()
        view.actualSize()
        var shared = 0, canvas = 0
        let observations = [
            view.objectWillChange.sink { _ in shared += 1 },
            view.offset.objectWillChange.sink { _ in canvas += 1 },
        ]
        defer { observations.forEach { $0.cancel() } }
        for step in 1...30 { view.viewOffset = CGSize(width: step * 3, height: -step) }
        XCTAssertEqual(shared, 0, "Finestra e menu non seguono lo spostamento della vista")
        XCTAssertEqual(canvas, 30)
        view.fit()
        XCTAssertEqual(view.viewOffset, .zero, "Adatta azzera comunque lo spostamento")
        XCTAssertEqual(shared, 1, "Adatta cambia solo la modalità della vista")
    }

    func testFilmstripCellAspectFollowsThePresetNotTheThumbnail() async throws {
        let model = try await loadedModel()
        let portrait = FilmstripValues(model).cells[0]
        XCTAssertEqual(portrait.aspect, CGFloat(model.preset.width) / CGFloat(model.preset.height), accuracy: 1e-9)

        let square = try XCTUnwrap(Preset.all.first { $0.width == $0.height })
        model.selectPreset(square)
        let afterPreset = FilmstripValues(model).cells[0]
        XCTAssertEqual(afterPreset.aspect, 1, accuracy: 1e-9, "La cella attiva usa subito il nuovo formato")
        XCTAssertTrue(afterPreset.thumbnail === portrait.thumbnail, "Prima che arrivi la nuova miniatura")
        XCTAssertNotEqual(FilmstripCell.thumbnailWidth(aspect: portrait.aspect), FilmstripCell.thumbnailWidth(aspect: afterPreset.aspect))
    }
}
