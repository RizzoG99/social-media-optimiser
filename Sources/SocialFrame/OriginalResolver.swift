import Foundation

// Ricerca degli originali alla riapertura di un progetto (#37, ADR-022). Fuori dal MainActor;
// il model applica i risultati scartando quelli di un'apertura precedente.

/// Un originale da ritrovare: ciò che il progetto ha salvato.
struct OriginalRequest: Equatable, Sendable {
    var id: UUID
    /// Percorso con cui la foto entra nel set prima della ricerca (assoluto, altrimenti relativo).
    var url: URL
    var absoluteURL: URL?
    /// Percorso relativo salvato, risolto dalla cartella che contiene il progetto.
    var relativeURL: URL?
    var bookmark: Data?
    /// Identità di F-16 salvata: volume, percorso nel volume, dimensione, data.
    var origin: FileOrigin?
}

/// Esito della ricerca di un originale.
struct OriginalResolution: Equatable, Sendable {
    var url: URL
    var availability: PhotoAvailability
    /// Identità letta ora dal file trovato; `nil` lascia quella salvata.
    var origin: FileOrigin?
    /// Segnalibro rigenerato (scaduto, oppure file trovato per percorso o in un'altra posizione);
    /// `nil` lascia quello salvato. Si salva con la modifica successiva, senza segnarne una.
    var bookmark: Data?
    /// Stesso file nella stessa posizione, cambiato dopo l'ultimo salvataggio (decisione del
    /// 3 dicembre 2026): disponibile, con un avviso.
    var modifiedElsewhere = false
}

/// Ricerca di un originale: segnalibro, poi percorso relativo al progetto, poi percorso
/// assoluto, sempre con il controllo d'identità di F-16. Le operazioni sul file system sono
/// iniettate: i test simulano volumi assenti, segnalibri scaduti e file cambiati.
struct OriginalResolver: Sendable {
    /// Risolve un segnalibro senza interfaccia e senza montare volumi; `isStale` se va rigenerato.
    var resolveBookmark: @Sendable (Data) -> (url: URL, isStale: Bool)?
    /// Nome e radice del volume registrati nel segnalibro, letti senza risolverlo: servono anche
    /// quando la scheda non è inserita.
    var bookmarkVolume: @Sendable (Data) -> (name: String?, root: URL?)?
    var fileExists: @Sendable (URL) -> Bool
    var readOrigin: @Sendable (URL) -> FileOrigin?
    var makeBookmark: @Sendable (URL) -> Data?

    static let system = OriginalResolver(
        resolveBookmark: { data in
            var stale = false
            guard let url = try? URL(resolvingBookmarkData: data, options: [.withoutUI, .withoutMounting],
                                     relativeTo: nil, bookmarkDataIsStale: &stale) else { return nil }
            return (url, stale)
        },
        bookmarkVolume: { data in
            guard let values = URL.resourceValues(forKeys: [.volumeNameKey, .volumeURLKey], fromBookmarkData: data) else { return nil }
            return (values.volumeName, values.volume)
        },
        fileExists: { FileManager.default.fileExists(atPath: $0.path) },
        readOrigin: { FileOrigin.read($0) },
        makeBookmark: { SourceRecord.makeBookmark(for: $0) })

    private enum Verdict { case same, modified, different }

    /// Stesso originale: dimensione e data di modifica uguali a quelle salvate (identità di
    /// F-16), su qualunque volume. Unico confronto per la ricerca alla riapertura e per
    /// Individua… (#39): un file che la riapertura accetta non fa mai chiedere "Usa questo file?".
    /// Senza identità salvata o leggibile non si può dire che il file sia diverso.
    static func sameOriginal(_ current: FileOrigin?, saved: FileOrigin?) -> Bool {
        guard let current, let saved else { return true }
        return current.sameFile(as: saved)
    }

    /// Stesso percorso a meno di collegamenti simbolici (`/var` e `/private/var`).
    private static func samePath(_ a: URL, _ b: URL) -> Bool {
        a.resolvingSymlinksInPath().standardizedFileURL.path == b.resolvingSymlinksInPath().standardizedFileURL.path
    }

    /// Confronto con l'identità salvata. Un file trovato sullo stesso volume nella stessa
    /// posizione (o dal segnalibro, che segue il file) ma con dimensione o data diverse è lo
    /// stesso originale modificato altrove; altrove, o su un altro volume con gli stessi nomi, è
    /// un file diverso (F-16).
    private func verdict(_ current: FileOrigin?, saved: FileOrigin?, byBookmark: Bool) -> Verdict {
        if Self.sameOriginal(current, saved: saved) { return .same }
        guard let current, let saved, current.sameVolume(as: saved) else { return .different }
        if byBookmark || (current.relativePath != nil && current.relativePath == saved.relativePath) { return .modified }
        return .different
    }

    func resolve(_ request: OriginalRequest) -> OriginalResolution {
        var different: URL?
        // 1. Segnalibro: segue spostamenti e rinomine sullo stesso volume.
        if let bookmark = request.bookmark, let found = resolveBookmark(bookmark), fileExists(found.url) {
            let current = readOrigin(found.url)
            let result = verdict(current, saved: request.origin, byBookmark: true)
            if result != .different {
                let saved = request.absoluteURL.flatMap { Self.samePath($0, found.url) ? $0 : nil }
                let moved = saved == nil
                return OriginalResolution(url: saved ?? found.url, availability: .available, origin: current,
                                          bookmark: found.isStale || moved ? makeBookmark(found.url) : nil,
                                          modifiedElsewhere: result == .modified)
            }
            different = found.url
        }
        // 2. Percorso relativo (progetto e foto spostati insieme), 3. percorso assoluto.
        for candidate in [request.relativeURL, request.absoluteURL].compactMap({ $0 }) where fileExists(candidate) {
            let current = readOrigin(candidate)
            let result = verdict(current, saved: request.origin, byBookmark: false)
            if result != .different {
                // Il segnalibro salvato non porta qui: se ne prepara uno nuovo.
                return OriginalResolution(url: candidate, availability: .available, origin: current,
                                          bookmark: makeBookmark(candidate), modifiedElsewhere: result == .modified)
            }
            if different == nil { different = candidate }
        }
        if let different { return OriginalResolution(url: different, availability: .different) }
        // Non trovato: volume non montato (con il nome dal segnalibro) oppure file mancante.
        let fallback = request.absoluteURL ?? request.relativeURL ?? request.url
        let volume = request.bookmark.flatMap(bookmarkVolume)
        let root = volume?.root ?? request.origin?.volumeURL
        let name = volume?.name ?? request.origin?.volumeName
        if let root, !fileExists(root) {
            return OriginalResolution(url: fallback, availability: .volumeEjected(name: name ?? root.lastPathComponent))
        }
        return OriginalResolution(url: fallback, availability: .missing)
    }
}
