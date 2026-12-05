import SwiftUI
import AppKit
import os

private let launchLog = Logger(subsystem: "it.socialframe.editor", category: "avvio")

/// Scena dell'app. Il punto d'ingresso (`@main`) sta in `App/SocialFrameMain.swift`, condiviso
/// da SwiftPM e dal progetto Xcode (ADR-019): per questo la struttura è pubblica.
///
/// Ogni finestra di editor è un progetto (`SocialFrameProject`, NSDocument, ADR-022) con la sua
/// finestra AppKit: la scena SwiftUI dichiara solo `Settings`, a cui si appendono i comandi, così
/// SwiftUI non apre né ripristina finestre proprie. I comandi seguono il progetto della finestra
/// principale (`ActiveProject`).
public struct SocialFrameApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    /// Osservato solo dai comandi: pubblica il cambio di progetto attivo e i valori dei suoi menu,
    /// mai gli eventi del model (ADR-016).
    @StateObject private var active = ActiveProject.shared
    /// Recenti per File › Apri recente (#38).
    @StateObject private var recents = RecentProjects.shared

    public init() {}

    public var body: some Scene {
        Settings {
            EmptyView()
        }
        .commands {
            // Nessuna impostazione per ora: la voce Impostazioni… aprirebbe una finestra vuota.
            CommandGroup(replacing: .appSettings) {}
            EditorCommands(active: active)
            WelcomeCommands(active: active, recents: recents)
        }
    }
}

/// Controller dei documenti dell'app (il primo creato diventa `NSDocumentController.shared`).
/// Conta le aperture in corso: con la lettura concorrente (#37) un progetto aperto dal Finder o
/// ripristinato dopo un riavvio entra in `documents` solo a lettura finita, dopo la fine del
/// ripristino delle finestre. L'avvio aspetta che non ce ne siano più prima di decidere se mostrare
/// il benvenuto. Inoltra anche gli eventi che il benvenuto e i Recenti seguono (#38).
final class ProjectDocumentController: NSDocumentController {
    private(set) var openingCount = 0
    /// Chiamata quando l'ultima apertura in corso si conclude.
    var onOpeningsFinished: (() -> Void)?
    /// Un progetto è entrato nell'elenco dei documenti (nuovo, aperto o ripristinato).
    var onDocumentAdded: (() -> Void)?
    /// Un progetto si è chiuso davvero: dopo l'eventuale domanda Salva/Elimina, mai con Annulla.
    var onDocumentRemoved: (() -> Void)?
    /// L'elenco dei recenti è cambiato (apertura, salvataggio, rinomina, Cancella menu).
    var onRecentsChanged: (() -> Void)?

    override func addDocument(_ document: NSDocument) {
        super.addDocument(document)
        onDocumentAdded?()
    }

    override func removeDocument(_ document: NSDocument) {
        super.removeDocument(document)
        onDocumentRemoved?()
    }

    override func noteNewRecentDocumentURL(_ url: URL) {
        super.noteNewRecentDocumentURL(url)
        onRecentsChanged?()
    }

    override func clearRecentDocuments(_ sender: Any?) {
        super.clearRecentDocuments(sender)
        onRecentsChanged?()
    }

    override func openDocument(withContentsOf url: URL, display displayDocument: Bool,
                               completionHandler: @escaping (NSDocument?, Bool, Error?) -> Void) {
        begin()
        super.openDocument(withContentsOf: url, display: displayDocument) { [weak self] document, wasOpen, error in
            completionHandler(document, wasOpen, error)
            MainActor.assumeIsolated { self?.end() }
        }
    }

    override func reopenDocument(for urlOrNil: URL?, withContentsOf contentsURL: URL, display displayDocument: Bool,
                                 completionHandler: @escaping (NSDocument?, Bool, Error?) -> Void) {
        begin()
        super.reopenDocument(for: urlOrNil, withContentsOf: contentsURL, display: displayDocument) { [weak self] document, wasOpen, error in
            completionHandler(document, wasOpen, error)
            MainActor.assumeIsolated { self?.end() }
        }
    }

    private func begin() {
        openingCount += 1
    }

    private func end() {
        openingCount -= 1
        if openingCount == 0 { onOpeningsFinished?() }
    }
}

/// Apertura dei file dal Finder e dal Dock, avvio e riapertura senza finestre, notifiche dei
/// volumi per tutti i progetti. L'uscita segue il comportamento di sistema di `NSDocument`: nessun
/// avviso "Uscire senza esportare?" (decisione del 4 dicembre 2026, ADR-022).
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Scheda espulsa e reinserita (F-16): una sola osservazione per tutti i progetti aperti.
    private var volumeMonitor: VolumeMonitor?
    private var launchHandled = false
    private var restorationFinished = false
    private var restorationObserver: NSObjectProtocol?
    private let opener: ProjectOpener
    private let active: ActiveProject
    private let welcome: Welcome
    /// Preferenza "Mostra questa finestra all'avvio", letta al momento della decisione.
    private let showsWelcomeAtLaunch: () -> Bool
    private let documents: () -> [NSDocument]
    /// Progetti in apertura (Finder o ripristino): finché ce ne sono la decisione dell'avvio aspetta.
    private let isOpening: () -> Bool

    override convenience init() {
        self.init(opener: .system, active: .shared, welcome: .shared,
                  showsWelcomeAtLaunch: { Welcome.showsAtLaunch() },
                  documents: { NSDocumentController.shared.documents },
                  isOpening: { ((NSDocumentController.shared as? ProjectDocumentController)?.openingCount ?? 0) > 0 })
    }

    init(opener: ProjectOpener, active: ActiveProject, welcome: Welcome,
         showsWelcomeAtLaunch: @escaping () -> Bool = { true },
         documents: @escaping () -> [NSDocument], isOpening: @escaping () -> Bool = { false }) {
        self.opener = opener
        self.active = active
        self.welcome = welcome
        self.showsWelcomeAtLaunch = showsWelcomeAtLaunch
        self.documents = documents
        self.isOpening = isOpening
        super.init()
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        // Il primo controller creato diventa `NSDocumentController.shared`.
        let controller = ProjectDocumentController()
        controller.onOpeningsFinished = { [weak self] in self?.openingsDidFinish() }
        controller.onDocumentAdded = { [welcome] in welcome.projectDidOpen() }
        // Al giro successivo: un documento sostituito da un altro (stesso giro) non lascia
        // l'elenco vuoto, e il benvenuto non compare in mezzo.
        controller.onDocumentRemoved = { [welcome] in
            DispatchQueue.main.async { MainActor.assumeIsolated { welcome.projectDidClose() } }
        }
        controller.onRecentsChanged = { RecentProjects.shared.scheduleRefresh() }
        volumeMonitor = VolumeMonitor(models: { [documents] in
            documents().compactMap { ($0 as? SocialFrameProject)?.loadedModel }
        })
        // Il ciclo di vita SwiftUI non chiama `applicationShouldOpenUntitledFile`: il benvenuto
        // dell'avvio si decide dopo il ripristino delle finestre, se non è tornato nulla.
        restorationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didFinishRestoringWindowsNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleLaunchProject() }
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        RecentProjects.shared.refresh()
        // Riserva, se la notizia della fine del ripristino non arrivasse.
        scheduleLaunchProject(after: 1)
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }

    /// All'avvio senza progetti, né ripristinati né aperti dal Finder, compare il benvenuto (#38),
    /// se la preferenza lo vuole. Dopo la fine del ripristino, al giro successivo del main thread,
    /// così i documenti ripristinati senza file sono già registrati.
    private func scheduleLaunchProject(after delay: TimeInterval = 0) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            MainActor.assumeIsolated { self?.restorationDidFinish() }
        }
    }

    /// Ripristino delle finestre concluso (o scaduta la riserva): da qui l'avvio può decidere.
    func restorationDidFinish() {
        restorationFinished = true
        decideLaunchProject()
    }

    /// Un progetto con file, ripristinato o aperto dal Finder, entra in `documents` solo a lettura
    /// finita, dopo la fine del ripristino: con aperture in corso la decisione aspetta la loro fine
    /// (`openingsDidFinish`), così il benvenuto non compare accanto ai progetti tornati. Foto
    /// ricevute all'avvio creano subito un progetto; un progetto ricevuto all'avvio conta come
    /// apertura in corso: se la sua apertura fallisce non resta nessun documento e il benvenuto
    /// compare.
    private func decideLaunchProject() {
        guard restorationFinished, !launchHandled, !isOpening() else { return }
        launchHandled = true
        let count = documents().count
        launchLog.info("avvio: documenti \(count, privacy: .public)")
        if count == 0 && showsWelcomeAtLaunch() {
            welcome.show()
        }
    }

    /// L'ultima apertura in corso è finita: se l'avvio la stava aspettando, decide ora.
    func openingsDidFinish() {
        decideLaunchProject()
    }

    /// Clic sull'icona nel Dock senza finestre né progetti: il benvenuto, qualunque sia la
    /// preferenza dell'avvio (#38). Con progetti ridotti nel Dock, il comportamento di sistema.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard !flag, documents().isEmpty else { return true }
        welcome.show()
        return false
    }

    /// Apri con, trascinamento sull'icona nel Dock, file all'avvio: tutti i file in un'unica
    /// chiamata. Le foto vanno al progetto della finestra principale, letto prima di aprire i
    /// progetti ricevuti insieme; senza progetto a un nuovo progetto.
    func application(_ application: NSApplication, open urls: [URL]) {
        guard !urls.isEmpty else { return }
        opener.open(urls, photosInto: active.project?.model)
    }
}
