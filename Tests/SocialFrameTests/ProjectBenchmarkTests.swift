import XCTest
import AppKit
import SwiftUI
import SocialCore
@testable import SocialFrame

/// Misure di un progetto da 500 foto (#37): non sono test di correttezza e non falliscono per i
/// tempi. Girano solo con `SOCIALFRAME_BENCHMARK=1` e scrivono i numeri nel registro del test;
/// i risultati sono in `docs/verifica.md`.
@MainActor
final class ProjectBenchmarkTests: XCTestCase {
    private var folder: URL!

    override func setUp() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["SOCIALFRAME_BENCHMARK"] == "1", "Solo con SOCIALFRAME_BENCHMARK=1")
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("project-benchmark-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        if let folder { try? FileManager.default.removeItem(at: folder) }
    }

    private func milliseconds(_ body: () throws -> Void) rethrows -> Double {
        let start = DispatchTime.now().uptimeNanoseconds
        try body()
        return Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
    }

    /// Fotografia di 500 foto reali (piccole), con miniatura codificata, segnalibro e identità.
    private func snapshot(count: Int) throws -> ProjectSnapshot {
        let photos = folder.appendingPathComponent("Foto", isDirectory: true)
        try FileManager.default.createDirectory(at: photos, withIntermediateDirectories: true)
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 320, pixelsHigh: 240, bitsPerSample: 8,
                                      samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                      bytesPerRow: 0, bitsPerPixel: 0)!
        for y in 0..<240 { for x in 0..<320 {
            bitmap.setColor(NSColor(red: CGFloat(x) / 320, green: CGFloat(y) / 240, blue: 0.4, alpha: 1), atX: x, y: y)
        } }
        let data = bitmap.representation(using: .png, properties: [:])!
        let thumbnail = ProjectThumbnail.encode(bitmap.cgImage!)
        var result = ProjectSnapshot()
        for index in 0..<count {
            let url = photos.appendingPathComponent(String(format: "IMG_%04d.png", index))
            try data.write(to: url)
            var edit = EditState()
            edit.quarterTurns = index % 4
            edit.cloneStrokes = [CloneStroke(sourceX: 0.1, sourceY: 0.2, targetX: 0.3, targetY: 0.4, radius: 0.05)]
            let current = EditorSnapshot(edit: edit, preset: Preset.all[index % Preset.all.count])
            result.photos.append(PhotoSnapshot(id: UUID(), url: url, origin: FileOrigin.read(url),
                                               bookmark: SourceRecord.makeBookmark(for: url), current: current,
                                               preserved: EditorSnapshot(edit: EditState(), preset: current.preset),
                                               exported: nil, rating: .none, thumbnailJPEG: thumbnail))
        }
        result.activePhotoID = result.photos[count / 2].id
        return result
    }

    func testFiveHundredPhotoProject() async throws {
        let count = 500
        let snapshot = try snapshot(count: count)
        let url = folder.appendingPathComponent("Grande.socialframe")
        var wrapper: FileWrapper!
        let encode = try milliseconds { wrapper = try ProjectPackage.fileWrapper(for: snapshot, projectURL: url) }
        let write = try milliseconds { try wrapper.write(to: url, options: .atomic, originalContentsURL: nil) }
        let size = (try FileManager.default.subpathsOfDirectory(atPath: url.path)).reduce(0) { total, path in
            total + ((try? FileManager.default.attributesOfItem(atPath: url.appendingPathComponent(path).path)[.size] as? Int) ?? 0)
        }

        var read: FileWrapper!
        let fileWrapper = try milliseconds { read = try FileWrapper(url: url, options: .immediate) }
        let json = read.fileWrappers![ProjectFile.descriptionName]!.regularFileContents!
        let decodeJSON = try milliseconds { _ = try ProjectFile.decode(json).snapshot(projectURL: url) }
        var contents: ProjectContents!
        let decodeAll = try milliseconds { contents = try ProjectPackage.contents(of: read, projectURL: url) }

        let model = EditorModel()
        let restore = milliseconds { model.restore(from: contents) }
        let take = milliseconds { _ = model.projectSnapshot() }

        let resolve = milliseconds {
            for photo in snapshot.photos {
                var stale = false
                _ = try? URL(resolvingBookmarkData: photo.bookmark!, options: [.withoutUI, .withoutMounting],
                             relativeTo: nil, bookmarkDataIsStale: &stale)
            }
        }
        let identity = milliseconds { for photo in snapshot.photos { _ = FileOrigin.read(photo.url) } }

        // Lavoro del MainActor a ogni evento del model (pan, fotogramma): ogni porzione di ADR-016
        // rilegge i propri valori; con 500 foto pesano pellicola e conteggi. Dal #47 la pellicola
        // rilegge a ogni evento solo la foto attiva; la lettura completa resta a parte, perché
        // la pellicola la ripete quando cambia l'elenco `items` (miniatura, valutazione…).
        let rounds = 200
        let store = FilmstripStore(model: model)
        let slices = milliseconds {
            for _ in 0..<rounds {
                _ = ShellValues(model); _ = InspectorValues(model); _ = StatusValues(model)
                store.update(); _ = model.windowSubtitle
            }
        } / Double(rounds)
        let filmstrip = milliseconds { for _ in 0..<rounds { store.update() } } / Double(rounds)
        let fullRead = milliseconds { for _ in 0..<rounds { _ = FilmstripValues(model) } } / Double(rounds)

        // Fotogramma dell'anteprima (fuori dal MainActor nell'app) su una foto da 12 MP, per
        // confronto con il lavoro del MainActor.
        let context = CGContext(data: nil, width: 4000, height: 3000, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.setFillColor(red: 0.2, green: 0.5, blue: 0.7, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 4000, height: 3000))
        context.setFillColor(red: 0.9, green: 0.6, blue: 0.1, alpha: 1)
        context.fillEllipse(in: CGRect(x: 800, y: 600, width: 2400, height: 1800))
        let large = folder.appendingPathComponent("grande.jpg")
        try NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .jpeg, properties: [:])!.write(to: large)
        let document = try ImageDocument(url: large)
        let renderer = ImageRenderer()
        var edit = EditState()
        edit.straightenDegrees = 2
        _ = try renderer.render(document: document, preset: Preset.all[0], edit: edit, maxPixelSize: 1400, allowProxy: true)
        let frame = try milliseconds {
            for step in 0..<10 {
                edit.panX = Double(step) * 0.01
                _ = try renderer.render(document: document, preset: Preset.all[0], edit: edit, maxPixelSize: 1400, allowProxy: true)
            }
        } / 10

        let report = String(format: """
            Progetto da %d foto (%.1f MB)
            codifica pacchetto (fuori dal MainActor) %.1f ms · scrittura %.1f ms
            lettura FileWrapper %.1f ms · decodifica JSON %.1f ms · JSON + miniature %.1f ms
            restore sul MainActor %.1f ms · fotografia sul MainActor %.2f ms
            risoluzione segnalibri %.1f ms · lettura identità %.1f ms
            porzioni per evento del model %.3f ms (di cui pellicola %.3f ms) · lettura completa della pellicola %.3f ms
            fotogramma dell'anteprima 1400 px da 12 MP (fuori dal MainActor) %.1f ms
            """, count, Double(size) / 1_000_000, encode, write, fileWrapper, decodeJSON, decodeAll, restore, take, resolve, identity,
            slices, filmstrip, fullRead, frame)
        print(report)
        XCTContext.runActivity(named: report) { _ in }
    }

    // MARK: - Pellicola con 500 foto (#47)

    /// Esegue il run loop principale finché non restano blocchi pronti: le porzioni di ADR-016
    /// leggono il model al giro successivo.
    private func drain() {
        for _ in 0..<4 { RunLoop.main.run(mode: .default, before: Date()) }
    }

    private func settle(_ seconds: Double = 0.3, until condition: () -> Bool = { true }) {
        let deadline = Date().addingTimeInterval(10)
        let minimum = Date().addingTimeInterval(seconds)
        while Date() < deadline, Date() < minimum || !condition() { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
    }

    /// Osservatore della pellicola senza vista: lo stesso lavoro del MainActor che la vista fa a
    /// ogni evento del model.
    /// Prima di #47 era `ModelSlice(model: model, read: FilmstripValues.init)`.
    private func filmstripObserver(_ model: EditorModel) -> AnyObject {
        FilmstripStore(model: model)
    }

    /// Tempi per evento del model: `main` è il solo lavoro del MainActor della pellicola (senza
    /// vista), `hosted` include l'aggiornamento della vista SwiftUI in una finestra.
    private struct EventTimes { var pan = 0.0, rating = 0.0, select = 0.0 }

    private func measureEvents(_ model: EditorModel, window: NSWindow?) -> EventTimes {
        func layout() {
            guard let window else { return }
            window.contentView?.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
        }
        var times = EventTimes()
        let middle = model.items.count / 2
        // Trascinamento: 200 eventi come quelli del canvas.
        model.beginInteraction()
        let origin = model.edit
        let pans = 200
        times.pan = milliseconds {
            for step in 1...pans {
                model.pan(from: origin, translationX: Double(step % 40) * 0.002, translationY: 0)
                drain(); layout()
            }
        } / Double(pans)
        model.endInteraction()
        settle(until: { !model.isRendering })
        // Valutazione di una foto visibile accanto a quella attiva.
        let rated = model.items[middle + 1].id
        let ratings = 50
        times.rating = milliseconds {
            for round in 0..<ratings {
                model.setRating(round.isMultiple(of: 2) ? .liked : .none, for: rated)
                drain(); layout()
            }
        } / Double(ratings)
        settle(0.1)
        // Cambio foto: solo il primo giro (la decodifica arriva dopo, fuori misura).
        let selections = 20
        var total = 0.0
        for round in 0..<selections {
            let target = model.items[middle + (round.isMultiple(of: 2) ? 2 : 0)].id
            total += milliseconds { model.select(target); drain(); layout() }
            settle(0.05, until: { !model.isLoading && !model.isRendering })
        }
        times.select = total / Double(selections)
        return times
    }

    func testFilmstripWithFiveHundredPhotos() throws {
        let count = 500
        let snapshot = try snapshot(count: count)
        let url = folder.appendingPathComponent("Pellicola.socialframe")
        try ProjectPackage.fileWrapper(for: snapshot, projectURL: url).write(to: url, options: .atomic, originalContentsURL: nil)
        let contents = try ProjectPackage.contents(of: FileWrapper(url: url, options: .immediate), projectURL: url)

        // Riferimento: il model da solo, senza pellicola.
        let alone = EditorModel()
        alone.restore(from: contents)
        settle(0.5, until: { alone.document != nil && !alone.isLoading && !alone.isRendering })
        let none = measureEvents(alone, window: nil)

        // Solo MainActor: osservatore senza vista.
        let bare = EditorModel()
        bare.restore(from: contents)
        settle(0.5, until: { bare.document != nil && !bare.isLoading && !bare.isRendering })
        var observer: AnyObject? = filmstripObserver(bare)
        drain()
        let main = measureEvents(bare, window: nil)
        observer = nil
        _ = observer

        // Con la vista: la pellicola reale in una finestra non mostrata, 1400 × 100 punti.
        let model = EditorModel()
        model.restore(from: contents)
        settle(0.5, until: { model.document != nil && !model.isLoading && !model.isRendering })
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 1400, height: 100), styleMask: [.titled],
                              backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: FilmstripView(model: model))
        window.contentView?.layoutSubtreeIfNeeded(); window.displayIfNeeded()
        settle(0.2)
        let hosted = measureEvents(model, window: window)
        window.contentView = nil

        let report = String(format: """
            Pellicola, %d foto, ms per evento (model da solo / + porzione della pellicola / + vista SwiftUI)
            trascinamento %.3f / %.3f / %.3f
            valutazione %.3f / %.3f / %.3f
            cambio foto %.3f / %.3f / %.3f
            """, count, none.pan, main.pan, hosted.pan, none.rating, main.rating, hosted.rating,
            none.select, main.select, hosted.select)
        print(report)
        XCTContext.runActivity(named: report) { _ in }
    }
}
