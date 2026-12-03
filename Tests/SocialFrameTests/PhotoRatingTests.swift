import XCTest
import AppKit
import SocialCore
@testable import SocialFrame

/// Valutazione Mi piace / Non mi piace e filtro della pellicola (#16, ADR-018).
/// Test del modello, non XCUITest.
@MainActor
final class PhotoRatingTests: XCTestCase {
    private var folder: URL!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("rating-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private func sample(_ name: String) throws -> URL {
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 40, pixelsHigh: 30,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let url = folder.appendingPathComponent(name)
        try bitmap.representation(using: .png, properties: [:])!.write(to: url)
        return url
    }

    private func settled(_ model: EditorModel) async throws {
        for _ in 0..<500 {
            if !model.isLoading && !model.isImporting && !model.isExporting { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("Timed out waiting for asynchronous operation")
    }

    private func loadedSet(_ names: [String]) async throws -> (EditorModel, [URL]) {
        let urls = try names.map { try sample($0) }
        let model = EditorModel()
        model.open(urls)
        try await settled(model)
        return (model, urls)
    }

    private func rating(_ model: EditorModel, _ url: URL) -> PhotoRating? {
        model.items.first { $0.url == url }?.rating
    }

    func testRatingBelongsToEachPhotoAndSurvivesSwitchingPhotos() async throws {
        let (model, urls) = try await loadedSet(["a.png", "b.png", "c.png"])
        model.setRating(.liked)
        model.selectNext()
        try await settled(model)
        model.setRating(.rejected)
        model.setRating(.liked, for: model.items[2].id)
        XCTAssertEqual(model.sourceURL, urls[1], "Rating another photo from the filmstrip does not open it")
        model.selectPrevious()
        try await settled(model)
        XCTAssertEqual(model.selectedRating, .liked)
        XCTAssertEqual(urls.map { rating(model, $0) }, [.liked, .rejected, .liked],
                       "Stashing the active photo must not overwrite ratings")
        model.setRating(.none)
        XCTAssertEqual(rating(model, urls[0]), PhotoRating.none)
    }

    func testRatingIsNotAnEditAndLeavesHistoryAndStatusAlone() async throws {
        let (model, _) = try await loadedSet(["a.png", "b.png"])
        model.rotate()
        model.undo()
        XCTAssertTrue(model.canRedo)
        let edit = model.edit, status = model.photoStatus(of: model.items[0])
        model.setRating(.rejected)
        model.setRating(.liked)
        XCTAssertTrue(model.canRedo, "A rating must not checkpoint: that would clear redo")
        XCTAssertFalse(model.canUndo, "A rating is not undoable")
        XCTAssertEqual(model.edit, edit)
        XCTAssertEqual(model.photoStatus(of: model.items[0]), status)
        XCTAssertFalse(model.hasUnexportedItems, "Ratings alone do not trigger the quit warning")
        model.undo()
        XCTAssertEqual(model.selectedRating, .liked, "Undo does not touch the rating")
    }

    func testExportAllSkipsDislikedPhotosAndIgnoresTheirConflicts() async throws {
        let (model, _) = try await loadedSet(["a.png", "b.png", "c.png"])
        let preset = model.preset
        model.setRating(.rejected, for: model.items[1].id)
        let output = folder.appendingPathComponent("export")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let skippedName = "b-\(preset.id).jpg"
        try Data("old".utf8).write(to: output.appendingPathComponent(skippedName))
        model.exportAll(to: output)
        XCTAssertFalse(model.showExportConflicts, "A disliked photo's name is not a conflict")
        try await settled(model)
        XCTAssertNil(model.errorMessage)
        let written = try FileManager.default.contentsOfDirectory(atPath: output.path).sorted()
        XCTAssertEqual(written, ["a-\(preset.id).jpg", skippedName, "c-\(preset.id).jpg"])
        XCTAssertEqual(try Data(contentsOf: output.appendingPathComponent(skippedName)), Data("old".utf8))
        XCTAssertEqual(model.photoStatus(of: model.items[1]), .unedited, "Skipped photos are not marked exported")
        XCTAssertTrue(model.status.hasSuffix(L10n.format("%d foto “Non mi piace” saltate.", 1)), model.status)

        for item in model.items { model.setRating(.rejected, for: item.id) }
        XCTAssertFalse(model.canExportAll, "Nothing to export when every photo is disliked")
        model.exportAll(to: output)
        XCTAssertFalse(model.isExporting)
    }

    func testSingleExportStillWorksForADislikedPhoto() async throws {
        let (model, _) = try await loadedSet(["a.png", "b.png"])
        model.setRating(.rejected)
        let output = folder.appendingPathComponent("single.jpg")
        model.export(to: output)
        try await settled(model)
        XCTAssertTrue(FileManager.default.fileExists(atPath: output.path))
    }

    func testEditsOfDislikedPhotosAreNotProtected() async throws {
        let (model, _) = try await loadedSet(["a.png", "b.png"])
        model.rotate()
        XCTAssertTrue(model.hasUnexportedItems)
        model.setRating(.rejected)
        XCTAssertEqual(model.photoStatus(of: model.items[0]), .edited, "The badge still shows the edit")
        XCTAssertFalse(model.hasUnexportedItems, "Replace and quit no longer ask for a disliked photo")
        model.requestRemoval(of: model.items[0].id)
        XCTAssertFalse(model.showRemovalConfirmation)
        try await settled(model)
        XCTAssertEqual(model.items.count, 1)
    }

    func testFilterHidingTheActivePhotoMovesToTheNextVisibleOne() async throws {
        let (model, urls) = try await loadedSet(["a.png", "b.png", "c.png", "d.png"])
        model.filmstripFilter = .hideRejected
        model.setRating(.rejected)
        try await settled(model)
        XCTAssertEqual(model.sourceURL, urls[1])
        // ⇧X con il filtro attivo: un solo passo, non due.
        model.setRating(.rejected, advance: true)
        try await settled(model)
        XCTAssertEqual(model.sourceURL, urls[2])
        XCTAssertFalse(model.canSelectPrevious, "Navigation skips hidden photos")
        XCTAssertEqual(model.visibleItems.map(\.url), Array(urls[2...]))
        XCTAssertEqual(model.items.count, 4, "The filter never changes the set")

        model.filmstripFilter = .liked
        try await settled(model)
        XCTAssertEqual(model.sourceURL, urls[2], "With nothing visible the editor keeps the active photo")
        XCTAssertTrue(model.visibleItems.isEmpty)
        XCTAssertTrue(FilmstripValues(model).cells.isEmpty)
        XCTAssertFalse(model.canSelectNext)

        model.filmstripFilter = .all
        model.setRating(.rejected, for: model.items[3].id)
        model.filmstripFilter = .hideRejected
        model.setRating(.rejected)
        try await settled(model)
        XCTAssertEqual(model.sourceURL, urls[2], "No visible photo either side: stay")
        model.filmstripFilter = .all
        model.select(model.items[3].id)
        try await settled(model)
        model.setRating(.liked, for: model.items[0].id)
        model.filmstripFilter = .liked
        try await settled(model)
        XCTAssertEqual(model.sourceURL, urls[0], "The last photo falls back to the previous visible one")
    }

    func testImportResetsTheFilterSoTheNewPhotoIsVisible() async throws {
        let (model, _) = try await loadedSet(["a.png", "b.png"])
        model.setRating(.liked)
        model.filmstripFilter = .liked
        let extra = try sample("c.png")
        model.open([extra])
        model.addPendingImport()
        try await settled(model)
        XCTAssertEqual(model.sourceURL, extra)
        XCTAssertEqual(model.filmstripFilter, .all)
        XCTAssertTrue(FilmstripValues(model).cells.contains { $0.url == extra })
    }

    func testShiftShortcutsRateAndAdvanceWithoutFilter() async throws {
        let (model, urls) = try await loadedSet(["a.png", "b.png", "c.png"])
        model.setRating(.liked, advance: true)
        try await settled(model)
        model.setRating(.rejected, advance: true)
        try await settled(model)
        XCTAssertEqual(model.sourceURL, urls[2])
        model.setRating(.liked, advance: true)
        try await settled(model)
        XCTAssertEqual(model.sourceURL, urls[2], "The last photo stays active")
        XCTAssertEqual(urls.map { rating(model, $0) }, [.liked, .rejected, .liked])
        XCTAssertEqual(model.visibleItems.count, 3, "Disliked photos stay visible with Tutte")
    }

    func testRemovingTheActivePhotoSelectsAVisibleNeighbour() async throws {
        let (model, urls) = try await loadedSet(["a.png", "b.png", "c.png"])
        model.setRating(.rejected, for: model.items[1].id)
        model.filmstripFilter = .hideRejected
        model.remove(model.items[0].id)
        try await settled(model)
        XCTAssertEqual(model.sourceURL, urls[2], "The hidden neighbour is skipped")
    }

    func testRatingWaitsWhileAnotherPhotoIsOpening() async throws {
        let (model, urls) = try await loadedSet(["a.png", "b.png"])
        model.select(model.items[1].id)
        XCTAssertTrue(model.isLoading)
        XCTAssertFalse(model.canRate)
        model.setRating(.rejected)
        try await settled(model)
        XCTAssertEqual(rating(model, urls[0]), PhotoRating.none, "The key press must not land on the photo being left")
    }

    /// ADR-016: `Cell.==` è scritto a mano; senza la valutazione la pellicola non si aggiornerebbe.
    func testFilmstripValuesChangeWithRatingAndFilter() async throws {
        let (model, _) = try await loadedSet(["a.png", "b.png"])
        let before = FilmstripValues(model)
        model.setRating(.liked, for: model.items[1].id)
        let after = FilmstripValues(model)
        XCTAssertNotEqual(before, after)
        XCTAssertEqual(after.cells.map(\.rating), [PhotoRating.none, .liked])
        XCTAssertNotEqual(ShellValues(model).rating, PhotoRating.liked)
        model.setRating(.liked)
        XCTAssertEqual(ShellValues(model).rating, .liked)
        model.filmstripFilter = .liked
        XCTAssertNotEqual(FilmstripValues(model), after)
    }

    func testDislikedCellsAreDimmedAndAnnounced() {
        XCTAssertEqual(FilmstripCell.thumbnailOpacity(rating: .liked, increasedContrast: false), 1)
        let dimmed = FilmstripCell.thumbnailOpacity(rating: .rejected, increasedContrast: false)
        let contrasted = FilmstripCell.thumbnailOpacity(rating: .rejected, increasedContrast: true)
        XCTAssertLessThan(dimmed, 1)
        XCTAssertGreaterThan(contrasted, dimmed, "Increase Contrast keeps the thumbnail readable")
        XCTAssertEqual(FilmstripCell.accessibilityValue(rating: .rejected, status: .edited),
                       L10n.text("Non mi piace") + ", " + L10n.text("Modificata, non esportata"))
        XCTAssertEqual(FilmstripCell.accessibilityValue(rating: .none, status: .exported), L10n.text("Esportata"))
    }

    func testExportPlanSkipsOnlyDislikedRequests() {
        let preset = Preset.all[0]
        func request(_ rating: PhotoRating) -> ExportPlan.Request {
            ExportPlan.Request(itemID: UUID(), source: URL(fileURLWithPath: "/p/\(UUID()).png"), preset: preset, rating: rating)
        }
        let requests = [request(.liked), request(.rejected), request(.none), request(.rejected)]
        let plan = ExportPlan.included(requests)
        XCTAssertEqual(plan.requests.map(\.itemID), [requests[0].itemID, requests[2].itemID])
        XCTAssertEqual(plan.skipped, 2)
    }

    func testSkippedCountUsesPluralRules() throws {
        let cases: [(language: String, one: String, many: String)] = [
            ("it", "1 foto “Non mi piace” saltata.", "3 foto “Non mi piace” saltate."),
            ("en", "1 disliked photo skipped.", "3 disliked photos skipped."),
        ]
        for item in cases {
            let path = try XCTUnwrap(Bundle.module.path(forResource: item.language, ofType: "lproj"))
            let format = try XCTUnwrap(Bundle(path: path)).localizedString(forKey: "%d foto “Non mi piace” saltate.", value: nil, table: nil)
            let locale = Locale(identifier: item.language)
            XCTAssertEqual(String(format: format, locale: locale, 1), item.one)
            XCTAssertEqual(String(format: format, locale: locale, 3), item.many)
        }
    }
}
