import Foundation

/// Volume di un file per la copia all'import (F-17, ADR-021).
struct VolumeInfo: Equatable, Sendable {
    /// Identità del volume per i confronti tra sorgenti e destinazione.
    let id: String
    /// Scheda, chiavetta, disco esterno o immagine disco: le foto si possono staccare dal Mac.
    let isExternal: Bool

    /// Regola di ADR-021, decisa con l'utente: locale, non il disco di avvio, rimovibile **o**
    /// espellibile. `volumeIsInternal` non conta: la scheda nel lettore integrato risulta interna.
    static func isExternal(isLocal: Bool?, isRoot: Bool?, isRemovable: Bool?, isEjectable: Bool?) -> Bool {
        isLocal == true && isRoot != true && (isRemovable == true || isEjectable == true)
    }

    static func read(_ url: URL) -> VolumeInfo? {
        let keys: Set<URLResourceKey> = [.volumeURLKey, .volumeIsLocalKey, .volumeIsRootFileSystemKey,
                                         .volumeIsRemovableKey, .volumeIsEjectableKey]
        guard let values = try? url.resourceValues(forKeys: keys), let volume = values.volume else { return nil }
        return VolumeInfo(id: volume.standardizedFileURL.path,
                          isExternal: isExternal(isLocal: values.volumeIsLocal, isRoot: values.volumeIsRootFileSystem,
                                                 isRemovable: values.volumeIsRemovable, isEjectable: values.volumeIsEjectable))
    }
}

/// Accesso al file system della copia all'import, iniettato nel model: i test simulano una
/// scheda con una cartella temporanea, lo spazio disponibile e una copia lenta.
struct ImportEnvironment: Sendable {
    var volume: @Sendable (URL) -> VolumeInfo?
    var availableCapacity: @Sendable (URL) -> Int64?
    var copyFile: @Sendable (URL, URL) throws -> Void

    static let system = ImportEnvironment(
        volume: { VolumeInfo.read($0) },
        availableCapacity: { url in
            (try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?
                .volumeAvailableCapacityForImportantUsage
        },
        copyFile: { try FileManager.default.copyItem(at: $0, to: $1) })
}

/// Piano della copia (F-17), senza I/O di scrittura: per ogni file da importare dice se resta
/// dov'è, se si riusa un file identico già nella cartella o se va copiato e con quale nome.
enum CopyPlan {
    enum Entry: Equatable {
        /// Già sul Mac: si importa dalla sua posizione.
        case keep(URL)
        /// Nella cartella c'è già lo stesso file: si importa quello, senza copiare.
        case reuse(source: URL, existing: URL)
        case copy(source: URL, destination: URL)

        var importedURL: URL {
            switch self {
            case .keep(let url): return url
            case .reuse(_, let existing): return existing
            case .copy(_, let destination): return destination
            }
        }
    }

    /// Nome con suffisso numerico, come Mantieni entrambi di Esporta tutto.
    static func name(for source: URL, index: Int) -> String {
        guard index > 1 else { return source.lastPathComponent }
        let stem = source.deletingPathExtension().lastPathComponent, ext = source.pathExtension
        return ext.isEmpty ? "\(stem)-\(index)" : "\(stem)-\(index).\(ext)"
    }

    /// Mai sovrascrivere: un nome già presente si riusa solo se il contenuto è identico,
    /// altrimenti si prova `-2`, `-3`… I nomi si confrontano senza maiuscole (APFS e exFAT non
    /// le distinguono) e due file omonimi della selezione ricevono nomi diversi.
    static func make(files: [URL], into folder: URL, isExternal: (URL) -> Bool,
                     fileExists: (URL) -> Bool, sameContents: (URL, URL) -> Bool) -> [Entry] {
        var claimed = Set<String>()
        return files.map { source in
            guard isExternal(source) else { return .keep(source) }
            var index = 1
            while true {
                let candidate = folder.appendingPathComponent(name(for: source, index: index))
                let key = candidate.lastPathComponent.lowercased()
                index += 1
                guard !claimed.contains(key) else { continue }
                if fileExists(candidate) {
                    guard sameContents(source, candidate) else { continue }
                    claimed.insert(key)
                    return .reuse(source: source, existing: candidate)
                }
                claimed.insert(key)
                return .copy(source: source, destination: candidate)
            }
        }
    }

    /// Stesso contenuto: peso uguale e confronto byte per byte (fuori dal MainActor).
    static func sameContents(_ a: URL, _ b: URL) -> Bool {
        let manager = FileManager.default
        let sizeA = (try? a.resourceValues(forKeys: [.fileSizeKey]))?.fileSize
        let sizeB = (try? b.resourceValues(forKeys: [.fileSizeKey]))?.fileSize
        guard let sizeA, sizeA == sizeB else { return false }
        return manager.contentsEqual(atPath: a.path, andPath: b.path)
    }

    /// Copia un file sotto un nome temporaneo nella cartella e lo rinomina senza sostituire
    /// nulla: se nel frattempo il nome è stato occupato si prova il successivo. Restituisce il
    /// file definitivo.
    static func perform(_ source: URL, to destination: URL, using copyFile: (URL, URL) throws -> Void) throws -> URL {
        let manager = FileManager.default
        let folder = destination.deletingLastPathComponent()
        let partial = folder.appendingPathComponent(".\(UUID().uuidString)-\(destination.lastPathComponent).partial")
        do {
            try copyFile(source, partial)
        } catch {
            try? manager.removeItem(at: partial)
            throw error
        }
        var index = 1
        var target = destination
        while true {
            do {
                // `moveItem` non sostituisce un file esistente.
                try manager.moveItem(at: partial, to: target)
                return target
            } catch CocoaError.fileWriteFileExists where index < 100 {
                index += 1
                target = folder.appendingPathComponent(name(for: destination, index: index))
            } catch {
                try? manager.removeItem(at: partial)
                throw error
            }
        }
    }
}
