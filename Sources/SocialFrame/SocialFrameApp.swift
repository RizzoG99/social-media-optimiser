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

    public init() {}

    public var body: some Scene {
        Settings {
            EmptyView()
        }
        .commands {
            // Nessuna impostazione per ora: la voce Impostazioni… aprirebbe una finestra vuota.
            CommandGroup(replacing: .appSettings) {}
            EditorCommands(active: active)
        }
    }
}

/// Controller dei documenti dell'app (il primo creato diventa `NSDocumentController.shared`).
/// Conta le aperture in corso: con la lettura concorrente (#37) un progetto aperto dal Finder o
/// ripristinato dopo un riavvio entra in `documents` solo a lettura finita, dopo la fine del
/// ripristino delle finestre. L'avvio aspetta che non ce ne siano più prima di decidere se aprire
/// un "Senza titolo".
final class ProjectDocumentController: NSDocumentController {
    private(set) var openingCount = 0
    /// Chiamata quando l'ultima apertura in corso si conclude.
    var onOpeningsFinished: (() -> Void)?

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
    /// File ricevuti all'avvio: niente progetto vuoto in più.
    private var openedFilesAtLaunch = false
    private var launchHandled = false
    private var restorationFinished = false
    private var restorationObserver: NSObjectProtocol?
    private let opener: ProjectOpener
    private let active: ActiveProject
    private let documents: () -> [NSDocument]
    /// Progetti in apertura (Finder o ripristino): finché ce ne sono la decisione dell'avvio aspetta.
    private let isOpening: () -> Bool

    override convenience init() {
        self.init(opener: .system, active: .shared,
                  documents: { NSDocumentController.shared.documents },
                  isOpening: { ((NSDocumentController.shared as? ProjectDocumentController)?.openingCount ?? 0) > 0 })
    }

    init(opener: ProjectOpener, active: ActiveProject, documents: @escaping () -> [NSDocument],
         isOpening: @escaping () -> Bool = { false }) {
        self.opener = opener
        self.active = active
        self.documents = documents
        self.isOpening = isOpening
        super.init()
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        // Il primo controller creato diventa `NSDocumentController.shared`.
        let controller = ProjectDocumentController()
        controller.onOpeningsFinished = { [weak self] in self?.openingsDidFinish() }
        volumeMonitor = VolumeMonitor(models: { [documents] in
            documents().compactMap { ($0 as? SocialFrameProject)?.loadedModel }
        })
        // Il ciclo di vita SwiftUI non chiama `applicationShouldOpenUntitledFile`: il progetto
        // vuoto dell'avvio si apre dopo il ripristino delle finestre, se non è tornato nulla.
        restorationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didFinishRestoringWindowsNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleLaunchProject() }
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Riserva, se la notizia della fine del ripristino non arrivasse.
        scheduleLaunchProject(after: 1)
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }

    /// Provvisorio fino al benvenuto (#38): all'avvio senza progetti ripristinati né file da aprire
    /// si apre un progetto "Senza titolo". Dopo la fine del ripristino, al giro successivo del main
    /// thread, così i documenti ripristinati senza file sono già registrati.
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
    /// (`openingsDidFinish`), così non si apre un "Senza titolo" accanto ai progetti tornati.
    private func decideLaunchProject() {
        guard restorationFinished, !launchHandled, !isOpening() else { return }
        launchHandled = true
        launchLog.info("avvio: documenti \(self.documents().count, privacy: .public), file \(self.openedFilesAtLaunch, privacy: .public)")
        if !openedFilesAtLaunch && documents().isEmpty {
            _ = opener.newProject()
        }
    }

    /// L'ultima apertura in corso è finita: se l'avvio la stava aspettando, decide ora.
    func openingsDidFinish() {
        decideLaunchProject()
    }

    /// Clic sull'icona nel Dock senza finestre: nuovo progetto (fino al benvenuto, #38).
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard !flag, documents().isEmpty else { return true }
        _ = opener.newProject()
        return false
    }

    /// Apri con, trascinamento sull'icona nel Dock, file all'avvio: tutti i file in un'unica
    /// chiamata. Le foto vanno al progetto della finestra principale, letto prima di aprire i
    /// progetti ricevuti insieme; senza progetto a un nuovo progetto.
    func application(_ application: NSApplication, open urls: [URL]) {
        guard !urls.isEmpty else { return }
        if !launchHandled { openedFilesAtLaunch = true }
        opener.open(urls, photosInto: active.project?.model)
    }
}
