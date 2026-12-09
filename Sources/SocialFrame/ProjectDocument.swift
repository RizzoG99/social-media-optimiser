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
//   `.changeUndone` o `.changeCleared` se il model torna all'ultimo contenuto salvato (#41,
//   "Stato modificato" più sotto);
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
        /// Destinazione di una scrittura sicura avviata sul main thread (`writeSafely`): Duplica
        /// e le scritture sincrone non passano da `canAsynchronouslyWrite`, e `write` riceve solo
        /// la cartella temporanea.
        var safeDestination: URL?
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
            referencesFromRead()
        }
        return model
    }

    /// Il model se esiste già, senza crearlo (instradamento, volumi, export degli altri progetti).
    var loadedModel: EditorModel? { storedModel }

    private(set) lazy var viewState = EditorViewState()
    /// Ritaglio e timbro clone, condivisi da canvas, inspector e barra dei menu (H-01): i menu
    /// leggono solo i valori ripubblicati da `EditorMenuState` (ADR-016).
    private(set) lazy var tools = EditorToolState(model: model, viewState: viewState)
    private(set) lazy var menu = EditorMenuState(model: model, tools: tools)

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

    // MARK: - Stato modificato (#41)
    //
    // Con il salvataggio automatico sul posto AppKit tiene due conteggi: le modifiche dall'ultima
    // scrittura nel file (`isDocumentEdited`, azzerato da ogni salvataggio automatico) e quelle
    // dall'ultima apertura o dall'ultimo Salva esplicito, da cui dipendono "— Modificato" nel
    // titolo e Ripristina a › Ultimo salvataggio. `.changeDone`/`.changeRedone` li alzano entrambi,
    // `.changeUndone` li abbassa entrambi, `.changeCleared` e Salva li azzerano; il salvataggio
    // automatico parte già circa 100 ms dopo una modifica fatta dal menu. Il secondo conteggio non
    // ha un'API pubblica: il documento ne tiene una copia (`explicitChanges`) e confronta il model
    // con due riferimenti, il file (`diskContent`) e l'ultimo contenuto aperto o salvato
    // esplicitamente (`explicitContent`). Comportamento di AppKit non documentato, controllato
    // da `ProjectDocumentTests`.

    /// Contenuto dell'ultimo pacchetto letto o scritto in `fileURL` (anche dal salvataggio
    /// automatico), senza miniature né segnalibri (`ProjectSnapshot.savedContent`). `nil` finché
    /// il progetto non ha un file.
    private var diskContent: ProjectSnapshot?
    /// Contenuto dell'ultima apertura, di Ripristina o dell'ultimo Salva / Salva con nome.
    private var explicitContent: ProjectSnapshot?
    /// Copia del conteggio di AppKit delle modifiche dall'ultima apertura o dall'ultimo Salva.
    private(set) var explicitChanges = 0
    /// `explicitChanges` quando AppKit ha preso il contatore per il salvataggio in corso.
    private var explicitChangesAtToken = 0

    /// Riferimenti dopo una lettura o un Ripristina: il file è il model.
    private func referencesFromRead() {
        let content = storedModel?.projectSnapshot().savedContent
        diskContent = content
        explicitContent = content
        explicitChanges = 0
    }

    /// Un progetto "Senza titolo" senza foto non è mai modificato (ADR-022): si chiude senza
    /// domande e non lascia file. Un progetto con file tornato esattamente all'ultimo contenuto
    /// aperto o salvato (Annulla o Ripristina fino a quello stato) non è "Modificato" nel titolo,
    /// anche se il salvataggio automatico ha già scritto la modifica annullata.
    private func persistentChange() {
        reconcile(afterChange: true)
    }

    /// Porta i conteggi di AppKit allo stato del model rispetto ai due riferimenti. Dopo una
    /// modifica (`afterChange`) una differenza da entrambi conta sempre come modifica; dopo una
    /// scrittura o un riferimento aggiornato si corregge solo uno stato incoerente.
    private func reconcile(afterChange: Bool) {
        guard let storedModel else { return }
        guard fileURL != nil else {
            if storedModel.items.isEmpty {
                if isDocumentEdited { updateChangeCount(.changeCleared) }
            } else if afterChange {
                updateChangeCount(.changeDone)
            }
            return
        }
        let now = storedModel.projectSnapshot().savedContent
        let onDisk = now == diskContent, saved = now == explicitContent
        switch (onDisk, saved) {
        case (true, true):
            if isDocumentEdited || explicitChanges != 0 { updateChangeCount(.changeCleared) }
        case (false, true):
            // Tornato all'ultimo salvataggio, ma il file contiene ancora la modifica: si annullano
            // le modifiche contate, così il titolo è pulito e il salvataggio automatico riscrive.
            while explicitChanges > 0 { updateChangeCount(.changeUndone) }
            while explicitChanges < 0 { updateChangeCount(.changeRedone) }
            if !isDocumentEdited { updateChangeCount(.changeDone) }
        case (true, false):
            // Uguale al file ma diverso dall'ultimo salvataggio: il titolo resta "Modificato".
            if explicitChanges == 0 { updateChangeCount(.changeDone) }
        case (false, false):
            if afterChange || !isDocumentEdited { updateChangeCount(.changeDone) }
        }
    }

    /// L'app ha aggiornato da sola il riferimento ad alcuni originali (ricerca alla riapertura,
    /// volume rimontato o rinominato, identità riletta): i riferimenti salvati di quelle foto
    /// seguono, perché non è una modifica dell'utente e si scrive con il salvataggio successivo.
    /// Senza, un originale spostato o rinominato e ritrovato dal segnalibro lasciava "Modificato"
    /// dopo ogni Annulla (collaudo di #41).
    private func referencesRefreshed(_ ids: [PhotoItem.ID], includesURL: Bool) {
        guard let storedModel else { return }
        let wanted = Set(ids)
        let current = Dictionary(storedModel.items.filter { wanted.contains($0.id) }.map { ($0.id, $0) },
                                 uniquingKeysWith: { first, _ in first })
        func refreshed(_ content: ProjectSnapshot?) -> ProjectSnapshot? {
            guard var content else { return nil }
            for index in content.photos.indices {
                guard let item = current[content.photos[index].id] else { continue }
                content.photos[index].origin = item.origin
                if includesURL { content.photos[index].url = item.url }
            }
            return content
        }
        diskContent = refreshed(diskContent)
        explicitContent = refreshed(explicitContent)
        reconcile(afterChange: false)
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
        // Copia del conteggio dall'ultima apertura o dall'ultimo Salva (vedi "Stato modificato").
        switch NSDocument.ChangeType(rawValue: change.rawValue & ~NSDocument.ChangeType.changeDiscardable.rawValue) {
        case .changeDone?, .changeRedone?: explicitChanges += 1
        case .changeUndone?: explicitChanges -= 1
        case .changeCleared?: explicitChanges = 0
        default: break
        }
        postStateChange()
    }

    public override func changeCountToken(for saveOperation: NSDocument.SaveOperationType) -> Any {
        explicitChangesAtToken = explicitChanges
        return super.changeCountToken(for: saveOperation)
    }

    /// Percorso della fine di un salvataggio: segna salvate le modifiche contate all'inizio.
    public override func updateChangeCount(withToken changeCountToken: Any, for saveOperation: NSDocument.SaveOperationType) {
        super.updateChangeCount(withToken: changeCountToken, for: saveOperation)
        // Solo le scritture nel file del progetto spostano i riferimenti; Duplica e il
        // salvataggio automatico di un "Senza titolo" scrivono altrove. Salva e Salva con nome
        // spostano anche l'ultimo salvataggio esplicito; restano contate le modifiche arrivate
        // durante la scrittura.
        let written = writeState.withLock { state in defer { state.written = nil }; return state.written }
        if [.saveOperation, .saveAsOperation, .autosaveInPlaceOperation].contains(saveOperation) {
            var content: ProjectSnapshot?
            if let written, written.operation == saveOperation {
                content = written.content
            } else if !isDocumentEdited, let storedModel {
                // Salvataggio concluso senza una scrittura registrata (per esempio un pacchetto
                // salvato altrove e spostato da AppKit): nulla da salvare, quindi il file è il model.
                content = storedModel.projectSnapshot().savedContent
            }
            if let content {
                diskContent = content
                if saveOperation != .autosaveInPlaceOperation {
                    explicitContent = content
                    explicitChanges -= explicitChangesAtToken
                }
            }
            reconcile(afterChange: false)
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

    /// Chiusura del progetto (C-05): import, copia, apertura di una foto, ricerca degli originali
    /// e anteprima si fermano senza bloccare la chiusura; nessun model creato solo per chiudere.
    public override func close() {
        storedModel?.cancelBackgroundWork()
        super.close()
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
        referencesFromRead()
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

    /// Ricorda la destinazione delle scritture sicure avviate sul main thread (Duplica, versioni):
    /// il percorso relativo degli originali si calcola da lì (C-11), non dal file del progetto.
    /// Le scritture asincrone hanno già la destinazione da `canAsynchronouslyWrite`.
    public nonisolated override func writeSafely(to url: URL, ofType typeName: String,
                                                 for saveOperation: NSDocument.SaveOperationType) throws {
        guard Thread.isMainThread else {
            try super.writeSafely(to: url, ofType: typeName, for: saveOperation)
            return
        }
        writeState.withLock { $0.safeDestination = url }
        defer { writeState.withLock { $0.safeDestination = nil } }
        try super.writeSafely(to: url, ofType: typeName, for: saveOperation)
    }

    /// Scrive il pacchetto. Sul MainActor (Duplica, versioni, ogni scrittura sincrona) prende una
    /// fotografia nuova; fuori usa quella appena presa da `canAsynchronouslyWrite` e la consuma,
    /// così non può mai servire una seconda volta. Subito dopo sblocca l'interfaccia: codifica e
    /// scrittura non la fermano.
    public nonisolated override func write(to url: URL, ofType typeName: String,
                                           for saveOperation: NSDocument.SaveOperationType,
                                           originalContentsURL absoluteOriginalContentsURL: URL?) throws {
        let (pending, safeDestination, writer) = writeState.withLock { state in
            defer { state.pending = nil; state.safeDestination = nil }
            return (state.pending, state.safeDestination, state.writer)
        }
        let write: ProjectWrite
        if Thread.isMainThread {
            write = MainActor.assumeIsolated {
                takeWriteSnapshot(destination: safeDestination ?? pending?.destination ?? fileURL)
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
        let root = EditorView(model: model, viewState: project.viewState, tools: project.tools)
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
