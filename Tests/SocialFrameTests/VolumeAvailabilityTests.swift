import XCTest
import AppKit
import SocialCore
@testable import SocialFrame

/// Foto non disponibili dopo l'espulsione della scheda (F-16, ADR-020). Test del modello, non
/// XCUITest: una cartella temporanea fa da scheda, con uno UUID di volume simulato, e gli eventi
/// di montaggio si chiamano direttamente sul model.
@MainActor
final class VolumeAvailabilityTests: XCTestCase {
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
    private var card: URL!
    private var parked: URL!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("volumes-" + UUID().uuidString)
        card = folder.appendingPathComponent("SCHEDA")
        parked = folder.appendingPathComponent("parked")
        try FileManager.default.createDirectory(at: card.appendingPathComponent("DCIM"), withIntermediateDirectories: true)
        volumes = FakeVolumes()
        volumes.register(card, uuid: "CARD-1")
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
    }

    @discardableResult
    private func sample(_ name: String, width: Int = 40, in directory: URL? = nil) throws -> URL {
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: 30,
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
        try await waitUntil { !model.isLoading && !model.isImporting && !model.isExporting }
    }

    private func makeModel() -> EditorModel {
        let volumes = volumes!
        return EditorModel(readOrigin: { volumes.origin(of: $0) })
    }

    /// Set di tre foto della scheda; la prima è attiva e ruotata.
    private func cardSet() async throws -> (EditorModel, [URL]) {
        let urls = try ["a.png", "b.png", "c.png"].map { try sample($0) }
        let model = makeModel()
        model.open(urls)
        try await settled(model)
        model.rotate()
        return (model, urls)
    }

    /// Scheda tolta: la cartella sparisce dal suo percorso.
    private func eject(_ model: EditorModel) throws {
        try FileManager.default.moveItem(at: card, to: parked)
        model.volumeDidUnmount(at: card)
    }

    private func availability(_ model: EditorModel, _ index: Int) -> PhotoAvailability {
        model.items[index].availability
    }

    func testImportRecordsVolumeAndRelativePath() async throws {
        let (model, _) = try await cardSet()
        let origin = try XCTUnwrap(model.items[1].origin)
        XCTAssertEqual(origin.volumeUUID, "CARD-1")
        XCTAssertEqual(origin.volumeName, "SCHEDA")
        XCTAssertEqual(origin.relativePath, ["DCIM", "b.png"])
        XCTAssertNotNil(origin.fileSize)
    }

    func testEjectingMarksPhotosUnavailableButActivePhotoStaysEditable() async throws {
        let (model, urls) = try await cardSet()
        let elsewhere = try sample("x.png", in: folder)
        model.open([elsewhere]); model.addPendingImport(); try await settled(model)
        model.select(model.items[0].id); try await settled(model)

        try eject(model)
        XCTAssertEqual(availability(model, 0), .volumeEjected(name: "SCHEDA"))
        XCTAssertEqual(availability(model, 2), .volumeEjected(name: "SCHEDA"))
        XCTAssertEqual(availability(model, 3), .available, "Photos on other volumes are not affected")
        XCTAssertTrue(model.status.contains("SCHEDA"))

        // La foto attiva ha il documento in memoria: si modifica ancora.
        XCTAssertTrue(model.canEdit)
        XCTAssertNil(model.unavailableMessage)
        model.rotate()
        XCTAssertEqual(model.edit.quarterTurns, 2)
        XCTAssertEqual(model.sourceURL, urls[0])
    }

    func testSelectingAnUnavailablePhotoKeepsItsEditAndDisablesEditing() async throws {
        let (model, _) = try await cardSet()
        model.select(model.items[1].id); try await settled(model)
        model.setStraighten(4)
        model.select(model.items[0].id); try await settled(model)
        try eject(model)

        model.select(model.items[1].id); try await settled(model)
        XCTAssertEqual(model.selectedIndex, 1, "An unavailable photo can be selected")
        XCTAssertNil(model.document)
        XCTAssertFalse(model.canEdit)
        XCTAssertFalse(model.canUndo, "Its history stays but cannot be replayed without the original")
        XCTAssertEqual(model.unavailableMessage, PhotoAvailability.volumeEjected(name: "SCHEDA").message(for: model.items[1].url))
        XCTAssertEqual(model.status, model.unavailableMessage)
        XCTAssertNotNil(model.preview, "The thumbnail stays on the canvas")

        let edit = model.edit, preset = model.preset
        model.rotate(); model.reset(); model.setZoom(3); model.setStraighten(-9); model.setSharpening(.high)
        model.addClone(source: CGPoint(x: 0.2, y: 0.2), target: CGPoint(x: 0.6, y: 0.6), radius: 0.05)
        model.selectPreset(Preset.all.first { $0 != preset }!)
        model.undo()
        model.beginCrop()
        XCTAssertEqual(model.edit, edit, "No command edits an unavailable photo")
        XCTAssertEqual(model.preset, preset)
        XCTAssertNil(model.cropPreview)
        XCTAssertEqual(model.edit.straightenDegrees, 4)

        model.setRating(.liked)
        XCTAssertEqual(model.items[1].rating, .liked, "Rating does not need the original (ADR-018)")
        XCTAssertTrue(model.canSelectNext, "Navigation does not skip unavailable photos")
    }

    func testReinsertingTheCardRestoresPhotosAndReopensTheSelectedOne() async throws {
        let (model, _) = try await cardSet()
        try eject(model)
        model.select(model.items[1].id); try await settled(model)
        XCTAssertNil(model.document)

        try FileManager.default.moveItem(at: parked, to: card)
        model.volumeDidMount(at: card)
        try await waitUntil { model.items.allSatisfy { $0.availability.isAvailable } && model.document != nil }
        try await settled(model)
        XCTAssertEqual(model.selectedIndex, 1)
        XCTAssertTrue(model.canEdit)
        XCTAssertNil(model.unavailableMessage)
        model.select(model.items[0].id); try await settled(model)
        XCTAssertEqual(model.edit.quarterTurns, 1, "The edit survives eject and reinsert")
        XCTAssertTrue(model.canUndo)
    }

    func testCardRemountedWithAnotherPathIsRecognizedByVolumeUUID() async throws {
        let (model, urls) = try await cardSet()
        try eject(model)
        let renamed = folder.appendingPathComponent("SCHEDA 1")
        try FileManager.default.moveItem(at: parked, to: renamed)
        volumes.register(renamed, uuid: "CARD-1")

        model.volumeDidMount(at: renamed)
        try await waitUntil { model.items.allSatisfy { $0.availability.isAvailable } }
        XCTAssertEqual(model.items[2].url.standardizedFileURL,
                       renamed.appendingPathComponent("DCIM/c.png").standardizedFileURL)
        XCTAssertEqual(model.sourceURL?.standardizedFileURL, renamed.appendingPathComponent("DCIM/a.png").standardizedFileURL)
        XCTAssertNotEqual(model.items[2].url, urls[2])
        model.select(model.items[2].id); try await settled(model)
        XCTAssertNotNil(model.document)
    }

    func testAnotherCardWithTheSameNamesDoesNotReplaceThePhotos() async throws {
        let (model, _) = try await cardSet()
        try eject(model)
        // Un'altra scheda della stessa fotocamera: stesso nome di volume e di file, UUID diverso.
        try FileManager.default.createDirectory(at: card.appendingPathComponent("DCIM"), withIntermediateDirectories: true)
        try sample("b.png", width: 80)
        volumes.register(card, uuid: "CARD-2")

        model.volumeDidMount(at: card)
        try await waitUntil { model.items[1].availability == .different }
        XCTAssertEqual(availability(model, 2), .volumeEjected(name: "SCHEDA"), "No file at that path: still waiting for its card")
        model.select(model.items[1].id); try await settled(model)
        XCTAssertNil(model.document, "A different file never opens under another photo's edit")
    }

    func testSameCardWithAChangedFileIsReportedAsDifferent() async throws {
        let (model, _) = try await cardSet()
        try eject(model)
        try FileManager.default.moveItem(at: parked, to: card)
        try sample("c.png", width: 90)
        model.volumeDidMount(at: card)
        try await waitUntil { model.items[2].availability == .different && model.items[1].availability.isAvailable }
    }

    func testMissingFileOnAMountedVolume() async throws {
        let (model, urls) = try await cardSet()
        try FileManager.default.moveItem(at: urls[2], to: card.appendingPathComponent("moved.png"))
        model.select(model.items[2].id); try await settled(model)
        XCTAssertEqual(availability(model, 2), .missing)
        XCTAssertNil(model.errorMessage, "Not a generic read error")
        XCTAssertEqual(model.unavailableMessage, PhotoAvailability.missing.message(for: urls[2]))

        // Il file torna al suo posto: riselezionandolo si apre.
        try FileManager.default.moveItem(at: card.appendingPathComponent("moved.png"), to: urls[2])
        model.select(model.items[0].id); try await settled(model)
        model.select(model.items[2].id); try await settled(model)
        XCTAssertEqual(availability(model, 2), .available)
        XCTAssertNotNil(model.document)
    }

    func testVolumeGoneWithoutNotificationIsStillReportedAsEjected() async throws {
        let (model, _) = try await cardSet()
        try FileManager.default.moveItem(at: card, to: parked)
        model.select(model.items[1].id); try await settled(model)
        XCTAssertEqual(availability(model, 1), .volumeEjected(name: "SCHEDA"))
        XCTAssertNil(model.errorMessage)
    }

    func testOtherReadErrorsKeepTheirMessage() async throws {
        let (model, urls) = try await cardSet()
        try Data("not an image".utf8).write(to: urls[1])
        model.select(model.items[1].id); try await settled(model)
        XCTAssertEqual(availability(model, 1), .available)
        XCTAssertNotNil(model.errorMessage)
    }

    func testVolumesAreComparedByComponentsNotByPrefix() async throws {
        let other = folder.appendingPathComponent("SCHEDA 1")
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        volumes.register(other, uuid: "CARD-9")
        let (model, _) = try await cardSet()
        let extra = try sample("z.png", in: other)
        model.open([extra]); model.addPendingImport(); try await settled(model)

        model.volumeDidUnmount(at: other)
        XCTAssertEqual(availability(model, 0), .available, "Unmounting “SCHEDA 1” leaves “SCHEDA” alone")
        XCTAssertEqual(availability(model, 3), .volumeEjected(name: "SCHEDA 1"))
    }

    func testRenamingTheVolumeFollowsThePhotos() async throws {
        let (model, _) = try await cardSet()
        let renamed = folder.appendingPathComponent("VIAGGIO")
        try FileManager.default.moveItem(at: card, to: renamed)
        volumes.register(renamed, uuid: "CARD-1")
        model.volumeDidRename(from: card, to: renamed)
        XCTAssertEqual(model.items[1].url.standardizedFileURL, renamed.appendingPathComponent("DCIM/b.png").standardizedFileURL)
        XCTAssertEqual(model.items[1].origin?.volumeName, "VIAGGIO")
        XCTAssertTrue(model.items.allSatisfy { $0.availability.isAvailable })
        model.select(model.items[1].id); try await settled(model)
        XCTAssertNotNil(model.document)
    }

    func testUnavailableEditedPhotosStayProtected() async throws {
        let (model, _) = try await cardSet()
        model.select(model.items[1].id); try await settled(model)
        model.rotate()
        model.select(model.items[2].id); try await settled(model)
        try eject(model)
        XCTAssertTrue(model.hasUnexportedItems, "Reinserting the card still allows exporting them")
        XCTAssertEqual(model.unavailableProtectedCount, 2)
        model.setRating(.rejected, for: model.items[1].id)
        XCTAssertEqual(model.unavailableProtectedCount, 1, "Rejected photos are not protected (ADR-018)")
    }

    func testExportAllSkipsUnavailablePhotosButExportsTheOpenOne() async throws {
        let (model, _) = try await cardSet()
        model.select(model.items[1].id); try await settled(model)
        model.rotate()
        model.select(model.items[0].id); try await settled(model)
        try eject(model)
        XCTAssertTrue(model.canExportAll, "The open photo is still in memory")

        let destination = folder.appendingPathComponent("out")
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        model.exportAll(to: destination)
        try await settled(model)
        let names = try FileManager.default.contentsOfDirectory(atPath: destination.path)
        XCTAssertEqual(names.count, 1)
        XCTAssertTrue(names[0].hasPrefix("a-"))
        XCTAssertNil(model.errorMessage, "Unavailable photos are not errors")
        XCTAssertEqual(model.photoStatus(of: model.items[0]), .exported)
        XCTAssertEqual(model.photoStatus(of: model.items[1]), .edited)

        model.select(model.items[2].id); try await settled(model)
        XCTAssertFalse(model.canExportAll, "Nothing left that can be read")
    }

    func testExportPlanCountsRejectedAndUnavailableSeparately() {
        let preset = Preset.all[0]
        func request(_ rating: PhotoRating, available: Bool) -> ExportPlan.Request {
            ExportPlan.Request(itemID: UUID(), source: URL(fileURLWithPath: "/p/\(UUID()).png"), preset: preset,
                               rating: rating, available: available)
        }
        let plan = ExportPlan.included([request(.none, available: true), request(.rejected, available: false),
                                        request(.liked, available: false), request(.none, available: false)])
        XCTAssertEqual(plan.requests.count, 1)
        XCTAssertEqual(plan.skipped, 1, "A rejected unavailable photo counts once, as rejected")
        XCTAssertEqual(plan.unavailable, 2)
    }

    func testFilmstripAndAccessibilityShowTheReason() async throws {
        let (model, _) = try await cardSet()
        try eject(model)
        let cell = try XCTUnwrap(FilmstripValues(model).cells.last)
        XCTAssertEqual(cell.availability, .volumeEjected(name: "SCHEDA"))
        let value = FilmstripCell.accessibilityValue(rating: cell.rating, status: cell.status, availability: cell.availability)
        XCTAssertTrue(value.contains("SCHEDA"))
    }

    func testExportAndOpenIsOffWhenOnlyUnavailablePhotosAreProtected() async throws {
        let (model, _) = try await cardSet()
        try eject(model)
        model.select(model.items[1].id); try await settled(model)
        XCTAssertNil(model.document)
        let fresh = try sample("new.png", in: folder)
        model.open([fresh])
        model.replaceSetWithPendingImport()
        XCTAssertTrue(model.showReplacementConfirmation, "The rotated photo is still protected")
        XCTAssertFalse(model.canExportBeforeReplacing, "Nothing that can be read is left to export")

        model.exportAndOpenPendingImage()
        XCTAssertTrue(model.showReplacementConfirmation, "A stale click never drops the pending import")
        XCTAssertFalse(model.isExporting)
        model.discardAndOpenPendingImage()
        try await settled(model)
        XCTAssertEqual(model.items.map(\.url.lastPathComponent), ["new.png"])
    }

    func testExportAndOpenStaysOnWhileTheOpenPhotoCanBeExported() async throws {
        let (model, _) = try await cardSet()
        try eject(model)
        XCTAssertTrue(model.canExportBeforeReplacing, "The open photo is edited and still in memory")
    }

    func testReadErrorOnAnotherPhotoKeepsTheUnavailableSelection() async throws {
        let (model, urls) = try await cardSet()
        try FileManager.default.moveItem(at: urls[2], to: card.appendingPathComponent("moved.png"))
        model.select(model.items[2].id); try await settled(model)
        try Data("not an image".utf8).write(to: urls[1])
        model.select(model.items[1].id); try await settled(model)
        XCTAssertNotNil(model.errorMessage)
        XCTAssertEqual(model.selectedIndex, 2, "The set stays open on the unavailable photo")
        XCTAssertEqual(model.items.count, 3)
    }
}
