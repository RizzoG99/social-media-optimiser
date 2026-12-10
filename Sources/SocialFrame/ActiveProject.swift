import AppKit
import Combine

/// Progetto della finestra principale, letto dai comandi della barra dei menu (#37, ADR-022).
/// Con più progetti aperti i menu agiscono solo su questo. Quando davanti c'è una finestra che non
/// è un progetto (Impostazioni, il benvenuto di #38) non c'è progetto attivo e i comandi di
/// progetto sono disattivati (decisione dell'utente, opzione A di #42).
///
/// I comandi SwiftUI non vedono le modifiche di oggetti annidati: `ActiveProject` ripubblica
/// quelle di `EditorMenuState` ed `EditorViewState` del progetto attivo, che già pubblicano solo
/// i valori dei menu (ADR-016).
@MainActor
final class ActiveProject: ObservableObject {
    static let shared = ActiveProject()

    @Published private(set) var project: SocialFrameProject?
    /// Abilitazione dei comandi documento come la decide AppKit per il progetto attivo.
    @Published private(set) var documentCommands = DocumentCommands()

    /// Stand-in senza progetto: i comandi lo leggono ma sono tutti disattivati.
    private let placeholderModel = EditorModel()
    private let placeholderViewState = EditorViewState()
    private lazy var placeholderTools = EditorToolState(model: placeholderModel, viewState: placeholderViewState)
    private lazy var placeholderMenu = EditorMenuState(model: placeholderModel, tools: placeholderTools)
    private var subscriptions: [AnyCancellable] = []
    private var observers: [NSObjectProtocol] = []
    private let center: NotificationCenter

    var model: EditorModel { project?.model ?? placeholderModel }
    var menu: EditorMenuState { project?.menu ?? placeholderMenu }
    var viewState: EditorViewState { project?.viewState ?? placeholderViewState }
    /// Ritaglio e timbro del progetto attivo. I menu non lo osservano: ne leggono lo stato da
    /// `menu.values` (H-01, ADR-016) e lo usano solo per eseguire i comandi.
    var tools: EditorToolState { project?.tools ?? placeholderTools }

    init(center: NotificationCenter = .default) {
        self.center = center
        observers.append(center.addObserver(forName: NSWindow.didBecomeMainNotification, object: nil, queue: .main) { [weak self] note in
            let window = note.object as? NSWindow
            MainActor.assumeIsolated { self?.windowDidBecomeMain(window) }
        })
        observers.append(center.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { [weak self] note in
            let window = note.object as? NSWindow
            MainActor.assumeIsolated { self?.windowWillClose(window) }
        })
        observers.append(center.addObserver(forName: SocialFrameProject.stateDidChangeNotification, object: nil, queue: .main) { [weak self] note in
            let document = note.object as? SocialFrameProject
            MainActor.assumeIsolated {
                guard let self, document === self.project else { return }
                self.refreshDocumentCommands()
            }
        })
    }

    deinit {
        for observer in observers { center.removeObserver(observer) }
    }

    /// Progetto di una finestra, se è la finestra di un progetto modificabile. Le finestre delle
    /// versioni (Sfoglia tutte le versioni) non sono progetti attivi.
    static func project(of window: NSWindow?) -> SocialFrameProject? {
        guard let project = window?.windowController?.document as? SocialFrameProject, !project.isInViewingMode else { return nil }
        return project
    }

    func windowDidBecomeMain(_ window: NSWindow?) {
        set(Self.project(of: window))
    }

    func windowWillClose(_ window: NSWindow?) {
        guard let project, window?.windowController?.document === project else { return }
        set(nil)
    }

    private func set(_ project: SocialFrameProject?) {
        guard project !== self.project else { refreshDocumentCommands(); return }
        self.project = project
        subscriptions = [
            menu.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() },
            viewState.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() },
        ]
        refreshDocumentCommands()
    }

    func refreshDocumentCommands() {
        let commands = project.map(DocumentCommands.init) ?? DocumentCommands()
        if commands != documentCommands { documentCommands = commands }
    }

    /// Invia un comando di `NSDocument` al progetto attivo: Salva, Duplica, Rinomina, Sposta in,
    /// Ripristina, Sfoglia tutte le versioni. AppKit mostra i propri pannelli e fogli sulla sua
    /// finestra.
    func perform(_ command: DocumentCommands.Command) {
        guard let project, project.validate(command) else { return }
        NSApp.sendAction(command.selector, to: project, from: nil)
    }
}

/// Comandi documento del menu File e la loro abilitazione, chiesta al documento con la stessa
/// convalida che AppKit usa per le voci di menu (`validateUserInterfaceItem`).
struct DocumentCommands: Equatable {
    enum Command: CaseIterable {
        case save, saveAs, duplicate, rename, move, revert, browseVersions

        var selector: Selector {
            switch self {
            case .save: return #selector(NSDocument.save(_:))
            case .saveAs: return #selector(NSDocument.saveAs(_:))
            case .duplicate: return #selector(NSDocument.duplicate(_:))
            case .rename: return #selector(NSDocument.rename(_:))
            case .move: return #selector(NSDocument.move(_:))
            case .revert: return #selector(NSDocument.revertToSaved(_:))
            case .browseVersions: return #selector(NSDocument.browseVersions(_:))
            }
        }
    }

    private(set) var enabled: Set<Command> = []

    init() {}

    @MainActor init(_ project: SocialFrameProject) {
        enabled = Set(Command.allCases.filter(project.validate))
    }

    func isEnabled(_ command: Command) -> Bool { enabled.contains(command) }
}

/// Voce fittizia per chiedere al documento se un'azione è disponibile, come per una voce di menu.
private final class ValidationItem: NSObject, NSValidatedUserInterfaceItem {
    let action: Selector?
    let tag = 0
    init(_ action: Selector) { self.action = action }
}

extension SocialFrameProject {
    func validate(_ command: DocumentCommands.Command) -> Bool {
        validateUserInterfaceItem(ValidationItem(command.selector))
    }
}
