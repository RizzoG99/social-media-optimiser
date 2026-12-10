import AppKit

/// Provenienza dell'originale di una foto del set (F-16, ADR-020): volume, percorso relativo e
/// identità del file. Serve a riconoscere la stessa scheda rimontata con un altro percorso e a
/// non caricare un file diverso con lo stesso nome sotto le modifiche di un'altra foto.
/// Il progetto la salva con chiavi proprie (`SourceRecord`, #36): niente `Codable` sintetizzato
/// che leghi le chiavi JSON ai nomi interni (ADR-022).
struct FileOrigin: Equatable, Sendable {
    /// Radice del volume al momento della lettura (`/Volumes/NOME`).
    var volumeURL: URL
    /// UUID del volume; assente su alcuni file system di rete.
    var volumeUUID: String?
    var volumeName: String
    /// Componenti del percorso sotto la radice del volume; `nil` se non ricavabili.
    var relativePath: [String]?
    var fileSize: Int?
    var modificationDate: Date?

    /// Stesso file: dimensione e data di modifica coincidono.
    func sameFile(as other: FileOrigin) -> Bool {
        fileSize == other.fileSize && modificationDate == other.modificationDate
    }

    /// Stesso volume: UUID uguali, oppure senza UUID stessa radice.
    func sameVolume(as other: FileOrigin) -> Bool {
        if let volumeUUID, let otherUUID = other.volumeUUID { return volumeUUID == otherUUID }
        return VolumeKey(volumeURL) == VolumeKey(other.volumeURL)
    }

    /// Percorso del file sotto un'altra radice dello stesso volume.
    func fileURL(onVolume root: URL) -> URL? {
        guard let relativePath else { return nil }
        return relativePath.reduce(root) { $0.appendingPathComponent($1) }
    }

    /// Legge l'origine di un file dal file system (fuori dal MainActor).
    static func read(_ url: URL) -> FileOrigin? {
        let keys: Set<URLResourceKey> = [.volumeURLKey, .volumeUUIDStringKey, .volumeNameKey]
        guard let values = try? url.resourceValues(forKeys: keys), let volume = values.volume else { return nil }
        return make(url: url, volumeURL: volume, volumeUUID: values.volumeUUIDString,
                    volumeName: values.volumeName ?? volume.lastPathComponent)
    }

    /// Origine con il volume indicato; dimensione e data si leggono dal file. Usata anche dai
    /// test per simulare una scheda con una cartella temporanea.
    static func make(url: URL, volumeURL: URL, volumeUUID: String?, volumeName: String) -> FileOrigin {
        let file = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        let fileComponents = url.resolvingSymlinksInPath().standardizedFileURL.pathComponents
        let rootComponents = volumeURL.resolvingSymlinksInPath().standardizedFileURL.pathComponents
        let relative = fileComponents.starts(with: rootComponents) && fileComponents.count > rootComponents.count
            ? Array(fileComponents.dropFirst(rootComponents.count)) : nil
        return FileOrigin(volumeURL: volumeURL, volumeUUID: volumeUUID, volumeName: volumeName, relativePath: relative,
                          fileSize: file?.fileSize, modificationDate: file?.contentModificationDate)
    }
}

/// Identità di una radice di volume per i confronti: per uguaglianza dei componenti, mai per
/// prefisso di stringa (`/Volumes/SD` è prefisso di `/Volumes/SD 1`).
struct VolumeKey: Hashable {
    let components: [String]
    init(_ url: URL) { components = url.standardizedFileURL.pathComponents }
}

/// Disponibilità dell'originale di una foto del set (F-16). Come la valutazione (ADR-018) non è
/// una modifica: fuori da snapshot, cronologia, stato di esportazione ed export.
enum PhotoAvailability: Equatable, Sendable {
    case available
    /// Il volume dell'originale non è montato.
    case volumeEjected(name: String)
    /// Il volume è montato ma il file non c'è più (spostato, rinominato o eliminato).
    case missing
    /// Allo stesso percorso c'è un file diverso (altra scheda con gli stessi nomi).
    case different

    var isAvailable: Bool { self == .available }

    /// Messaggio per canvas e barra di stato.
    func message(for url: URL) -> String? {
        switch self {
        case .available: return nil
        case .volumeEjected(let name): return L10n.format("Reinserisci «%@» per modificare questa foto.", name)
        case .missing:
            return L10n.format("Il file «%@» non si trova più in «%@». È stato spostato, rinominato o eliminato.",
                               url.lastPathComponent, url.deletingLastPathComponent().lastPathComponent)
        case .different: return L10n.format("Al posto di «%@» c’è un file diverso.", url.lastPathComponent)
        }
    }

    /// Breve descrizione per badge e VoiceOver.
    var shortDescription: String? {
        switch self {
        case .available: return nil
        case .volumeEjected(let name): return L10n.format("Non disponibile: «%@» espulso", name)
        case .missing: return L10n.text("Non disponibile: file mancante")
        case .different: return L10n.text("Non disponibile: file diverso")
        }
    }
}

/// Osserva montaggio, smontaggio e rinomina dei volumi e li inoltra ai model di tutti i progetti
/// aperti (F-16, #37): uno solo per l'app, posseduto dall'`AppDelegate`. Il model non conosce
/// `NSWorkspace`: i test chiamano direttamente i suoi metodi.
@MainActor
final class VolumeMonitor {
    private let center: NotificationCenter
    private let observers: [NSObjectProtocol]

    /// `models` si legge a ogni evento: un progetto aperto dopo riceve i successivi.
    init(models: @escaping @MainActor () -> [EditorModel],
         center: NotificationCenter = NSWorkspace.shared.notificationCenter) {
        self.center = center
        var observers: [NSObjectProtocol] = []
        observers.append(center.addObserver(forName: NSWorkspace.didUnmountNotification, object: nil, queue: .main) { note in
            guard let url = Self.volume(note) else { return }
            MainActor.assumeIsolated { models().forEach { $0.volumeDidUnmount(at: url) } }
        })
        observers.append(center.addObserver(forName: NSWorkspace.didMountNotification, object: nil, queue: .main) { note in
            guard let url = Self.volume(note) else { return }
            MainActor.assumeIsolated { models().forEach { $0.volumeDidMount(at: url) } }
        })
        observers.append(center.addObserver(forName: NSWorkspace.didRenameVolumeNotification, object: nil, queue: .main) { note in
            guard let old = Self.volume(note, NSWorkspace.oldVolumeURLUserInfoKey), let new = Self.volume(note) else { return }
            MainActor.assumeIsolated { models().forEach { $0.volumeDidRename(from: old, to: new) } }
        })
        self.observers = observers
    }

    /// Un solo progetto (test).
    convenience init(model: EditorModel, center: NotificationCenter = NSWorkspace.shared.notificationCenter) {
        self.init(models: { [weak model] in model.map { [$0] } ?? [] }, center: center)
    }

    nonisolated private static func volume(_ note: Notification, _ key: String = NSWorkspace.volumeURLUserInfoKey) -> URL? {
        note.userInfo?[key] as? URL
    }

    deinit {
        for observer in observers { center.removeObserver(observer) }
    }
}
