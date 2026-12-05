import XCTest
import AppKit
import os
import SocialCore
@testable import SocialFrame

/// Più progetti aperti (#37, ADR-022): ricerca degli originali alla riapertura, progetto attivo
/// dei menu, finestra, volumi e export condivisi tra progetti, lettura fuori dal main thread.
/// Test del model e del documento, non XCUITest: finestre e notifiche si creano nel processo dei
/// test senza mostrarle; menu, fogli e scorciatoie si verificano sull'app reale.
@MainActor
final class MultiProjectTests: XCTestCase {
    private var folder: URL!
    private var documents: [SocialFrameProject] = []
    private let type = SocialFrameProject.typeIdentifier

    override func setUp() async throws {
        _ = NSApplication.shared
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("multi-project-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        for document in documents {
            document.windowControllers.forEach { $0.window?.orderOut(nil) }
            document.close()
        }
        documents = []
        try? FileManager.default.removeItem(at: folder)
    }

    // MARK: - Strumenti

    @discardableResult
    private func sample(_ name: String, width: Int = 40, in directory: URL? = nil) throws -> URL {
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: 30,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let directory = directory ?? folder!
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent(name)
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
        try await Task.sleep(for: .milliseconds(50))
    }

    private func document() -> SocialFrameProject {
        let document = SocialFrameProject(model: EditorModel())
        documents.append(document)
        return document
    }

    private func save(_ document: SocialFrameProject, to url: URL) async -> Error? {
        await withCheckedContinuation { continuation in
            document.save(to: url, ofType: type, for: .saveAsOperation) { continuation.resume(returning: $0) }
        }
    }

    private func origin(_ url: URL, volume: String = "SCHEDA", uuid: String = "CARD-1",
                        size: Int? = 100, date: Date? = Date(timeIntervalSince1970: 1_000)) -> FileOrigin {
        FileOrigin(volumeURL: URL(fileURLWithPath: "/Volumes/" + volume, isDirectory: true), volumeUUID: uuid,
                   volumeName: volume, relativePath: Array(url.pathComponents.dropFirst(3)), fileSize: size, modificationDate: date)
    }

    /// Ricerca con un file system simulato: file presenti, segnalibri e identità lette.
    private func resolver(existing: Set<String>, bookmark: ((Data) -> (url: URL, isStale: Bool)?)? = nil,
                          bookmarkVolume: (name: String?, root: URL?)? = nil,
                          origins: [String: FileOrigin] = [:]) -> OriginalResolver {
        OriginalResolver(resolveBookmark: { bookmark?($0) },
                         bookmarkVolume: { _ in bookmarkVolume },
                         fileExists: { existing.contains($0.path) },
                         readOrigin: { origins[$0.path] },
                         makeBookmark: { Data(("nuovo:" + $0.path).utf8) })
    }

    // MARK: - Ricerca degli originali

    func testAbsentVolumeIsEjectedWithTheNameReadFromTheBookmark() {
        let photo = URL(fileURLWithPath: "/Volumes/SCHEDA/DCIM/a.jpg")
        let request = OriginalRequest(id: UUID(), url: photo, absoluteURL: photo, relativeURL: nil,
                                      bookmark: Data("vecchio".utf8), origin: nil)
        let result = resolver(existing: [], bookmarkVolume: ("Viaggio 2026", URL(fileURLWithPath: "/Volumes/SCHEDA")))
            .resolve(request)
        XCTAssertEqual(result.availability, .volumeEjected(name: "Viaggio 2026"), "Name from the bookmark, even without an origin")
        XCTAssertEqual(result.url, photo)
    }

    func testFileFoundOnlyByPathWithAnotherIdentityIsDifferent() {
        let photo = URL(fileURLWithPath: "/Volumes/SCHEDA/DCIM/a.jpg")
        let saved = origin(photo)
        let request = OriginalRequest(id: UUID(), url: photo, absoluteURL: photo, relativeURL: nil, bookmark: nil, origin: saved)
        let other = origin(photo, uuid: "CARD-2", size: 200)
        let result = resolver(existing: [photo.path], origins: [photo.path: other]).resolve(request)
        XCTAssertEqual(result.availability, .different)
        XCTAssertFalse(result.modifiedElsewhere)
    }

    func testSameFileChangedInPlaceIsAvailableWithAWarning() {
        let photo = URL(fileURLWithPath: "/Volumes/SCHEDA/DCIM/a.jpg")
        let request = OriginalRequest(id: UUID(), url: photo, absoluteURL: photo, relativeURL: nil,
                                      bookmark: Data("b".utf8), origin: origin(photo))
        let changed = origin(photo, size: 300, date: Date(timeIntervalSince1970: 2_000))
        let byBookmark = resolver(existing: [photo.path], bookmark: { _ in (photo, false) }, origins: [photo.path: changed])
            .resolve(request)
        XCTAssertEqual(byBookmark.availability, .available)
        XCTAssertTrue(byBookmark.modifiedElsewhere)
        XCTAssertNil(byBookmark.bookmark, "Same place, fresh bookmark: nothing to regenerate")
        XCTAssertEqual(byBookmark.origin, changed)

        var withoutBookmark = request
        withoutBookmark.bookmark = nil
        let byPath = resolver(existing: [photo.path], origins: [photo.path: changed]).resolve(withoutBookmark)
        XCTAssertEqual(byPath.availability, .available, "Same volume and same relative path")
        XCTAssertTrue(byPath.modifiedElsewhere)
    }

    func testStaleOrMovedBookmarkIsRegenerated() {
        let saved = URL(fileURLWithPath: "/Volumes/SCHEDA/DCIM/a.jpg")
        let moved = URL(fileURLWithPath: "/Volumes/SCHEDA/Scelte/a.jpg")
        let identity = origin(saved)
        let request = OriginalRequest(id: UUID(), url: saved, absoluteURL: saved, relativeURL: nil,
                                      bookmark: Data("b".utf8), origin: identity)
        let stale = resolver(existing: [saved.path], bookmark: { _ in (saved, true) }, origins: [saved.path: identity])
            .resolve(request)
        XCTAssertEqual(stale.availability, .available)
        XCTAssertEqual(stale.bookmark, Data(("nuovo:" + saved.path).utf8))
        XCTAssertFalse(stale.modifiedElsewhere)

        let followed = resolver(existing: [moved.path], bookmark: { _ in (moved, false) }, origins: [moved.path: identity])
            .resolve(request)
        XCTAssertEqual(followed.url, moved, "The bookmark follows a move on the same volume")
        XCTAssertEqual(followed.bookmark, Data(("nuovo:" + moved.path).utf8))
    }

    func testRelativePathIsTriedBeforeTheAbsoluteOne() {
        let absolute = URL(fileURLWithPath: "/Users/x/Vecchio/a.jpg")
        let relative = URL(fileURLWithPath: "/Users/x/Nuovo/a.jpg")
        let request = OriginalRequest(id: UUID(), url: absolute, absoluteURL: absolute, relativeURL: relative,
                                      bookmark: nil, origin: nil)
        let result = resolver(existing: [absolute.path, relative.path]).resolve(request)
        XCTAssertEqual(result.url, relative, "Project and photos moved together")
        XCTAssertNotNil(result.bookmark)
        XCTAssertEqual(resolver(existing: []).resolve(request).availability, .missing)
    }

    /// Segnalibro reale: segue il file spostato e legge il nome del volume senza risolverlo.
    func testSystemBookmarkFollowsAMovedFile() throws {
        let original = try sample("a.png")
        let bookmark = try XCTUnwrap(SourceRecord.makeBookmark(for: original))
        let identity = try XCTUnwrap(FileOrigin.read(original))
        let moved = folder.appendingPathComponent("spostata.png")
        try FileManager.default.moveItem(at: original, to: moved)
        let result = OriginalResolver.system.resolve(OriginalRequest(id: UUID(), url: original, absoluteURL: original,
                                                                     relativeURL: nil, bookmark: bookmark, origin: identity))
        XCTAssertEqual(result.availability, .available)
        XCTAssertEqual(result.url.resolvingSymlinksInPath().path, moved.resolvingSymlinksInPath().path)
        XCTAssertNotNil(result.bookmark)
        XCTAssertNotNil(OriginalResolver.system.bookmarkVolume(bookmark)?.name)
    }

    /// Riapertura nel model: esiti applicati senza segnare modifiche; l'avviso del file cambiato
    /// sta nella barra di stato; una ricerca di un'apertura precedente si scarta.
    func testRestoreAppliesResolutionsWithoutMarkingTheProjectModified() async throws {
        let urls = try ["a.png", "b.png", "c.png"].map { try sample($0) }
        let source = EditorModel()
        source.open(urls); try await settled(source)
        let snapshot = source.projectSnapshot()
        let ids = snapshot.photos.map(\.id)
        let card = urls[1]
        let calls = OSAllocatedUnfairLock(initialState: 0)
        var changes = 0
        let model = EditorModel(resolveOriginal: { request in
            let call = calls.withLock { $0 += 1; return $0 }
            // La prima ricerca (apertura precedente) è lenta e direbbe "mancante".
            if call == 1 { Thread.sleep(forTimeInterval: 0.3); return OriginalResolution(url: request.url, availability: .missing) }
            switch request.id {
            case ids[1]: return OriginalResolution(url: card, availability: .volumeEjected(name: "SCHEDA"))
            case ids[0]: return OriginalResolution(url: request.url, availability: .available, bookmark: Data("nuovo".utf8),
                                                   modifiedElsewhere: true)
            default: return OriginalResolution(url: request.url, availability: .available)
            }
        }, onPersistentChange: { changes += 1 })
        let contents = ProjectContents(snapshot: snapshot)
        model.restore(from: contents)
        XCTAssertEqual(model.status, L10n.text("Ricerca degli originali…"))
        try await waitUntil { calls.withLock { $0 } >= 1 }
        model.restore(from: contents)
        try await waitUntil { model.items.count == 3 && model.items[1].availability != .available }
        try await settled(model)
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertEqual(model.items.map(\.availability), [.available, .volumeEjected(name: "SCHEDA"), .available],
                       "The slow search of the earlier opening is discarded")
        XCTAssertEqual(model.items[0].bookmark, Data("nuovo".utf8))
        XCTAssertNotNil(model.document)
        XCTAssertEqual(model.status, L10n.format("«%@» è cambiato dopo l’ultimo salvataggio del progetto.", "a.png"))
        XCTAssertEqual(changes, 0, "A regenerated bookmark or a missing volume is not a change")
    }

    // MARK: - Progetto attivo e finestra

    func testActiveProjectFollowsTheMainWindowAndNotOtherWindows() async throws {
        let center = NotificationCenter()
        let active = ActiveProject(center: center)
        let first = document(), second = document()
        first.makeWindowControllers(); second.makeWindowControllers()
        let firstWindow = try XCTUnwrap(first.windowControllers.first?.window)
        let secondWindow = try XCTUnwrap(second.windowControllers.first?.window)
        XCTAssertNil(active.project)
        XCTAssertFalse(active.documentCommands.isEnabled(.save))

        center.post(name: NSWindow.didBecomeMainNotification, object: firstWindow)
        XCTAssertTrue(active.project === first)
        XCTAssertTrue(active.model === first.model)
        center.post(name: NSWindow.didBecomeMainNotification, object: secondWindow)
        XCTAssertTrue(active.project === second)
        XCTAssertTrue(active.model === second.model, "Menus act on the front project only")

        center.post(name: NSWindow.didBecomeMainNotification, object: NSWindow())
        XCTAssertNil(active.project, "A window that is not a project disables project commands (option A)")
        XCTAssertFalse(active.model === first.model || active.model === second.model)

        center.post(name: NSWindow.didBecomeMainNotification, object: firstWindow)
        center.post(name: NSWindow.willCloseNotification, object: secondWindow)
        XCTAssertTrue(active.project === first, "Closing another window keeps the active project")
        center.post(name: NSWindow.willCloseNotification, object: firstWindow)
        XCTAssertNil(active.project)
    }

    /// Abilitazione chiesta ad AppKit: un progetto mai salvato non ha nulla a cui tornare né
    /// versioni da sfogliare; Salva vale sempre.
    func testDocumentCommandsFollowAppKitValidation() async throws {
        let project = document()
        let untitled = DocumentCommands(project)
        XCTAssertTrue(untitled.isEnabled(.save))
        XCTAssertFalse(untitled.isEnabled(.revert), "Nothing saved to revert to")
        XCTAssertFalse(untitled.isEnabled(.browseVersions))
        let error = await save(project, to: folder.appendingPathComponent("P.socialframe"))
        XCTAssertNil(error)
        let saved = DocumentCommands(project)
        XCTAssertTrue(saved.isEnabled(.saveAs))
        XCTAssertTrue(saved.isEnabled(.rename))
        XCTAssertTrue(saved.isEnabled(.move))
        XCTAssertTrue(saved.isEnabled(.browseVersions), "A saved project has versions to browse")
    }

    func testWindowTitleIsTheProjectNameAndNeverThePhoto() async throws {
        let project = document()
        project.makeWindowControllers()
        let window = try XCTUnwrap(project.windowControllers.first?.window)
        XCTAssertTrue(project.model.hostWindow === window, "Panels attach to the project window")
        XCTAssertEqual(window.title, project.displayName)
        XCTAssertEqual(window.subtitle, L10n.text("Nessuna foto"))
        XCTAssertEqual(window.contentRect(forFrameRect: window.frame).size, CGSize(width: 1280, height: 820))
        window.layoutIfNeeded()
        // Minimo dal frame SwiftUI (.minSize); l'altezza comprende la toolbar sopra il contenuto.
        XCTAssertEqual(window.contentMinSize.width, 1020)
        XCTAssertGreaterThanOrEqual(window.contentMinSize.height, 680)
        project.model.open([try sample("tramonto.png")])
        try await settled(project.model)
        try await waitUntil { window.subtitle.hasPrefix("tramonto.png") }
        XCTAssertEqual(window.title, project.displayName)
        XCTAssertFalse(window.title.contains("tramonto"))
    }

    func testEmptyUntitledProjectIsNeverEdited() async throws {
        let project = document()
        project.model.jpegQuality = 0.5
        project.model.gridStyle = .diagonals
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertFalse(project.isDocumentEdited, "Closes without asking and leaves no file")
        project.model.open([try sample("a.png")])
        try await settled(project.model)
        XCTAssertTrue(project.isDocumentEdited)
    }

    // MARK: - Risorse condivise tra progetti

    func testExportNeverOverwritesAnotherProjectsOriginals() async throws {
        let first = EditorModel(), second = EditorModel()
        let other = try sample("altro.png", width: 50)
        first.open([other]); try await settled(first)
        second.otherProjectOriginals = { first.items.map(\.url) }
        second.open([try sample("mia.png", in: folder.appendingPathComponent("mie"))]); try await settled(second)
        let before = try Data(contentsOf: other)

        second.export(to: other)
        XCTAssertNotNil(second.errorMessage)
        XCTAssertFalse(second.isExporting)

        // Esporta tutto con Sostituisci: il nome che coincide con l'originale dell'altro progetto
        // prende un suffisso.
        second.errorMessage = nil
        let output = folder.appendingPathComponent("out")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let clash = output.appendingPathComponent("mia-\(second.preset.id).jpg")
        try FileManager.default.copyItem(at: other, to: clash)
        first.open([clash]); first.addPendingImport(); try await settled(first)
        let clashData = try Data(contentsOf: clash)
        second.exportAll(to: output, resolution: .replace)
        try await settled(second)
        XCTAssertEqual(try Data(contentsOf: clash), clashData, "Another project's original is never replaced")
        XCTAssertEqual(try Data(contentsOf: other), before)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: output.path).count, 2)
    }

    func testOneVolumeMonitorServesEveryProject() async throws {
        let card = folder.appendingPathComponent("SCHEDA")
        let readOrigin: @Sendable (URL) -> FileOrigin? = { url in
            FileManager.default.fileExists(atPath: card.path)
                ? FileOrigin.make(url: url, volumeURL: card, volumeUUID: "CARD-1", volumeName: "SCHEDA") : nil
        }
        let first = EditorModel(readOrigin: readOrigin), second = EditorModel(readOrigin: readOrigin)
        first.open([try sample("a.png", in: card), try sample("b.png", in: card)]); try await settled(first)
        second.open([try sample("c.png", in: card), try sample("d.png", in: card)]); try await settled(second)
        let center = NotificationCenter()
        var models = [first]
        let monitor = VolumeMonitor(models: { models }, center: center)
        models.append(second) // Un progetto aperto dopo riceve gli eventi successivi.
        try FileManager.default.moveItem(at: card, to: folder.appendingPathComponent("parcheggio"))
        center.post(name: NSWorkspace.didUnmountNotification, object: nil, userInfo: [NSWorkspace.volumeURLUserInfoKey: card])
        XCTAssertEqual(first.items[1].availability, .volumeEjected(name: "SCHEDA"))
        XCTAssertEqual(second.items[1].availability, .volumeEjected(name: "SCHEDA"))
        withExtendedLifetime(monitor) {}
    }

    // MARK: - Lettura concorrente

    /// `NSDocumentController` legge i progetti fuori dal main thread: il contenuto aspetta il
    /// model, creato poi sul MainActor, oppure gli arriva al giro successivo del main thread.
    func testReadOffTheMainThreadReachesTheModel() async throws {
        let saved = document()
        saved.model.open([try sample("a.png"), try sample("b.png")]); try await settled(saved.model)
        let url = folder.appendingPathComponent("Letto.socialframe")
        let error = await save(saved, to: url)
        XCTAssertNil(error)
        let ids = saved.model.items.map(\.id)
        let type = type

        let lazy = SocialFrameProject()
        documents.append(lazy)
        nonisolated(unsafe) let lazyDocument = lazy
        try await Task.detached { try lazyDocument.read(from: url, ofType: type) }.value
        XCTAssertEqual(lazy.model.items.map(\.id), ids, "The model created afterwards takes the read contents")
        XCTAssertFalse(lazy.isDocumentEdited)

        let existing = document()
        nonisolated(unsafe) let existingDocument = existing
        try await Task.detached { try existingDocument.read(from: url, ofType: type) }.value
        try await waitUntil { existing.model.items.count == 2 }
        XCTAssertEqual(existing.model.items.map(\.id), ids)
        try await settled(existing.model)
        XCTAssertFalse(existing.isDocumentEdited)
    }
}
