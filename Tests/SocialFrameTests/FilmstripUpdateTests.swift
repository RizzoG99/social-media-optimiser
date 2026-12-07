import XCTest
import Combine
import AppKit
import SwiftUI
import SocialCore
@testable import SocialFrame

/// #47: la pellicola aggiorna solo le celle che cambiano. Cambiare foto, valutare, modificare e
/// trascinare non devono ripubblicare né ridisegnare le celle delle altre foto. Test del model e
/// della vista SwiftUI ospitata in una finestra non mostrata, non XCUITest: il collaudo nell'app
/// reale e le misure sono in `docs/verifica.md`.
@MainActor
final class FilmstripUpdateTests: XCTestCase {
    private func fixture(gray: Int32) throws -> URL {
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 400, pixelsHigh: 300, bitsPerSample: 8,
                                      samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                      bytesPerRow: 0, bitsPerPixel: 0)!
        memset(bitmap.bitmapData!, gray, bitmap.bytesPerRow * 300)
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

    private func settled(_ model: EditorModel) async throws {
        try await waitUntil { !model.isImporting && !model.isLoading && !model.isRendering && model.preview != nil }
        // Miniatura dell'ultimo fotogramma e letture delle porzioni al giro successivo.
        try await Task.sleep(for: .milliseconds(150))
    }

    private func loadedModel(files: Int = 6) async throws -> EditorModel {
        let urls = try (0..<files).map { try fixture(gray: Int32(40 + $0 * 30)) }
        let model = EditorModel()
        model.open(urls)
        try await waitUntil { model.items.count == files }
        try await settled(model)
        return model
    }

    /// Lo zoom serve al pan; la sua miniatura arriva prima del gesto.
    private func zoomForDrag(_ model: EditorModel) async throws {
        model.setZoom(2)
        try await settled(model)
    }

    private func drag(_ model: EditorModel) async throws {
        model.beginInteraction()
        model.checkpoint()
        let origin = model.edit
        for step in 1...40 {
            model.pan(from: origin, translationX: Double(step) * 0.003, translationY: 0)
            try await Task.sleep(for: .milliseconds(8))
        }
        try await waitUntil { !model.isRendering }
        try await Task.sleep(for: .milliseconds(50))
    }

    /// Pubblicazioni di ogni cella e dell'elenco delle foto visibili.
    private final class Publications {
        var cells: [PhotoItem.ID: Int] = [:]
        var ids = 0
        var observations: [AnyCancellable] = []

        @MainActor init(_ store: FilmstripStore) {
            for id in store.ids {
                observations.append(store.cell(id).$values.dropFirst().sink { [unowned self] _ in self.cells[id, default: 0] += 1 })
            }
            observations.append(store.$ids.dropFirst().sink { [unowned self] _ in self.ids += 1 })
        }

        func others(than involved: Set<PhotoItem.ID>) -> [PhotoItem.ID: Int] {
            cells.filter { !involved.contains($0.key) }
        }

        func reset() { cells = [:]; ids = 0 }
    }

    // MARK: - Store

    func testOnlyInvolvedCellsPublish() async throws {
        let model = try await loadedModel()
        let store = FilmstripStore(model: model)
        let ids = model.items.map(\.id)
        let publications = Publications(store)
        let first = try XCTUnwrap(model.selectedItemID)

        // Cambio foto: solo la foto lasciata e quella scelta.
        model.select(ids[3])
        try await settled(model)
        XCTAssertEqual(publications.others(than: [first, ids[3]]), [:], "Cambio foto")
        XCTAssertGreaterThan(publications.cells[first] ?? 0, 0, "La foto lasciata perde il bordo")
        XCTAssertGreaterThan(publications.cells[ids[3]] ?? 0, 0, "La foto scelta prende il bordo")
        XCTAssertEqual(publications.ids, 0, "L'elenco delle foto visibili non cambia")

        // Valutazione di una foto non attiva.
        publications.reset()
        model.setRating(.liked, for: ids[1])
        try await settled(model)
        XCTAssertEqual(publications.cells, [ids[1]: 1], "Valutazione")
        XCTAssertEqual(publications.ids, 0)

        // Modifica discreta della foto attiva: stato e poi miniatura.
        publications.reset()
        model.rotate()
        try await settled(model)
        XCTAssertEqual(publications.others(than: [ids[3]]), [:], "Modifica")
        XCTAssertGreaterThan(publications.cells[ids[3]] ?? 0, 0, "La cella attiva segue la modifica")
        XCTAssertEqual(publications.ids, 0)

        // Trascinamento: durante il gesto nessuna lettura completa e al più la cella attiva.
        try await zoomForDrag(model)
        publications.reset()
        let reads = store.fullReads
        try await drag(model)
        XCTAssertEqual(store.fullReads, reads, "Durante il gesto si rilegge solo la foto attiva")
        XCTAssertEqual(publications.others(than: [ids[3]]), [:], "Trascinamento")
        XCTAssertLessThanOrEqual(publications.cells[ids[3]] ?? 0, 1, "Al più il passaggio a modificata")
        model.endInteraction()
        try await settled(model)
        XCTAssertEqual(publications.others(than: [ids[3]]), [:], "Miniatura a gesto concluso")
        XCTAssertEqual(publications.ids, 0)
    }

    /// Dopo una sequenza di azioni, ogni cella del negozio vale quanto la lettura completa.
    func testStoreMatchesAFullRead() async throws {
        let model = try await loadedModel(files: 5)
        let store = FilmstripStore(model: model)
        let ids = model.items.map(\.id)
        func assertMatches(_ step: String, file: StaticString = #filePath, line: UInt = #line) async throws {
            try await settled(model)
            let full = FilmstripValues(model)
            XCTAssertEqual(store.ids, full.cells.map(\.id), step, file: file, line: line)
            XCTAssertEqual(store.ids.map { store.cell($0).values }, full.cells, step, file: file, line: line)
        }

        model.select(ids[2]); try await assertMatches("cambio foto")
        // Filtro cambiato con le stesse foto visibili: i selettori Mostra lo seguono comunque.
        model.filmstripFilter = .hideRejected; try await assertMatches("filtro senza foto nascoste")
        XCTAssertEqual(store.filter, .hideRejected)
        model.filmstripFilter = .all; try await assertMatches("di nuovo tutte")
        XCTAssertEqual(store.filter, .all)
        model.setRating(.rejected, for: ids[0]); try await assertMatches("valutazione")
        model.filmstripFilter = .hideRejected; try await assertMatches("filtro")
        let square = try XCTUnwrap(Preset.all.first { $0.width == $0.height && $0 != model.preset })
        model.selectPreset(square); try await assertMatches("formato")
        model.rotate(); try await assertMatches("modifica")
        try await zoomForDrag(model); try await assertMatches("zoom")
        try await drag(model); try await assertMatches("trascinamento in corso")
        model.endInteraction(); try await assertMatches("fine del gesto")
        model.undo(); try await assertMatches("annulla")
        model.setRating(.rejected); try await assertMatches("foto attiva nascosta dal filtro")
        model.filmstripFilter = .all; try await assertMatches("tutte")
        model.remove(ids[4]); try await assertMatches("rimozione")
        XCTAssertEqual(store.ids.count, 4)
    }

    // MARK: - Vista SwiftUI

#if DEBUG // `FilmstripCell.bodyEvaluated` esiste solo nelle build di debug.
    /// La pellicola reale in una finestra non mostrata: conta le valutazioni del corpo di ogni
    /// cella. Rileva anche ciò che le pubblicazioni non mostrano, come una chiusura o un valore
    /// condiviso passati dal genitore a tutte le celle.
    func testHostedFilmstripRedrawsOnlyInvolvedCells() async throws {
        let model = try await loadedModel()
        let ids = model.items.map(\.id)
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 1400, height: 100), styleMask: [.titled],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        var bodies: [PhotoItem.ID: Int] = [:]
        FilmstripCell.bodyEvaluated = { bodies[$0, default: 0] += 1 }
        window.contentView = NSHostingView(rootView: FilmstripView(model: model))
        defer { window.contentView = nil; FilmstripCell.bodyEvaluated = nil }
        func render() async throws {
            try await settled(model)
            window.contentView?.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
        }
        try await render()
        XCTAssertEqual(Set(bodies.keys), Set(ids), "Tutte le celle sono nella finestra")
        let first = try XCTUnwrap(model.selectedItemID)

        bodies = [:]
        model.select(ids[3]); try await render()
        XCTAssertEqual(bodies.keys.filter { $0 != first && $0 != ids[3] }, [], "Cambio foto: \(bodies)")
        XCTAssertNotNil(bodies[ids[3]], "La cella scelta si ridisegna")

        bodies = [:]
        model.setRating(.liked, for: ids[1]); try await render()
        XCTAssertEqual(Array(bodies.keys), [ids[1]], "Valutazione")

        bodies = [:]
        model.rotate(); try await render()
        XCTAssertEqual(bodies.keys.filter { $0 != ids[3] }, [], "Modifica: \(bodies)")

        try await zoomForDrag(model); try await render()
        bodies = [:]
        try await drag(model)
        window.contentView?.layoutSubtreeIfNeeded(); window.displayIfNeeded()
        XCTAssertEqual(bodies.keys.filter { $0 != ids[3] }, [], "Trascinamento: \(bodies)")
        model.endInteraction(); try await render()
        XCTAssertEqual(bodies.keys.filter { $0 != ids[3] }, [], "Fine del gesto: \(bodies)")
    }
#endif
}
