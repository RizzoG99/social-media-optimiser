import AppKit
import SwiftUI
import UniformTypeIdentifiers

// Schermata di benvenuto (#38, ADR-022) sul modello di Xcode: finestra AppKit propria con
// contenuto SwiftUI, dimensione fissa, mai ripristinata. Nuovo progetto, Apri…, Recenti e
// trascinamento di foto o progetti. Compare all'avvio senza progetti (se "Mostra all'avvio" è
// attivo), al clic sul Dock senza finestre, con Finestra › Benvenuto in SocialFrame (⇧⌘1) e quando
// si chiude l'ultimo progetto; si chiude quando un progetto si apre.

/// Finestra del benvenuto vista dal coordinatore: i test la sostituiscono senza finestre reali.
@MainActor
protocol WelcomePresenting: AnyObject {
    var isVisible: Bool { get }
    func show()
    func close()
}

/// Decide quando il benvenuto compare e si chiude. Riceve gli eventi dei documenti da
/// `ProjectDocumentController` (`addDocument`, `removeDocument`): un progetto aperto lo chiude,
/// la chiusura dell'ultimo lo riporta. La decisione dell'avvio resta nell'`AppDelegate`.
@MainActor
final class Welcome {
    static let shared = Welcome(makePresenter: { WelcomeWindowController(recents: .shared) },
                                documents: { NSDocumentController.shared.documents })

    /// Preferenza "Mostra questa finestra all'avvio" (vera se mai impostata).
    static let showAtLaunchKey = "showWelcomeAtLaunch"

    static func showsAtLaunch(in defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: showAtLaunchKey) as? Bool ?? true
    }

    private let makePresenter: () -> WelcomePresenting
    /// Creata al primo `show()`: un avvio con progetti ripristinati non costruisce la finestra.
    private var presenter: WelcomePresenting?
    private let documents: () -> [NSDocument]

    init(makePresenter: @escaping () -> WelcomePresenting, documents: @escaping () -> [NSDocument]) {
        self.makePresenter = makePresenter
        self.documents = documents
    }

    var isVisible: Bool { presenter?.isVisible == true }

    func show() {
        let presenter = self.presenter ?? makePresenter()
        self.presenter = presenter
        presenter.show()
    }

    /// Un progetto si è aperto (nuovo, da file, ripristinato): il benvenuto si chiude.
    func projectDidOpen() {
        guard let presenter, presenter.isVisible else { return }
        presenter.close()
    }

    /// Un progetto si è chiuso davvero (dopo l'eventuale domanda Salva/Elimina): se era l'ultimo
    /// il benvenuto ricompare, anche con "Mostra all'avvio" disattivato.
    func projectDidClose() {
        guard documents().isEmpty else { return }
        show()
    }
}

// MARK: - Finestra

final class WelcomeWindowController: NSWindowController, WelcomePresenting {
    static let size = NSSize(width: 760, height: 440)
    private let recents: RecentProjects

    init(recents: RecentProjects, actions: WelcomeActions? = nil) {
        self.recents = recents
        let actions = actions ?? .system
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: Self.size),
                              styleMask: [.titled, .closable, .fullSizeContentView],
                              backing: .buffered, defer: true)
        // Titolo per VoiceOver e il menu Finestra, nascosto come in Xcode.
        window.title = L10n.text("Benvenuto in SocialFrame")
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        // Mai ripristinata dopo un riavvio: all'avvio decide l'`AppDelegate`.
        window.isRestorable = false
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.fullScreenNone]
        window.standardWindowButton(.miniaturizeButton)?.isHidden = true
        window.standardWindowButton(.zoomButton)?.isHidden = true
        window.contentView = NSHostingView(rootView: WelcomeView(recents: recents, actions: actions))
        window.setContentSize(Self.size)
        window.center()
        super.init(window: window)
    }

    var isVisible: Bool { window?.isVisible == true }

    func show() {
        recents.refresh()
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) non usato") }
}

/// Azioni del benvenuto: le stesse di File › Nuovo progetto e Apri…, e l'instradamento unico per
/// il trascinamento (senza progetto destinatario: le foto vanno a un nuovo progetto).
@MainActor
struct WelcomeActions {
    var newProject: () -> Void
    var open: () -> Void
    var drop: ([URL]) -> Void

    static let system = WelcomeActions(
        newProject: { NSDocumentController.shared.newDocument(nil) },
        open: { ProjectOpener.showOpenPanel(for: nil) },
        drop: { ProjectOpener.system.open($0, photosInto: nil) })
}

// MARK: - Contenuto

struct WelcomeView: View {
    @ObservedObject var recents: RecentProjects
    let actions: WelcomeActions
    @AppStorage(Welcome.showAtLaunchKey) private var showAtLaunch = true
    @State private var selection: URL?
    @State private var isDropTargeted = false
    @FocusState private var listFocused: Bool

    private static var version: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        return version.isEmpty ? "" : L10n.format("Versione %@", version)
    }

    var body: some View {
        HStack(spacing: 0) {
            intro
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            recentList
                .frame(width: 300)
        }
        .frame(width: WelcomeWindowController.size.width, height: WelcomeWindowController.size.height)
        .dropDestination(for: URL.self) { urls, _ in
            guard !urls.isEmpty else { return false }
            actions.drop(urls)
            return true
        } isTargeted: { isDropTargeted = $0 }
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(Color.accentColor, lineWidth: 3)
                    .padding(4)
                    .allowsHitTesting(false)
            }
        }
    }

    private var intro: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 36)
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 128, height: 128)
                .accessibilityHidden(true)
            Text(verbatim: "SocialFrame")
                .font(.largeTitle.weight(.semibold))
                .padding(.top, 6)
            Text(verbatim: Self.version)
                .foregroundStyle(.secondary)
            VStack(spacing: 10) {
                actionButton("Nuovo progetto", systemImage: "plus.square.on.square", action: actions.newProject)
                actionButton("Apri…", systemImage: "folder", action: actions.open)
            }
            .frame(width: 280)
            .padding(.top, 28)
            Text("Trascina qui foto o progetti per aprirli.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .padding(.top, 14)
            Spacer()
            Toggle("Mostra questa finestra all’avvio", isOn: $showAtLaunch)
                .toggleStyle(.checkbox)
                .padding(.bottom, 18)
        }
        .padding(.horizontal, 24)
    }

    private func actionButton(_ title: LocalizedStringKey, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
    }

    @ViewBuilder
    private var recentList: some View {
        if recents.urls.isEmpty {
            Text("Nessun progetto recente")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            // Doppio clic e Invio aprono (azione primaria); frecce per scorrere; menu contestuale.
            List(recents.entries, selection: $selection) { entry in
                RecentProjectRow(entry: entry)
                    .tag(entry.url)
            }
            .listStyle(.sidebar)
            .focused($listFocused)
            .contextMenu(forSelectionType: URL.self) { urls in
                if let url = urls.first {
                    Button("Apri") { recents.open(url) }
                    Button("Mostra nel Finder") { recents.reveal(url) }
                    Divider()
                    Button("Rimuovi dai recenti") { recents.remove(url) }
                }
            } primaryAction: { urls in
                if let url = urls.first { recents.open(url) }
            }
            .accessibilityLabel(Text("Progetti recenti"))
            .onAppear {
                selectFirstIfNeeded()
                listFocused = true
            }
            .onChange(of: recents.entries) { _, _ in selectFirstIfNeeded() }
        }
    }

    /// Come in Xcode la prima voce è scelta: Invio apre il progetto più recente.
    private func selectFirstIfNeeded() {
        guard !recents.entries.contains(where: { $0.url == selection }) else { return }
        selection = recents.entries.first?.url
    }
}

private struct RecentProjectRow: View {
    let entry: RecentProject

    private static let icon = NSWorkspace.shared.icon(for: UTType(exportedAs: SocialFrameProject.typeIdentifier))

    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: Self.icon)
                .resizable()
                .frame(width: 32, height: 32)
                .opacity(entry.isMissing ? 0.4 : 1)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: entry.name)
                    .fontWeight(.semibold)
                    .lineLimit(1)
                Text(verbatim: entry.folder)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(verbatim: entry.detail)
            }
            .font(.callout)
            .foregroundStyle(entry.isMissing ? .secondary : .primary)
        }
        .padding(.vertical, 3)
        .help(entry.url.path)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: entry.accessibilityLabel))
    }
}

// MARK: - Menu

/// Voci di menu del benvenuto e dei recenti, separate da `EditorCommands`: File › Apri recente
/// (con Cancella menu), File › Importa foto… (⇧⌘I, solo con un progetto davanti) e Finestra ›
/// Benvenuto in SocialFrame (⇧⌘1).
struct WelcomeCommands: Commands {
    @ObservedObject var active: ActiveProject
    @ObservedObject var recents: RecentProjects

    var body: some Commands {
        CommandGroup(after: .newItem) {
            Menu("Apri recente") {
                ForEach(recents.urls, id: \.self) { url in
                    Button(RecentProject.name(of: url)) { recents.open(url) }
                }
                Divider()
                Button("Cancella menu") { recents.clear() }
                    .disabled(recents.urls.isEmpty)
            }
        }
        CommandGroup(before: .importExport) {
            Button("Importa foto…") { active.model.chooseImage() }
                .keyboardShortcut("i", modifiers: [.command, .shift])
                .disabled(active.project == nil)
        }
        CommandGroup(before: .windowList) {
            Button("Benvenuto in SocialFrame") { Welcome.shared.show() }
                .keyboardShortcut("1", modifiers: [.command, .shift])
            Divider()
        }
    }
}
