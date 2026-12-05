import AppKit
import CoreGraphics
import SocialCore
import UniformTypeIdentifiers

/// Stato annullabile di una foto: modifica e formato social. Fa parte della
/// cronologia e decide se una foto ha modifiche non esportate.
struct EditorSnapshot: Equatable, Sendable {
    let edit: EditState
    let preset: Preset
}

/// Una foto del set in memoria (F-11). Finché è attiva, lo stato vive nelle
/// proprietà di `EditorModel`; questi campi si aggiornano al cambio foto.
struct PhotoItem: Identifiable {
    /// Identificativo stabile: salvato nel progetto e usato per il nome della miniatura (#36).
    let id: UUID
    /// Percorso dell'originale. Cambia solo se lo stesso volume viene rimontato o rinominato
    /// con un altro percorso (F-16).
    var url: URL
    var edit = EditState()
    var preset: Preset
    var undoStack: [EditorSnapshot] = []
    var redoStack: [EditorSnapshot] = []
    /// Ultimo stato che non richiede protezione: iniziale o esportato.
    var preservedSnapshot: EditorSnapshot
    /// Ultimo stato esportato con successo, se c'è.
    var exportedSnapshot: EditorSnapshot?
    /// Miniatura del risultato modificato, mai esportata.
    var thumbnail: NSImage?
    /// La stessa miniatura già codificata in JPEG su bianco (`ProjectThumbnail`), preparata fuori
    /// dal MainActor insieme a `thumbnail`: il salvataggio del progetto la copia senza ricodificarla.
    var thumbnailJPEG: Data?
    /// Segnalibro normale dell'originale (#36), creato fuori dal MainActor all'import o letto dal
    /// progetto. Si conserva anche quando il file non è raggiungibile.
    var bookmark: Data?
    /// Valutazione (#16, ADR-018): vive solo qui, anche per la foto attiva. Non è una
    /// modifica: fuori da snapshot, cronologia e stato di esportazione.
    var rating = PhotoRating.none
    /// Volume e identità del file letti all'import (F-16, ADR-020).
    var origin: FileOrigin?
    /// Originale raggiungibile o no (F-16): come la valutazione, non è una modifica.
    var availability = PhotoAvailability.available
    /// Originale trovato nella stessa posizione ma cambiato dopo l'ultimo salvataggio del
    /// progetto (#37): resta disponibile, con un avviso nella barra di stato. Mai salvato.
    var modifiedElsewhere = false

    init(id: UUID = UUID(), url: URL, preset: Preset) {
        self.id = id
        self.url = url
        self.preset = preset
        preservedSnapshot = EditorSnapshot(edit: EditState(), preset: preset)
    }

    var snapshot: EditorSnapshot { EditorSnapshot(edit: edit, preset: preset) }
}

/// Stato mostrato dal badge della pellicola.
enum PhotoStatus: Equatable {
    case unedited, edited, exported

    static func of(current: EditorSnapshot, preserved: EditorSnapshot?, exported: EditorSnapshot?) -> PhotoStatus {
        if current == exported { return .exported }
        return current == preserved ? .unedited : .edited
    }
}

/// Valutazione di una foto del set (#16), come Scelta/Rifiutata di Lightroom Classic.
enum PhotoRating: Equatable, Sendable {
    case none, liked, rejected
}

/// Filtro della pellicola (#16): cambia solo le foto mostrate, mai il set o l'export.
enum FilmstripFilter: String, CaseIterable, Identifiable {
    case all, liked, hideRejected

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return L10n.text("Tutte")
        // Chiave propria: in inglese il filtro è "Liked", il comando "Like".
        case .liked: return L10n.text("Mi piace (filtro)")
        case .hideRejected: return L10n.text("Nascondi rifiutate")
        }
    }

    func includes(_ rating: PhotoRating) -> Bool {
        switch self {
        case .all: return true
        case .liked: return rating == .liked
        case .hideRejected: return rating != .rejected
        }
    }
}

/// Destinazione delle foto scelte con un progetto aperto (ADR-022): il progetto stesso, oppure
/// un nuovo progetto che lascia intatto quello di partenza.
enum ImportMode { case append, newProject }

enum ExportConflictResolution { case replace, keepBoth }

/// Pianificazione dei nomi di Esporta tutto (F-13), separata dall'I/O per i test.
enum ExportPlan {
    struct Request {
        let itemID: PhotoItem.ID
        let source: URL
        let preset: Preset
        var rating = PhotoRating.none
        /// Originale leggibile: falso per le foto non disponibili (F-16), tranne la foto attiva
        /// con il documento già in memoria.
        var available = true
    }

    /// Esporta tutto salta le foto "Non mi piace" (#16) e quelle non disponibili (F-16):
    /// richieste da esportare e numero delle une e delle altre. Una foto rifiutata conta solo
    /// tra le rifiutate.
    static func included(_ requests: [Request]) -> (requests: [Request], skipped: Int, unavailable: Int) {
        let rated = requests.filter { $0.rating != .rejected }
        let kept = rated.filter(\.available)
        return (kept, requests.count - rated.count, rated.count - kept.count)
    }

    struct Entry: Equatable {
        let itemID: PhotoItem.ID
        let destination: URL
    }

    /// Chiave di identità di un file: percorso standardizzato e collegamenti risolti.
    static func fileKey(_ url: URL) -> String {
        url.standardizedFileURL.resolvingSymlinksInPath().path
    }

    static func fileName(for source: URL, preset: Preset, fileExtension: String, index: Int = 1) -> String {
        let stem = source.deletingPathExtension().lastPathComponent + "-" + preset.id
        return index == 1 ? "\(stem).\(fileExtension)" : "\(stem)-\(index).\(fileExtension)"
    }

    /// Nomi base che esistono già nella cartella e che l'utente può scegliere di
    /// sostituire. Gli originali del set non contano: non si sostituiscono mai.
    static func conflictCount(for requests: [Request], in folder: URL, fileExtension: String,
                              protected: Set<String>, fileExists: (URL) -> Bool) -> Int {
        var seen = Set<String>()
        return requests.reduce(0) { count, request in
            let url = folder.appendingPathComponent(fileName(for: request.source, preset: request.preset, fileExtension: fileExtension))
            let key = fileKey(url)
            guard seen.insert(key).inserted, !protected.contains(key), fileExists(url) else { return count }
            return count + 1
        }
    }

    /// Destinazioni definitive. Due foto con lo stesso nome nel set e gli originali
    /// ricevono sempre un suffisso numerico; i file esistenti solo con `.keepBoth`.
    static func destinations(for requests: [Request], in folder: URL, fileExtension: String,
                             resolution: ExportConflictResolution, protected: Set<String>,
                             fileExists: (URL) -> Bool) -> [Entry] {
        var claimed = Set<String>()
        return requests.map { request in
            var index = 1
            while true {
                let url = folder.appendingPathComponent(fileName(for: request.source, preset: request.preset,
                                                                 fileExtension: fileExtension, index: index))
                let key = fileKey(url)
                let blocked = claimed.contains(key) || protected.contains(key) ||
                    (resolution == .keepBoth && fileExists(url))
                if !blocked {
                    claimed.insert(key)
                    return Entry(itemID: request.itemID, destination: url)
                }
                index += 1
            }
        }
    }
}

enum PhotoImport {
    /// Espande le cartelle (solo primo livello, file immagine visibili, ordine del Finder)
    /// e conserva l'ordine dei file scelti. Non decodifica nulla. Un pacchetto (un progetto
    /// `.socialframe`, una libreria) non è una cartella di foto: non si apre e non si importa.
    static func expand(_ urls: [URL]) -> [URL] {
        let manager = FileManager.default
        var result: [URL] = []
        for url in urls {
            if OpenRouting.isPackage(url) { continue }
            var isDirectory: ObjCBool = false
            if manager.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue {
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                let keys: [URLResourceKey] = [.isRegularFileKey, .contentTypeKey]
                let children = (try? manager.contentsOfDirectory(at: url, includingPropertiesForKeys: keys,
                                                                 options: [.skipsHiddenFiles])) ?? []
                let images = children.filter { child in
                    guard let values = try? child.resourceValues(forKeys: Set(keys)),
                          values.isRegularFile == true, let type = values.contentType else { return false }
                    return type.conforms(to: .image)
                }
                result += images.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            } else {
                result.append(url)
            }
        }
        return result
    }

    /// Riduce un'immagine renderizzata al lato massimo indicato, per la pellicola.
    static func thumbnail(from image: CGImage, maxSide: Int = 160) -> CGImage? {
        let scale = min(1, Double(maxSide) / Double(max(image.width, image.height)))
        let width = max(1, Int((Double(image.width) * scale).rounded()))
        let height = max(1, Int((Double(image.height) * scale).rounded()))
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }
}

extension NSImage {
    convenience init(thumbnail image: CGImage) {
        self.init(cgImage: image, size: NSSize(width: image.width, height: image.height))
    }
}
