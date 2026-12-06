import AppKit
import SwiftUI
import Combine
import os

// Documento del progetto `.socialframe` (ADR-022): lettura e scrittura (#43), una finestra per
// progetto con la `EditorView` ospitata e i servizi del model (#37).
//
// Regole che il resto del documento deve rispettare:
// - nessun `UndoManager`: la cronologia resta quella del model (ADR-014) e lo stato modificato
//   arriva da `EditorModel.onPersistentChange` → `updateChangeCount`: `.changeDone`, oppure
//   `.changeCleared` se il model coincide di nuovo con il file (`savedContent`, #41);
// - una sola fonte per ciò che si scrive: `takeWriteSnapshot()`, sul MainActor, presa in ogni
//   percorso di scrittura (salvataggio, salvataggio automatico, Salva con nome, Duplica, versioni).
//   Mai una fotografia di un salvataggio precedente;
// - codifica JSON e scrittura del pacchetto fuori dal MainActor (`canAsynchronouslyWrite`).

/// Fotografia pronta per la scrittura in corso: valori del model e destinazione reale del
/// pacchetto, che decide il percorso relativo degli originali (la scrittura sicura di
/// `NSDocument` scrive prima in una cartella temporanea).
struct ProjectWrite: Sendable {
    var snapshot: ProjectSnapshot
    var destination: URL?
}

@objc(SocialFrameProject)
public final class SocialFrameProject: NSDocument {
    /// Tipo esportato in `Resources/Info.plist` (`UTExportedTypeDeclarations`).
    static let typeIdentifier = "it.socialframe.project"

    /// Scrive il pacchetto già codificato in `url` (temporaneo durante la scrittura sicura).
    /// Iniettabile: i test lo rallentano o lo fanno fallire. Chiamato fuori dal MainActor.
    typealias PackageWriter = @Sendable (_ package: FileWrapper, _ url: URL, _ originalContentsURL: URL?) throws -> Void

    nonisolated static let systemWriter: PackageWriter = { package, url, original in
        try package.write(to: url, options: [], originalContentsURL: original)
    }

    private struct WriteState: Sendable {
        /// Fotografia presa sul MainActor per la scrittura asincrona che sta per partire.
        var pending: ProjectWrite?
        var writer: PackageWriter = SocialFrameProject.systemWriter
        /// Contenuto dell'ultima scrittura riuscita, consumato alla fine del salvataggio.
        var written: (operation: NSDocument.SaveOperationType, content: ProjectSnapshot)?
    }

    private let writeState = OSAllocatedUnfairLock(initialState: WriteState())
    /// Contenuto letto fuori dal MainActor, in attesa del model (#37).
    private let pendingRead = OSAllocatedUnfairLock<ProjectContents?>(initialState: nil)

    var packageWriter: PackageWriter {
        get { writeState.withLock { $0.writer } }
        set { writeState.withLock { $0.writer = newValue } }
    }

    /// Model del progetto, creato al primo uso sul MainActor. Con la lettura concorrente
    /// `NSDocumentController` crea il documento e chiama `read(from:ofType:)` fuori dal main
    /// thread: lì non si tocca nessun oggetto del MainActor, e il contenuto letto aspetta qui.
    private var storedModel: EditorModel?

    /// Il documento possiede il model senza osservarlo (ADR-016): segnare il documento come
    /// modificato non passa da SwiftUI.
    var model: EditorModel {
        if let storedModel { return storedModel }
        let model = EditorModel()
        storedModel = model
        connect(model)
        if let contents = pendingRead.withLock({ state in defer { state = nil }; return state }) {
            model.restore(from: contents)
            savedContent = model.projectSnapshot().savedContent
        }
        return model
    }

    /// Il model se esiste già, senza crearlo (instradamento, volumi, export degli altri progetti).
    var loadedModel: EditorModel? { storedModel }

    private(set) lazy var viewState = EditorViewState()
    private(set) lazy var menu = EditorMenuState(model: model)

    /// Documento con un model già pronto (test).
    init(model: EditorModel) {
        storedModel = model
        super.init()
        connect(model)
    }

    /// Usato da `NSDocumentController` (Nuovo e Apri), anche fuori dal main thread con la lettura
    /// concorrente: non crea nulla del MainActor.
    public override init() {
        super.init()
    }

    private func connect(_ model: EditorModel) {
        model.onPersistentChange = { [weak self] in self?.persistentChange() }
        model.onReferencesRefreshed = { [weak self] ids, includesURL in
            self?.referencesRefreshed(ids, includesURL: includesURL)
        }
        model.routeOpenedURLs = { [weak model] urls in ProjectOpener.system.open(urls, photosInto: model) }
        model.onNewProject = { urls, copy in ProjectOpener.system.newProject(with: urls, copy: copy) }
        model.otherProjectOriginals = { [weak self] in
            Self.originals(of: NSDocumentController.shared.documents, excluding: self)
        }
    }

    /// Originali di tutti i progetti aperti tranne uno: l'export di quello non li sovrascrive.
    static func originals(of documents: [NSDocument], excluding project: SocialFrameProject?) -> [URL] {
        documents.compactMap { $0 as? SocialFrameProject }.filter { $0 !== project }
            .flatMap { $0.loadedModel.map { $0.items.map(\.url) + [$0.sourceURL].compactMap { $0 } } ?? [] }
    }

    /// Un progetto "Senza titolo" senza foto non è mai modificato (ADR-022): si chiude senza
    /// domande e non lascia file. Un progetto con file tornato esattamente al contenuto salvato
    /// (Annulla o Ripristina fino a quello stato, #41) non è modificato. Ogni altra modifica
    /// persistente segna il documento.
    private func persistentChange() {
        if fileURL == nil, model.items.isEmpty {
            if isDocumentEdited { updateChangeCount(.changeCleared) }
        } else if matchesSavedContent() {
            if isDocumentEdited { updateChangeCount(.changeCleared) }
        } else {
            updateChangeCount(.changeDone)
        }
    }

    /// Contenuto dell'ultimo pacchetto letto o scritto in `fileURL`, senza miniature né
    /// segnalibri (`ProjectSnapshot.savedContent`). `nil` finché il progetto non ha un file: un
    /// "Senza titolo" salvato solo in automatico altrove resta modificato, come vuole `NSDocument`.
    private var savedContent: ProjectSnapshot?

    /// Il model descrive esattamente ciò che sta nel file del progetto. Sul MainActor, solo copie
    /// e un confronto di valori (circa mezzo millisecondo con 500 foto, `docs/verifica.md`).
    private func matchesSavedContent() -> Bool {
        guard fileURL != nil, let savedContent, let storedModel else { return false }
        return storedModel.projectSnapshot().savedContent == savedContent
    }

    /// L'app ha aggiornato da sola il riferimento ad alcuni originali (ricerca alla riapertura,
    /// volume rimontato o rinominato, identità riletta): il riferimento salvato di quelle foto
    /// segue, perché non è una modifica dell'utente e si scrive con il salvataggio successivo.
    /// Senza, un originale spostato o rinominato e ritrovato dal segnalibro lasciava "Modificato"
    /// dopo ogni Annulla (collaudo di #41).
    private func referencesRefreshed(_ ids: [PhotoItem.ID], includesURL: Bool) {
        guard var content = savedContent, let storedModel else { return }
        let wanted = Set(ids)
        let current = Dictionary(storedModel.items.filter { wanted.contains($0.id) }.map { ($0.id, $0) },
                                 uniquingKeysWith: { first, _ in first })
        for index in content.photos.indices {
            guard let item = current[content.photos[index].id] else { continue }
            content.photos[index].origin = item.origin
            if includesURL { content.photos[index].url = item.url }
        }
        savedContent = content
        if isDocumentEdited, matchesSavedContent() { updateChangeCount(.changeCleared) }
    }

    /// Dopo una lettura o un salvataggio nel file del progetto lo stato modificato segue il
    /// confronto: una modifica arrivata durante la scrittura, o annullata mentre si scriveva lo
    /// stato precedente, resta da salvare.
    private func reconcileWithSavedContent() {
        guard fileURL != nil, savedContent != nil, storedModel != nil else { return }
        if matchesSavedContent() {
            if isDocumentEdited { updateChangeCount(.changeCleared) }
        } else if !isDocumentEdited {
            updateChangeCount(.changeDone)
        }
    }

    // MARK: - Stato per i menu

    /// Pubblicata quando cambiano lo stato modificato, il file o il nome: `ActiveProject`
    /// ricalcola l'abilitazione dei comandi documento.
    static let stateDidChangeNotification = Notification.Name("SocialFrameProjectStateDidChange")

    private nonisolated func postStateChange() {
        let document = self
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: Self.stateDidChangeNotification, object: document)
        }
    }

    public override func updateChangeCount(_ change: NSDocument.ChangeType) {
        super.updateChangeCount(change)
        postStateChange()
    }

    /// Percorso della fine di un salvataggio: segna salvate le modifiche contate all'inizio.
    public override func updateChangeCount(withToken changeCountToken: Any, for saveOperation: NSDocument.SaveOperationType) {
        super.updateChangeCount(withToken: changeCountToken, for: saveOperation)
        // Solo le scritture nel file del progetto spostano il riferimento; Duplica e il
        // salvataggio automatico di un "Senza titolo" scrivono altrove.
        let written = writeState.withLock { state in defer { state.written = nil }; return state.written }
        if [.saveOperation, .saveAsOperation, .autosaveInPlaceOperation].contains(saveOperation) {
            if let written, written.operation == saveOperation {
                savedContent = written.content
            } else if !isDocumentEdited, let storedModel {
                // Salvataggio concluso senza una scrittura registrata (per esempio un pacchetto
                // salvato altrove e spostato da AppKit): nulla da salvare, quindi il file è il model.
                savedContent = storedModel.projectSnapshot().savedContent
            }
            reconcileWithSavedContent()
        }
        postStateChange()
    }

    public nonisolated override var fileURL: URL? {
        didSet { postStateChange() }
    }

    // MARK: - Finestra

    /// Una finestra per progetto (ADR-022), con la `EditorView` ospitata.
    public override func makeWindowControllers() {
        let controller = ProjectWindowController(project: self)
        addWindowController(controller)
        model.hostWindow = controller.window
    }

    // MARK: - Comportamento di sistema

    /// Salvataggio automatico, Versioni e domanda alla chiusura di AppKit. L'uscita segue il
    /// comportamento di sistema senza override (decisione del 4 dicembre 2026).
    public override class var autosavesInPlace: Bool { true }

    /// Lettura fuori dal MainActor (#37): con 500 foto lettura del pacchetto e decodifica di JSON
    /// e miniature costano centinaia di millisecondi (`docs/verifica.md`). Il model riceve il
    /// contenuto sul MainActor.
    public override class func canConcurrentlyReadDocuments(ofType typeName: String) -> Bool { true }

    // MARK: - Lettura

    /// Legge e decodifica il pacchetto (JSON e miniature), anche fuori dal main thread, e lo
    /// consegna al model sul MainActor: subito se si è già sul main thread (Ripristina, test),
    /// altrimenti alla creazione del model o al giro successivo del main thread. Un errore di
    /// formato (JSON corrotto, versione futura) arriva al documento con il messaggio localizzato
    /// di `ProjectFileError`; il file non si tocca, nessuna finestra si apre e il model resta
    /// com'era.
    public nonisolated override func read(from url: URL, ofType typeName: String) throws {
        let contents = try ProjectPackage.read(url)
        pendingRead.withLock { $0 = contents }
        if Thread.isMainThread {
            MainActor.assumeIsolated { deliverPendingRead() }
        } else {
            let document = self
            DispatchQueue.main.async { MainActor.assumeIsolated { document.deliverPendingRead() } }
        }
    }

    /// Applica il contenuto letto se il model esiste già; altrimenti lo prenderà alla creazione.
    private func deliverPendingRead() {
        guard let storedModel, let contents = pendingRead.withLock({ state in defer { state = nil }; return state }) else { return }
        storedModel.restore(from: contents)
        savedContent = storedModel.projectSnapshot().savedContent
    }

    // MARK: - Scrittura

    /// Fotografia di ciò che il progetto salva e destinazione del pacchetto. L'unico punto da cui
    /// passa ogni scrittura.
    private func takeWriteSnapshot(destination: URL?) -> ProjectWrite {
        ProjectWrite(snapshot: model.projectSnapshot(), destination: destination)
    }

    /// Scrittura asincrona per ogni operazione. AppKit lo chiede sul MainActor all'interno
    /// dell'accesso al file del salvataggio, subito prima di avviare la scrittura su un altro
    /// thread e insieme al contatore delle modifiche (`changeCountToken`): la fotografia presa qui
    /// corrisponde esattamente alle modifiche che il salvataggio segnerà come salvate. Una modifica
    /// arrivata dopo resta da salvare.
    public override func canAsynchronouslyWrite(to url: URL, ofType typeName: String,
                                                for saveOperation: NSDocument.SaveOperationType) -> Bool {
        let write = takeWriteSnapshot(destination: url)
        writeState.withLock { $0.pending = write }
        return true
    }

    /// Scrive il pacchetto. Sul MainActor (Duplica, versioni, ogni scrittura sincrona) prende una
    /// fotografia nuova; fuori usa quella appena presa da `canAsynchronouslyWrite` e la consuma,
    /// così non può mai servire una seconda volta. Subito dopo sblocca l'interfaccia: codifica e
    /// scrittura non la fermano.
    public nonisolated override func write(to url: URL, ofType typeName: String,
                                           for saveOperation: NSDocument.SaveOperationType,
                                           originalContentsURL absoluteOriginalContentsURL: URL?) throws {
        let (pending, writer) = writeState.withLock { state in
            defer { state.pending = nil }
            return (state.pending, state.writer)
        }
        let write: ProjectWrite
        if Thread.isMainThread {
            write = MainActor.assumeIsolated {
                takeWriteSnapshot(destination: pending?.destination ?? fileURL)
            }
        } else if let pending {
            write = pending
        } else {
            // Nessuna fotografia per questa scrittura: meglio un errore che un contenuto vecchio.
            throw CocoaError(.fileWriteUnknown, userInfo: [NSURLErrorKey: url])
        }
        unblockUserInteraction()
        let package = try ProjectPackage.fileWrapper(for: write.snapshot, projectURL: write.destination)
        try writer(package, url, absoluteOriginalContentsURL)
        let content = write.snapshot.savedContent
        writeState.withLock { $0.written = (saveOperation, content) }
    }
}

// MARK: - Finestra del progetto

/// Finestra AppKit che ospita la `EditorView` (prototipo #42): toolbar, sidebar, inspector e
/// pellicola SwiftUI arrivano nella finestra con il bridging delle sole toolbar. Il titolo è il
/// nome del progetto (anche "Senza titolo"), con l'icona e il menu del titolo di sistema; il
/// sottotitolo dice foto e formato.
final class ProjectWindowController: NSWindowController {
    static let initialSize = NSSize(width: 1280, height: 820)
    static let minimumSize = NSSize(width: 1020, height: 680)

    /// Sottotitolo osservato come porzione (ADR-016): cambia solo con foto o formato, mai
    /// durante un trascinamento.
    private let subtitle: ModelSlice<String>
    private var observation: AnyCancellable?

    init(project: SocialFrameProject) {
        let model = project.model
        // La dimensione minima data dal window controller viene azzerata dal bridging: la
        // decide la vista, con `sizingOptions` (#42).
        let root = EditorView(model: model, viewState: project.viewState)
            .frame(minWidth: Self.minimumSize.width, minHeight: Self.minimumSize.height)
        let hosting = NSHostingController(rootView: root)
        hosting.sceneBridgingOptions = [.toolbars]
        hosting.sizingOptions = [.minSize]
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: Self.initialSize),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.contentViewController = hosting
        // Il titolo segue il documento, mai il titolo della vista ospitata (nel prototipo un
        // "Senza titolo" prendeva il nome della foto).
        window.unbind(.title)
        window.toolbarStyle = .unified
        window.setContentSize(Self.initialSize)
        // `shouldCascadeWindows` vale solo per le finestre caricate da un nib: qui la cascata si
        // fa a mano rispetto alla finestra di progetto più avanti. Il ripristino dopo il riavvio
        // reimposta poi la posizione salvata.
        Self.place(window, after: NSApp.orderedWindows.first { $0.isVisible && $0.windowController is ProjectWindowController })
        subtitle = ModelSlice(model: model, read: { $0.windowSubtitle })
        super.init(window: window)
        window.subtitle = subtitle.values
        observation = subtitle.$values.dropFirst().sink { [weak window] value in
            if window?.subtitle != value { window?.subtitle = value }
        }
    }

    /// Nuova finestra a cascata sotto e a destra di `previous`, entro lo schermo; senza finestre
    /// di progetto al centro.
    static func place(_ window: NSWindow, after previous: NSWindow?) {
        guard let previous else { window.center(); return }
        // La prima chiamata mette l'angolo in alto a sinistra su quello della finestra precedente
        // e restituisce il punto spostato; la seconda ve la porta.
        let next = window.cascadeTopLeft(from: NSPoint(x: previous.frame.minX, y: previous.frame.maxY))
        _ = window.cascadeTopLeft(from: next)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) non usato") }
}
