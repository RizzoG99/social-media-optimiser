import XCTest
import AppKit
import SocialCore
@testable import SocialFrame

/// Formato del progetto `.socialframe` (#36, T-57). Il confronto con la fixture v1 scritta a mano
/// usa valori attesi scritti qui, non generati dal codice: un cambio involontario del formato fa
/// fallire questi test.
final class ProjectFileTests: XCTestCase {
    private var folder: URL!

    private let id1 = UUID(uuidString: "6F1C2A10-0000-4000-8000-000000000001")!
    private let id2 = UUID(uuidString: "6F1C2A10-0000-4000-8000-000000000002")!
    private let id3 = UUID(uuidString: "6F1C2A10-0000-4000-8000-000000000003")!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("project-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    /// Letta dai sorgenti (`exclude` in Package.swift): risorse nel target di test cambierebbero il
    /// `Bundle.module` che altri test usano per le stringhe della libreria.
    private var fixture: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/v1.socialframe")
    }

    /// Copia della fixture in una cartella temporanea, da alterare.
    private func fixtureCopy() throws -> URL {
        let copy = folder.appendingPathComponent("copia.socialframe")
        try FileManager.default.copyItem(at: fixture, to: copy)
        return copy
    }

    private func fixtureJSON() throws -> [String: Any] {
        let data = try Data(contentsOf: fixture.appendingPathComponent("project.json"))
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    /// Pacchetto con il solo `project.json` indicato.
    private func package(json object: Any) throws -> URL {
        try package(data: JSONSerialization.data(withJSONObject: object))
    }

    private func package(data: Data) throws -> URL {
        let url = folder.appendingPathComponent(UUID().uuidString + ".socialframe")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try data.write(to: url.appendingPathComponent("project.json"))
        return url
    }

    private func minimalPhoto(_ extra: [String: Any] = [:]) -> [String: Any] {
        ["id": id1.uuidString, "source": ["absolutePath": "/Users/esempio/a.jpg"]].merging(extra) { $1 }
    }

    private func preset(_ id: String) -> Preset { Preset.all.first { $0.id == id }! }

    // MARK: - Fixture v1

    func testFixtureV1DecodesToTheHandWrittenValues() throws {
        let contents = try ProjectPackage.read(fixture)
        let snapshot = contents.snapshot

        XCTAssertEqual(snapshot.settings, ProjectSettings(png: true, jpegQuality: 0.85, gridStyle: .goldenRatio,
                                                          gridOpacity: 0.5, showDestinationGuides: false))
        XCTAssertEqual(snapshot.activePhotoID, id2, "La foto attiva non è la prima")
        XCTAssertEqual(snapshot.photos.map(\.id), [id1, id2, id3], "Ordine del set")

        let first = snapshot.photos[0]
        XCTAssertEqual(first.url.path, "/Users/esempio/Progetti/Foto/DSCF0001.jpg")
        XCTAssertEqual(first.current, EditorSnapshot(edit: EditState(panX: 0.125, panY: -0.0625, zoom: 1.25),
                                                     preset: preset("instagram-portrait")))
        XCTAssertEqual(first.preserved, EditorSnapshot(edit: EditState(), preset: preset("instagram-portrait")))
        XCTAssertNil(first.exported)
        XCTAssertEqual(first.rating, .liked)
        XCTAssertEqual(first.bookmark, Data("bookmark-1".utf8))
        XCTAssertEqual(first.origin, FileOrigin(volumeURL: URL(fileURLWithPath: "/", isDirectory: true),
                                                volumeUUID: "0A1B2C3D-0000-4000-8000-00000000AAAA", volumeName: "Macintosh HD",
                                                relativePath: ["Users", "esempio", "Progetti", "Foto", "DSCF0001.jpg"],
                                                fileSize: 2_048_576,
                                                modificationDate: Date(timeIntervalSinceReferenceDate: 786_543_210.123456)))
        let thumbnail = try XCTUnwrap(contents.thumbnails[id1])
        XCTAssertEqual([thumbnail.width, thumbnail.height], [160, 128])
        XCTAssertNotNil(first.thumbnailJPEG)

        var edit = EditState(panX: -0.25, panY: 0.1, zoom: 2, straightenDegrees: -2.5, quarterTurns: 1,
                             cloneStrokes: [CloneStroke(sourceX: 0.2, sourceY: 0.3, targetX: 0.6, targetY: 0.7, radius: 0.05)])
        edit.outputSharpening = .standard
        let second = snapshot.photos[1]
        let exported = EditorSnapshot(edit: edit, preset: preset("youtube-thumbnail"))
        XCTAssertEqual(second.current, exported)
        XCTAssertEqual(second.preserved, exported)
        XCTAssertEqual(second.exported, exported, "Badge esportata")
        XCTAssertEqual(second.rating, .rejected)
        XCTAssertNil(second.bookmark)
        XCTAssertEqual(second.origin?.volumeName, "SD32")
        XCTAssertEqual(second.origin?.volumeUUID, "5E5E5E5E-0000-4000-8000-00000000BBBB")
        XCTAssertEqual(second.origin?.volumeURL.path, "/Volumes/SD32")
        XCTAssertEqual(second.origin?.relativePath, ["DCIM", "100MSDCF", "DSC00002.ARW"])
        XCTAssertEqual(second.origin?.fileSize, 25_165_824)
        XCTAssertEqual(second.origin?.modificationDate, Date(timeIntervalSinceReferenceDate: 786_000_000.5))
        XCTAssertNil(contents.thumbnails[id2], "Nessuna miniatura nel pacchetto: segnaposto")

        let third = snapshot.photos[2]
        let custom = Preset(id: "tiktok-cover", platform: .instagram, name: "Copertina TikTok", width: 1080, height: 1920)
        var thirdEdit = EditState(zoom: 1.5)
        thirdEdit.outputSharpening = .low
        XCTAssertEqual(third.current, EditorSnapshot(edit: thirdEdit, preset: custom))
        XCTAssertEqual(third.preserved, EditorSnapshot(edit: EditState(), preset: custom),
                       "Stesso preset personalizzato in tutti gli snapshot: il badge non cambia")
        XCTAssertFalse(custom.isInCatalog)
        XCTAssertNotNil(custom.catalogNote)
        XCTAssertNil(third.origin)
        XCTAssertEqual(third.rating, .none)
    }

    func testFixtureRoundTripKeepsEveryValue() throws {
        let original = try ProjectPackage.read(fixture).snapshot
        let copy = folder.appendingPathComponent("salvato.socialframe")
        try ProjectPackage.write(original, to: copy, writer: "test")
        let reread = try ProjectPackage.read(copy).snapshot
        XCTAssertEqual(reread, original)

        let written = try ProjectFile.decode(Data(contentsOf: copy.appendingPathComponent("project.json")))
        var expected = try ProjectFile.decode(Data(contentsOf: fixture.appendingPathComponent("project.json")))
        expected.writer = "test"
        // Il percorso relativo si ricalcola rispetto alla nuova posizione del progetto.
        for index in expected.photos.indices { expected.photos[index].source.relativePath = written.photos[index].source.relativePath }
        XCTAssertEqual(written, expected)
    }

    /// Le chiavi scritte sono quelle dello schema v1: un rinomino nel motore non le cambia.
    func testWrittenKeysAreTheV1Schema() throws {
        let copy = folder.appendingPathComponent("chiavi.socialframe")
        try ProjectPackage.write(try ProjectPackage.read(fixture).snapshot, to: copy)
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: copy.appendingPathComponent("project.json"))) as? [String: Any])
        XCTAssertEqual(Set(root.keys), ["formatVersion", "writer", "activePhotoID", "settings", "photos"])
        XCTAssertEqual(root["formatVersion"] as? Int, 1)
        let settings = try XCTUnwrap(root["settings"] as? [String: Any])
        XCTAssertEqual(Set(settings.keys), ["exportFormat", "jpegQuality", "grid", "gridOpacity", "destinationGuides"])
        let photos = try XCTUnwrap(root["photos"] as? [[String: Any]])
        XCTAssertEqual(Set(photos[1].keys), ["id", "rating", "preset", "edit", "preserved", "exported", "source"])
        XCTAssertEqual(Set(try XCTUnwrap(photos[1]["preset"] as? [String: Any]).keys), ["id", "platform", "name", "width", "height"])
        let edit = try XCTUnwrap(photos[1]["edit"] as? [String: Any])
        XCTAssertEqual(Set(edit.keys), ["panX", "panY", "zoom", "straightenDegrees", "quarterTurns", "sharpening", "cloneStrokes"])
        XCTAssertEqual(edit["sharpening"] as? String, "standard")
        let stroke = try XCTUnwrap((edit["cloneStrokes"] as? [[String: Any]])?.first)
        XCTAssertEqual(Set(stroke.keys), ["sourceX", "sourceY", "targetX", "targetY", "radius"])
        let source = try XCTUnwrap(photos[0]["source"] as? [String: Any])
        // `relativePath` manca solo perché la copia sta su un altro ramo del disco (vedi testRelativePath…).
        XCTAssertEqual(Set(source.keys), ["bookmark", "absolutePath", "volume", "pathInVolume", "fileSize", "modificationDate"])
        XCTAssertEqual(source["bookmark"] as? String, "Ym9va21hcmstMQ==")
        XCTAssertEqual(Set(try XCTUnwrap(source["volume"] as? [String: Any]).keys), ["uuid", "name", "path"])
    }

    func testPackageContainsOnlyTheDescriptionAndThumbnails() throws {
        let copy = folder.appendingPathComponent("contenuto.socialframe")
        try ProjectPackage.write(try ProjectPackage.read(fixture).snapshot, to: copy)
        let manager = FileManager.default
        XCTAssertEqual(Set(try manager.contentsOfDirectory(atPath: copy.path)), ["project.json", "Thumbnails"])
        XCTAssertEqual(try manager.contentsOfDirectory(atPath: copy.appendingPathComponent("Thumbnails").path),
                       ["6F1C2A10-0000-4000-8000-000000000001.jpg"])
    }

    // MARK: - Lettura tollerante

    func testUnknownKeysAreIgnored() throws {
        var object = try fixtureJSON()
        object["futureRootKey"] = ["anything": 1]
        var settings = try XCTUnwrap(object["settings"] as? [String: Any])
        settings["newSetting"] = true
        object["settings"] = settings
        var photos = try XCTUnwrap(object["photos"] as? [[String: Any]])
        photos[1]["colorLabel"] = "red"
        var edit = try XCTUnwrap(photos[1]["edit"] as? [String: Any])
        edit["exposure"] = 0.3
        photos[1]["edit"] = edit
        object["photos"] = photos
        let altered = try ProjectPackage.read(try package(json: object)).snapshot
        var expected = try ProjectPackage.read(fixture).snapshot
        // La miniatura non è nel pacchetto alterato.
        for index in expected.photos.indices { expected.photos[index].thumbnailJPEG = nil }
        XCTAssertEqual(altered, expected)
    }

    func testMissingFieldsTakeTheInitialValues() throws {
        let snapshot = try ProjectPackage.read(try package(json: ["formatVersion": 1, "photos": [minimalPhoto()]])).snapshot
        XCTAssertEqual(snapshot.settings, ProjectSettings())
        XCTAssertEqual(snapshot.activePhotoID, id1, "Senza foto attiva: la prima")
        let photo = try XCTUnwrap(snapshot.photos.first)
        XCTAssertEqual(photo.current, EditorSnapshot(edit: EditState(), preset: Preset.all[0]))
        XCTAssertEqual(photo.preserved, photo.current)
        XCTAssertNil(photo.exported)
        XCTAssertEqual(photo.rating, .none)
        XCTAssertNil(photo.origin)
        XCTAssertNil(photo.bookmark)

        let empty = try ProjectPackage.read(try package(json: ["formatVersion": 1])).snapshot
        XCTAssertEqual(empty, ProjectSnapshot())
    }

    func testUnknownValuesFallBackToDefaults() throws {
        let photo = minimalPhoto(["rating": "starred",
                                  "edit": ["sharpening": "extreme", "zoom": "molto", "quarterTurns": 7, "straightenDegrees": 90,
                                           "cloneStrokes": [["sourceX": 0.1], ["sourceX": 0.1, "sourceY": 0.2, "targetX": 0.3, "targetY": 0.4, "radius": 0.5]]]])
        let object: [String: Any] = ["formatVersion": 1, "activePhotoID": "non-un-uuid",
                                     "settings": ["exportFormat": "webp", "grid": "spirale", "gridOpacity": 5, "jpegQuality": "alta"],
                                     "photos": [photo, "non una foto"]]
        let snapshot = try ProjectPackage.read(try package(json: object)).snapshot
        XCTAssertEqual(snapshot.settings, ProjectSettings(png: false, jpegQuality: 0.95, gridStyle: .thirds, gridOpacity: 1,
                                                          showDestinationGuides: true))
        XCTAssertEqual(snapshot.photos.count, 1, "Un elemento illeggibile si scarta, gli altri restano")
        let edit = try XCTUnwrap(snapshot.photos.first).current.edit
        XCTAssertEqual(edit.outputSharpening, .none, "Nitidezza sconosciuta → nessuna")
        XCTAssertEqual(edit.zoom, 1)
        XCTAssertEqual(edit.quarterTurns, 3)
        XCTAssertEqual(edit.straightenDegrees, 45)
        XCTAssertEqual(edit.cloneStrokes, [CloneStroke(sourceX: 0.1, sourceY: 0.2, targetX: 0.3, targetY: 0.4, radius: 0.5)])
        XCTAssertEqual(snapshot.photos.first?.rating, PhotoRating.none)
    }

    func testDuplicateIDsAndPhotosWithoutAPathAreRepaired() throws {
        let object: [String: Any] = ["formatVersion": 1, "photos": [
            minimalPhoto(), minimalPhoto(["source": ["absolutePath": "/Users/esempio/b.jpg"]]), ["id": id3.uuidString]
        ]]
        let snapshot = try ProjectPackage.read(try package(json: object)).snapshot
        XCTAssertEqual(snapshot.photos.map(\.url.lastPathComponent), ["a.jpg", "b.jpg"])
        XCTAssertEqual(snapshot.photos[0].id, id1)
        XCTAssertNotEqual(snapshot.photos[1].id, id1)
    }

    // MARK: - Versioni

    func testNewerVersionIsRejectedAndTheFileIsUntouched() throws {
        var object = try fixtureJSON()
        object["formatVersion"] = 2
        let url = try package(json: object)
        let before = try Data(contentsOf: url.appendingPathComponent("project.json"))
        XCTAssertThrowsError(try ProjectPackage.read(url)) { error in
            XCTAssertEqual(error as? ProjectFileError, .newerVersion(2))
            XCTAssertEqual((error as? LocalizedError)?.errorDescription,
                           L10n.text("Il progetto è stato creato con una versione più recente di SocialFrame."))
        }
        XCTAssertEqual(try Data(contentsOf: url.appendingPathComponent("project.json")), before)
    }

    func testCorruptOrIncompleteDescriptionIsDamaged() throws {
        let cases: [(String, Data)] = [
            ("JSON troncato", Data(#"{"formatVersion": 1, "photos": ["#.utf8)),
            ("non JSON", Data("ciao".utf8)),
            ("array alla radice", Data("[1, 2]".utf8)),
            ("senza versione", Data(#"{"photos": []}"#.utf8)),
            ("versione testuale", Data(#"{"formatVersion": "1"}"#.utf8)),
            ("versione decimale", Data(#"{"formatVersion": 1.5}"#.utf8)),
            ("versione booleana", Data(#"{"formatVersion": true}"#.utf8))
        ]
        for (name, data) in cases {
            let url = try package(data: data)
            XCTAssertThrowsError(try ProjectPackage.read(url), name) { XCTAssertEqual($0 as? ProjectFileError, .damaged, name) }
            XCTAssertEqual(try Data(contentsOf: url.appendingPathComponent("project.json")), data, name)
        }
        let withoutDescription = folder.appendingPathComponent("vuoto.socialframe")
        try FileManager.default.createDirectory(at: withoutDescription, withIntermediateDirectories: true)
        XCTAssertThrowsError(try ProjectPackage.read(withoutDescription)) { XCTAssertEqual($0 as? ProjectFileError, .damaged) }
        XCTAssertThrowsError(try ProjectPackage.read(folder.appendingPathComponent("assente.socialframe"))) {
            XCTAssertEqual($0 as? ProjectFileError, .damaged)
        }
    }

    func testOlderVersionsMigrateWithPureStepsInOrder() throws {
        // Versione 0 fittizia: due passi registrati, applicati in ordine in memoria.
        let object: [String: Any] = ["formatVersion": 0, "photos": [["id": id1.uuidString, "path": "/Users/esempio/a.jpg"]]]
        let steps: [Int: ProjectMigration.Step] = [0: { old in
            var new = old
            new["photos"] = (old["photos"] as? [[String: Any]] ?? []).map { photo in
                var photo = photo
                photo["source"] = ["absolutePath": photo.removeValue(forKey: "path") ?? ""]
                return photo
            }
            new["writer"] = "migrato"
            return new
        }]
        let url = try package(json: object)
        let before = try Data(contentsOf: url.appendingPathComponent("project.json"))
        let wrapper = try FileWrapper(url: url, options: .immediate)
        let snapshot = try ProjectPackage.contents(of: wrapper, projectURL: url, migrationSteps: steps).snapshot
        XCTAssertEqual(snapshot.photos.map(\.url.path), ["/Users/esempio/a.jpg"])
        XCTAssertEqual(try ProjectFile.decode(before, migrationSteps: steps).writer, "migrato")
        XCTAssertEqual(try ProjectFile.decode(before, migrationSteps: steps).formatVersion, ProjectFile.currentVersion)
        XCTAssertEqual(try Data(contentsOf: url.appendingPathComponent("project.json")), before, "Il file non si riscrive")

        XCTAssertThrowsError(try ProjectFile.decode(before)) { XCTAssertEqual($0 as? ProjectFileError, .damaged, "Nessun passo dalla v0") }
        let migrated = try ProjectMigration.migrate(["formatVersion": 0, "a": 1], to: 2,
                                                    steps: [0: { var o = $0; o["a"] = 2; return o }, 1: { var o = $0; o["b"] = o["a"]; return o }])
        XCTAssertEqual(migrated["formatVersion"] as? Int, 2)
        XCTAssertEqual(migrated["b"] as? Int, 2, "Passi nell'ordine delle versioni")
    }

    // MARK: - Preset

    func testPresetIsResolvedByIDWithFallback() throws {
        XCTAssertEqual(PresetRecord(id: "instagram-portrait", platform: "instagram", name: "Vecchio nome", width: 1000, height: 1000).preset,
                       preset("instagram-portrait"), "Id nel catalogo: valori del catalogo")
        XCTAssertEqual(PresetRecord(id: "x-nuovo", platform: "", name: "Nuovo", width: 800, height: 600).preset,
                       Preset(id: "x-nuovo", platform: .x, name: "Nuovo", width: 800, height: 600), "Piattaforma dall'id")
        XCTAssertEqual(PresetRecord(id: "sconosciuto", platform: "myspace", name: "", width: 0, height: 600).preset, Preset.all[0],
                       "Senza dimensioni valide: il primo del catalogo")
        for preset in Preset.all { XCTAssertEqual(PresetRecord(preset).preset, preset) }
    }

    /// Un formato il cui id esiste ancora ma con dimensioni cambiate torna dal catalogo: lo snapshot
    /// esportato non coincide più e la foto risulta modificata (segnale corretto).
    func testCatalogDimensionChangeMarksThePhotoEdited() throws {
        var object = try fixtureJSON()
        var photos = try XCTUnwrap(object["photos"] as? [[String: Any]])
        // Progetto esportato quando la miniatura YouTube era 1280 × 720: tutti e tre i preset di allora.
        let old: [String: Any] = ["id": "youtube-thumbnail", "platform": "youtube", "name": "Miniatura", "width": 1280, "height": 720]
        photos[1]["preset"] = old
        for key in ["preserved", "exported"] {
            var snapshot = try XCTUnwrap(photos[1][key] as? [String: Any])
            snapshot["preset"] = old
            photos[1][key] = snapshot
        }
        object["photos"] = photos
        let url = try package(json: object)
        let photo = try ProjectPackage.read(url).snapshot.photos[1]
        XCTAssertEqual(photo.current.preset, preset("youtube-thumbnail"), "La modifica usa il catalogo attuale")
        XCTAssertEqual(photo.exported?.preset, Preset(id: "youtube-thumbnail", platform: .youtube, name: "Miniatura", width: 1280, height: 720),
                       "Lo snapshot esportato resta com'era")
        XCTAssertEqual(PhotoStatus.of(current: photo.current, preserved: photo.preserved, exported: photo.exported), .edited)

        // Andata e ritorno stabile: le dimensioni di allora restano nel file.
        let copy = folder.appendingPathComponent("storico.socialframe")
        try ProjectPackage.write(try ProjectPackage.read(url).snapshot, to: copy)
        XCTAssertEqual(try ProjectPackage.read(copy).snapshot.photos[1], photo)
    }

    // MARK: - Miniature

    func testMissingOrUnreadableThumbnailGivesAPlaceholder() throws {
        let copy = try fixtureCopy()
        let thumbnail = copy.appendingPathComponent("Thumbnails/6F1C2A10-0000-4000-8000-000000000001.jpg")
        let valid = try Data(contentsOf: thumbnail)
        try valid.prefix(valid.count / 2).write(to: thumbnail)
        XCTAssertNil(try ProjectPackage.read(copy).thumbnails[id1], "JPEG troncato: segnaposto, non righe grigie")

        try Data("non è un JPEG".utf8).write(to: thumbnail)
        var contents = try ProjectPackage.read(copy)
        XCTAssertNil(contents.thumbnails[id1])
        XCTAssertNil(contents.snapshot.photos[0].thumbnailJPEG, "Una miniatura illeggibile non si riscrive")
        XCTAssertEqual(contents.snapshot.photos.count, 3)

        try FileManager.default.removeItem(at: copy.appendingPathComponent("Thumbnails"))
        contents = try ProjectPackage.read(copy)
        XCTAssertTrue(contents.thumbnails.isEmpty)
        XCTAssertEqual(contents.snapshot.photos.map(\.id), [id1, id2, id3])
    }

    func testThumbnailIsAJPEGOnWhiteNoLargerThan160() throws {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let context = CGContext(data: nil, width: 400, height: 200, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 200, y: 0, width: 200, height: 200))  // metà sinistra trasparente
        let data = try XCTUnwrap(ProjectThumbnail.encode(context.makeImage()!))
        let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
        XCTAssertEqual(CGImageSourceGetType(source) as String?, "public.jpeg")
        let image = try XCTUnwrap(ProjectThumbnail.decode(data))
        XCTAssertEqual([image.width, image.height], [160, 80])
        let bitmap = NSBitmapImageRep(cgImage: image)
        let transparent = try XCTUnwrap(bitmap.colorAt(x: 20, y: 40)?.usingColorSpace(.sRGB))
        XCTAssertGreaterThan(transparent.redComponent, 0.95)
        XCTAssertGreaterThan(transparent.greenComponent, 0.95, "Trasparenza su bianco, non su nero")
        let red = try XCTUnwrap(bitmap.colorAt(x: 140, y: 40)?.usingColorSpace(.sRGB))
        XCTAssertGreaterThan(red.redComponent, 0.8)
        XCTAssertLessThan(red.greenComponent, 0.3)
    }

    // MARK: - Riferimento all'originale

    private func photoSnapshot(url: URL, bookmark: Data? = nil, origin: FileOrigin? = nil) -> PhotoSnapshot {
        let state = EditorSnapshot(edit: EditState(), preset: Preset.all[0])
        return PhotoSnapshot(id: UUID(), url: url, origin: origin, bookmark: bookmark, current: state, preserved: state,
                             exported: nil, rating: .none, thumbnailJPEG: nil)
    }

    func testSourceRecordHasBookmarkPathsAndIdentityOfARealFile() throws {
        let photos = folder.appendingPathComponent("Foto")
        try FileManager.default.createDirectory(at: photos, withIntermediateDirectories: true)
        let file = photos.appendingPathComponent("a.jpg")
        try Data(repeating: 7, count: 1234).write(to: file)
        let origin = try XCTUnwrap(FileOrigin.read(file))
        let project = folder.appendingPathComponent("Lavoro.socialframe")
        let record = SourceRecord(photo: photoSnapshot(url: file, origin: origin), projectURL: project)

        XCTAssertEqual(record.relativePath, "Foto/a.jpg")
        XCTAssertEqual(record.absolutePath, file.path)
        XCTAssertEqual(record.fileSize, 1234)
        XCTAssertEqual(record.volume?.name, origin.volumeName)
        XCTAssertEqual(record.pathInVolume, origin.relativePath)
        let bookmark = try XCTUnwrap(record.bookmark)
        // Normale, non security-scoped: si risolve senza ambito, e porta dimensione e volume.
        var stale = false
        let resolved = try URL(resolvingBookmarkData: bookmark, options: [.withoutUI, .withoutMounting], bookmarkDataIsStale: &stale)
        XCTAssertEqual(resolved.resolvingSymlinksInPath().path, file.resolvingSymlinksInPath().path)
        let values = URL.resourceValues(forKeys: [.fileSizeKey, .volumeNameKey], fromBookmarkData: bookmark)
        XCTAssertEqual(values?.fileSize, 1234)
        XCTAssertEqual(values?.volumeName, origin.volumeName)

        // Le date restano esatte nel JSON: F-16 le confronta senza tolleranza.
        try ProjectPackage.write(ProjectSnapshot(photos: [photoSnapshot(url: file, origin: origin)]), to: project)
        let reread = try XCTUnwrap(ProjectPackage.read(project).snapshot.photos.first?.origin)
        XCTAssertEqual(reread, origin)
        XCTAssertTrue(reread.sameFile(as: origin))
    }

    func testStoredBookmarkSurvivesWhenTheOriginalIsUnreachable() throws {
        let missing = URL(fileURLWithPath: "/Volumes/SCHEDA-ASSENTE-\(UUID().uuidString)/DCIM/a.jpg")
        let old = Data("segnalibro salvato".utf8)
        XCTAssertEqual(SourceRecord(photo: photoSnapshot(url: missing, bookmark: old), projectURL: nil).bookmark, old)
        XCTAssertNil(SourceRecord(photo: photoSnapshot(url: missing), projectURL: nil).bookmark)
    }

    func testRelativePathFromTheProjectFolder() {
        let project = URL(fileURLWithPath: "/Users/esempio/Progetti/Matrimonio.socialframe")
        func relative(_ path: String) -> String? {
            SourceRecord.relativePath(of: URL(fileURLWithPath: path), from: project.deletingLastPathComponent())
        }
        XCTAssertEqual(relative("/Users/esempio/Progetti/Foto/a.jpg"), "Foto/a.jpg")
        XCTAssertEqual(relative("/Users/esempio/Immagini/a.jpg"), "../Immagini/a.jpg")
        XCTAssertNil(relative("/Volumes/SD/DCIM/a.jpg"), "Altro volume: nessun percorso relativo")
        XCTAssertNil(SourceRecord(photo: photoSnapshot(url: URL(fileURLWithPath: "/tmp/a.jpg")), projectURL: nil).relativePath,
                     "Senza destinazione (Senza titolo) solo il percorso assoluto")
    }
}
