import XCTest
import AppKit
import Combine
import SocialCore
@testable import SocialFrame

/// Lavoro asincrono che sopravvive al suo contesto (audit del codice, C-01, C-02, C-05, C-06,
/// C-10, C-13): foto non disponibile, Ripristina, chiusura del progetto, eventi di volume. Test
/// del model e del documento, non XCUITest: una cartella fa da scheda, volumi, copia e identità
/// dei file sono iniettati.
@MainActor
final class StaleWorkTests: XCTestCase {
    /// Volumi simulati (radice → UUID) e una lettura lenta dell'identità per i file indicati.
    private final class FakeVolumes: @unchecked Sendable {
        private let lock = NSLock()
        private var roots: [(url: URL, uuid: String)] = []
        private var slowNames: Set<String> = []

        func register(_ url: URL, uuid: String) {
            lock.withLock { roots.removeAll { $0.url == url }; roots.append((url, uuid)) }
        }

        func slowDown(_ name: String) { lock.withLock { _ = slowNames.insert(name) } }

        func origin(of url: URL) -> FileOrigin? {
            if lock.withLock({ slowNames.contains(url.lastPathComponent) }) { Thread.sleep(forTimeInterval: 1) }
            let components = url.standardizedFileURL.pathComponents
            let root = lock.withLock { roots.first { components.starts(with: $0.url.standardizedFileURL.pathComponents) } }
            guard let root, FileManager.default.fileExists(atPath: root.url.path) else { return nil }
            return FileOrigin.make(url: url, volumeURL: root.url, volumeUUID: root.uuid, volumeName: root.url.lastPathComponent)
        }
    }

    /// Copia lenta e contata, come in `ImportCopyModelTests`.
    private final class Copier: @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0
        var copies: Int { lock.withLock { count } }
        func copy(_ from: URL, _ to: URL) throws {
            Thread.sleep(forTimeInterval: 0.15)
            try FileManager.default.copyItem(at: from, to: to)
            lock.withLock { count += 1 }
        }
    }

    private var folder: URL!
    private var card: URL!
    private var parked: URL!
    private var mac: URL!
    private var volumes: FakeVolumes!
    private var savedFolder: Any?

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("stale-work-" + UUID().uuidString)
        card = folder.appendingPathComponent("SCHEDA")
        parked = folder.appendingPathComponent("parked")
        mac = folder.appendingPathComponent("Mac")
        for url: URL in [card.appendingPathComponent("DCIM"), mac] {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
        volumes = FakeVolumes()
        volumes.register(card, uuid: "CARD-1")
        savedFolder = UserDefaults.standard.object(forKey: EditorModel.lastCopyFolderKey)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
        UserDefaults.standard.set(savedFolder, forKey: EditorModel.lastCopyFolderKey)
    }

    // MARK: - Strumenti

    @discardableResult
    private func sample(_ name: String, in directory: URL? = nil) throws -> URL {
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 40, pixelsHigh: 30,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let url = (directory ?? card.appendingPathComponent("DCIM")).appendingPathComponent(name)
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
        try await waitUntil { !model.isCopying && !model.isLoading && !model.isImporting && !model.isExporting }
    }

    /// Aspetta che la copia non avanzi più: il file in corso finisce comunque.
    private func copiesStopped(_ copier: Copier) async throws {
        var last = -1
        while last != copier.copies {
            last = copier.copies
            try await Task.sleep(for: .milliseconds(500))
        }
    }

    private func volumeModel() -> EditorModel {
        let volumes = volumes!
        return EditorModel(readOrigin: { volumes.origin(of: $0) })
    }

    /// Model con la scheda dichiarata esterna, copia lenta e cartella del Mac già scelta.
    private func copyModel(_ copier: Copier) -> EditorModel {
        let card = card!, root = folder!, mac = mac!
        let environment = ImportEnvironment(
            volume: { url in
                let path = url.standardizedFileURL.path
                if path.hasPrefix(card.path + "/") || path == card.path { return VolumeInfo(id: card.path, isExternal: true) }
                return VolumeInfo(id: root.path, isExternal: false)
            },
            availableCapacity: { _ in nil },
            copyFile: { try copier.copy($0, $1) })
        let model = EditorModel(importEnvironment: environment)
        model.copyFolderPicker = { _, completion in completion(mac) }
        return model
    }

    /// Avvia la copia di quattro foto della scheda e aspetta il primo file copiato.
    private func startCopy(_ model: EditorModel, _ copier: Copier) async throws {
        model.open(try (1...4).map { try sample("p\($0).png") })
        XCTAssertTrue(model.showExternalImport)
        model.chooseExternalImport(.append)
        model.externalImportSheetDidClose()
        try await waitUntil { copier.copies >= 1 }
        XCTAssertTrue(model.isCopying)
    }

    // MARK: - C-01

    /// Il pizzico su una foto non disponibile (sequenza della vista: `beginInteraction`,
    /// `checkpoint`, `clearCloneStrokes`, `setZoom(_, recordUndo: false)`, `endInteraction`) non
    /// cambia la modifica, non segna il progetto e non svuota la cronologia della foto.
    func testPinchOnAnUnavailablePhotoChangesNothingAndKeepsItsHistory() async throws {
        let urls = try ["a.png", "b.png"].map { try sample($0) }
        let model = volumeModel()
        model.open(urls)
        try await settled(model)
        model.select(model.items[1].id); try await settled(model)
        model.setStraighten(4)
        model.undo()
        XCTAssertTrue(model.canRedo)
        model.select(model.items[0].id); try await settled(model)
        try FileManager.default.moveItem(at: card, to: parked)
        model.volumeDidUnmount(at: card)
        model.select(model.items[1].id); try await settled(model)
        XCTAssertNil(model.document)
        XCTAssertFalse(model.canEdit)

        var changes = 0
        model.onPersistentChange = { changes += 1 }
        let edit = model.edit
        model.beginInteraction()
        model.checkpoint(); model.clearCloneStrokes()
        XCTAssertFalse(model.setZoom(edit.zoom * 2.5, recordUndo: false))
        model.endInteraction()
        XCTAssertEqual(model.edit, edit)
        XCTAssertEqual(changes, 0, "Nothing to save")
        // Cambiare foto salva nella foto lasciata la cronologia dell'editor.
        model.select(model.items[0].id); try await settled(model)

        // La foto torna disponibile con la sua cronologia intatta.
        try FileManager.default.moveItem(at: parked, to: card)
        model.volumeDidMount(at: card)
        try await waitUntil { model.document != nil }
        model.select(model.items[1].id)
        try await waitUntil { model.document != nil && model.selectedIndex == 1 }
        try await settled(model)
        XCTAssertEqual(model.selectedIndex, 1)
        XCTAssertTrue(model.canRedo, "checkpoint() on the unavailable photo must not clear its redo")
        XCTAssertFalse(model.canUndo)
        XCTAssertEqual(model.edit.straightenDegrees, 0)
    }

    /// Con la foto modificabile il pizzico resta uno zoom continuo, limitato a 1…8, con un solo
    /// passo di cronologia.
    func testPinchOnAnAvailablePhotoIsOneUndoStepWithinLimits() async throws {
        let model = volumeModel()
        model.open([try sample("a.png", in: mac)])
        try await settled(model)
        var changes = 0
        model.onPersistentChange = { changes += 1 }
        model.beginInteraction()
        model.checkpoint(); model.clearCloneStrokes()
        for value in [1.5, 3, 20] { model.setZoom(value, recordUndo: false) }
        XCTAssertEqual(model.edit.zoom, 8)
        XCTAssertEqual(changes, 0, "Marked only at the end of the gesture")
        model.endInteraction()
        XCTAssertEqual(changes, 1)
        model.undo()
        XCTAssertEqual(model.edit.zoom, 1)
        XCTAssertFalse(model.canUndo)
    }

    // MARK: - C-02

    /// Ripristina durante una copia all'import: le copie già fatte non entrano nel progetto
    /// ripristinato, che non risulta modificato e non mostra avvisi della copia.
    func testRestoreDuringACopyLeavesTheRestoredProjectAlone() async throws {
        let copier = Copier()
        let model = copyModel(copier)
        try await startCopy(model, copier)
        var changes = 0
        model.onPersistentChange = { changes += 1 }

        model.restore(from: ProjectContents(snapshot: ProjectSnapshot()))
        XCTAssertFalse(model.isCopying)
        try await copiesStopped(copier)
        XCTAssertLessThan(copier.copies, 4, "The copy stops after the file in progress")
        XCTAssertTrue(model.items.isEmpty)
        XCTAssertFalse(model.isImporting)
        XCTAssertFalse(model.isLoading)
        XCTAssertNil(model.errorMessage)
        XCTAssertEqual(changes, 0)

        // Il progetto ripristinato importa ancora normalmente.
        model.open([try sample("l.png", in: mac)])
        try await settled(model)
        XCTAssertEqual(model.items.map(\.url.lastPathComponent), ["l.png"])
    }

    // MARK: - C-05

    /// Chiudere il progetto ferma la copia in corso senza importare nel model orfano.
    func testClosingTheProjectStopsTheCopy() async throws {
        let copier = Copier()
        let model = copyModel(copier)
        let document = SocialFrameProject(model: model)
        try await startCopy(model, copier)
        document.close()
        try await copiesStopped(copier)
        XCTAssertLessThan(copier.copies, 4)
        XCTAssertTrue(model.items.isEmpty, "Nothing imported after closing")
        XCTAssertNil(model.errorMessage)
    }

    /// Chiudere il progetto ferma l'apertura della foto e lascia il model com'era.
    func testClosingTheProjectStopsAnImport() async throws {
        let model = volumeModel()
        let document = SocialFrameProject(model: model)
        volumes.slowDown("a.png")
        model.open([try sample("a.png", in: mac), try sample("b.png", in: mac)])
        XCTAssertTrue(model.isImporting)
        document.close()
        try await Task.sleep(for: .milliseconds(1500))
        XCTAssertTrue(model.items.isEmpty, "The import stops at its next step")
    }

    // MARK: - C-06

    /// Un export singolo finito dopo Ripristina non segna esportato lo stato di prima e non
    /// segna il progetto come modificato; il file esportato resta.
    func testSingleExportFinishingAfterRestoreIsDiscarded() async throws {
        let model = volumeModel()
        model.open([try sample("a.png", in: mac)])
        try await settled(model)
        let saved = model.projectSnapshot()
        model.rotate()
        var changes = 0
        model.onPersistentChange = { changes += 1 }
        let output = folder.appendingPathComponent("a-export.jpg")

        // Nello stesso giro del MainActor: l'export riprende solo dopo Ripristina.
        model.export(to: output)
        XCTAssertTrue(model.isExporting)
        model.restore(from: ProjectContents(snapshot: saved))
        try await waitUntil { !model.isExporting }
        try await settled(model)

        XCTAssertTrue(FileManager.default.fileExists(atPath: output.path))
        XCTAssertEqual(changes, 0)
        XCTAssertNil(model.projectSnapshot().photos.first?.exported)
        XCTAssertEqual(model.photoStatus(of: model.items[0]), .unedited)
    }

    /// Lo stesso per Esporta tutto.
    func testExportAllFinishingAfterRestoreIsDiscarded() async throws {
        let model = volumeModel()
        model.open([try sample("a.png", in: mac), try sample("b.png", in: mac)])
        try await settled(model)
        let saved = model.projectSnapshot()
        model.rotate()
        var changes = 0
        model.onPersistentChange = { changes += 1 }
        let output = folder.appendingPathComponent("out", isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

        model.exportAll(to: output)
        XCTAssertTrue(model.isExporting)
        model.restore(from: ProjectContents(snapshot: saved))
        try await waitUntil { !model.isExporting }
        try await settled(model)

        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: output.path).count, 2)
        XCTAssertEqual(changes, 0)
        XCTAssertEqual(model.projectSnapshot().photos.map(\.exported), [nil, nil])
    }

    // MARK: - C-10

    /// Un import che non aggiunge nulla e finisce mentre si apre un'altra foto non rende
    /// modificabile la foto lasciata: `isLoading` resta vero fino all'apertura.
    func testImportEndingDuringASelectionKeepsLoading() async throws {
        let urls = try ["a.png", "b.png"].map { try sample($0) }
        let model = volumeModel()
        model.open(urls)
        try await settled(model)
        XCTAssertEqual(model.selectedIndex, 0)
        // Scheda segnalata come espulsa con i file ancora lì: aprire b rilegge la sua identità,
        // che qui è lenta.
        model.volumeDidUnmount(at: card)
        volumes.slowDown("b.png")
        model.select(model.items[1].id)
        XCTAssertTrue(model.isLoading)

        model.open([urls[0]])
        XCTAssertTrue(model.showImportChoice)
        model.addPendingImport()
        try await waitUntil { !model.isImporting }
        XCTAssertTrue(model.isLoading, "b is still opening")
        XCTAssertFalse(model.canEdit)

        try await settled(model)
        XCTAssertEqual(model.selectedIndex, 1)
        XCTAssertNotNil(model.document)
        XCTAssertTrue(model.canEdit)
    }

    // MARK: - C-13

    /// Smontaggio, montaggio e rinomina di una scheda con più foto pubblicano `items` una volta
    /// per evento (ADR-016).
    func testVolumeEventsPublishItemsOncePerEvent() async throws {
        let model = volumeModel()
        let elsewhere = try sample("x.png", in: mac)
        model.open([elsewhere] + (try ["a.png", "b.png", "c.png"].map { try sample($0) }))
        try await settled(model)
        XCTAssertEqual(model.selectedIndex, 0, "The open photo is not on the card")
        var publications = 0
        let observation = model.$items.dropFirst().sink { _ in publications += 1 }
        defer { observation.cancel() }

        try FileManager.default.moveItem(at: card, to: parked)
        model.volumeDidUnmount(at: card)
        XCTAssertEqual(model.items.filter { !$0.availability.isAvailable }.count, 3)
        XCTAssertEqual(publications, 1, "Unmount")

        publications = 0
        try FileManager.default.moveItem(at: parked, to: card)
        model.volumeDidMount(at: card)
        try await waitUntil { model.items.allSatisfy(\.availability.isAvailable) }
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(publications, 1, "Mount")

        publications = 0
        let renamed = folder.appendingPathComponent("SCHEDA 2")
        try FileManager.default.moveItem(at: card, to: renamed)
        volumes.register(renamed, uuid: "CARD-1")
        model.volumeDidRename(from: card, to: renamed)
        XCTAssertEqual(model.items.dropFirst().map { $0.url.deletingLastPathComponent().deletingLastPathComponent().lastPathComponent },
                       ["SCHEDA 2", "SCHEDA 2", "SCHEDA 2"])
        XCTAssertEqual(publications, 1, "Rename")
    }
}
