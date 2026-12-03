import XCTest
import AppKit
import ImageIO
import UniformTypeIdentifiers
import SocialCore
@testable import SocialFrame

/// Mostra originale (#15): stato di presentazione che non tocca modifica, cronologia, stato
/// della foto né export, e un originale che ignora ogni modifica. Test del model, non
/// XCUITest: il collaudo nell'app reale è in `docs/verifica.md`.
@MainActor
final class ShowOriginalTests: XCTestCase {
    /// Metà sinistra rossa, metà destra blu.
    private func fixture(width: Int, height: Int) throws -> URL {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width / 2, height: height))
        context.setFillColor(red: 0, green: 0, blue: 1, alpha: 1)
        context.fill(CGRect(x: width / 2, y: 0, width: width - width / 2, height: height))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
        let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, context.makeImage()!, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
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

    private func loaded(_ urls: [URL]) async throws -> EditorModel {
        let model = EditorModel()
        model.open(urls)
        try await waitUntil {
            model.items.count == urls.count && !model.isImporting && !model.isLoading && model.preview != nil && !model.isRendering
        }
        return model
    }

    /// Ogni tipo di modifica: formato 4:5, zoom, livella, quarto di giro e un timbro.
    private func applyEdits(_ model: EditorModel) {
        model.selectPreset(Preset.all.first { $0.id == "instagram-portrait" }!)
        model.setZoom(2)
        model.setStraighten(10)
        model.rotate()
        model.addClone(source: CGPoint(x: 0.2, y: 0.5), target: CGPoint(x: 0.8, y: 0.5), radius: 0.05)
    }

    private func export(_ model: EditorModel) async throws -> Data {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        model.export(to: url)
        try await waitUntil { !model.isExporting }
        return try Data(contentsOf: url)
    }

    private func pixel(_ image: NSImage, x: Int, y: Int) -> (r: UInt8, b: UInt8) {
        let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil)!
        let context = CGContext(data: nil, width: cg.width, height: cg.height, bitsPerComponent: 8, bytesPerRow: cg.width * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        let p = context.data!.bindMemory(to: UInt8.self, capacity: cg.width * cg.height * 4)
        let o = y * cg.width * 4 + x * 4
        return (p[o], p[o + 2])
    }

    func testShowingOriginalLeavesEditHistoryStatusAndExportUnchanged() async throws {
        let model = try await loaded([try fixture(width: 400, height: 300)])
        let viewState = EditorViewState()
        applyEdits(model)
        model.png = true
        try await waitUntil { !model.isRendering }
        let before = try await export(model)
        let edit = model.edit, preset = model.preset
        let canUndo = model.canUndo, canRedo = model.canRedo
        let status = model.photoStatus(of: model.items[0]), unexported = model.hasUnexportedChanges
        XCTAssertEqual(status, .exported)

        viewState.showsOriginal = true
        model.prepareOriginalPreview()
        try await waitUntil { model.originalPreview != nil }
        viewState.showsOriginal = false

        XCTAssertEqual(model.edit, edit)
        XCTAssertEqual(model.preset, preset)
        XCTAssertEqual(model.canUndo, canUndo)
        XCTAssertEqual(model.canRedo, canRedo)
        XCTAssertEqual(model.photoStatus(of: model.items[0]), status, "Vedere l'originale non rende la foto modificata")
        XCTAssertEqual(model.hasUnexportedChanges, unexported)
        let after = try await export(model)
        XCTAssertEqual(after, before, "L'export non deve cambiare dopo aver visto l'originale")
    }

    func testOriginalIgnoresEveryEditAndKeepsItsOwnAspect() async throws {
        let model = try await loaded([try fixture(width: 400, height: 300)])
        applyEdits(model)
        try await waitUntil { !model.isRendering }
        let edited = try XCTUnwrap(model.preview)
        XCTAssertEqual(edited.size.width / edited.size.height, 1080.0 / 1350, accuracy: 0.01, "L'anteprima segue il formato")

        model.prepareOriginalPreview()
        try await waitUntil { model.originalPreview != nil }
        let original = try XCTUnwrap(model.originalPreview)
        XCTAssertEqual(original.size, NSSize(width: 400, height: 300), "Originale intero, nel suo rapporto 4:3")
        // Con il quarto di giro rosso e blu sarebbero sopra e sotto; con il ritaglio un lato mancherebbe.
        XCTAssertEqual(pixel(original, x: 5, y: 150).r, 255)
        XCTAssertEqual(pixel(original, x: 395, y: 150).b, 255)
        XCTAssertEqual(pixel(original, x: 5, y: 5).r, 255, "Nessun livellamento: l'angolo resta della foto")
    }

    func testOriginalOfPreviousPhotoIsNeverShownForTheNextOne() async throws {
        let model = try await loaded([try fixture(width: 400, height: 300), try fixture(width: 300, height: 500)])
        let first = try XCTUnwrap(model.items.first?.id), second = model.items[1].id
        if model.selectedItemID != first { model.select(first); try await waitUntil { !model.isLoading } }
        model.prepareOriginalPreview()
        model.select(second)
        try await waitUntil { !model.isLoading && model.document?.pixelHeight == 500 }
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertNil(model.originalPreview, "Un originale arrivato dopo il cambio foto va scartato")

        model.prepareOriginalPreview()
        try await waitUntil { model.originalPreview != nil }
        XCTAssertEqual(model.originalPreview?.size, NSSize(width: 300, height: 500))
    }

    func testChangingToolClosesOriginalAndReselectingTheSameToolDoesNot() {
        let viewState = EditorViewState()
        viewState.showsOriginal = true
        viewState.tool = .composition
        XCTAssertTrue(viewState.showsOriginal, "Riscegliere lo strumento attivo non chiude l'originale")
        viewState.tool = .crop
        XCTAssertFalse(viewState.showsOriginal)
        viewState.showsOriginal = true
        viewState.closeOriginal()
        XCTAssertFalse(viewState.showsOriginal)
    }
}
