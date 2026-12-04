import AppKit
import os

// Documento del progetto `.socialframe` (#43, passo 2 di #33, ADR-022 in proposta). Solo lettura e
// scrittura: finestre, menu e instradamento dei file aperti arrivano nei passi successivi (#37).
//
// Regole che il resto del documento deve rispettare:
// - nessun `UndoManager`: la cronologia resta quella del model (ADR-014) e lo stato modificato
//   arriva da `EditorModel.onPersistentChange` → `updateChangeCount(.changeDone)`;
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

    let model: EditorModel

    private struct WriteState: Sendable {
        /// Fotografia presa sul MainActor per la scrittura asincrona che sta per partire.
        var pending: ProjectWrite?
        var writer: PackageWriter = SocialFrameProject.systemWriter
    }

    private let writeState = OSAllocatedUnfairLock(initialState: WriteState())

    var packageWriter: PackageWriter {
        get { writeState.withLock { $0.writer } }
        set { writeState.withLock { $0.writer = newValue } }
    }

    /// Il documento possiede il model senza osservarlo (ADR-016): segnare il documento come
    /// modificato non passa da SwiftUI.
    init(model: EditorModel) {
        self.model = model
        super.init()
        model.onPersistentChange = { [weak self] in self?.updateChangeCount(.changeDone) }
    }

    /// Usato da `NSDocumentController` (Nuovo e Apri).
    public override convenience init() {
        self.init(model: EditorModel())
    }

    // MARK: - Comportamento di sistema

    /// Salvataggio automatico, Versioni e domanda alla chiusura di AppKit. L'uscita segue il
    /// comportamento di sistema senza override (decisione del 4 dicembre 2026).
    public override class var autosavesInPlace: Bool { true }

    /// Lettura sul MainActor: il model si crea e si aggiorna solo lì. La decodifica del JSON e
    /// delle miniature avviene in `read(from:ofType:)`, prima di toccare il model.
    public override class func canConcurrentlyReadDocuments(ofType typeName: String) -> Bool { false }

    // MARK: - Lettura

    /// Legge e decodifica il pacchetto, poi lo applica al model. Un errore di formato (JSON
    /// corrotto, versione futura) arriva al documento con il messaggio localizzato di
    /// `ProjectFileError`; il file non si tocca e il model resta com'era.
    public nonisolated override func read(from url: URL, ofType typeName: String) throws {
        let contents = try ProjectPackage.read(url)
        if Thread.isMainThread {
            MainActor.assumeIsolated { model.restore(from: contents) }
        } else {
            // Non succede con `canConcurrentlyReadDocuments` falso: nessun model toccato fuori
            // dal MainActor.
            DispatchQueue.main.sync { MainActor.assumeIsolated { model.restore(from: contents) } }
        }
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
    }
}
