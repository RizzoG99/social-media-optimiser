import XCTest
import AppKit
import Combine
import CoreImage
import ImageIO
import UniformTypeIdentifiers
import SocialCore
@testable import SocialFrame

/// Test di model e stato dei menu per i comandi di ritaglio e timbro raggiungibili dal menu
/// Immagine (H-01), il ridimensionamento del ritaglio da tastiera (A-02), il filtro del
/// trascinamento (H-04) e gli annunci VoiceOver (A-03). Non sono XCUITest: non provano la barra
/// dei menu né i tasti nell'app reale (vedi `docs/verifica.md`).
@MainActor
final class MenuToolCommandsTests: XCTestCase {
    private func imageFile(width: Int = 600, height: Int = 400) throws -> URL {
        let url = try writeTestPNG(to: temporaryPNGURL(), width: width, height: height, gray: 120)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    private func loadedModel() async throws -> EditorModel {
        let model = EditorModel()
        model.open(try imageFile())
        for _ in 0..<250 where model.document == nil || model.isLoading { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertNotNil(model.document)
        return model
    }

    /// I menu leggono i valori al giro successivo del run loop.
    private func settle() async throws { try await Task.sleep(for: .milliseconds(30)) }

    func testMenuStateFollowsCropThroughTheProjectTools() async throws {
        let model = try await loadedModel()
        model.setZoom(2)
        let project = SocialFrameProject(model: model)
        let tools = project.tools, menu = project.menu
        XCTAssertFalse(menu.values.cropping)

        project.viewState.tool = .crop
        tools.startCropMode()
        try await settle()
        XCTAssertTrue(menu.values.cropping, "Applica/Annulla ritaglio si attivano dal menu anche senza inspector")
        for _ in 0..<150 where !menu.values.hasCropPreview { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(menu.values.hasCropPreview)

        let before = model.edit
        tools.move(horizontal: -0.1, vertical: 0)
        // Invio arriva dal menu e, con l'inspector aperto, anche dal pulsante predefinito.
        tools.applyCrop()
        tools.applyCrop()
        let applied = model.edit
        XCTAssertNotEqual(applied, before)
        XCTAssertEqual(project.viewState.tool, .composition)
        model.undo()
        XCTAssertEqual(model.edit, before, "Il ritaglio applicato due volte di seguito è un solo passo")
        model.redo()
        XCTAssertEqual(model.edit, applied)
        try await settle()
        XCTAssertFalse(menu.values.cropping)

        // Esc fuori dal ritaglio non cambia strumento.
        project.viewState.tool = .tools
        tools.cancelCrop()
        XCTAssertEqual(project.viewState.tool, .tools)
    }

    /// Il focus dei campi dell'inspector arriva allo stato dei menu, da cui dipendono le scorciatoie
    /// ↩/⎋/⌘⌫ (tolte finché si scrive). Non prova i tasti né `TextFocusReport`: provati a schermo
    /// (`docs/verifica.md`).
    func testTextFieldFocusReachesTheMenuAndPublishesOnlyOnChange() async throws {
        let model = try await loadedModel()
        let project = SocialFrameProject(model: model)
        let tools = project.tools, menu = project.menu
        XCTAssertFalse(menu.values.editingText)
        var publishes = 0
        let counter = menu.objectWillChange.sink { publishes += 1 }
        defer { counter.cancel() }
        let straighten = UUID(), cloneX = UUID()

        tools.setTextFocus(true, field: straighten)
        tools.setTextFocus(true, field: straighten)
        try await settle()
        XCTAssertTrue(menu.values.editingText)
        XCTAssertEqual(publishes, 1, "Lo stesso focus ripetuto non ripubblica i menu")

        // Passando a un altro campo il nuovo può segnalarsi prima che il vecchio perda il focus.
        tools.setTextFocus(true, field: cloneX)
        tools.setTextFocus(false, field: straighten)
        try await settle()
        XCTAssertTrue(menu.values.editingText, "Un campo resta a fuoco: le scorciatoie restano al campo")

        tools.setTextFocus(false, field: cloneX)
        try await settle()
        XCTAssertFalse(menu.values.editingText)
    }

    func testCloneCommandsFromTheMenu() async throws {
        let model = try await loadedModel()
        let viewState = EditorViewState()
        let tools = EditorToolState(model: model, viewState: viewState)
        let menu = EditorMenuState(model: model, tools: tools)

        tools.setCloneMode(true)
        XCTAssertEqual(viewState.tool, .tools, "Il timbro vive nello strumento Strumenti")
        XCTAssertTrue(tools.cloneMode)
        try await settle()
        XCTAssertTrue(menu.values.cloneMode)
        XCTAssertFalse(menu.values.hasCloneSource)

        tools.applyCloneAtTarget()          // prima volta: sceglie la sorgente
        tools.move(horizontal: 0.1, vertical: 0)
        tools.applyCloneAtTarget()          // poi applica un timbro
        try await settle()
        XCTAssertTrue(menu.values.hasCloneSource)
        XCTAssertTrue(menu.values.hasCloneStrokes)

        tools.clearCloneSource()
        try await settle()
        XCTAssertFalse(menu.values.hasCloneSource, "Cambia sorgente del timbro")

        let withStroke = model.edit
        tools.deleteCloneStrokes()
        XCTAssertTrue(model.edit.cloneStrokes.isEmpty)
        model.undo()
        XCTAssertEqual(model.edit, withStroke, "Elimina timbri si annulla in un passo")

        tools.setCloneMode(false)
        XCTAssertEqual(viewState.tool, .tools)
        try await settle()
        XCTAssertFalse(menu.values.cloneMode)
    }

    func testMenuDoesNotPublishForCloneTargetMovesOrRadius() async throws {
        let model = try await loadedModel()
        let tools = EditorToolState(model: model, viewState: EditorViewState())
        tools.setCloneMode(true)
        let menu = EditorMenuState(model: model, tools: tools)
        try await settle()
        var published = 0
        let observation = menu.$values.dropFirst().sink { _ in published += 1 }
        defer { observation.cancel() }
        for _ in 0..<20 { tools.move(horizontal: 0.01, vertical: 0) }
        tools.cloneRadius = 0.05
        try await settle()
        XCTAssertEqual(published, 0, "Frecce e raggio del timbro non ricostruiscono la barra dei menu (ADR-016)")
    }

    func testDestinationGuidesOnlyForFormatsThatHaveThem() async throws {
        let model = try await loadedModel()
        let menu = EditorMenuState(model: model)
        let banner = try XCTUnwrap(Preset.all.first { $0.id == "youtube-banner" })
        let plain = try XCTUnwrap(Preset.all.first { !$0.hasDestinationGuides })
        model.selectPreset(plain)
        try await settle()
        XCTAssertFalse(menu.values.hasDestinationGuides)
        model.selectPreset(banner)
        try await settle()
        XCTAssertTrue(menu.values.hasDestinationGuides)
        XCTAssertTrue(Preset.all.contains { $0.id.hasSuffix("-profile") && $0.hasDestinationGuides })
    }

    func testCropResizeKeepsCenterRatioAndLimits() {
        let rect = CGRect(x: 0.3, y: 0.3, width: 0.4, height: 0.4)
        let larger = CropSelectionGeometry.resized(rect, by: 0.1, minimum: 0.1)
        XCTAssertEqual(larger.width, 0.5, accuracy: 1e-9)
        XCTAssertEqual(larger.height, 0.5, accuracy: 1e-9)
        XCTAssertEqual(larger.midX, rect.midX, accuracy: 1e-9)
        XCTAssertEqual(larger.midY, rect.midY, accuracy: 1e-9)

        let smallest = CropSelectionGeometry.resized(rect, by: -1, minimum: 0.2)
        XCTAssertEqual(smallest.width, 0.2, accuracy: 1e-9, "Mai sotto il lato minimo")

        let whole = CropSelectionGeometry.resized(rect, by: 5, minimum: 0.1)
        XCTAssertEqual(whole, CGRect(x: 0, y: 0, width: 1, height: 1), "Mai oltre il contesto")

        // Vicino a un bordo la selezione cresce spostandosi dentro il contesto.
        let corner = CGRect(x: 0, y: 0, width: 0.4, height: 0.4)
        let grown = CropSelectionGeometry.resized(corner, by: 0.1, minimum: 0.1)
        XCTAssertEqual(grown.width, 0.5, accuracy: 1e-9)
        XCTAssertEqual(grown.minX, 0, accuracy: 1e-9)
        XCTAssertEqual(grown.minY, 0, accuracy: 1e-9)

        // Rapporto diverso da 1 (contesto non quadrato): resta quello di partenza.
        let wide = CGRect(x: 0.2, y: 0.25, width: 0.6, height: 0.3)
        let shrunk = CropSelectionGeometry.resized(wide, by: -0.2, minimum: 0.1)
        XCTAssertEqual(shrunk.height / shrunk.width, 0.5, accuracy: 1e-9)
        XCTAssertEqual(shrunk.width, 0.4, accuracy: 1e-9)
    }

    func testCropHandlesHaveDistinctNames() {
        let names = (0..<8).map(CropOverlay.handleName)
        XCTAssertEqual(Set(names).count, 8)
    }

    func testDropAcceptsImagesFoldersAndProjectsOnly() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let image = try imageFile()
        let text = folder.appendingPathComponent("note.txt")
        try Data("x".utf8).write(to: text)
        let jpeg = URL(fileURLWithPath: "/tmp/non-esiste.jpg")
        let project = URL(fileURLWithPath: "/tmp/Lavoro." + ProjectFile.fileExtension)
        let remote = try XCTUnwrap(URL(string: "https://example.com/foto.jpg"))
        XCTAssertEqual(OpenRouting.droppable([image, text, folder, jpeg, project, remote]), [image, folder, jpeg, project])
        XCTAssertTrue(OpenRouting.droppable([text, remote]).isEmpty, "Nessun file adatto: il rilascio si rifiuta")
    }

    func testImportOutcomeIsAnnouncedButNotProgress() async throws {
        let model = EditorModel()
        var announcements: [String] = []
        model.announce = { announcements.append($0) }
        model.open([try imageFile(), try imageFile(width: 300, height: 300)])
        for _ in 0..<300 where model.items.count < 2 || model.isImporting || model.isLoading {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertEqual(announcements, [L10n.format("Foto nel progetto: %d · aggiunte: %d", 2, 2)])
    }

    func testAutoLevelOutcomeIsAnnounced() async throws {
        let model = EditorModel(estimateLevel: { _, _, _ in .init(straightenDegrees: -3, confidence: 0.9) })
        var announcements: [String] = []
        model.announce = { announcements.append($0) }
        let cg = CIContext().createCGImage(CIImage(color: .white), from: CGRect(x: 0, y: 0, width: 20, height: 20))!
        let data = NSMutableData()
        let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, cg, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        model.document = try ImageDocument(data: data as Data)
        model.autoLevel()
        for _ in 0..<150 where model.isAutoLeveling { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(announcements, [L10n.format("Livellamento applicato: %.1f°. Puoi annullare con ⌘Z.", -3.0)],
                       "Solo l'esito, non \"Analisi dell’orizzonte…\"")
    }
}
