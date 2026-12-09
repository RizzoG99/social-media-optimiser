import XCTest
import AppKit
import os
import SocialCore
@testable import SocialFrame

/// Documento `SocialFrameProject` senza finestre (#43): lettura, scrittura e stato modificato
/// con l'`NSDocument` reale. Test del documento e del model, non XCUITest: salvataggio
/// automatico a tempo, Versioni e dialoghi si verificano solo sull'app reale.
@MainActor
final class ProjectDocumentTests: XCTestCase {
    private var folder: URL!
    private var documents: [SocialFrameProject] = []
    private let type = SocialFrameProject.typeIdentifier

    override func setUp() async throws {
        _ = NSApplication.shared
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("project-document-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        documents.forEach { $0.close() }
        documents = []
        try? FileManager.default.removeItem(at: folder)
    }

    // MARK: - Strumenti

    @discardableResult
    private func sample(_ name: String) throws -> URL {
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 40, pixelsHigh: 30,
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
        try await Task.sleep(for: .milliseconds(50))
    }

    private func projectURL(_ name: String = "Progetto") -> URL {
        folder.appendingPathComponent("Progetti", isDirectory: true).appendingPathComponent(name + ".socialframe")
    }

    /// Documento già salvato con nome in una cartella temporanea, prima di ogni modifica: il
    /// salvataggio automatico scrive lì e mai in `~/Library/Autosave Information`.
    private func makeDocument(at url: URL? = nil) async throws -> SocialFrameProject {
        let url = url ?? projectURL()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let document = SocialFrameProject(model: EditorModel())
        documents.append(document)
        let error = await save(document, to: url, .saveAsOperation)
        XCTAssertNil(error)
        XCTAssertEqual(document.fileURL, url)
        return document
    }

    /// Documento con due foto, alcune modifiche e una valutazione.
    private func editedDocument() async throws -> SocialFrameProject {
        let document = try await makeDocument()
        let model = document.model
        model.open(try ["a.png", "b.png"].map { try sample($0) })
        try await settled(model)
        model.rotate()
        model.setRating(.liked)
        model.select(model.items[1].id)
        try await settled(model)
        model.setStraighten(3)
        model.jpegQuality = 0.8
        try await settled(model)
        return document
    }

    private func save(_ document: SocialFrameProject, to url: URL, _ operation: NSDocument.SaveOperationType) async -> Error? {
        await withCheckedContinuation { continuation in
            document.save(to: url, ofType: type, for: operation) { continuation.resume(returning: $0) }
        }
    }

    private func reopen(_ url: URL) throws -> SocialFrameProject {
        let document = try SocialFrameProject(contentsOf: url, ofType: type)
        documents.append(document)
        return document
    }

    /// Fotografia senza miniature (la miniatura della foto attiva si rifà dopo la decodifica).
    private func comparable(_ snapshot: ProjectSnapshot) -> ProjectSnapshot {
        var snapshot = snapshot
        for index in snapshot.photos.indices { snapshot.photos[index].thumbnailJPEG = nil }
        return snapshot
    }

    private func description(at url: URL) throws -> ProjectFile {
        try ProjectFile.decode(Data(contentsOf: url.appendingPathComponent(ProjectFile.descriptionName)))
    }

    /// Modifiche dall'ultima apertura o dall'ultimo Salva secondo AppKit: da questo conteggio
    /// dipende "— Modificato" nel titolo di un documento con salvataggio automatico sul posto.
    /// Non c'è un'API pubblica: si legge la variabile privata `_differenceDueToExplicitChanges`
    /// (macOS 27.2, una struttura di due interi a 64 bit, il conteggio nel secondo). Solo nei
    /// test; se AppKit la cambia il test si salta e il controllo torna a schermo (T-65).
    private func titleChanges(_ document: NSDocument) throws -> Int {
        guard let value = document.value(forKey: "_differenceDueToExplicitChanges") as? NSValue else {
            throw XCTSkip("Conteggio di AppKit per il titolo non leggibile su questo sistema")
        }
        var size = 0
        NSGetSizeAndAlignment(value.objCType, &size, nil)
        guard size == 16 else { throw XCTSkip("Conteggio di AppKit per il titolo con una forma diversa (\(size) byte)") }
        var pair: (Int64, Int64) = (0, 0)
        withUnsafeMutableBytes(of: &pair) { value.getValue($0.baseAddress!, size: 16) }
        return Int(pair.1)
    }

    /// Il titolo è pulito e la copia del documento coincide con il conteggio di AppKit.
    private func assertTitle(_ document: SocialFrameProject, edited: Bool, _ message: String,
                             file: StaticString = #filePath, line: UInt = #line) throws {
        let changes = try titleChanges(document)
        XCTAssertEqual(changes != 0, edited, "Titolo: " + message, file: file, line: line)
        XCTAssertEqual(document.explicitChanges, changes, "Copia del conteggio: " + message, file: file, line: line)
    }

    // MARK: - Andata e ritorno

    func testSaveAndReopenRestoreTheProject() async throws {
        let document = try await editedDocument()
        XCTAssertTrue(document.isDocumentEdited)
        let saved = document.model.projectSnapshot()
        let url = try XCTUnwrap(document.fileURL)

        let error = await save(document, to: url, .saveOperation)
        XCTAssertNil(error)
        XCTAssertFalse(document.isDocumentEdited, "Tutto salvato")

        // Solo JSON e miniature; il percorso relativo parte dalla cartella del progetto, non
        // dalla cartella temporanea della scrittura sicura.
        let contents = try FileManager.default.contentsOfDirectory(atPath: url.path)
        XCTAssertEqual(Set(contents), [ProjectFile.descriptionName, ProjectFile.thumbnailsName])
        XCTAssertEqual(try description(at: url).photos.map(\.source.relativePath), ["../a.png", "../b.png"])

        let reopened = try reopen(url)
        XCTAssertFalse(reopened.isDocumentEdited, "Aprire un progetto non è una modifica")
        XCTAssertEqual(comparable(reopened.model.projectSnapshot()), comparable(saved))
        XCTAssertEqual(reopened.model.items.map(\.rating), [.liked, .none])
        XCTAssertEqual(reopened.model.selectedItemID, saved.activePhotoID)
        XCTAssertFalse(reopened.model.canUndo)
        try await settled(reopened.model)
        XCTAssertFalse(reopened.isDocumentEdited)
    }

    // MARK: - Errori

    func testWriteErrorLeavesThePreviousPackageReadable() async throws {
        let document = try await editedDocument()
        let url = try XCTUnwrap(document.fileURL)
        let first = await save(document, to: url, .saveOperation)
        XCTAssertNil(first)
        let before = try Data(contentsOf: url.appendingPathComponent(ProjectFile.descriptionName))

        document.model.png = true
        XCTAssertTrue(document.isDocumentEdited)
        document.packageWriter = { package, target, original in
            // Scrive in parte, poi fallisce: come un disco pieno.
            try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
            try Data("{".utf8).write(to: target.appendingPathComponent(ProjectFile.descriptionName))
            throw CocoaError(.fileWriteOutOfSpace)
        }
        let error = await save(document, to: url, .saveOperation)
        XCTAssertEqual((error as? CocoaError)?.code, .fileWriteOutOfSpace)
        XCTAssertTrue(document.isDocumentEdited, "La modifica resta da salvare")
        XCTAssertEqual(try Data(contentsOf: url.appendingPathComponent(ProjectFile.descriptionName)), before,
                       "Il pacchetto precedente non si tocca")
        XCTAssertFalse(try reopen(url).model.png)

        document.packageWriter = SocialFrameProject.systemWriter
        let retry = await save(document, to: url, .saveOperation)
        XCTAssertNil(retry)
        XCTAssertTrue(try reopen(url).model.png)
    }

    func testFutureVersionAndCorruptJSONAreRejectedWithoutTouchingTheFile() throws {
        let cases: [(String, Data, ProjectFileError)] = [
            ("futuro", Data(#"{"formatVersion": 2, "photos": []}"#.utf8), .newerVersion(2)),
            ("corrotto", Data(#"{"formatVersion": 1, "photos": ["#.utf8), .damaged)
        ]
        for (name, json, expected) in cases {
            let url = folder.appendingPathComponent(name + ".socialframe")
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            let file = url.appendingPathComponent(ProjectFile.descriptionName)
            try json.write(to: file)
            let date = try FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate] as? Date

            XCTAssertThrowsError(try SocialFrameProject(contentsOf: url, ofType: type), name) { error in
                XCTAssertEqual(error as? ProjectFileError, expected, name)
                XCTAssertEqual(error.localizedDescription, expected.errorDescription, "Messaggio localizzato di #36")
            }
            XCTAssertEqual(try Data(contentsOf: file), json, name)
            XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate] as? Date, date, name)
            XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: url.path), [ProjectFile.descriptionName], name)
        }
    }

    // MARK: - Fotografia in ogni percorso di scrittura

    /// Una modifica arrivata mentre il pacchetto si scrive non entra in quella scrittura e resta
    /// da salvare: il contatore di `NSDocument` lo sa, nessun booleano azzerato alla fine.
    func testChangeDuringASlowWriteStaysUnsaved() async throws {
        let document = try await makeDocument()
        let url = try XCTUnwrap(document.fileURL)
        document.model.jpegQuality = 0.8
        XCTAssertTrue(document.isDocumentEdited)

        let release = DispatchSemaphore(value: 0)
        let writerThreads = OSAllocatedUnfairLock(initialState: [Bool]())
        document.packageWriter = { package, target, original in
            writerThreads.withLock { $0.append(Thread.isMainThread) }
            release.wait()
            try SocialFrameProject.systemWriter(package, target, original)
        }
        let saving = Task { await save(document, to: url, .saveOperation) }
        // L'interfaccia è già sbloccata: il MainActor accetta modifiche durante la scrittura.
        try await waitUntil { !writerThreads.withLock { $0 }.isEmpty }
        document.model.png = true
        release.signal()
        let error = await saving.value
        XCTAssertNil(error)
        XCTAssertEqual(writerThreads.withLock { $0 }, [false], "Scrittura fuori dal main thread")

        XCTAssertTrue(document.isDocumentEdited, "La modifica arrivata durante la scrittura resta da salvare")
        XCTAssertEqual(try description(at: url).settings.jpegQuality, 0.8)
        XCTAssertEqual(try description(at: url).settings.exportFormat, "jpeg", "Fotografia presa prima della modifica")

        document.packageWriter = SocialFrameProject.systemWriter
        let second = await save(document, to: url, .saveOperation)
        XCTAssertNil(second)
        XCTAssertFalse(document.isDocumentEdited)
        XCTAssertEqual(try description(at: url).settings.exportFormat, "png")
    }

    /// Salva con nome, salvataggio automatico e le scritture sincrone sul MainActor (Duplica e
    /// versioni passano da `writeSafely` senza `save(to:)`) scrivono lo stato corrente, mai la
    /// fotografia di un salvataggio precedente.
    func testEveryWritePathUsesTheCurrentState() async throws {
        let document = try await makeDocument()
        document.model.jpegQuality = 0.7
        let saved = await save(document, to: try XCTUnwrap(document.fileURL), .saveOperation)
        XCTAssertNil(saved)

        // Scrittura sincrona come Duplica: niente `canAsynchronouslyWrite`, fotografia nuova.
        document.model.gridOpacity = 0.3
        let duplicate = folder.appendingPathComponent("Duplicato.socialframe")
        try document.writeSafely(to: duplicate, ofType: type, for: .autosaveElsewhereOperation)
        XCTAssertEqual(try description(at: duplicate).settings.gridOpacity, 0.3)
        XCTAssertEqual(try description(at: duplicate).settings.jpegQuality, 0.7)

        // Salva con nome in un'altra cartella: stato corrente e percorso relativo dalla nuova cartella.
        document.model.open([try sample("c.png")])
        try await settled(document.model)
        document.model.showDestinationGuides = false
        let other = folder.appendingPathComponent("Altrove", isDirectory: true).appendingPathComponent("Copia.socialframe")
        try FileManager.default.createDirectory(at: other.deletingLastPathComponent(), withIntermediateDirectories: true)
        let savedAs = await save(document, to: other, .saveAsOperation)
        XCTAssertNil(savedAs)
        XCTAssertEqual(document.fileURL, other)
        let written = try description(at: other)
        XCTAssertFalse(written.settings.destinationGuides)
        XCTAssertEqual(written.photos.map(\.source.relativePath), ["../c.png"])

        // Salvataggio automatico sul posto.
        document.model.gridOpacity = 0.9
        let autosaved = await save(document, to: other, .autosaveInPlaceOperation)
        XCTAssertNil(autosaved)
        XCTAssertEqual(try description(at: other).settings.gridOpacity, 0.9)
    }

    /// C-11: una scrittura sincrona in un'altra cartella (Duplica, che scrive il duplicato nella
    /// cartella dei salvataggi automatici) calcola il percorso relativo dalla propria
    /// destinazione, non dal file del progetto di partenza: il duplicato letto da lì ritrova gli
    /// originali anche dal percorso relativo.
    func testSynchronousWriteElsewhereComputesTheRelativePathFromItsDestination() async throws {
        let document = try await makeDocument()
        document.model.open([try sample("a.png")])
        try await settled(document.model)
        let duplicate = folder.appendingPathComponent("Altrove/Annidata", isDirectory: true)
            .appendingPathComponent("Duplicato.socialframe")
        try FileManager.default.createDirectory(at: duplicate.deletingLastPathComponent(), withIntermediateDirectories: true)
        try document.writeSafely(to: duplicate, ofType: type, for: .autosaveElsewhereOperation)
        let written = try description(at: duplicate)
        XCTAssertEqual(written.photos.map(\.source.relativePath), ["../../a.png"])
        XCTAssertEqual(written.photos.first?.source.locations(projectURL: duplicate).relative?.path,
                       folder.appendingPathComponent("a.png").standardizedFileURL.path)
        XCTAssertEqual(document.fileURL?.standardizedFileURL.path, projectURL().standardizedFileURL.path,
                       "Il progetto di partenza non cambia file")
        // Il file del progetto continua a calcolarlo dalla propria cartella.
        try document.writeSafely(to: projectURL(), ofType: type, for: .saveOperation)
        XCTAssertEqual(try description(at: projectURL()).photos.map(\.source.relativePath), ["../a.png"])
    }

    /// Fuori dal main thread la scrittura usa solo la fotografia appena presa e la consuma:
    /// senza, fallisce invece di riscrivere uno stato vecchio.
    func testBackgroundWriteWithoutAFreshSnapshotFails() async throws {
        let document = try await makeDocument()
        document.model.jpegQuality = 0.65
        let saved = await save(document, to: try XCTUnwrap(document.fileURL), .saveOperation)
        XCTAssertNil(saved)

        let target = folder.appendingPathComponent("Fuori.socialframe")
        let result = await Task.detached { [type] in
            Result { try document.write(to: target, ofType: type, for: .saveToOperation, originalContentsURL: nil) }
        }.value
        XCTAssertThrowsError(try result.get())
        XCTAssertFalse(FileManager.default.fileExists(atPath: target.path))
    }

    // MARK: - Registrazione del tipo

    /// `Resources/Info.plist`, usato così com'è da `build-app.sh` e dal progetto Xcode, dichiara
    /// il tipo esportato e la classe che `NSDocumentController` cerca per nome Objective-C. Che i
    /// due bundle costruiti la trovino si controlla sui bundle (`docs/verifica.md`).
    func testInfoPlistDeclaresTheProjectTypeAndDocumentClass() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let info = try XCTUnwrap(NSDictionary(contentsOf: root.appendingPathComponent("Resources/Info.plist")) as? [String: Any])

        let documentTypes = try XCTUnwrap(info["CFBundleDocumentTypes"] as? [[String: Any]])
        let project = try XCTUnwrap(documentTypes.first { ($0["LSItemContentTypes"] as? [String]) == [type] })
        XCTAssertEqual(project["CFBundleTypeRole"] as? String, "Editor")
        XCTAssertEqual(project["LSTypeIsPackage"] as? Bool, true)
        let className = try XCTUnwrap(project["NSDocumentClass"] as? String)
        XCTAssertTrue(NSClassFromString(className) === SocialFrameProject.self, "Nome Objective-C esplicito della classe")

        let exported = try XCTUnwrap(info["UTExportedTypeDeclarations"] as? [[String: Any]])
        let declaration = try XCTUnwrap(exported.first { $0["UTTypeIdentifier"] as? String == type })
        XCTAssertTrue((declaration["UTTypeConformsTo"] as? [String] ?? []).contains("com.apple.package"))
        let tags = try XCTUnwrap(declaration["UTTypeTagSpecification"] as? [String: Any])
        XCTAssertEqual(tags["public.filename-extension"] as? [String], [ProjectFile.fileExtension])
    }

    // MARK: - Stato modificato

    /// `updateChangeCount` arriva da una modifica salvabile, non dal pan in corso né dal filtro.
    func testChangeCountFollowsPersistentChangesOnly() async throws {
        let document = try await makeDocument()
        let model = document.model
        model.open([try sample("a.png")])
        try await settled(model)
        model.setZoom(2)
        try await settled(model)
        let saved = await save(document, to: try XCTUnwrap(document.fileURL), .saveOperation)
        XCTAssertNil(saved)
        XCTAssertFalse(document.isDocumentEdited)

        model.filmstripFilter = .liked
        model.filmstripFilter = .all
        XCTAssertFalse(document.isDocumentEdited, "Il filtro non si salva")

        model.beginInteraction(); model.checkpoint(); model.clearCloneStrokes()
        let origin = model.edit
        for step in 1...5 { model.pan(from: origin, translationX: 0.01 * Double(step), translationY: 0) }
        XCTAssertNotEqual(model.edit, origin)
        XCTAssertFalse(document.isDocumentEdited, "Pan in corso")
        model.endInteraction()
        XCTAssertTrue(document.isDocumentEdited, "Fine del gesto con un risultato diverso")
    }

    // MARK: - Annulla fino allo stato salvato (#41)

    /// Collaudo di #38: Ruota 90° e Annulla su un progetto appena salvato lasciavano "Modificato".
    /// Annullare o ripristinare fino al contenuto del file toglie lo stato modificato; salvare
    /// sposta il riferimento.
    func testUndoAndRedoToTheSavedStateFollowTheFile() async throws {
        let document = try await makeDocument()
        let model = document.model
        model.open([try sample("a.png")])
        try await settled(model)
        let url = try XCTUnwrap(document.fileURL)
        let first = await save(document, to: url, .saveOperation)
        XCTAssertNil(first)
        XCTAssertFalse(document.isDocumentEdited)

        model.rotate()
        XCTAssertTrue(document.isDocumentEdited)
        model.undo()
        XCTAssertFalse(document.isDocumentEdited, "Tornato al contenuto del file")
        model.redo()
        XCTAssertTrue(document.isDocumentEdited)

        // Salvare con la rotazione sposta il riferimento: ora è Annulla a creare una differenza.
        let second = await save(document, to: url, .saveOperation)
        XCTAssertNil(second)
        XCTAssertFalse(document.isDocumentEdited)
        model.undo()
        XCTAssertTrue(document.isDocumentEdited, "Diverso dal file appena salvato")
        model.redo()
        XCTAssertFalse(document.isDocumentEdited, "Ripristina fino al contenuto salvato")
        XCTAssertEqual(try description(at: url).photos.first?.edit.quarterTurns, 1)

        // Ciò che non va nel progetto non cambia nulla, neanche dopo un ritorno allo stato salvato.
        model.filmstripFilter = .liked
        model.filmstripFilter = .all
        XCTAssertFalse(document.isDocumentEdited)
    }

    /// Lo stesso dopo la riapertura: il riferimento è il pacchetto letto.
    func testUndoAfterReopeningReturnsToTheFile() async throws {
        let document = try await editedDocument()
        let url = try XCTUnwrap(document.fileURL)
        let saved = await save(document, to: url, .saveOperation)
        XCTAssertNil(saved)

        let reopened = try reopen(url)
        let model = reopened.model
        try await settled(model)
        XCTAssertFalse(reopened.isDocumentEdited)
        model.setZoom(1.5)
        XCTAssertTrue(reopened.isDocumentEdited)
        model.undo()
        XCTAssertFalse(reopened.isDocumentEdited)
    }

    /// Con più foto la cronologia è per foto (ADR-014): il progetto torna non modificato solo
    /// quando tutte le foto, la foto attiva e le impostazioni coincidono con il file.
    func testUndoWithSeveralPhotosClearsOnlyWhenEverythingMatches() async throws {
        let document = try await makeDocument()
        let model = document.model
        model.open(try ["a.png", "b.png"].map { try sample($0) })
        try await settled(model)
        model.select(model.items[0].id)
        try await settled(model)
        let first = await save(document, to: try XCTUnwrap(document.fileURL), .saveOperation)
        XCTAssertNil(first)
        XCTAssertFalse(document.isDocumentEdited)

        model.rotate()
        model.select(model.items[1].id)
        try await settled(model)
        model.setStraighten(4)
        model.undo()
        XCTAssertTrue(document.isDocumentEdited, "La prima foto è ancora ruotata e la foto attiva è un'altra")
        model.select(model.items[0].id)
        try await settled(model)
        XCTAssertTrue(document.isDocumentEdited, "Rotazione ancora presente")
        model.undo()
        XCTAssertFalse(document.isDocumentEdited, "Foto, foto attiva e impostazioni come nel file")
    }

    /// Collaudo di #41: foto aperte da una cartella raggiunta tramite un collegamento simbolico
    /// (come `/tmp` → `/private/tmp`), primo salvataggio con nome di un "Senza titolo", Ruota e
    /// Annulla. Poi un originale rinominato e uno spostato, la riapertura: la ricerca li ritrova
    /// dal segnalibro e aggiorna da sola percorso e identità, che non sono una modifica. Prima
    /// della correzione quel riferimento aggiornato lasciava "Modificato" dopo ogni Annulla.
    func testUndoAfterFirstSaveOfAnUntitledProjectAndAfterReopeningThroughASymlink() async throws {
        let real = folder.appendingPathComponent("Reale", isDirectory: true)
        try FileManager.default.createDirectory(at: real, withIntermediateDirectories: true)
        let link = folder.appendingPathComponent("Collegamento", isDirectory: true)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
        let photos = try ["uno.png", "due.png", "tre.png"].map { name -> URL in
            let url = try sample(name)
            try FileManager.default.moveItem(at: url, to: real.appendingPathComponent(name))
            return link.appendingPathComponent(name)
        }

        let document = SocialFrameProject(model: EditorModel())
        documents.append(document)
        let model = document.model
        model.open(photos)
        try await settled(model)
        model.rotate()
        model.select(model.items[1].id)
        try await settled(model)
        model.setRating(.liked)
        model.select(model.items[2].id)
        try await settled(model)
        XCTAssertTrue(document.isDocumentEdited)

        let url = projectURL("Collaudo")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let named = await save(document, to: url, .saveAsOperation)
        XCTAssertNil(named)
        XCTAssertEqual(document.fileURL, url)
        XCTAssertFalse(document.isDocumentEdited)

        model.rotate()
        XCTAssertTrue(document.isDocumentEdited)
        model.undo()
        XCTAssertFalse(document.isDocumentEdited, "Primo salvataggio con nome di un Senza titolo")

        // Originali rinominato e spostato dopo il salvataggio (passi di T-55 del collaudo).
        let elsewhere = folder.appendingPathComponent("Altrove", isDirectory: true)
        try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: real.appendingPathComponent("due.png"),
                                         to: real.appendingPathComponent("due-rinominata.png"))
        try FileManager.default.moveItem(at: real.appendingPathComponent("tre.png"),
                                         to: elsewhere.appendingPathComponent("tre.png"))
        document.close()

        let reopened = try reopen(url)
        let again = reopened.model
        try await settled(again)
        try await waitUntil {
            again.items.allSatisfy(\.availability.isAvailable)
                && again.items.map(\.url.lastPathComponent).contains("due-rinominata.png")
        }
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertNotEqual(again.items.map(\.url), photos, "Ritrovati dal segnalibro con un percorso nuovo")
        XCTAssertFalse(reopened.isDocumentEdited, "Il riferimento aggiornato non è una modifica")
        again.rotate()
        XCTAssertTrue(reopened.isDocumentEdited)
        again.undo()
        XCTAssertFalse(reopened.isDocumentEdited, "Dopo la riapertura e la ricerca degli originali")
    }

    /// Collaudo a schermo di #41: dal menu il salvataggio automatico sul posto parte circa 100 ms
    /// dopo Ruota e scrive la rotazione prima di Annulla. Il documento risultava non modificato,
    /// ma "— Modificato" restava nel titolo, perché Annulla arrivava ad AppKit come una modifica
    /// nuova. Ora Annulla fino all'ultimo salvataggio pulisce il titolo e lascia da scrivere lo
    /// stato annullato; il salvataggio automatico successivo lo scrive.
    func testUndoAfterAnAutosaveOfTheChangeCleansTheTitleAndRewritesTheFile() async throws {
        let document = try await makeDocument()
        let model = document.model
        model.open([try sample("a.png")])
        try await settled(model)
        let url = try XCTUnwrap(document.fileURL)
        let saved = await save(document, to: url, .saveOperation)
        XCTAssertNil(saved)
        try assertTitle(document, edited: false, "appena salvato")

        for round in 1...2 {
            model.rotate()
            let autosaved = await save(document, to: url, .autosaveInPlaceOperation)
            XCTAssertNil(autosaved)
            XCTAssertEqual(try description(at: url).photos.first?.edit.quarterTurns, 1, "Rotazione scritta (\(round))")
            XCTAssertFalse(document.isDocumentEdited)
            try assertTitle(document, edited: true, "rotazione scritta in automatico (\(round))")

            model.undo()
            try assertTitle(document, edited: false, "Annulla fino all'ultimo salvataggio (\(round))")
            XCTAssertTrue(document.isDocumentEdited, "Il file contiene ancora la rotazione (\(round))")
            let rewritten = await save(document, to: url, .autosaveInPlaceOperation)
            XCTAssertNil(rewritten)
            XCTAssertEqual(try description(at: url).photos.first?.edit.quarterTurns, 0, "Stato annullato scritto (\(round))")
            XCTAssertFalse(document.isDocumentEdited)
            try assertTitle(document, edited: false, "dopo la riscrittura (\(round))")
        }

        // Due modifiche scritte in automatico una per una, poi due Annulla.
        model.rotate()
        _ = await save(document, to: url, .autosaveInPlaceOperation)
        model.setStraighten(3)
        _ = await save(document, to: url, .autosaveInPlaceOperation)
        model.undo()
        try assertTitle(document, edited: true, "resta la rotazione")
        model.undo()
        try assertTitle(document, edited: false, "tornato all'ultimo salvataggio")
        XCTAssertTrue(document.isDocumentEdited)

        // Ripristina dopo il salvataggio automatico dello stato annullato rimette "Modificato".
        _ = await save(document, to: url, .autosaveInPlaceOperation)
        model.redo()
        try assertTitle(document, edited: true, "Ripristina")
    }

    /// Ciò che il salvataggio automatico ha scritto non è l'ultimo salvataggio: tornare al file
    /// senza tornare all'ultimo Salva lascia "— Modificato", e Ripristina a › Ultimo salvataggio
    /// resta disponibile.
    func testReturningToTheAutosavedFileKeepsTheTitleEdited() async throws {
        let document = try await makeDocument()
        let model = document.model
        model.open(try ["a.png", "b.png"].map { try sample($0) })
        try await settled(model)
        model.select(model.items[0].id)
        try await settled(model)
        let url = try XCTUnwrap(document.fileURL)
        _ = await save(document, to: url, .saveOperation)

        model.rotate()
        _ = await save(document, to: url, .autosaveInPlaceOperation)
        model.setRating(.liked)
        model.setRating(.none)
        try assertTitle(document, edited: true, "valutazione messa e tolta dopo il salvataggio automatico")

        // Foto attiva cambiata e rimessa, poi Annulla: pulito solo quando tutto coincide.
        model.select(model.items[1].id)
        try await settled(model)
        try assertTitle(document, edited: true, "altra foto attiva e rotazione")
        model.select(model.items[0].id)
        try await settled(model)
        try assertTitle(document, edited: true, "rotazione ancora presente")
        model.undo()
        try assertTitle(document, edited: false, "foto, foto attiva e valutazione come all'ultimo salvataggio")
        _ = await save(document, to: url, .autosaveInPlaceOperation)
        XCTAssertFalse(document.isDocumentEdited)
        try assertTitle(document, edited: false, "dopo la riscrittura")
    }

    /// Un volume rinominato aggiorna da solo percorso e identità delle sue foto: non è una
    /// modifica, e Annulla fino allo stato salvato toglie ancora "Modificato".
    func testVolumeRenameIsNotAChangeAndUndoStillReturnsToTheFile() async throws {
        let document = try await makeDocument()
        let model = document.model
        model.open([try sample("a.png")])
        try await settled(model)
        let saved = await save(document, to: try XCTUnwrap(document.fileURL), .saveOperation)
        XCTAssertNil(saved)
        let volume = try XCTUnwrap(model.items.first?.origin?.volumeURL)

        model.volumeDidRename(from: volume, to: URL(fileURLWithPath: "/Volumes/Rinominato", isDirectory: true))
        XCTAssertEqual(model.items.first?.origin?.volumeName, "Rinominato")
        XCTAssertFalse(document.isDocumentEdited, "Il nuovo nome del volume si scrive con il prossimo salvataggio")
        model.rotate()
        XCTAssertTrue(document.isDocumentEdited)
        model.undo()
        XCTAssertFalse(document.isDocumentEdited, "Tornato al file, a parte il riferimento aggiornato dall'app")
    }

    /// Annullare mentre il salvataggio automatico scrive lo stato modificato: alla fine della
    /// scrittura il file contiene la rotazione, il model no, quindi il progetto resta da salvare.
    func testUndoDuringAWriteOfTheEditedStateStaysUnsaved() async throws {
        let document = try await makeDocument()
        let model = document.model
        model.open([try sample("a.png")])
        try await settled(model)
        let url = try XCTUnwrap(document.fileURL)
        let first = await save(document, to: url, .saveOperation)
        XCTAssertNil(first)

        model.rotate()
        let release = DispatchSemaphore(value: 0)
        let started = OSAllocatedUnfairLock(initialState: false)
        document.packageWriter = { package, target, original in
            started.withLock { $0 = true }
            release.wait()
            try SocialFrameProject.systemWriter(package, target, original)
        }
        let saving = Task { await save(document, to: url, .autosaveInPlaceOperation) }
        try await waitUntil { started.withLock { $0 } }
        model.undo()
        XCTAssertFalse(document.isDocumentEdited, "Uguale al file, finché la scrittura non finisce")
        release.signal()
        let error = await saving.value
        XCTAssertNil(error)
        XCTAssertEqual(try description(at: url).photos.first?.edit.quarterTurns, 1, "Scritta la rotazione")
        XCTAssertTrue(document.isDocumentEdited, "Il model senza rotazione resta da salvare")

        document.packageWriter = SocialFrameProject.systemWriter
        let second = await save(document, to: url, .saveOperation)
        XCTAssertNil(second)
        XCTAssertFalse(document.isDocumentEdited)
        XCTAssertEqual(try description(at: url).photos.first?.edit.quarterTurns, 0)
    }
}
