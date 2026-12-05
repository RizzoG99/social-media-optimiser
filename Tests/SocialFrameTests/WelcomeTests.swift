import XCTest
import AppKit
@testable import SocialFrame

/// Finestra del benvenuto finta: conta comparse e chiusure senza finestre reali.
@MainActor
final class FakeWelcomeWindow: WelcomePresenting {
    var isVisible = false
    var shows = 0
    var closes = 0

    func show() { shows += 1; isVisible = true }
    func close() { closes += 1; isVisible = false }

    static func welcome(documents: @escaping () -> [NSDocument] = { [] }) -> (welcome: Welcome, window: FakeWelcomeWindow) {
        let window = FakeWelcomeWindow()
        return (Welcome(makePresenter: { window }, documents: documents), window)
    }
}

/// Benvenuto e Recenti (#38, ADR-022): decisione dell'avvio, comparsa e chiusura con i progetti,
/// elenco dei Recenti. Test del model e di AppKit senza finestre a schermo: non sono XCUITest e
/// non sostituiscono il collaudo dell'app reale.
@MainActor
final class WelcomeTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private final class Recorder {
        var events: [String] = []
    }

    private func opener(_ recorder: Recorder, onNew: @escaping () -> Void = {}) -> ProjectOpener {
        ProjectOpener(
            openProject: { recorder.events.append("open " + $0.lastPathComponent) },
            newProject: { recorder.events.append("new"); onNew(); return EditorModel() })
    }

    private func makeDelegate(_ recorder: Recorder, welcome: Welcome, showsAtLaunch: Bool = true,
                          documents: @escaping () -> [NSDocument] = { [] },
                          isOpening: @escaping () -> Bool = { false }, onNew: @escaping () -> Void = {}) -> AppDelegate {
        AppDelegate(opener: opener(recorder, onNew: onNew), active: ActiveProject(center: NotificationCenter()),
                    welcome: welcome, showsWelcomeAtLaunch: { showsAtLaunch }, documents: documents, isOpening: isOpening)
    }

    // MARK: - Decisione dell'avvio

    func testLaunchWithoutProjectsShowsTheWelcomeOnceInsteadOfAnUntitled() {
        let recorder = Recorder()
        let (welcome, window) = FakeWelcomeWindow.welcome()
        let delegate = makeDelegate(recorder, welcome: welcome)
        delegate.restorationDidFinish()
        delegate.restorationDidFinish()
        XCTAssertEqual(window.shows, 1, "The launch decides once")
        XCTAssertTrue(recorder.events.isEmpty, "No provisional untitled project any more")
    }

    func testShowAtLaunchOffShowsNothingButTheDockStillShowsTheWelcome() {
        let recorder = Recorder()
        let (welcome, window) = FakeWelcomeWindow.welcome()
        let delegate = makeDelegate(recorder, welcome: welcome, showsAtLaunch: false)
        delegate.restorationDidFinish()
        XCTAssertEqual(window.shows, 0, "No window at all")
        XCTAssertFalse(delegate.applicationShouldHandleReopen(NSApplication.shared, hasVisibleWindows: false))
        XCTAssertEqual(window.shows, 1, "Dock click without windows shows the welcome")
        XCTAssertTrue(delegate.applicationShouldHandleReopen(NSApplication.shared, hasVisibleWindows: true))
        XCTAssertEqual(window.shows, 1)
        XCTAssertTrue(recorder.events.isEmpty)
    }

    func testDockWithMinimizedProjectsLeavesItToTheSystem() {
        let (welcome, window) = FakeWelcomeWindow.welcome()
        let delegate = makeDelegate(Recorder(), welcome: welcome, documents: { [NSDocument()] })
        XCTAssertTrue(delegate.applicationShouldHandleReopen(NSApplication.shared, hasVisibleWindows: false))
        XCTAssertEqual(window.shows, 0)
    }

    /// Avvio dopo un riavvio o `kill -9`: i progetti tornano a lettura conclusa, dopo la fine del
    /// ripristino. Il benvenuto non compare accanto a loro.
    func testLaunchWaitsForRestoredProjectsAndShowsNoWelcome() {
        var opening = true
        var documents: [NSDocument] = []
        let (welcome, window) = FakeWelcomeWindow.welcome()
        let delegate = makeDelegate(Recorder(), welcome: welcome, documents: { documents }, isOpening: { opening })
        delegate.restorationDidFinish()
        XCTAssertEqual(window.shows, 0, "Projects still being read: no decision yet")
        documents = [NSDocument()]
        opening = false
        delegate.openingsDidFinish()
        XCTAssertEqual(window.shows, 0, "Restored projects: no welcome")
        documents = []
        delegate.restorationDidFinish()
        delegate.openingsDidFinish()
        XCTAssertEqual(window.shows, 0, "The launch decides once")
    }

    /// Un progetto ricevuto all'avvio che non si apre (danneggiato, versione futura) non lascia
    /// l'app senza finestre: finita l'apertura, compare il benvenuto.
    func testFailedOpeningAtLaunchShowsTheWelcome() {
        let recorder = Recorder()
        var opening = false
        let (welcome, window) = FakeWelcomeWindow.welcome()
        let delegate = makeDelegate(recorder, welcome: welcome, isOpening: { opening })
        // `openDocument` conta l'apertura già dentro `application(_:open:)`.
        let project = folder.appendingPathComponent("Rotto.socialframe")
        delegate.application(NSApplication.shared, open: [project])
        opening = true
        delegate.restorationDidFinish()
        XCTAssertEqual(window.shows, 0, "Before the opening ends nothing is decided")
        opening = false
        delegate.openingsDidFinish()
        XCTAssertEqual(recorder.events, ["open Rotto.socialframe"])
        XCTAssertEqual(window.shows, 1)
    }

    func testPhotosReceivedAtLaunchOpenAProjectAndNoWelcome() {
        let recorder = Recorder()
        var documents: [NSDocument] = []
        let (welcome, window) = FakeWelcomeWindow.welcome()
        let delegate = makeDelegate(recorder, welcome: welcome, documents: { documents },
                                onNew: { documents.append(NSDocument()) })
        delegate.application(NSApplication.shared, open: [folder.appendingPathComponent("a.jpg")])
        delegate.restorationDidFinish()
        XCTAssertEqual(recorder.events, ["new"])
        XCTAssertEqual(window.shows, 0)
    }

    // MARK: - Comparsa e chiusura con i progetti

    func testWelcomeClosesWhenAProjectOpensAndReturnsWhenTheLastOneCloses() {
        var documents: [NSDocument] = []
        var created = 0
        let window = FakeWelcomeWindow()
        let welcome = Welcome(makePresenter: { created += 1; return window }, documents: { documents })
        welcome.projectDidOpen()
        XCTAssertEqual(created, 0, "A launch with restored projects never builds the welcome")

        welcome.show()
        XCTAssertTrue(welcome.isVisible)
        documents = [NSDocument(), NSDocument()]
        welcome.projectDidOpen()
        XCTAssertFalse(welcome.isVisible, "Opening a project closes the welcome")
        welcome.projectDidOpen()
        XCTAssertEqual(window.closes, 1)

        documents.removeLast()
        welcome.projectDidClose()
        XCTAssertFalse(welcome.isVisible, "Another project is still open")
        documents.removeLast()
        welcome.projectDidClose()
        XCTAssertTrue(welcome.isVisible, "The last project closed: the welcome comes back")
        XCTAssertEqual(created, 1, "One window, reused")
    }

    /// Il controller dei documenti inietta gli eventi: un progetto aggiunto chiude il benvenuto,
    /// rimuovere l'ultimo lo riporta. Un'apertura fallita non aggiunge nulla e non lo chiude.
    func testDocumentControllerEventsDriveTheWelcome() {
        let controller = ProjectDocumentController()
        let window = FakeWelcomeWindow()
        let welcome = Welcome(makePresenter: { window }, documents: { controller.documents })
        controller.onDocumentAdded = { welcome.projectDidOpen() }
        controller.onDocumentRemoved = { welcome.projectDidClose() }
        welcome.show()

        let first = NSDocument(), second = NSDocument()
        controller.addDocument(first)
        XCTAssertFalse(window.isVisible)
        controller.addDocument(second)
        controller.removeDocument(first)
        XCTAssertFalse(window.isVisible)
        controller.removeDocument(second)
        XCTAssertTrue(window.isVisible)
        XCTAssertEqual(window.shows, 2)
    }

    // MARK: - Finestra

    /// Finestra propria, a dimensione fissa, mai ripristinata; davanti non c'è un progetto
    /// attivo, quindi i comandi di progetto sono spenti (decisione A).
    func testWelcomeWindowIsFixedNotRestoredAndDisablesProjectCommands() throws {
        let store = FakeRecentStore()
        let controller = WelcomeWindowController(recents: store.recents())
        let window = try XCTUnwrap(controller.window)
        XCTAssertFalse(window.styleMask.contains(.resizable))
        XCTAssertFalse(window.isRestorable)
        XCTAssertFalse(window.isReleasedWhenClosed)
        XCTAssertFalse(window is NSPanel, "It must become main, so the project loses the menus")
        XCTAssertEqual(window.title, L10n.text("Benvenuto in SocialFrame"))
        XCTAssertEqual(window.contentView?.frame.size, WelcomeWindowController.size)

        let center = NotificationCenter()
        let active = ActiveProject(center: center)
        let project = SocialFrameProject(model: EditorModel())
        project.makeWindowControllers()
        center.post(name: NSWindow.didBecomeMainNotification, object: project.windowControllers.first?.window)
        XCTAssertTrue(active.project === project)
        center.post(name: NSWindow.didBecomeMainNotification, object: window)
        XCTAssertNil(active.project, "With the welcome in front project commands are off")
        project.close()
    }

    // MARK: - Recenti

    func testRecentEntriesHaveNameFolderDateAndMissingFiles() throws {
        let present = folder.appendingPathComponent("Matrimonio Rossi.socialframe")
        try FileManager.default.createDirectory(at: present, withIntermediateDirectories: true)
        let date = Date(timeIntervalSinceReferenceDate: 786_000_000)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: present.path)
        let missing = folder.appendingPathComponent("Spostato.socialframe")

        let entries = RecentProject.entries(for: [present, missing], info: RecentFileInfo.system)
        XCTAssertEqual(entries.map(\.name), ["Matrimonio Rossi", "Spostato"], "Same order, no extension")
        XCTAssertEqual(entries[0].folder, folder.path)
        XCTAssertEqual(entries[0].modified, date)
        XCTAssertFalse(entries[0].isMissing)
        XCTAssertEqual(entries[0].detail, date.formatted(date: .abbreviated, time: .shortened))
        XCTAssertTrue(entries[1].isMissing)
        XCTAssertNil(entries[1].modified)
        XCTAssertEqual(entries[1].detail, L10n.text("Non trovato"))

        // Un file eliminato dopo la prima lettura risulta mancante alla successiva.
        try FileManager.default.removeItem(at: present)
        XCTAssertTrue(RecentProject.entries(for: [present], info: RecentFileInfo.system)[0].isMissing)
    }

    func testRecentFolderUsesTildeAndVoiceOverReadsNameFolderAndDate() {
        let url = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Progetti/Viaggio.socialframe")
        let date = Date(timeIntervalSinceReferenceDate: 0)
        let entry = RecentProject.entries(for: [url], info: { _ in RecentFileInfo(modified: date) })[0]
        XCTAssertEqual(entry.folder, "~/Progetti")
        XCTAssertEqual(entry.accessibilityLabel, "Viaggio, ~/Progetti, " + date.formatted(date: .abbreviated, time: .shortened))
    }

    func testRemoveFromRecentsKeepsTheOrderOfTheOthers() async {
        let store = FakeRecentStore(["A", "B", "C"])
        let recents = store.recents()
        await recents.refresh()?.value
        XCTAssertEqual(recents.urls.map(\.lastPathComponent), ["A.socialframe", "B.socialframe", "C.socialframe"])
        recents.remove(store.url("B"))
        XCTAssertEqual(store.urls.map(\.lastPathComponent), ["A.socialframe", "C.socialframe"], "Most recent still first")
        XCTAssertEqual(recents.urls, store.urls)
        recents.remove(store.url("Z"))
        XCTAssertEqual(store.clears, 1, "Removing an unknown project leaves the list alone")
        recents.clear()
        XCTAssertTrue(recents.urls.isEmpty)
    }

    func testOpeningAMissingRecentExplainsAndOffersRemoval() async {
        let store = FakeRecentStore(["Presente", "Sparito"])
        let recents = store.recents(missing: ["Sparito.socialframe"])
        await recents.open(store.url("Presente")).value
        XCTAssertEqual(store.opened.map(\.lastPathComponent), ["Presente.socialframe"])

        await recents.open(store.url("Sparito")).value
        XCTAssertEqual(store.opened.count, 1, "A missing project is not opened")
        XCTAssertEqual(store.missing.map(\.name), ["Sparito"])
        XCTAssertEqual(store.urls.count, 2, "Nothing removed without the user's choice")
        store.removeMissing?()
        XCTAssertEqual(store.urls.map(\.lastPathComponent), ["Presente.socialframe"])

        await recents.reveal(store.url("Presente")).value
        XCTAssertEqual(store.revealed.map(\.lastPathComponent), ["Presente.socialframe"])
    }

    /// Rinomina, Sposta in, Salva con nome: un progetto con un file non ancora nei recenti fa
    /// rileggere l'elenco; un file già presente (una modifica qualsiasi) no.
    func testProjectFileChangeRefreshesRecentsOnlyForANewAddress() async throws {
        let store = FakeRecentStore(["A"])
        let recents = store.recents()
        await recents.refresh()?.value
        store.urls.insert(store.url("Altro"), at: 0)
        recents.projectFileMayHaveChanged(store.url("A"))
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(recents.urls.count, 1, "A known file reads nothing")
        recents.projectFileMayHaveChanged(store.url("Rinominato"))
        for _ in 0..<100 where recents.urls.count == 1 { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(recents.urls, store.urls)
    }

    /// Una lettura lenta superata da una più recente non sovrascrive l'elenco.
    func testStaleRecentReadsAreDiscarded() async {
        let store = FakeRecentStore(["Lento"])
        let recents = store.recents(slow: ["Lento.socialframe"])
        let first = recents.refresh()
        store.urls = [store.url("Nuovo")]
        let second = recents.refresh()
        await second?.value
        await first?.value
        XCTAssertEqual(recents.entries.map(\.name), ["Nuovo"])
    }
}

/// Elenco dei recenti in memoria al posto di quello di AppKit (i test non toccano i Recenti
/// dell'utente), con le azioni registrate.
@MainActor
final class FakeRecentStore {
    var urls: [URL]
    var clears = 0
    var opened: [URL] = []
    var revealed: [URL] = []
    var missing: [RecentProject] = []
    var removeMissing: (() -> Void)?

    init(_ names: [String] = []) {
        urls = []
        urls = names.map(url)
    }

    func url(_ name: String) -> URL {
        URL(fileURLWithPath: "/Volumes/Progetti/\(name).socialframe")
    }

    func recents(missing missingNames: Set<String> = [], slow: Set<String> = []) -> RecentProjects {
        RecentProjects(
            store: .init(urls: { self.urls }, clear: { self.urls = []; self.clears += 1 },
                         note: { url in self.urls.removeAll { $0 == url }; self.urls.insert(url, at: 0) }),
            info: { url in
                if slow.contains(url.lastPathComponent) { Thread.sleep(forTimeInterval: 0.2) }
                return missingNames.contains(url.lastPathComponent) ? nil : RecentFileInfo(modified: nil)
            },
            openProject: { self.opened.append($0) },
            revealInFinder: { self.revealed.append($0) },
            presentMissing: { project, remove in self.missing.append(project); self.removeMissing = remove })
    }
}
