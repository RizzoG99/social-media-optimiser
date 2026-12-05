import XCTest
import AppKit
import SocialCore
@testable import SocialFrame

/// Piano della copia all'import (F-17, ADR-021), senza model.
final class CopyPlanTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("copyplan-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    func testExternalRuleCountsEjectableAndRemovableButNeverTheStartupDisk() {
        XCTAssertTrue(VolumeInfo.isExternal(isLocal: true, isRoot: false, isRemovable: true, isEjectable: false), "Card in the built-in reader")
        XCTAssertTrue(VolumeInfo.isExternal(isLocal: true, isRoot: false, isRemovable: false, isEjectable: true), "External SSD")
        XCTAssertFalse(VolumeInfo.isExternal(isLocal: true, isRoot: true, isRemovable: false, isEjectable: true))
        XCTAssertFalse(VolumeInfo.isExternal(isLocal: true, isRoot: false, isRemovable: false, isEjectable: false), "Internal data volume")
        XCTAssertFalse(VolumeInfo.isExternal(isLocal: false, isRoot: false, isRemovable: true, isEjectable: true), "Network share")
        XCTAssertFalse(VolumeInfo.isExternal(isLocal: nil, isRoot: nil, isRemovable: nil, isEjectable: nil))
    }

    func testPlanKeepsLocalFilesReusesIdenticalAndSuffixesDifferent() {
        let card = URL(fileURLWithPath: "/Volumes/SD/DCIM")
        let a = card.appendingPathComponent("A.JPG"), b = card.appendingPathComponent("b.jpg")
        let c = card.appendingPathComponent("c.jpg"), local = URL(fileURLWithPath: "/Users/x/l.jpg")
        let existing: Set<String> = ["a.jpg", "b.jpg"]
        let plan = CopyPlan.make(files: [a, b, c, local], into: folder,
                                 isExternal: { $0 != local },
                                 fileExists: { existing.contains($0.lastPathComponent.lowercased()) },
                                 sameContents: { source, _ in source == a })
        XCTAssertEqual(plan, [
            .reuse(source: a, existing: folder.appendingPathComponent("A.JPG")),
            .copy(source: b, destination: folder.appendingPathComponent("b-2.jpg")),
            .copy(source: c, destination: folder.appendingPathComponent("c.jpg")),
            .keep(local),
        ])
    }

    func testSameNameFromTwoFoldersGetsDistinctNamesIgnoringCase() {
        let one = URL(fileURLWithPath: "/Volumes/SD/100/IMG.jpg"), two = URL(fileURLWithPath: "/Volumes/SD/101/img.JPG")
        let plan = CopyPlan.make(files: [one, two], into: folder, isExternal: { _ in true },
                                 fileExists: { _ in false }, sameContents: { _, _ in false })
        XCTAssertEqual(plan.map(\.importedURL.lastPathComponent), ["IMG.jpg", "img-2.JPG"])
    }

    func testPerformNeverReplacesAFileThatAppearedMeanwhile() throws {
        let source = folder.appendingPathComponent("src.bin")
        try Data([1, 2, 3]).write(to: source)
        let out = folder.appendingPathComponent("out")
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let destination = out.appendingPathComponent("src.bin")
        try Data([9]).write(to: destination) // occupato dopo il piano
        let result = try CopyPlan.perform(source, to: destination) { try FileManager.default.copyItem(at: $0, to: $1) }
        XCTAssertEqual(result.lastPathComponent, "src-2.bin")
        XCTAssertEqual(try Data(contentsOf: destination), Data([9]))
        XCTAssertEqual(try Data(contentsOf: result), Data([1, 2, 3]))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: out.path).sorted(), ["src-2.bin", "src.bin"],
                       "No partial file left behind")
    }

    func testFailedCopyLeavesNoPartialFile() {
        let source = folder.appendingPathComponent("missing.bin")
        XCTAssertThrowsError(try CopyPlan.perform(source, to: folder.appendingPathComponent("missing.bin")) { from, to in
            try Data([1]).write(to: to)
            throw CocoaError(.fileReadNoSuchFile, userInfo: [NSFilePathErrorKey: from.path])
        })
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), [])
    }

    func testSameContentsComparesBytes() throws {
        let a = folder.appendingPathComponent("a"), b = folder.appendingPathComponent("b"), c = folder.appendingPathComponent("c")
        try Data([1, 2]).write(to: a); try Data([1, 2]).write(to: b); try Data([1, 3]).write(to: c)
        XCTAssertTrue(CopyPlan.sameContents(a, b))
        XCTAssertFalse(CopyPlan.sameContents(a, c))
    }
}

/// Flusso della copia nel model (F-17). Test del modello, non XCUITest: una cartella fa da
/// scheda, l'ambiente d'import la dichiara esterna e la scelta della cartella è iniettata.
@MainActor
final class ImportCopyModelTests: XCTestCase {
    private final class Copier: @unchecked Sendable {
        private let lock = NSLock()
        private var delay: Duration = .zero
        private var count = 0
        var copies: Int { lock.withLock { count } }
        func slow(_ duration: Duration) { lock.withLock { delay = duration } }
        func copy(_ from: URL, _ to: URL) throws {
            let wait = lock.withLock { delay }
            if wait > .zero { Thread.sleep(forTimeInterval: Double(wait.components.seconds) + Double(wait.components.attoseconds) / 1e18) }
            try FileManager.default.copyItem(at: from, to: to)
            lock.withLock { count += 1 }
        }
    }

    private var root: URL!
    private var card: URL!
    private var mac: URL!
    private var copier: Copier!
    private var capacity: Int64?
    private var savedFolder: Any?

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("importcopy-" + UUID().uuidString)
        card = root.appendingPathComponent("SCHEDA")
        mac = root.appendingPathComponent("Mac")
        for url: URL in [card.appendingPathComponent("DCIM"), mac] {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
        copier = Copier()
        capacity = nil
        savedFolder = UserDefaults.standard.object(forKey: EditorModel.lastCopyFolderKey)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: root)
        UserDefaults.standard.set(savedFolder, forKey: EditorModel.lastCopyFolderKey)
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
        try await waitUntil { !model.isCopying && !model.isLoading && !model.isImporting && !model.isExporting }
    }

    /// `pick` è la cartella restituita dal pannello; `nil` lo annulla.
    private func makeModel(pick: URL?? = .none) -> EditorModel {
        let card = card!, root = root!, copier = copier!, capacity = capacity, mac = mac!
        let environment = ImportEnvironment(
            volume: { url in
                let path = url.standardizedFileURL.path
                if path.hasPrefix(card.path + "/") || path == card.path { return VolumeInfo(id: card.path, isExternal: true) }
                return VolumeInfo(id: root.path, isExternal: false)
            },
            availableCapacity: { _ in capacity },
            copyFile: { try copier.copy($0, $1) })
        let model = EditorModel(importEnvironment: environment)
        let folder: URL? = pick ?? mac
        model.copyFolderPicker = { _, completion in completion(folder) }
        return model
    }

    /// Pulsante del foglio seguito dalla sua chiusura, come nella finestra.
    private func choose(_ model: EditorModel, _ mode: ImportMode) {
        model.chooseExternalImport(mode)
        XCTAssertFalse(model.showExternalImport)
        model.externalImportSheetDidClose()
    }

    private func files(in url: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: url.path).sorted()
    }

    func testLocalFilesSkipTheQuestion() async throws {
        let local = try sample("l.png", in: mac)
        let model = makeModel()
        model.open([local])
        XCTAssertFalse(model.showExternalImport)
        try await settled(model)
        XCTAssertEqual(model.items.map(\.url), [local])
    }

    func testCheckedImportCopiesAndImportsTheCopiesLeavingOriginalsIntact() async throws {
        let originals = try ["a.png", "b.png"].map { try sample($0) }
        let before = try originals.map { try Data(contentsOf: $0) }
        let model = makeModel()
        model.open(originals)
        XCTAssertTrue(model.showExternalImport)
        XCTAssertTrue(model.copyBeforeImport, "The checkbox starts checked")
        choose(model, .append)
        try await settled(model)

        XCTAssertEqual(try files(in: mac), ["a.png", "b.png"])
        XCTAssertEqual(model.items.map { $0.url.standardizedFileURL }, ["a.png", "b.png"].map { mac.appendingPathComponent($0).standardizedFileURL })
        XCTAssertEqual(try originals.map { try Data(contentsOf: $0) }, before)
        XCTAssertNotNil(model.document)
        XCTAssertEqual(UserDefaults.standard.string(forKey: EditorModel.lastCopyFolderKey), mac.path)
    }

    func testUncheckedImportWorksInPlace() async throws {
        let original = try sample("a.png")
        let model = makeModel()
        model.open([original])
        model.copyBeforeImport = false
        choose(model, .append)
        try await settled(model)
        XCTAssertEqual(model.items.map(\.url), [original])
        XCTAssertEqual(try files(in: mac), [])
    }

    func testCheckboxIsNotRemembered() async throws {
        let model = makeModel()
        model.open([try sample("a.png")])
        model.copyBeforeImport = false
        model.showExternalImport = false // Annulla o Esc
        model.externalImportSheetDidClose()
        XCTAssertTrue(model.pendingImportURLs.isEmpty)
        model.open([try sample("b.png")])
        XCTAssertTrue(model.copyBeforeImport)
        XCTAssertTrue(model.items.isEmpty)
    }

    func testMixedSelectionCopiesOnlyExternalFiles() async throws {
        let external = try sample("a.png")
        let local = try sample("l.png", in: root)
        let model = makeModel()
        model.open([external, local])
        XCTAssertTrue(model.showExternalImport)
        choose(model, .append)
        try await settled(model)
        XCTAssertEqual(try files(in: mac), ["a.png"])
        XCTAssertEqual(Set(model.items.map { $0.url.standardizedFileURL }),
                       [mac.appendingPathComponent("a.png").standardizedFileURL, local.standardizedFileURL])
    }

    func testIdenticalFileIsReusedAndDifferentOneIsSuffixed() async throws {
        let same = try sample("a.png"), different = try sample("b.png", width: 50)
        try FileManager.default.copyItem(at: same, to: mac.appendingPathComponent("a.png"))
        try sample("b.png", width: 60, in: mac)
        let model = makeModel()
        model.open([same, different])
        choose(model, .append)
        try await settled(model)
        XCTAssertEqual(copier.copies, 1)
        XCTAssertEqual(try files(in: mac), ["a.png", "b-2.png", "b.png"])
        XCTAssertEqual(Set(model.items.map(\.url.lastPathComponent)), ["a.png", "b-2.png"])
    }

    func testFolderOnTheSameDiskIsRefused() async throws {
        let original = try sample("a.png")
        let model = makeModel(pick: card)
        model.open([original])
        choose(model, .append)
        try await settled(model)
        XCTAssertTrue(model.items.isEmpty)
        XCTAssertNotNil(model.errorMessage)
        XCTAssertEqual(copier.copies, 0)
    }

    func testNotEnoughSpaceCopiesNothing() async throws {
        capacity = 10
        let model = makeModel()
        model.open([try sample("a.png")])
        choose(model, .append)
        try await settled(model)
        XCTAssertTrue(model.items.isEmpty)
        XCTAssertNotNil(model.errorMessage)
        XCTAssertEqual(try files(in: mac), [])
    }

    func testCancellingTheFolderPanelImportsNothing() async throws {
        let model = makeModel(pick: .some(nil))
        model.open([try sample("a.png")])
        choose(model, .append)
        try await settled(model)
        XCTAssertTrue(model.items.isEmpty)
        XCTAssertTrue(model.pendingImportURLs.isEmpty)
        XCTAssertEqual(try files(in: mac), [])
    }

    func testStoppingKeepsCompletedCopiesInTheSet() async throws {
        let originals = try (1...5).map { try sample("p\($0).png") }
        copier.slow(.milliseconds(150))
        let model = makeModel()
        model.open(originals)
        choose(model, .append)
        try await waitUntil { copier.copies >= 1 }
        XCTAssertTrue(model.isCopying)
        model.open([try sample("late.png")])
        XCTAssertFalse(model.showExternalImport, "No new import while copying")
        model.cancelCopy()
        try await settled(model)

        let copied = try files(in: mac)
        XCTAssertGreaterThanOrEqual(copied.count, 1)
        XCTAssertLessThan(copied.count, 5)
        XCTAssertFalse(copied.contains { $0.hasSuffix(".partial") })
        XCTAssertEqual(model.items.count, copied.count)
        XCTAssertNil(model.errorMessage)
    }

    func testAppendToOpenSetCopiesOnlyNewPhotos() async throws {
        let local = try sample("l.png", in: root)
        let model = makeModel()
        model.open([local]); try await settled(model)
        model.open([try sample("a.png")])
        XCTAssertTrue(model.showExternalImport)
        XCTAssertFalse(model.showImportChoice, "One single question")
        choose(model, .append)
        try await settled(model)
        XCTAssertEqual(model.items.map(\.url.lastPathComponent), ["l.png", "a.png"])
        XCTAssertEqual(try files(in: mac), ["a.png"])
    }

    /// Nuovo progetto con la spunta: il progetto di partenza non copia né cambia; la cartella si
    /// chiede e la copia avviene nel nuovo progetto (ADR-022).
    func testNewProjectWithCopyCopiesInTheNewProjectAndLeavesTheStartIntact() async throws {
        let start = makeModel()
        start.open([try sample("l.png", in: root)]); try await settled(start)
        start.rotate()
        let snapshot = start.projectSnapshot()
        var request: (urls: [URL], copy: Bool)?
        start.onNewProject = { request = ($0, $1) }
        let external = try sample("a.png")
        start.open([external])
        XCTAssertTrue(start.showExternalImport)
        choose(start, .newProject)
        try await settled(start)
        XCTAssertEqual(copier.copies, 0, "The starting project copies nothing")
        XCTAssertEqual(start.projectSnapshot(), snapshot)
        XCTAssertTrue(start.pendingImportURLs.isEmpty)
        let (urls, copy) = try XCTUnwrap(request)
        XCTAssertEqual(urls, [external])
        XCTAssertTrue(copy)

        let created = makeModel()
        created.importIntoNewProject(urls, copy: copy)
        try await settled(created)
        XCTAssertEqual(created.items.map(\.url.lastPathComponent), ["a.png"])
        XCTAssertEqual(try files(in: mac), ["a.png"])
        XCTAssertEqual(created.items[0].url.standardizedFileURL, mac.appendingPathComponent("a.png").standardizedFileURL)
    }

    func testNewProjectWithoutCopyImportsInPlace() async throws {
        let start = makeModel()
        start.open([try sample("l.png", in: root)]); try await settled(start)
        var request: (urls: [URL], copy: Bool)?
        start.onNewProject = { request = ($0, $1) }
        let external = try sample("a.png")
        start.open([external])
        start.copyBeforeImport = false
        choose(start, .newProject)
        let (urls, copy) = try XCTUnwrap(request)
        XCTAssertFalse(copy)
        let created = makeModel()
        created.importIntoNewProject(urls, copy: copy)
        try await settled(created)
        XCTAssertEqual(created.items.map(\.url), [external])
        XCTAssertEqual(try files(in: mac), [])
        XCTAssertEqual(start.items.count, 1)
    }

    func testCopyCancelledOrInterruptedInTheNewProjectNeverTouchesTheStart() async throws {
        let start = makeModel()
        start.open([try sample("l.png", in: root)]); try await settled(start)
        let snapshot = start.projectSnapshot()
        let originals = try (1...4).map { try sample("p\($0).png") }

        let cancelled = makeModel(pick: .some(nil))
        cancelled.importIntoNewProject(originals, copy: true)
        try await settled(cancelled)
        XCTAssertTrue(cancelled.items.isEmpty)
        XCTAssertEqual(try files(in: mac), [])

        copier.slow(.milliseconds(150))
        let interrupted = makeModel()
        interrupted.importIntoNewProject(originals, copy: true)
        try await waitUntil { copier.copies >= 1 }
        interrupted.cancelCopy()
        try await settled(interrupted)
        XCTAssertLessThan(interrupted.items.count, 4)
        XCTAssertEqual(start.projectSnapshot(), snapshot, "The starting project is unchanged")
        XCTAssertEqual(start.items.count, 1)
    }
}
