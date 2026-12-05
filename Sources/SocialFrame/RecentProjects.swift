import AppKit

// Progetti recenti (#38, ADR-022): l'elenco è quello di `NSDocumentController`
// (`recentDocumentURLs`), mostrato dal benvenuto e da File › Apri recente. Date ed esistenza dei
// file si leggono fuori dal MainActor; i risultati di una lettura superata si scartano.

/// Proprietà del file di un progetto recente, lette fuori dal MainActor. `nil`: il file non c'è
/// più (spostato fuori dalla portata del segnalibro, rinominato o eliminato).
struct RecentFileInfo: Equatable, Sendable {
    var modified: Date?

    /// Lettura senza cache: gli attributi di `URL.resourceValues` restano in memoria nell'oggetto
    /// e non vedrebbero un file eliminato dopo la prima lettura.
    static let system: @Sendable (URL) -> RecentFileInfo? = { url in
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) else { return nil }
        return RecentFileInfo(modified: attributes[.modificationDate] as? Date)
    }
}

/// Una riga dei Recenti: nome, cartella e data dell'ultima modifica del progetto.
struct RecentProject: Identifiable, Equatable, Sendable {
    let url: URL
    let name: String
    /// Cartella che contiene il progetto, con `~` per la cartella Inizio.
    let folder: String
    /// Data di modifica del pacchetto, cioè dell'ultimo salvataggio.
    let modified: Date?
    let isMissing: Bool

    var id: URL { url }

    /// Nome mostrato: il nome del file senza estensione. Nessuna lettura dal disco.
    static func name(of url: URL) -> String {
        url.deletingPathExtension().lastPathComponent
    }

    /// Righe dei Recenti, nello stesso ordine (il più recente per primo). Funzione pura: le
    /// proprietà dei file arrivano da `info`, chiamata una volta per progetto.
    static func entries(for urls: [URL], info: (URL) -> RecentFileInfo?) -> [RecentProject] {
        urls.map { url in
            let file = info(url)
            return RecentProject(url: url, name: name(of: url),
                                 folder: (url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath,
                                 modified: file?.modified, isMissing: file == nil)
        }
    }

    /// Terza riga: la data, oppure che il progetto non si trova più.
    var detail: String {
        if isMissing { return L10n.text("Non trovato") }
        return modified?.formatted(date: .abbreviated, time: .shortened) ?? ""
    }

    /// VoiceOver: nome, cartella e data in un solo elemento.
    var accessibilityLabel: String {
        [name, folder, detail].filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

/// Elenco dei progetti recenti osservato dal benvenuto e dal menu Apri recente.
@MainActor
final class RecentProjects: ObservableObject {
    static let shared = RecentProjects()

    /// Accesso all'elenco di AppKit, iniettato: i test non toccano i Recenti dell'utente.
    @MainActor
    struct Store {
        var urls: () -> [URL]
        var clear: () -> Void
        var note: (URL) -> Void

        static let system = Store(
            urls: { NSDocumentController.shared.recentDocumentURLs },
            clear: { NSDocumentController.shared.clearRecentDocuments(nil) },
            note: { NSDocumentController.shared.noteNewRecentDocumentURL($0) })
    }

    /// Indirizzi nell'ordine di AppKit: bastano al menu, che mostra solo i nomi.
    @Published private(set) var urls: [URL] = []
    /// Righe complete per il benvenuto, pronte quando la lettura fuori dal MainActor finisce.
    @Published private(set) var entries: [RecentProject] = []

    private let store: Store
    private let info: @Sendable (URL) -> RecentFileInfo?
    private let openProject: (URL) -> Void
    private let revealInFinder: (URL) -> Void
    /// Progetto non più trovato: spiega cosa è successo e offre di toglierlo dai recenti.
    private let presentMissing: (RecentProject, _ remove: @escaping () -> Void) -> Void
    private var generation = 0
    private var refreshScheduled = false
    /// Durante Rimuovi dai recenti l'elenco di AppKit passa per uno stato intermedio (vuoto).
    private var isRewriting = false

    /// Senza argomenti: l'elenco di AppKit, il disco, l'instradamento unico e il Finder.
    init(store: Store? = nil,
         info: @escaping @Sendable (URL) -> RecentFileInfo? = RecentFileInfo.system,
         openProject: ((URL) -> Void)? = nil,
         revealInFinder: ((URL) -> Void)? = nil,
         presentMissing: ((RecentProject, @escaping () -> Void) -> Void)? = nil) {
        self.store = store ?? .system
        self.info = info
        self.openProject = openProject ?? { ProjectOpener.system.openProject($0) }
        self.revealInFinder = revealInFinder ?? { NSWorkspace.shared.activateFileViewerSelecting([$0]) }
        self.presentMissing = presentMissing ?? { Self.presentMissingAlert($0, remove: $1) }
        // Rinomina, Sposta in, Salva con nome: il file del progetto cambia. Se il nuovo indirizzo
        // non è ancora nell'elenco si rilegge (confronto in memoria: le modifiche non leggono nulla).
        observer = NotificationCenter.default.addObserver(
            forName: SocialFrameProject.stateDidChangeNotification, object: nil, queue: .main) { [weak self] note in
            let url = (note.object as? SocialFrameProject)?.fileURL
            MainActor.assumeIsolated { self?.projectFileMayHaveChanged(url) }
        }
    }

    private var observer: NSObjectProtocol?

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    func projectFileMayHaveChanged(_ url: URL?) {
        guard let url, !urls.contains(where: { Self.same($0, url) }) else { return }
        scheduleRefresh()
    }

    /// Rilegge l'elenco di AppKit e, fuori dal MainActor, date ed esistenza dei file. Restituisce
    /// la lettura avviata (i test la aspettano); una lettura superata da una più recente non
    /// pubblica nulla.
    @discardableResult
    func refresh() -> Task<Void, Never>? {
        guard !isRewriting else { return nil }
        let urls = store.urls()
        if urls != self.urls { self.urls = urls }
        generation += 1
        let current = generation, info = self.info
        return Task { [weak self] in
            let entries = await Task.detached(priority: .userInitiated) {
                RecentProject.entries(for: urls, info: info)
            }.value
            guard let self, current == self.generation else { return }
            if entries != self.entries { self.entries = entries }
        }
    }

    /// Più avvisi di AppKit di seguito (apertura, salvataggio, rinomina) danno una sola lettura.
    func scheduleRefresh() {
        guard !refreshScheduled else { return }
        refreshScheduled = true
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                self?.refreshScheduled = false
                self?.refresh()
            }
        }
    }

    /// Apre un progetto recente, se il file c'è ancora; altrimenti lo dice e offre di toglierlo.
    @discardableResult
    func open(_ url: URL) -> Task<Void, Never> {
        whenPresent(url) { [weak self] in self?.openProject(url) }
    }

    /// Mostra nel Finder, se il file c'è ancora.
    @discardableResult
    func reveal(_ url: URL) -> Task<Void, Never> {
        whenPresent(url) { [weak self] in self?.revealInFinder(url) }
    }

    /// Controlla l'esistenza fuori dal MainActor, poi esegue `action` o mostra il messaggio.
    private func whenPresent(_ url: URL, _ action: @escaping () -> Void) -> Task<Void, Never> {
        let info = self.info
        return Task { [weak self] in
            let present = await Task.detached(priority: .userInitiated) { info(url) != nil }.value
            guard let self else { return }
            if present {
                action()
            } else {
                let entry = RecentProject.entries(for: [url], info: { _ in nil })[0]
                self.refresh()
                self.presentMissing(entry) { [weak self] in self?.remove(url) }
            }
        }
    }

    /// Toglie un progetto dai recenti. AppKit non ha un'operazione per una sola voce: si svuota
    /// l'elenco e si riannotano gli altri dal più vecchio, così l'ordine resta lo stesso.
    func remove(_ url: URL) {
        let current = store.urls()
        let remaining = current.filter { !Self.same($0, url) }
        guard remaining.count != current.count else { return }
        isRewriting = true
        store.clear()
        remaining.reversed().forEach(store.note)
        isRewriting = false
        refresh()
    }

    /// File › Apri recente › Cancella menu.
    func clear() {
        store.clear()
        refresh()
    }

    private static func same(_ lhs: URL, _ rhs: URL) -> Bool {
        lhs.standardizedFileURL.path == rhs.standardizedFileURL.path
    }

    /// Avviso del progetto mancante: foglio sulla finestra davanti (benvenuto o progetto),
    /// finestra a sé senza finestre aperte.
    static func presentMissingAlert(_ project: RecentProject, remove: @escaping () -> Void) {
        let alert = NSAlert()
        alert.messageText = L10n.format("Impossibile trovare «%@».", project.name)
        alert.informativeText = L10n.text("Il progetto è stato spostato, rinominato o eliminato. Puoi toglierlo dai recenti.")
        alert.addButton(withTitle: L10n.text("Rimuovi dai recenti"))
        alert.addButton(withTitle: L10n.text("Annulla"))
        let completion: (NSApplication.ModalResponse) -> Void = { response in
            if response == .alertFirstButtonReturn { remove() }
        }
        if let window = NSApp.keyWindow ?? NSApp.mainWindow, window.attachedSheet == nil {
            alert.beginSheetModal(for: window, completionHandler: completion)
        } else {
            completion(alert.runModal())
        }
    }
}
