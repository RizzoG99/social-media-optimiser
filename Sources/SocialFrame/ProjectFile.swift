import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import SocialCore

// Formato del progetto `.socialframe` (#36, ADR-022). Il pacchetto contiene solo
// `project.json` e `Thumbnails/<id>.jpg`: gli originali non si copiano né si modificano.
//
// Tre livelli, nessuno dei quali è in `SocialCore`:
// - `ProjectSnapshot`: fotografia di valori presa sul MainActor da `EditorModel.projectSnapshot()`;
// - `ProjectFile` e i suoi record: lo schema JSON, con chiavi e valori scritti a mano. Mai
//   `Codable` sintetizzato sui tipi del motore: rinominare una proprietà di `EditState` non deve
//   cambiare il formato in silenzio. Aggiornare insieme `EditState` ⇄ `EditRecord`;
// - `ProjectPackage`: lettura e scrittura del pacchetto come `FileWrapper`, fuori dal MainActor.

// MARK: - Fotografia di valori

/// Impostazioni del lavoro salvate nel progetto (decisione del 3 dicembre 2026). Pellicola e
/// sfondo del canvas restano preferenze dell'app.
struct ProjectSettings: Equatable, Sendable {
    var png = false
    var jpegQuality = 0.95
    var gridStyle = CompositionGrid.thirds
    var gridOpacity = 0.75
    var showDestinationGuides = true
}

/// Una foto del progetto come valore. Per la foto attiva i campi vengono dalle proprietà
/// dell'editor, non da `PhotoItem` (nessun `stashActive`).
struct PhotoSnapshot: Equatable, Sendable {
    var id: UUID
    var url: URL
    var origin: FileOrigin?
    var bookmark: Data?
    var current: EditorSnapshot
    var preserved: EditorSnapshot
    var exported: EditorSnapshot?
    var rating: PhotoRating
    /// Miniatura già codificata (`ProjectThumbnail.encode`), o `nil`: segnaposto.
    var thumbnailJPEG: Data?
}

/// Tutto ciò che il progetto salva. Mai: cronologia, filtro della pellicola, `EditorViewState`,
/// disponibilità di F-16.
struct ProjectSnapshot: Equatable, Sendable {
    var activePhotoID: UUID?
    var settings = ProjectSettings()
    var photos: [PhotoSnapshot] = []

    /// Ciò che decide se il progetto è modificato rispetto al file (#41): tutto tranne miniature e
    /// segnalibri, che si rifanno senza una modifica dell'utente (miniatura dopo la decodifica,
    /// segnalibro scaduto rigenerato).
    var savedContent: ProjectSnapshot {
        var content = self
        for index in content.photos.indices {
            content.photos[index].thumbnailJPEG = nil
            content.photos[index].bookmark = nil
        }
        return content
    }
}

/// Contenuto letto da un pacchetto, pronto per `EditorModel.restore(from:)`: le miniature sono
/// già decodificate fuori dal MainActor.
struct ProjectContents: @unchecked Sendable {
    var snapshot: ProjectSnapshot
    /// Solo le miniature leggibili; le altre foto mostrano il segnaposto.
    var thumbnails: [UUID: CGImage] = [:]
    /// Percorsi salvati di ogni originale, per la ricerca alla riapertura (#37).
    var locations: [UUID: PhotoLocations] = [:]
}

/// Percorsi assoluto e relativo (risolto dalla cartella del progetto) salvati per un originale.
struct PhotoLocations: Equatable, Sendable {
    var absolute: URL?
    var relative: URL?
}

// MARK: - Errori

enum ProjectFileError: LocalizedError, Equatable {
    /// `formatVersion` più recente di quello supportato: il progetto non si apre (e non si riscrive).
    case newerVersion(Int)
    /// `project.json` mancante, non JSON o senza una versione leggibile.
    case damaged

    var errorDescription: String? {
        switch self {
        case .newerVersion: return L10n.text("Il progetto è stato creato con una versione più recente di SocialFrame.")
        case .damaged: return L10n.text("Il progetto è danneggiato e non si può aprire.")
        }
    }
}

// MARK: - Schema JSON

/// Radice di `project.json`.
struct ProjectFile: Equatable {
    static let currentVersion = 1
    static let fileExtension = "socialframe"
    static let descriptionName = "project.json"
    static let thumbnailsName = "Thumbnails"

    var formatVersion = ProjectFile.currentVersion
    /// Versione dell'app che ha scritto il file, solo informativa.
    var writer = ""
    var activePhotoID: UUID?
    var settings = SettingsRecord()
    var photos: [PhotoRecord] = []

    /// Versione dell'app per `writer`.
    static var currentWriter: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }
}

struct SettingsRecord: Equatable {
    var exportFormat = "jpeg"
    var jpegQuality = 0.95
    var grid = "thirds"
    var gridOpacity = 0.75
    var destinationGuides = true
}

struct PhotoRecord: Equatable {
    var id = UUID()
    var rating = "none"
    var preset = PresetRecord()
    var edit = EditRecord()
    /// Ultimo stato che non richiede protezione (iniziale o esportato).
    var preserved: SnapshotRecord?
    /// Ultimo stato esportato, per il badge di F-12.
    var exported: SnapshotRecord?
    var source = SourceRecord()
}

struct SnapshotRecord: Equatable {
    var preset = PresetRecord()
    var edit = EditRecord()
}

/// Preset per id, con piattaforma, nome e dimensioni di riserva per un formato tolto dal catalogo.
struct PresetRecord: Equatable {
    var id = ""
    var platform = ""
    var name = ""
    var width = 0
    var height = 0
}

/// `EditState` nel file. Ogni proprietà del motore ha qui una chiave esplicita.
struct EditRecord: Equatable {
    var panX = 0.0
    var panY = 0.0
    var zoom = 1.0
    var straightenDegrees = 0.0
    var quarterTurns = 0
    var sharpening = "none"
    var cloneStrokes: [CloneRecord] = []
}

struct CloneRecord: Equatable {
    var sourceX = 0.0, sourceY = 0.0, targetX = 0.0, targetY = 0.0, radius = 0.0
}

/// Riferimento all'originale: segnalibro, percorsi e identità di F-16. Qui solo creazione e
/// codifica; la ricerca alla riapertura è `OriginalResolver` (#37).
struct SourceRecord: Equatable {
    /// Segnalibro normale (non security-scoped) con nome e UUID del volume, dimensione e data.
    var bookmark: Data?
    /// Percorso POSIX relativo alla cartella che contiene il progetto (`../Foto/a.jpg`).
    var relativePath: String?
    var absolutePath: String?
    var volume: VolumeRecord?
    /// Componenti del percorso sotto la radice del volume.
    var pathInVolume: [String]?
    var fileSize: Int?
    /// Secondi dal 1° gennaio 2001 (`timeIntervalSinceReferenceDate`), senza arrotondamenti: F-16
    /// confronta la data esattamente.
    var modificationDate: Double?
}

struct VolumeRecord: Equatable {
    var uuid: String?
    var name = ""
    var path = ""
}

// MARK: Codifica con chiavi fisse e lettura tollerante

private extension KeyedDecodingContainer {
    /// Valore presente e del tipo giusto, altrimenti `nil`: chiavi mancanti o con un tipo
    /// inatteso prendono il valore iniziale invece di rendere illeggibile il progetto.
    func lenient<T: Decodable>(_ type: T.Type, _ key: Key) -> T? {
        (try? decodeIfPresent(type, forKey: key)) ?? nil
    }
}

/// Elemento di un array che si scarta se illeggibile, invece di scartare l'array intero.
private struct Lossy<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws { value = try? T(from: decoder) }
}

extension ProjectFile: Codable {
    enum CodingKeys: String, CodingKey { case formatVersion, writer, activePhotoID, settings, photos }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        formatVersion = c.lenient(Int.self, .formatVersion) ?? ProjectFile.currentVersion
        writer = c.lenient(String.self, .writer) ?? ""
        activePhotoID = c.lenient(String.self, .activePhotoID).flatMap(UUID.init(uuidString:))
        settings = c.lenient(SettingsRecord.self, .settings) ?? SettingsRecord()
        photos = (c.lenient([Lossy<PhotoRecord>].self, .photos) ?? []).compactMap(\.value)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(formatVersion, forKey: .formatVersion)
        try c.encode(writer, forKey: .writer)
        try c.encodeIfPresent(activePhotoID?.uuidString, forKey: .activePhotoID)
        try c.encode(settings, forKey: .settings)
        try c.encode(photos, forKey: .photos)
    }
}

extension SettingsRecord: Codable {
    enum CodingKeys: String, CodingKey { case exportFormat, jpegQuality, grid, gridOpacity, destinationGuides }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let initial = SettingsRecord()
        exportFormat = c.lenient(String.self, .exportFormat) ?? initial.exportFormat
        jpegQuality = c.lenient(Double.self, .jpegQuality) ?? initial.jpegQuality
        grid = c.lenient(String.self, .grid) ?? initial.grid
        gridOpacity = c.lenient(Double.self, .gridOpacity) ?? initial.gridOpacity
        destinationGuides = c.lenient(Bool.self, .destinationGuides) ?? initial.destinationGuides
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(exportFormat, forKey: .exportFormat)
        try c.encode(jpegQuality, forKey: .jpegQuality)
        try c.encode(grid, forKey: .grid)
        try c.encode(gridOpacity, forKey: .gridOpacity)
        try c.encode(destinationGuides, forKey: .destinationGuides)
    }
}

extension PhotoRecord: Codable {
    enum CodingKeys: String, CodingKey { case id, rating, preset, edit, preserved, exported, source }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.lenient(String.self, .id).flatMap(UUID.init(uuidString:)) ?? UUID()
        rating = c.lenient(String.self, .rating) ?? "none"
        preset = c.lenient(PresetRecord.self, .preset) ?? PresetRecord()
        edit = c.lenient(EditRecord.self, .edit) ?? EditRecord()
        preserved = c.lenient(SnapshotRecord.self, .preserved)
        exported = c.lenient(SnapshotRecord.self, .exported)
        source = c.lenient(SourceRecord.self, .source) ?? SourceRecord()
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id.uuidString, forKey: .id)
        try c.encode(rating, forKey: .rating)
        try c.encode(preset, forKey: .preset)
        try c.encode(edit, forKey: .edit)
        try c.encodeIfPresent(preserved, forKey: .preserved)
        try c.encodeIfPresent(exported, forKey: .exported)
        try c.encode(source, forKey: .source)
    }
}

extension SnapshotRecord: Codable {
    enum CodingKeys: String, CodingKey { case preset, edit }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        preset = c.lenient(PresetRecord.self, .preset) ?? PresetRecord()
        edit = c.lenient(EditRecord.self, .edit) ?? EditRecord()
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(preset, forKey: .preset)
        try c.encode(edit, forKey: .edit)
    }
}

extension PresetRecord: Codable {
    enum CodingKeys: String, CodingKey { case id, platform, name, width, height }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.lenient(String.self, .id) ?? ""
        platform = c.lenient(String.self, .platform) ?? ""
        name = c.lenient(String.self, .name) ?? ""
        width = c.lenient(Int.self, .width) ?? 0
        height = c.lenient(Int.self, .height) ?? 0
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(platform, forKey: .platform)
        try c.encode(name, forKey: .name)
        try c.encode(width, forKey: .width)
        try c.encode(height, forKey: .height)
    }
}

extension EditRecord: Codable {
    enum CodingKeys: String, CodingKey { case panX, panY, zoom, straightenDegrees, quarterTurns, sharpening, cloneStrokes }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        panX = c.lenient(Double.self, .panX) ?? 0
        panY = c.lenient(Double.self, .panY) ?? 0
        zoom = c.lenient(Double.self, .zoom) ?? 1
        straightenDegrees = c.lenient(Double.self, .straightenDegrees) ?? 0
        quarterTurns = c.lenient(Int.self, .quarterTurns) ?? 0
        sharpening = c.lenient(String.self, .sharpening) ?? "none"
        cloneStrokes = (c.lenient([Lossy<CloneRecord>].self, .cloneStrokes) ?? []).compactMap(\.value)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(panX, forKey: .panX)
        try c.encode(panY, forKey: .panY)
        try c.encode(zoom, forKey: .zoom)
        try c.encode(straightenDegrees, forKey: .straightenDegrees)
        try c.encode(quarterTurns, forKey: .quarterTurns)
        try c.encode(sharpening, forKey: .sharpening)
        try c.encode(cloneStrokes, forKey: .cloneStrokes)
    }
}

extension CloneRecord: Codable {
    enum CodingKeys: String, CodingKey { case sourceX, sourceY, targetX, targetY, radius }

    /// Un timbro senza tutte le coordinate non si può applicare: si scarta (`Lossy`).
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sourceX = try c.decode(Double.self, forKey: .sourceX)
        sourceY = try c.decode(Double.self, forKey: .sourceY)
        targetX = try c.decode(Double.self, forKey: .targetX)
        targetY = try c.decode(Double.self, forKey: .targetY)
        radius = try c.decode(Double.self, forKey: .radius)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(sourceX, forKey: .sourceX)
        try c.encode(sourceY, forKey: .sourceY)
        try c.encode(targetX, forKey: .targetX)
        try c.encode(targetY, forKey: .targetY)
        try c.encode(radius, forKey: .radius)
    }
}

extension SourceRecord: Codable {
    enum CodingKeys: String, CodingKey { case bookmark, relativePath, absolutePath, volume, pathInVolume, fileSize, modificationDate }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // `Data` in JSON è una stringa base64.
        bookmark = c.lenient(Data.self, .bookmark)
        relativePath = c.lenient(String.self, .relativePath)
        absolutePath = c.lenient(String.self, .absolutePath)
        volume = c.lenient(VolumeRecord.self, .volume)
        pathInVolume = c.lenient([String].self, .pathInVolume)
        fileSize = c.lenient(Int.self, .fileSize)
        modificationDate = c.lenient(Double.self, .modificationDate)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(bookmark?.base64EncodedString(), forKey: .bookmark)
        try c.encodeIfPresent(relativePath, forKey: .relativePath)
        try c.encodeIfPresent(absolutePath, forKey: .absolutePath)
        try c.encodeIfPresent(volume, forKey: .volume)
        try c.encodeIfPresent(pathInVolume, forKey: .pathInVolume)
        try c.encodeIfPresent(fileSize, forKey: .fileSize)
        try c.encodeIfPresent(modificationDate, forKey: .modificationDate)
    }
}

extension VolumeRecord: Codable {
    enum CodingKeys: String, CodingKey { case uuid, name, path }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        uuid = c.lenient(String.self, .uuid)
        name = c.lenient(String.self, .name) ?? ""
        path = c.lenient(String.self, .path) ?? ""
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(uuid, forKey: .uuid)
        try c.encode(name, forKey: .name)
        try c.encode(path, forKey: .path)
    }
}

// MARK: - Versioni e migrazioni

enum ProjectMigration {
    /// Passo puro da una versione alla successiva, sull'oggetto JSON in memoria.
    typealias Step = ([String: Any]) throws -> [String: Any]

    /// Passi noti, per versione di partenza (`n` → `n + 1`). Nessuno: la v1 è la prima.
    static let steps: [Int: Step] = [:]

    /// Porta l'oggetto alla versione `target` applicando i passi in ordine. Una versione più
    /// recente o senza passi verso la corrente rende il file illeggibile; il file su disco non
    /// si tocca: il formato corrente si scrive solo al salvataggio successivo.
    static func migrate(_ object: [String: Any], to target: Int = ProjectFile.currentVersion,
                        steps: [Int: Step] = steps) throws -> [String: Any] {
        guard let version = (object[ProjectFile.CodingKeys.formatVersion.rawValue] as? NSNumber).flatMap(exactInt) else {
            throw ProjectFileError.damaged
        }
        if version > target { throw ProjectFileError.newerVersion(version) }
        var object = object, current = version
        while current < target {
            guard let step = steps[current] else { throw ProjectFileError.damaged }
            object = try step(object)
            current += 1
            object[ProjectFile.CodingKeys.formatVersion.rawValue] = current
        }
        return object
    }

    /// Solo numeri interi (non booleani né decimali).
    private static func exactInt(_ number: NSNumber) -> Int? {
        guard CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        let value = number.doubleValue
        guard value.rounded() == value, abs(value) < 1e9 else { return nil }
        return Int(value)
    }
}

extension ProjectFile {
    /// Legge `project.json`: versione, migrazioni pure, poi lettura tollerante dei record.
    static func decode(_ data: Data, migrationSteps: [Int: ProjectMigration.Step] = ProjectMigration.steps) throws -> ProjectFile {
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw ProjectFileError.damaged
        }
        let migrated = try ProjectMigration.migrate(object, steps: migrationSteps)
        // Nella versione corrente si decodificano i byte originali, senza riserializzare.
        let unchanged = (object[CodingKeys.formatVersion.rawValue] as? NSNumber)?.intValue == ProjectFile.currentVersion
        let json = unchanged ? data : try JSONSerialization.data(withJSONObject: migrated)
        do {
            var file = try JSONDecoder().decode(ProjectFile.self, from: json)
            file.formatVersion = ProjectFile.currentVersion
            return file
        } catch {
            throw ProjectFileError.damaged
        }
    }

    /// JSON leggibile e stabile (chiavi ordinate) per i confronti.
    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }
}

// MARK: - Mappature EditState ⇄ record (aggiornare insieme)

extension EditRecord {
    init(_ edit: EditState) {
        panX = edit.panX; panY = edit.panY; zoom = edit.zoom
        straightenDegrees = edit.straightenDegrees; quarterTurns = edit.quarterTurns
        sharpening = Self.name(of: edit.outputSharpening)
        cloneStrokes = edit.cloneStrokes.map {
            CloneRecord(sourceX: $0.sourceX, sourceY: $0.sourceY, targetX: $0.targetX, targetY: $0.targetY, radius: $0.radius)
        }
    }

    /// Valori fuori dai limiti dell'editor riportati nei limiti; nitidezza sconosciuta → nessuna.
    var editState: EditState {
        var edit = EditState(panX: panX.isFinite ? panX : 0, panY: panY.isFinite ? panY : 0,
                             zoom: zoom.isFinite ? min(8, max(1, zoom)) : 1,
                             straightenDegrees: straightenDegrees.isFinite ? min(45, max(-45, straightenDegrees)) : 0,
                             quarterTurns: ((quarterTurns % 4) + 4) % 4,
                             cloneStrokes: cloneStrokes.map {
                                 CloneStroke(sourceX: $0.sourceX, sourceY: $0.sourceY, targetX: $0.targetX, targetY: $0.targetY, radius: $0.radius)
                             })
        edit.outputSharpening = Self.sharpening(named: sharpening)
        return edit
    }

    static func name(of sharpening: OutputSharpening) -> String {
        switch sharpening {
        case .none: return "none"
        case .low: return "low"
        case .standard: return "standard"
        case .high: return "high"
        }
    }

    static func sharpening(named name: String) -> OutputSharpening {
        switch name {
        case "low": return .low
        case "standard": return .standard
        case "high": return .high
        default: return .none
        }
    }
}

extension PresetRecord {
    init(_ preset: Preset) {
        id = preset.id; platform = Self.name(of: preset.platform); name = preset.name
        width = preset.width; height = preset.height
    }

    /// Preset del catalogo per id (con le dimensioni attuali del catalogo); fuori catalogo un
    /// preset personalizzato con i valori salvati; senza dimensioni valide il primo del catalogo.
    var preset: Preset {
        if let catalog = Preset.all.first(where: { $0.id == id }) { return catalog }
        guard !id.isEmpty, width > 0, height > 0 else { return Preset.all[0] }
        return Preset(id: id, platform: Self.platform(named: platform) ?? Self.platform(forID: id) ?? .instagram,
                      name: name, width: width, height: height)
    }

    /// Preset di uno snapshot preservato o esportato: con le dimensioni del catalogo il preset del
    /// catalogo; con dimensioni diverse (specifiche aggiornate dopo il salvataggio) il formato
    /// com'era, così lo snapshot non coincide più e la foto risulta modificata.
    var recordedPreset: Preset {
        let current = preset
        guard current.id == id, width > 0, height > 0, current.width != width || current.height != height else { return current }
        return Preset(id: id, platform: current.platform, name: name.isEmpty ? current.name : name, width: width, height: height)
    }

    static func name(of platform: Platform) -> String {
        switch platform {
        case .instagram: return "instagram"
        case .youtube: return "youtube"
        case .facebook: return "facebook"
        case .linkedin: return "linkedin"
        case .x: return "x"
        }
    }

    static func platform(named name: String) -> Platform? {
        Platform.allCases.first { self.name(of: $0) == name }
    }

    /// Piattaforma dal prefisso dell'id (`instagram-…`), se il nome manca.
    static func platform(forID id: String) -> Platform? {
        Platform.allCases.first { id.hasPrefix(name(of: $0) + "-") }
    }
}

extension Preset {
    /// Formato salvato in un progetto ma non più nel catalogo (`Preset.all`).
    var isInCatalog: Bool { Preset.all.contains { $0.id == id } }

    /// Nota per un formato tolto dal catalogo, per l'interfaccia dei passi successivi.
    var catalogNote: String? { isInCatalog ? nil : L10n.text("Formato non più nel catalogo") }
}

extension SnapshotRecord {
    init(_ snapshot: EditorSnapshot) {
        preset = PresetRecord(snapshot.preset); edit = EditRecord(snapshot.edit)
    }

    var snapshot: EditorSnapshot { EditorSnapshot(edit: edit.editState, preset: preset.recordedPreset) }
}

extension SettingsRecord {
    init(_ settings: ProjectSettings) {
        exportFormat = settings.png ? "png" : "jpeg"
        jpegQuality = settings.jpegQuality
        grid = Self.name(of: settings.gridStyle)
        gridOpacity = settings.gridOpacity
        destinationGuides = settings.showDestinationGuides
    }

    var settings: ProjectSettings {
        let initial = ProjectSettings()
        return ProjectSettings(png: exportFormat == "png",
                               jpegQuality: jpegQuality.isFinite ? min(1, max(0.6, jpegQuality)) : initial.jpegQuality,
                               gridStyle: Self.grid(named: grid) ?? initial.gridStyle,
                               gridOpacity: gridOpacity.isFinite ? min(1, max(0.2, gridOpacity)) : initial.gridOpacity,
                               showDestinationGuides: destinationGuides)
    }

    static func name(of grid: CompositionGrid) -> String {
        switch grid {
        case .none: return "none"
        case .thirds: return "thirds"
        case .goldenRatio: return "goldenRatio"
        case .center: return "center"
        case .diagonals: return "diagonals"
        case .fine: return "fine"
        }
    }

    static func grid(named name: String) -> CompositionGrid? {
        CompositionGrid.allCases.first { self.name(of: $0) == name }
    }
}

extension PhotoRating {
    var recordName: String {
        switch self {
        case .none: return "none"
        case .liked: return "liked"
        case .rejected: return "rejected"
        }
    }

    init(recordName: String) {
        switch recordName {
        case "liked": self = .liked
        case "rejected": self = .rejected
        default: self = .none
        }
    }
}

// MARK: - Riferimento all'originale

extension SourceRecord {
    /// Valori del volume e del file registrati nel segnalibro (leggibili senza risolverlo, #37).
    static let bookmarkKeys: Set<URLResourceKey> = [.volumeNameKey, .volumeUUIDStringKey, .fileSizeKey, .contentModificationDateKey]

    /// Segnalibro normale, senza ambito di sicurezza (l'app non è in sandbox). Fuori dal MainActor.
    static func makeBookmark(for url: URL) -> Data? {
        try? url.bookmarkData(options: [], includingResourceValuesForKeys: bookmarkKeys, relativeTo: nil)
    }

    /// Record della foto per un progetto in `projectURL` (il pacchetto). Usa il segnalibro già
    /// pronto; senza, prova a crearlo. Se il file non è raggiungibile resta quello salvato prima.
    init(photo: PhotoSnapshot, projectURL: URL?) {
        bookmark = photo.bookmark ?? Self.makeBookmark(for: photo.url)
        absolutePath = photo.url.standardizedFileURL.path
        relativePath = projectURL.flatMap { Self.relativePath(of: photo.url, from: $0.deletingLastPathComponent()) }
        if let origin = photo.origin {
            volume = VolumeRecord(uuid: origin.volumeUUID, name: origin.volumeName, path: origin.volumeURL.standardizedFileURL.path)
            pathInVolume = origin.relativePath
            fileSize = origin.fileSize
            modificationDate = origin.modificationDate?.timeIntervalSinceReferenceDate
        }
    }

    /// Percorso POSIX di `file` relativo a `folder`; `nil` se l'unico antenato comune è la radice
    /// (volumi diversi: il percorso relativo non direbbe nulla).
    static func relativePath(of file: URL, from folder: URL) -> String? {
        let target = file.standardizedFileURL.resolvingSymlinksInPath().pathComponents
        let base = folder.standardizedFileURL.resolvingSymlinksInPath().pathComponents
        var common = 0
        while common < min(target.count, base.count), target[common] == base[common] { common += 1 }
        guard common > 1, common < target.count else { return nil }
        let ups = Array(repeating: "..", count: base.count - common)
        return (ups + target[common...]).joined(separator: "/")
    }

    /// URL dell'originale senza risolvere il segnalibro: percorso assoluto, altrimenti relativo
    /// alla cartella del progetto. La ricerca alla riapertura (`OriginalResolver`) prova anche
    /// segnalibro e percorso relativo.
    func fileURL(projectURL: URL?) -> URL? {
        locations(projectURL: projectURL).absolute ?? locations(projectURL: projectURL).relative
    }

    func locations(projectURL: URL?) -> PhotoLocations {
        var result = PhotoLocations()
        if let absolutePath, absolutePath.hasPrefix("/") { result.absolute = URL(fileURLWithPath: absolutePath) }
        if let relativePath, !relativePath.hasPrefix("/"), let projectURL {
            result.relative = URL(fileURLWithPath: relativePath, relativeTo: projectURL.deletingLastPathComponent()).standardizedFileURL
        }
        return result
    }

    /// Identità di F-16 salvata, se c'è il volume.
    var origin: FileOrigin? {
        guard let volume, !volume.path.isEmpty else { return nil }
        return FileOrigin(volumeURL: URL(fileURLWithPath: volume.path, isDirectory: true), volumeUUID: volume.uuid,
                          volumeName: volume.name, relativePath: pathInVolume, fileSize: fileSize,
                          modificationDate: modificationDate.map(Date.init(timeIntervalSinceReferenceDate:)))
    }
}

// MARK: - Fotografia ⇄ file

extension ProjectFile {
    /// Descrizione del progetto da una fotografia. Può creare segnalibri: fuori dal MainActor.
    init(snapshot: ProjectSnapshot, projectURL: URL?, writer: String = ProjectFile.currentWriter) {
        self.writer = writer
        activePhotoID = snapshot.activePhotoID
        settings = SettingsRecord(snapshot.settings)
        photos = snapshot.photos.map { photo in
            PhotoRecord(id: photo.id, rating: photo.rating.recordName, preset: PresetRecord(photo.current.preset),
                        edit: EditRecord(photo.current.edit), preserved: SnapshotRecord(photo.preserved),
                        exported: photo.exported.map(SnapshotRecord.init), source: SourceRecord(photo: photo, projectURL: projectURL))
        }
    }

    /// Fotografia da restituire al model. Le foto senza alcun percorso si scartano; un id
    /// ripetuto ne riceve uno nuovo; la foto attiva assente diventa la prima.
    func snapshot(projectURL: URL?) -> ProjectSnapshot { contents(projectURL: projectURL).snapshot }

    /// Fotografia e percorsi salvati di ogni foto, per id (dopo il rinnovo degli id ripetuti).
    func contents(projectURL: URL?) -> (snapshot: ProjectSnapshot, locations: [UUID: PhotoLocations]) {
        var seen = Set<UUID>()
        var locations: [UUID: PhotoLocations] = [:]
        let photos: [PhotoSnapshot] = self.photos.compactMap { record in
            guard let url = record.source.fileURL(projectURL: projectURL) else { return nil }
            let id = seen.insert(record.id).inserted ? record.id : UUID()
            seen.insert(id)
            locations[id] = record.source.locations(projectURL: projectURL)
            let current = EditorSnapshot(edit: record.edit.editState, preset: record.preset.preset)
            return PhotoSnapshot(id: id, url: url, origin: record.source.origin, bookmark: record.source.bookmark,
                                 current: current,
                                 preserved: record.preserved?.snapshot ?? EditorSnapshot(edit: EditState(), preset: current.preset),
                                 exported: record.exported?.snapshot, rating: PhotoRating(recordName: record.rating),
                                 thumbnailJPEG: nil)
        }
        let active = activePhotoID.flatMap { id in photos.first { $0.id == id }?.id } ?? photos.first?.id
        return (ProjectSnapshot(activePhotoID: active, settings: settings.settings, photos: photos), locations)
    }
}

// MARK: - Miniature

enum ProjectThumbnail {
    static let maxSide = 160
    static let quality = 0.8

    /// JPEG sRGB su bianco, lato massimo 160 px, da un'immagine già ridotta (o da ridurre).
    /// Fuori dal MainActor: nessun `NSImage`.
    static func encode(_ image: CGImage) -> Data? {
        let scale = min(1, Double(maxSide) / Double(max(image.width, image.height)))
        let width = max(1, Int((Double(image.width) * scale).rounded()))
        let height = max(1, Int((Double(image.height) * scale).rounded()))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        context.fill(rect)
        context.interpolationQuality = .high
        context.draw(image, in: rect)
        guard let flattened = context.makeImage() else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, flattened, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }

    /// Miniatura JPEG leggibile per intero, altrimenti `nil` (segnaposto). Un file troncato non ha
    /// il marcatore di fine immagine (FF D9): ImageIO lo decodificherebbe con righe grigie.
    /// Decodificata subito, fuori dal MainActor: la pellicola non la decodifica al primo disegno.
    static func decode(_ data: Data) -> CGImage? {
        let tail = Array(data.suffix(64))
        guard tail.indices.dropLast().contains(where: { tail[$0] == 0xFF && tail[$0 + 1] == 0xD9 }),
              let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) > 0,
              CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }
}

// MARK: - Pacchetto

/// Lettura e scrittura del pacchetto `.socialframe`, fuori dal MainActor. Lavora su
/// `FileWrapper` come `NSDocument` (passo 2); le varianti con URL servono ai test.
enum ProjectPackage {
    /// Pacchetto per `projectURL` (la destinazione, che decide il percorso relativo).
    static func fileWrapper(for snapshot: ProjectSnapshot, projectURL: URL?,
                            writer: String = ProjectFile.currentWriter) throws -> FileWrapper {
        let file = ProjectFile(snapshot: snapshot, projectURL: projectURL, writer: writer)
        var thumbnails: [String: FileWrapper] = [:]
        for photo in snapshot.photos {
            guard let data = photo.thumbnailJPEG else { continue }
            thumbnails[thumbnailName(photo.id)] = FileWrapper(regularFileWithContents: data)
        }
        return FileWrapper(directoryWithFileWrappers: [
            ProjectFile.descriptionName: FileWrapper(regularFileWithContents: try file.encoded()),
            ProjectFile.thumbnailsName: FileWrapper(directoryWithFileWrappers: thumbnails)
        ])
    }

    static func thumbnailName(_ id: UUID) -> String { id.uuidString + ".jpg" }

    /// Contenuto del pacchetto. Miniature mancanti o illeggibili → nessuna (segnaposto).
    static func contents(of wrapper: FileWrapper, projectURL: URL?,
                         migrationSteps: [Int: ProjectMigration.Step] = ProjectMigration.steps) throws -> ProjectContents {
        guard wrapper.isDirectory, let data = wrapper.fileWrappers?[ProjectFile.descriptionName]?.regularFileContents else {
            throw ProjectFileError.damaged
        }
        let decoded = try ProjectFile.decode(data, migrationSteps: migrationSteps).contents(projectURL: projectURL)
        var snapshot = decoded.snapshot
        var files: [UUID: Data] = [:]
        for (name, child) in wrapper.fileWrappers?[ProjectFile.thumbnailsName]?.fileWrappers ?? [:] {
            guard name.lowercased().hasSuffix(".jpg"), let id = UUID(uuidString: String(name.dropLast(4))),
                  let contents = child.regularFileContents else { continue }
            files[id] = contents
        }
        var images: [UUID: CGImage] = [:]
        for index in snapshot.photos.indices {
            let id = snapshot.photos[index].id
            guard let data = files[id], let image = ProjectThumbnail.decode(data) else { continue }
            snapshot.photos[index].thumbnailJPEG = data
            images[id] = image
        }
        return ProjectContents(snapshot: snapshot, thumbnails: images, locations: decoded.locations)
    }

    static func write(_ snapshot: ProjectSnapshot, to url: URL, writer: String = ProjectFile.currentWriter) throws {
        try fileWrapper(for: snapshot, projectURL: url, writer: writer).write(to: url, options: .atomic, originalContentsURL: nil)
    }

    static func read(_ url: URL) throws -> ProjectContents {
        let wrapper: FileWrapper
        do { wrapper = try FileWrapper(url: url, options: .immediate) } catch { throw ProjectFileError.damaged }
        return try contents(of: wrapper, projectURL: url)
    }
}
