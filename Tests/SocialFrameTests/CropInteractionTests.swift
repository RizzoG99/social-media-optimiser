import XCTest
import AppKit
import SocialCore
@testable import SocialFrame

/// #10, #13, #14: griglia dentro la selezione del ritaglio, solo in Ritaglia, e selezione
/// spostabile senza applicare. Test di geometria e model, non XCUITest.
@MainActor
final class CropInteractionTests: XCTestCase {
    func testGridLinesFollowTheSelectionRectangle() {
        let rect = CGRect(x: 0.2, y: 0.1, width: 0.5, height: 0.6)
        let thirds = CompositionGrid.thirds.lines(in: rect)
        XCTAssertEqual(thirds.count, 4)
        // Prima verticale a un terzo della larghezza della selezione, alta quanto la selezione.
        XCTAssertEqual(thirds[0].start.x, 0.2 + 0.5 / 3, accuracy: 1e-9)
        XCTAssertEqual(thirds[0].start.y, 0.1, accuracy: 1e-9)
        XCTAssertEqual(thirds[0].end.y, 0.7, accuracy: 1e-9)
        // Prima orizzontale a un terzo dell'altezza, larga quanto la selezione.
        XCTAssertEqual(thirds[1].start.y, 0.1 + 0.6 / 3, accuracy: 1e-9)
        XCTAssertEqual(thirds[1].start.x, 0.2, accuracy: 1e-9)
        XCTAssertEqual(thirds[1].end.x, 0.7, accuracy: 1e-9)
        // Le diagonali uniscono gli angoli della selezione, non quelli del contesto.
        let diagonals = CompositionGrid.diagonals.lines(in: rect)
        XCTAssertEqual(diagonals[0].start, CGPoint(x: 0.2, y: 0.1))
        XCTAssertEqual(diagonals[0].end.x, 0.7, accuracy: 1e-9)
        XCTAssertEqual(diagonals[0].end.y, 0.7, accuracy: 1e-9)
        for grid in CompositionGrid.allCases {
            for line in grid.lines(in: rect) {
                for point in [line.start, line.end] {
                    XCTAssertTrue(rect.insetBy(dx: -1e-9, dy: -1e-9).contains(point), "\(grid.rawValue) esce dalla selezione")
                }
            }
        }
        XCTAssertTrue(CompositionGrid.none.lines(in: rect).isEmpty)
    }

    func testMovingTheSelectionStaysInsideTheContext() {
        let rect = CGRect(x: 0.25, y: 0.3, width: 0.5, height: 0.4)
        let right = CropSelectionGeometry.moved(rect, dx: 0.1, dy: 0)
        XCTAssertEqual(right.minX, 0.35, accuracy: 1e-9)
        XCTAssertEqual(right.size, rect.size)
        XCTAssertEqual(CropSelectionGeometry.moved(rect, dx: 2, dy: 2), CGRect(x: 0.5, y: 0.6, width: 0.5, height: 0.4))
        XCTAssertEqual(CropSelectionGeometry.moved(rect, dx: -2, dy: -2), CGRect(x: 0, y: 0, width: 0.5, height: 0.4))
        let full = CGRect(x: 0, y: 0, width: 1, height: 1)
        XCTAssertEqual(CropSelectionGeometry.moved(full, dx: 0.3, dy: -0.3), full, "Una selezione piena non si muove")
    }

    func testCompositionGridIsShownOnlyWhileCropping() {
        let view = EditorViewState()
        for tool in EditorTool.allCases {
            view.tool = tool
            XCTAssertEqual(view.showsCompositionGrid(.thirds), tool == .crop, "\(tool)")
            XCTAssertFalse(view.showsCompositionGrid(.none))
        }
    }

    private func croppingTools() async throws -> (EditorModel, EditorToolState) {
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 600, pixelsHigh: 400, bitsPerSample: 8,
                                      samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                      bytesPerRow: 0, bitsPerPixel: 0)!
        memset(bitmap.bitmapData!, 100, bitmap.bytesPerRow * 400)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
        try bitmap.representation(using: .png, properties: [:])!.write(to: url)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        let model = EditorModel()
        model.open(url)
        for _ in 0..<250 where model.document == nil || model.isLoading { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertNotNil(model.document)
        model.setZoom(2)
        let view = EditorViewState()
        view.tool = .crop
        let tools = EditorToolState(model: model, viewState: view)
        tools.startCropMode()
        return (model, tools)
    }

    func testMovedSelectionAppliesAsOneUndoStepAndClamps() async throws {
        let (model, tools) = try await croppingTools()
        let before = model.edit
        let centered = tools.crop.rect
        XCTAssertLessThan(centered.width, 1, "Con zoom 2 la selezione è più piccola del contesto")

        // Sposta la selezione tutta a sinistra con le frecce (passi dell'1%), oltre il bordo.
        for _ in 0..<200 { tools.move(horizontal: -0.01, vertical: 0) }
        XCTAssertEqual(tools.crop.rect.minX, 0, accuracy: 1e-9, "La selezione si ferma al bordo del contesto")
        XCTAssertEqual(tools.crop.rect.size, centered.size, "Spostare non ridimensiona")
        tools.applyCrop()
        let left = model.edit
        XCTAssertNotEqual(left.panX, before.panX, "Applica sposta l'inquadratura")
        XCTAssertEqual(left.zoom, before.zoom, accuracy: 1e-9, "Spostare la selezione non cambia lo zoom")
        model.undo()
        XCTAssertEqual(model.edit, before, "Un solo annulla torna all'inquadratura prima del ritaglio")
        model.redo()
        XCTAssertEqual(model.edit, left, "e un ripristina riapplica il ritaglio spostato")
        model.undo()

        // Simmetria: la selezione tutta a destra sposta l'inquadratura della stessa quantità
        // dall'altra parte (contesto centrato, pan iniziale nullo).
        tools.startCropMode()
        tools.move(horizontal: 5, vertical: 0)
        XCTAssertEqual(tools.crop.rect.maxX, 1, accuracy: 1e-9)
        tools.applyCrop()
        XCTAssertEqual(model.edit.panX - before.panX, -(left.panX - before.panX), accuracy: 1e-6)
    }

    func testCancelDiscardsTheMovedSelection() async throws {
        let (model, tools) = try await croppingTools()
        let before = model.edit
        let centered = tools.crop.rect
        tools.move(horizontal: 0.05, vertical: 0.05)
        XCTAssertNotEqual(tools.crop.rect, centered)
        tools.cancelCrop()
        XCTAssertEqual(model.edit, before, "Annulla non modifica l'inquadratura")
        XCTAssertFalse(tools.cropping)
        tools.startCropMode()
        XCTAssertEqual(tools.crop.rect, centered, "Il ritaglio successivo riparte dall'inquadratura corrente")
    }
}
