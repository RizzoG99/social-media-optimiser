import XCTest
import AppKit
import SocialCore
@testable import SocialFrame

/// Individua… e percorsi degli originali (#39, ADR-022). Test del model e del documento, non
/// XCUITest: il pannello è sostituito da `locatePicker`, le cartelle temporanee fanno da volumi
/// con uno UUID simulato (come in `VolumeAvailabilityTests`). Pannello attaccato alla finestra,
/// domanda "Usa questo file?" e immagine disco exFAT si verificano sull'app reale.
@MainActor
final class LocateOriginalTests: XCTestCase {
    /// Volumi simulati: radice → UUID. Letto fuori dal MainActor dal lettore d'origine.
    private final class FakeVolumes: @unchecked Sendable {
        private let lock = NSLock()
        private var roots: [(url: URL, uuid: String)] = []

        func register(_ url: URL, uuid: String) {
            lock.withLock { roots.removeAll { $0.url == url }; roots.append((url, uuid)) }
        }

        func origin(of url: URL) -> FileOrigin? {
            let components = url.standardizedFileURL.pathComponents
            let root = lock.withLock { roots.first { components.starts(with: $0.url.standardizedFileURL.pathComponents) } }
            guard let root, FileManager.default.fileExists(atPath: root.url.path) else { return nil }
            return FileOrigin.make(url: url, volumeURL: root.url, volumeUUID: root.uuid, volumeName: root.url.lastPathComponent)
        }
    }

    private var folder: URL!
    private var volumes: FakeVolumes!
    /// Scheda con le foto (`SCHEDA/DCIM`), un disco del Mac e una seconda scheda.
    private var card: URL!
    private var mac: URL!
    private var other: URL!
    private var parked: URL!
    private var documents: [SocialFrameProject] = []
    private let date = Date(timeIntervalSinceReferenceDate: 780_000_000)

    override func setUp() async throws {
        _ = NSApplication.shared
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("locate-" + UUID().uuidString)
        card = folder.appendingPathComponent("SCHEDA")
        mac = folder.appendingPathComponent("MAC")
        other = folder.appendingPathComponent("ALTRO")
        parked = folder.appendingPathComponent("parked")
        for directory in [card.appendingPathComponent("DCIM"), mac, other] {
            try FileManager.default.createDirectory(at: directory!, withIntermediateDirectories: true)
        }
        volumes = FakeVolumes()
        volumes.register(card, uuid: "CARD-1")
        volumes.register(mac, uuid: "MAC-1")
        volumes.register(other, uuid: "ALTRO-1")
    }

    override func tearDown() async throws {
        for document in documents { document.close() }
        documents = []
        try? FileManager.default.removeItem(at: folder)
    }

    // MARK: - Strumenti

    /// PNG con data di modifica fissa: copie e confronti non dipendono dall'orologio.
    @discardableResult
    private func sample(_ name: String, width: Int = 40, in directory: URL? = nil, date: Date? = nil) throws -> URL {
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: 30,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let directory = directory ?? card.appendingPathComponent("DCIM")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent(name)
        try bitmap.representation(using: .png, properties: [:])!.write(to: url)
        try FileManager.default.setAttributes([.modificationDate: date ?? self.date], ofItemAtPath: url.path)
        return url
    }

    /// Copia con la stessa data di modifica (come il Finder).
    @discardableResult
    private func copy(_ url: URL, to directory: URL) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let destination = directory.appendingPathComponent(url.lastPathComponent)
        try FileManager.default.copyItem(at: url, to: destination)
        let date = try XCTUnwrap(url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: destination.path)
        return destination
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<500 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("Timed out waiting for asynchronous operation")
    }

    private func settled(_ model: EditorModel) async throws {
        try await waitUntil { !model.isLoading && !model.isImporting && !model.isExporting && !model.isLocating }
        try await Task.sleep(for: .milliseconds(30))
    }

    private func makeModel(changes: (() -> Void)? = nil) -> EditorModel {
        let volumes = volumes!
        return EditorModel(readOrigin: { volumes.origin(of: $0) }, onPersistentChange: changes.map { change in { change() } })
    }

    /// Set di tre foto della scheda, la prima attiva e ruotata, la seconda raddrizzata; poi la
    /// scheda viene tolta e si seleziona la seconda, non disponibile.
    private func ejectedSet(changes: (() -> Void)? = nil) async throws -> (EditorModel, [URL]) {
        let urls = try ["a.png", "b.png", "c.png"].map { try sample($0) }
        let model = makeModel(changes: changes)
        model.open(urls); try await settled(model)
        model.rotate()
        model.select(model.items[1].id); try await settled(model)
        model.setStraighten(4)
        try FileManager.default.moveItem(at: card, to: parked)
        model.volumeDidUnmount(at: card)
        model.select(model.items[0].id); try await settled(model)
        model.select(model.items[1].id); try await settled(model)
        XCTAssertNil(model.document)
        XCTAssertEqual(model.items[1].availability, .volumeEjected(name: "SCHEDA"))
        return (model, urls)
    }

    /// Pannello simulato: ricorda il percorso proposto e risponde con `answer`.
    private func pick(_ model: EditorModel, _ answer: URL?) -> () -> URL? {
        var offered: URL?
        model.locatePicker = { original, completion in offered = original; completion(answer) }
        return { offered }
    }

    // MARK: - Identità

    func testSameOriginalComparesSizeAndDateOnAnyVolume() {
        let url = URL(fileURLWithPath: "/Volumes/SCHEDA/DCIM/a.jpg")
        let saved = FileOrigin(volumeURL: URL(fileURLWithPath: "/Volumes/SCHEDA"), volumeUUID: "CARD-1", volumeName: "SCHEDA",
                               relativePath: ["DCIM", "a.jpg"], fileSize: 100, modificationDate: date)
        var copied = saved
        copied.volumeURL = URL(fileURLWithPath: "/Volumes/ALTRO"); copied.volumeUUID = "ALTRO-1"
        XCTAssertTrue(OriginalResolver.sameOriginal(copied, saved: saved), "A copy on another disk is the same original")
        var resized = saved
        resized.fileSize = 101
        XCTAssertFalse(OriginalResolver.sameOriginal(resized, saved: saved))
        var touched = saved
        touched.modificationDate = date.addingTimeInterval(0.01)
        XCTAssertFalse(OriginalResolver.sameOriginal(touched, saved: saved), "Dates are compared exactly")
        XCTAssertTrue(OriginalResolver.sameOriginal(nil, saved: saved), "Unknown identity is not a different file")
        XCTAssertTrue(OriginalResolver.sameOriginal(saved, saved: nil))
        // La riapertura usa lo stesso confronto: la copia trovata per percorso è disponibile.
        let found = copied
        let resolver = OriginalResolver(resolveBookmark: { _ in nil }, bookmarkVolume: { _ in nil },
                                        fileExists: { $0.path.hasPrefix("/Volumes/ALTRO") },
                                        readOrigin: { _ in found }, makeBookmark: { _ in Data("nuovo".utf8) })
        let moved = URL(fileURLWithPath: "/Volumes/ALTRO/DCIM/a.jpg")
        let result = resolver.resolve(OriginalRequest(id: UUID(), url: url, absoluteURL: url, relativeURL: moved,
                                                      bookmark: nil, origin: saved))
        XCTAssertEqual(result.availability, .available)
        XCTAssertEqual(result.url, moved)
    }

    // MARK: - Individua…

    func testLocateWithTheSameIdentityReassignsTheEditsWithoutAsking() async throws {
        var changes = 0
        let (model, urls) = try await ejectedSet { changes += 1 }
        changes = 0
        let id = model.items[1].id
        let oldBookmark = model.items[1].bookmark
        let copied = try copy(parked.appendingPathComponent("DCIM/b.png"), to: mac.appendingPathComponent("Foto"))
        let offered = pick(model, copied)

        XCTAssertTrue(model.canLocate(id))
        XCTAssertFalse(model.canEdit, "Locate does not depend on canEdit")
        model.locate(id)
        try await settled(model)

        XCTAssertEqual(offered(), urls[1], "The panel starts from the saved path")
        XCTAssertFalse(model.showLocateConfirmation, "Same size and date: no question")
        XCTAssertEqual(model.items[1].availability, .available)
        XCTAssertEqual(model.items[1].url, copied)
        XCTAssertEqual(model.items[1].origin?.volumeUUID, "MAC-1", "Identity read from the located file")
        XCTAssertNotNil(model.items[1].bookmark)
        XCTAssertNotEqual(model.items[1].bookmark, oldBookmark, "The old bookmark would lead back to the card")
        XCTAssertEqual(changes, 1, "The new reference marks the project as modified once")
        XCTAssertNotNil(model.document, "The selected photo opens")
        XCTAssertEqual(model.sourceURL, copied)
        XCTAssertEqual(model.edit.straightenDegrees, 4, "The edits move to the located file")
        XCTAssertTrue(model.canEdit)
        XCTAssertFalse(model.isLocating)
        XCTAssertEqual(model.items[2].availability, .volumeEjected(name: "SCHEDA"), "Other photos are untouched")
    }

    func testLocateWithADifferentIdentityAsksBeforeReassigning() async throws {
        var changes = 0
        let (model, _) = try await ejectedSet { changes += 1 }
        changes = 0
        let id = model.items[1].id
        let before = model.items[1]
        let different = try sample("b.png", width: 80, in: mac, date: date.addingTimeInterval(60))
        _ = pick(model, different)

        model.locate(id)
        try await waitUntil { model.showLocateConfirmation }
        XCTAssertEqual(ShellValues(model).locateFileName, "b.png")
        XCTAssertTrue(ShellValues(model).showLocateConfirmation, "The root dialog reads it from its slice")
        XCTAssertEqual(model.items[1].url, before.url, "Nothing changes before the answer")
        XCTAssertFalse(model.items[1].availability.isAvailable)
        XCTAssertFalse(model.canLocate(id), "One Locate at a time")

        // Annulla: nulla cambia.
        model.cancelLocate()
        XCTAssertFalse(model.isLocating)
        XCTAssertNil(model.pendingLocate)
        XCTAssertEqual(model.items[1].url, before.url)
        XCTAssertEqual(model.items[1].bookmark, before.bookmark)
        XCTAssertEqual(model.items[1].origin, before.origin)
        XCTAssertEqual(changes, 0)

        // Usa questo file: modifiche riassegnate.
        model.locate(id)
        try await waitUntil { model.showLocateConfirmation }
        model.confirmLocate()
        try await settled(model)
        XCTAssertEqual(model.items[1].url, different)
        XCTAssertEqual(model.items[1].availability, .available)
        XCTAssertEqual(model.items[1].origin?.fileSize, FileOrigin.read(different)?.fileSize)
        XCTAssertEqual(model.edit.straightenDegrees, 4)
        XCTAssertNotNil(model.document)
        XCTAssertEqual(changes, 1)
    }

    /// SwiftUI può chiudere la domanda prima di eseguire l'azione del pulsante: Usa questo file
    /// vale anche dopo. Una domanda chiusa senza risposta non blocca il prossimo Individua….
    func testClosingTheQuestionDoesNotSwallowTheAnswer() async throws {
        let (model, _) = try await ejectedSet()
        let id = model.items[1].id
        let different = try sample("b.png", width: 80, in: mac, date: date.addingTimeInterval(60))
        _ = pick(model, different)
        model.locate(id)
        try await waitUntil { model.showLocateConfirmation }
        model.showLocateConfirmation = false
        try await Task.sleep(for: .milliseconds(30))
        XCTAssertTrue(model.canLocate(id), "A question closed without an answer does not block")
        model.confirmLocate()
        try await settled(model)
        XCTAssertEqual(model.items[1].url, different, "The answer still applies after the dialog closed")
    }

    func testQuestionClosedWithoutAnAnswerIsDiscardedByTheNextLocate() async throws {
        let (other, _) = try await ejectedSet()
        let different = try sample("b.png", width: 80, in: mac, date: date.addingTimeInterval(60))
        _ = pick(other, different)
        other.locate(other.items[1].id)
        try await waitUntil { other.showLocateConfirmation }
        other.showLocateConfirmation = false
        _ = pick(other, nil)
        other.locate(other.items[1].id)
        try await settled(other)
        XCTAssertNil(other.pendingLocate)
        XCTAssertFalse(other.isLocating)
        other.confirmLocate()
        XCTAssertFalse(other.items[1].availability.isAvailable)
    }

    /// Foto attiva aperta al momento dell'espulsione: il documento in memoria si rilegge dal file
    /// individuato, così canvas ed export non restano sui pixel di prima.
    func testLocatingTheOpenPhotoReloadsItFromTheLocatedFile() async throws {
        let urls = try ["a.png", "b.png"].map { try sample($0) }
        let model = makeModel()
        model.open(urls); try await settled(model)
        model.rotate()
        try FileManager.default.moveItem(at: card, to: parked)
        model.volumeDidUnmount(at: card)
        XCTAssertNotNil(model.document, "Still open in memory (F-16)")
        XCTAssertEqual(model.imageDescription, "40 × 30 px")
        XCTAssertTrue(model.canLocateSelection)

        let different = try sample("a.png", width: 64, in: mac, date: date.addingTimeInterval(60))
        _ = pick(model, different)
        model.locate(model.items[0].id)
        try await waitUntil { model.showLocateConfirmation }
        model.confirmLocate()
        try await settled(model)
        XCTAssertEqual(model.imageDescription, "64 × 30 px", "Pixels come from the located file")
        XCTAssertEqual(model.sourceURL, different)
        XCTAssertEqual(model.edit.quarterTurns, 1, "Edits stay")
    }

    func testCancelledPanelChangesNothing() async throws {
        var changes = 0
        let (model, urls) = try await ejectedSet { changes += 1 }
        changes = 0
        _ = pick(model, nil)
        model.locate(model.items[1].id)
        try await settled(model)
        XCTAssertFalse(model.isLocating)
        XCTAssertFalse(model.showLocateConfirmation)
        XCTAssertEqual(model.items[1].url, urls[1])
        XCTAssertEqual(model.items[1].availability, .volumeEjected(name: "SCHEDA"))
        XCTAssertEqual(changes, 0)
    }

    func testLocateIsOfferedOnlyForUnavailablePhotos() async throws {
        let (model, _) = try await ejectedSet()
        let elsewhere = try sample("x.png", in: mac)
        model.open([elsewhere]); model.addPendingImport(); try await settled(model)
        let available = model.items[3].id
        XCTAssertFalse(model.canLocate(available))
        var asked = false
        model.locatePicker = { _, _ in asked = true }
        model.locate(available)
        XCTAssertFalse(asked, "No panel for an available photo")
        XCTAssertTrue(model.canLocate(model.items[2].id), "A photo that is not selected can be located from the filmstrip")
        model.select(model.items[1].id); try await settled(model)
        XCTAssertTrue(model.canLocateSelection)
    }

    /// Foto rimossa, ritrovata o progetto riaperto mentre il pannello o la domanda sono aperti:
    /// il risultato si scarta senza modifiche.
    func testStaleResultsAreDiscarded() async throws {
        var changes = 0
        let (model, _) = try await ejectedSet { changes += 1 }
        let copied = try copy(parked.appendingPathComponent("DCIM/c.png"), to: mac)
        var answer: ((URL?) -> Void)?
        model.locatePicker = { _, completion in answer = completion }

        // Rimossa con il pannello aperto.
        let removed = model.items[2].id
        model.locate(removed)
        model.remove(removed)
        changes = 0
        answer?(copied)
        try await settled(model)
        XCTAssertFalse(model.items.contains { $0.url == copied })
        XCTAssertEqual(changes, 0)

        // Tornata disponibile (scheda reinserita) con il pannello aperto.
        let id = model.items[0].id
        model.locate(id)
        try FileManager.default.moveItem(at: parked, to: card)
        model.volumeDidMount(at: card)
        try await waitUntil { model.items[0].availability.isAvailable }
        answer?(copied)
        try await settled(model)
        XCTAssertNotEqual(model.items[0].url, copied, "The photo found again keeps its original")
        XCTAssertEqual(changes, 0)
    }

    func testProjectReopenedWhileTheQuestionIsOpenDiscardsIt() async throws {
        let (model, _) = try await ejectedSet()
        let snapshot = model.projectSnapshot()
        let different = try sample("b.png", width: 80, in: mac, date: date.addingTimeInterval(60))
        _ = pick(model, different)
        model.locate(model.items[1].id)
        try await waitUntil { model.showLocateConfirmation }
        model.restore(from: ProjectContents(snapshot: snapshot))
        XCTAssertFalse(model.showLocateConfirmation)
        XCTAssertFalse(model.isLocating)
        model.confirmLocate()
        try await settled(model)
        XCTAssertFalse(model.items.contains { $0.url == different })
    }

    func testFileAlreadyInTheProjectIsRefused() async throws {
        var changes = 0
        let (model, _) = try await ejectedSet { changes += 1 }
        let elsewhere = try sample("x.png", in: mac)
        model.open([elsewhere]); model.addPendingImport(); try await settled(model)
        model.select(model.items[1].id); try await settled(model)
        changes = 0
        _ = pick(model, elsewhere)
        model.locate(model.items[1].id)
        try await settled(model)
        XCTAssertFalse(model.items[1].availability.isAvailable)
        XCTAssertEqual(model.status, L10n.format("«%@» è già nel progetto.", "x.png"))
        XCTAssertEqual(changes, 0)
    }

    /// Il nuovo riferimento si salva nel progetto e resiste alla riapertura, anche con la scheda
    /// reinserita: il segnalibro salvato porta al file individuato, non a quello di prima.
    func testLocatedReferenceSurvivesSavingAndReopening() async throws {
        let projectURL = mac.appendingPathComponent("Progetti/Viaggio.socialframe")
        try FileManager.default.createDirectory(at: projectURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let volumes = volumes!
        let document = SocialFrameProject(model: EditorModel(readOrigin: { volumes.origin(of: $0) }))
        documents.append(document)
        let model = document.model
        let urls = try ["a.png", "b.png"].map { try sample($0) }
        model.open(urls); try await settled(model)
        model.select(model.items[1].id); try await settled(model)
        model.setStraighten(4)
        model.select(model.items[0].id); try await settled(model)
        var error = await save(document, to: projectURL, .saveAsOperation)
        XCTAssertNil(error)
        XCTAssertFalse(document.isDocumentEdited)

        try FileManager.default.moveItem(at: card, to: parked)
        model.volumeDidUnmount(at: card)
        let copied = try copy(parked.appendingPathComponent("DCIM/b.png"), to: mac.appendingPathComponent("Foto"))
        _ = pick(model, copied)
        model.locate(model.items[1].id)
        try await settled(model)
        XCTAssertEqual(model.items[1].url, copied)
        XCTAssertTrue(document.isDocumentEdited, "Locate marks the project as modified")
        error = await save(document, to: projectURL, .saveOperation)
        XCTAssertNil(error)

        let record = try ProjectFile.decode(Data(contentsOf: projectURL.appendingPathComponent(ProjectFile.descriptionName))).photos[1].source
        XCTAssertEqual(record.absolutePath, copied.standardizedFileURL.path)
        XCTAssertEqual(record.relativePath, "../Foto/b.png")
        XCTAssertEqual(record.volume?.uuid, "MAC-1")
        let bookmark = try XCTUnwrap(record.bookmark)
        XCTAssertEqual(OriginalResolver.system.resolveBookmark(bookmark)?.url.resolvingSymlinksInPath().path,
                       copied.resolvingSymlinksInPath().path)

        // Scheda reinserita: il progetto riaperto resta sul file individuato.
        try FileManager.default.moveItem(at: parked, to: card)
        let reopened = try SocialFrameProject(contentsOf: projectURL, ofType: SocialFrameProject.typeIdentifier)
        documents.append(reopened)
        try await settled(reopened.model)
        XCTAssertFalse(reopened.isDocumentEdited)
        XCTAssertEqual(reopened.model.items[1].availability, .available)
        XCTAssertEqual(reopened.model.items[1].url.resolvingSymlinksInPath().path, copied.resolvingSymlinksInPath().path)
        reopened.model.select(reopened.model.items[1].id); try await settled(reopened.model)
        XCTAssertNotNil(reopened.model.document)
        XCTAssertEqual(reopened.model.edit.straightenDegrees, 4)
    }

    // MARK: - Percorsi dopo Sposta in, Rinomina e Salva con nome

    private func save(_ document: SocialFrameProject, to url: URL, _ operation: NSDocument.SaveOperationType) async -> Error? {
        await withCheckedContinuation { continuation in
            document.save(to: url, ofType: SocialFrameProject.typeIdentifier, for: operation) { continuation.resume(returning: $0) }
        }
    }

    private func move(_ document: SocialFrameProject, to url: URL) async -> Error? {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        return await withCheckedContinuation { continuation in
            document.move(to: url) { continuation.resume(returning: $0) }
        }
    }

    private func source(_ url: URL) throws -> SourceRecord {
        try ProjectFile.decode(Data(contentsOf: url.appendingPathComponent(ProjectFile.descriptionName))).photos[0].source
    }

    func testRelativePathFollowsMoveRenameAndSaveAsWithoutLosingTheBookmark() async throws {
        let photo = try sample("a.png", in: mac.appendingPathComponent("Foto"))
        let first = mac.appendingPathComponent("Progetti/Viaggio.socialframe")
        try FileManager.default.createDirectory(at: first.deletingLastPathComponent(), withIntermediateDirectories: true)
        let document = SocialFrameProject(model: makeModel())
        documents.append(document)
        var error = await save(document, to: first, .saveAsOperation)
        XCTAssertNil(error)
        document.model.open([photo]); try await settled(document.model)
        error = await save(document, to: first, .saveOperation)
        XCTAssertNil(error)
        let saved = try source(first)
        XCTAssertEqual(saved.relativePath, "../Foto/a.png")
        let bookmark = try XCTUnwrap(saved.bookmark)

        // Sposta in: il percorso relativo si ricalcola al salvataggio successivo.
        let moved = mac.appendingPathComponent("Progetti/Archivio/2026/Viaggio.socialframe")
        error = await move(document, to: moved)
        XCTAssertNil(error)
        XCTAssertEqual(document.fileURL?.standardizedFileURL, moved.standardizedFileURL)
        document.model.rotate()
        error = await save(document, to: moved, .saveOperation)
        XCTAssertNil(error)
        var record = try source(moved)
        XCTAssertEqual(record.relativePath, "../../../Foto/a.png")
        XCTAssertEqual(record.absolutePath, photo.standardizedFileURL.path)
        XCTAssertEqual(record.bookmark, bookmark, "The bookmark is kept as it was")

        // Rinomina: stessa cartella, altro nome.
        let renamed = moved.deletingLastPathComponent().appendingPathComponent("Mare.socialframe")
        error = await move(document, to: renamed)
        XCTAssertNil(error)
        document.model.setRating(.liked)
        error = await save(document, to: renamed, .saveOperation)
        XCTAssertNil(error)
        record = try source(renamed)
        XCTAssertEqual(record.relativePath, "../../../Foto/a.png")
        XCTAssertEqual(record.bookmark, bookmark)

        // Salva con nome in un'altra cartella: il nuovo pacchetto ha il suo percorso relativo.
        let savedAs = mac.appendingPathComponent("Consegne/Mare.socialframe")
        try FileManager.default.createDirectory(at: savedAs.deletingLastPathComponent(), withIntermediateDirectories: true)
        error = await save(document, to: savedAs, .saveAsOperation)
        XCTAssertNil(error)
        record = try source(savedAs)
        XCTAssertEqual(record.relativePath, "../Foto/a.png")
        XCTAssertEqual(record.bookmark, bookmark)
    }

    // MARK: - Casi distinti alla riapertura (coerenti con F-16)

    /// Progetto e foto copiati insieme su un altro volume, originali spariti: segnalibro fallito,
    /// percorso relativo trovato, identità uguale → disponibile.
    func testProjectAndPhotosCopiedToAnotherVolumeAreFoundByRelativePath() async throws {
        let urls = try ["a.png", "b.png"].map { try sample($0) }
        let model = makeModel()
        model.open(urls); try await settled(model)
        let projectURL = card.appendingPathComponent("Progetti/Viaggio.socialframe")
        try FileManager.default.createDirectory(at: projectURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try ProjectPackage.write(model.projectSnapshot(), to: projectURL)

        try FileManager.default.createDirectory(at: other.appendingPathComponent("Progetti"), withIntermediateDirectories: true)
        let copiedProject = other.appendingPathComponent("Progetti/Viaggio.socialframe")
        try FileManager.default.copyItem(at: projectURL, to: copiedProject)
        let copies = try urls.map { try copy($0, to: other.appendingPathComponent("DCIM")) }
        try FileManager.default.removeItem(at: card)

        let reopened = makeModel()
        reopened.restore(from: try ProjectPackage.read(copiedProject))
        try await settled(reopened)
        XCTAssertEqual(reopened.items.map(\.availability), [.available, .available])
        XCTAssertEqual(reopened.items.map { $0.url.standardizedFileURL }, copies.map(\.standardizedFileURL))
        XCTAssertEqual(reopened.items[0].origin?.volumeUUID, "ALTRO-1")
        XCTAssertNotNil(reopened.document)
        XCTAssertFalse(reopened.items[0].modifiedElsewhere)
    }

    /// Un'altra scheda con gli stessi nomi: "file diverso" come in F-16; Individua… su quel file
    /// chiede prima "Usa questo file?".
    func testAnotherCardWithTheSameNamesIsADifferentFile() async throws {
        let urls = try ["a.png"].map { try sample($0) }
        let model = makeModel()
        model.open(urls); try await settled(model)
        let projectURL = mac.appendingPathComponent("Viaggio.socialframe")
        try ProjectPackage.write(model.projectSnapshot(), to: projectURL)

        try FileManager.default.removeItem(at: card)
        let impostor = try sample("a.png", width: 90, date: date.addingTimeInterval(3_600))
        volumes.register(card, uuid: "CARD-2")

        let reopened = makeModel()
        reopened.restore(from: try ProjectPackage.read(projectURL))
        try await settled(reopened)
        XCTAssertEqual(reopened.items[0].availability, .different)
        XCTAssertNil(reopened.document)
        XCTAssertTrue(reopened.canLocateSelection)

        _ = pick(reopened, impostor)
        reopened.locate(reopened.items[0].id)
        try await waitUntil { reopened.showLocateConfirmation }
        reopened.cancelLocate()
        XCTAssertEqual(reopened.items[0].availability, .different)
    }

    /// Stesso file nella stessa posizione, modificato dopo il salvataggio: disponibile con l'avviso
    /// (decisione del 3 dicembre 2026).
    func testOriginalModifiedInPlaceIsAvailableWithAWarning() async throws {
        let urls = try ["a.png"].map { try sample($0) }
        let model = makeModel()
        model.open(urls); try await settled(model)
        let projectURL = mac.appendingPathComponent("Viaggio.socialframe")
        try ProjectPackage.write(model.projectSnapshot(), to: projectURL)

        try sample("a.png", width: 70, date: date.addingTimeInterval(120))

        let reopened = makeModel()
        reopened.restore(from: try ProjectPackage.read(projectURL))
        try await settled(reopened)
        XCTAssertEqual(reopened.items[0].availability, .available)
        XCTAssertTrue(reopened.items[0].modifiedElsewhere)
        XCTAssertNotNil(reopened.document)
        XCTAssertEqual(reopened.status, L10n.format("«%@» è cambiato dopo l’ultimo salvataggio del progetto.", "a.png"))
        XCTAssertFalse(reopened.canLocateSelection, "Nothing to locate")
    }
}
