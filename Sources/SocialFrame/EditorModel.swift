import SwiftUI
import AppKit
import UniformTypeIdentifiers
import SocialCore
import os
import Accessibility

/// Punti di interesse per Instruments (Time Profiler, SwiftUI): eventi di trascinamento,
/// fotogrammi mostrati, miniature della pellicola e cambio foto. Costo trascurabile senza registrazione.
let editorSignposter = OSSignposter(subsystem: "it.socialframe", category: .pointsOfInterest)

@MainActor
final class EditorModel: ObservableObject {
    @Published var document: ImageDocument?
    @Published var sourceURL: URL?
    @Published var preset = Preset.all[0] { didSet { requestPreview(); if preset != oldValue { editDidChange() } } }
    @Published var edit = EditState() { didSet { requestPreview(); if edit != oldValue { editDidChange() } } }
    @Published var preview: NSImage?
    @Published private(set) var cropPreview: NSImage?
    /// Originale intero per Mostra originale (#15), della foto attiva. Solo presentazione:
    /// non entra in modifica, cronologia, snapshot o export.
    @Published private(set) var originalPreview: NSImage?
    /// Generazione del documento per cui `originalPreview` è pronto o in preparazione.
    private var originalGeneration: Int?
    @Published private(set) var cropSelection = CGRect(x: 0, y: 0, width: 1, height: 1)
    private var cropBase: EditState?
    private var cropRevision = 0
    var minimumCropSide: CGFloat { minimumSide(for: cropBase ?? edit) }
    private func minimumSide(for base: EditState) -> CGFloat { CGFloat(base.zoom / 8) }
    @Published var fullResolutionPreview = false { didSet { if oldValue != fullResolutionPreview { requestPreview() } } }
    @Published var errorMessage: String?
    @Published var status = L10n.text("Tutto sul tuo Mac. I tuoi originali restano intatti.")
    @Published var isLoading = false
    @Published var isExporting = false
    /// Non pubblicato: cambia a ogni fotogramma e l'interfaccia non deve ridisegnarsi per questo.
    private(set) var isRendering = false
    /// Pubblicato solo per i rendering lenti (oltre 200 ms), per l'indicatore nella barra di stato.
    @Published private(set) var showsRenderProgress = false
    // Impostazioni del lavoro: si salvano nel progetto (#36).
    @Published var png = false { didSet { if png != oldValue { persistentStateDidChange() } } }
    @Published var jpegQuality = 0.95 { didSet { if jpegQuality != oldValue { persistentStateDidChange() } } }
    @Published var gridStyle: CompositionGrid = .thirds { didSet { if gridStyle != oldValue { persistentStateDidChange() } } }
    @Published var gridOpacity = 0.75 { didSet { if gridOpacity != oldValue { persistentStateDidChange() } } }
    @Published var showDestinationGuides = true {
        didSet { if showDestinationGuides != oldValue { persistentStateDidChange() } }
    }
    /// File in attesa della scelta Aggiungi al progetto / Nuovo progetto (ADR-022).
    @Published private(set) var pendingImportURLs: [URL] = []
    @Published var showImportChoice = false
    @Published private(set) var isImporting = false
    /// Set di foto in memoria (F-11) e foto attiva nell'editor.
    @Published private(set) var items: [PhotoItem] = []
    @Published private(set) var selectedItemID: PhotoItem.ID?
    /// Foto mostrate dalla pellicola (#16). Presentazione: non cambia set, export o cronologia.
    @Published var filmstripFilter = FilmstripFilter.all {
        didSet { if oldValue != filmstripFilter { revealSelection() } }
    }
    @Published var showRemovalConfirmation = false
    @Published private(set) var pendingRemovalID: PhotoItem.ID?
    @Published var showExportConflicts = false
    @Published private(set) var pendingExportAll: PendingExportAll?
    @Published private(set) var documentGeneration = 0
    var showGrid: Bool { gridStyle != .none }
    @Published private(set) var isAutoLeveling = false
    @Published private(set) var autoLevelMessage: String?
    private let estimateLevel: (ImageDocument, Preset, EditState) async throws -> AutoLevelSuggestion?
    /// Volume e identità di un file (F-16). Iniettato: i test simulano una scheda con una
    /// cartella temporanea. Chiamato fuori dal MainActor.
    private let readOrigin: @Sendable (URL) -> FileOrigin?
    /// Ritrova l'originale di una foto alla riapertura del progetto (#37): segnalibro, percorso
    /// relativo, percorso assoluto e controllo d'identità. Iniettato: i test simulano volumi
    /// assenti e file modificati. Chiamato fuori dal MainActor.
    private let resolveOriginal: @Sendable (OriginalRequest) -> OriginalResolution

    /// Finestra del progetto che possiede il model (#37). Pannelli e fogli si attaccano a lei,
    /// fissata all'avvio dell'azione, mai a `keyWindow` o alla finestra principale: con più
    /// progetti aperti restano sul progetto che li ha chiesti. Senza finestra (test) il
    /// pannello è indipendente.
    weak var hostWindow: NSWindow?
    /// Smista i file aperti da questo progetto (pannello Apri immagini…, trascinamento sulla
    /// finestra): un `.socialframe` si apre nella sua finestra, le foto vengono qui. Impostato dal
    /// documento; senza, tutto viene importato qui.
    var routeOpenedURLs: (([URL]) -> Void)?
    /// Crea un nuovo progetto con le foto scelte (Nuovo progetto, ADR-022) e, se la spunta di
    /// F-17 è selezionata, la copia. Impostato dal documento: il model non conosce `NSDocument`.
    var onNewProject: ((_ urls: [URL], _ copy: Bool) -> Void)?
    /// Originali degli altri progetti aperti: l'export non li sovrascrive mai (#37).
    var otherProjectOriginals: (() -> [URL])?
    /// Annuncio VoiceOver dell'esito di export, import (anche dopo una copia) e Autolivella
    /// (A-03): solo esiti, mai avanzamenti come "Copia n di m". Gli errori arrivano già con
    /// l'avviso. Iniettabile per i test.
    var announce: @MainActor (String) -> Void = { text in
        // macOS 14+, come il deployment target (Accessibility.framework, verificato nell'SDK).
        AccessibilityNotification.Announcement(text).post()
    }

    init(estimateLevel: @escaping (ImageDocument, Preset, EditState) async throws -> AutoLevelSuggestion? = { document, preset, edit in
        try await Task.detached(priority: .userInitiated) {
            try AutoLevelEstimator().estimate(document: document, preset: preset, edit: edit)
        }.value
    }, readOrigin: @escaping @Sendable (URL) -> FileOrigin? = { FileOrigin.read($0) },
         importEnvironment: ImportEnvironment = .system,
         resolveOriginal: (@Sendable (OriginalRequest) -> OriginalResolution)? = nil,
         onPersistentChange: (@MainActor () -> Void)? = nil) {
        self.estimateLevel = estimateLevel
        self.readOrigin = readOrigin
        // Senza ricerca iniettata, quella di sistema con la stessa lettura dell'identità usata
        // all'import: un'identità salvata e quella letta alla riapertura vengono dalla stessa fonte.
        var system = OriginalResolver.system
        system.readOrigin = readOrigin
        let resolver = system
        self.resolveOriginal = resolveOriginal ?? { resolver.resolve($0) }
        self.importEnvironment = importEnvironment
        self.onPersistentChange = onPersistentChange
    }

    // MARK: - Progetto (#36, ADR-022)

    /// Chiamata a ogni cambiamento di ciò che il progetto salva: foto, ordine, modifiche, preset,
    /// valutazioni, stato esportato, foto attiva, impostazioni del lavoro. Mai per pan in corso,
    /// filtro, stato di vista, disponibilità (F-16) o miniature. Il documento vi chiama
    /// `updateChangeCount`; il model non conosce `NSDocument`.
    var onPersistentChange: (@MainActor () -> Void)?
    /// Riferimenti agli originali aggiornati dall'app senza una modifica dell'utente (#41): ricerca
    /// alla riapertura, volume rimontato o rinominato (`includesURL` vero), identità riletta
    /// aprendo la foto (solo `origin`). Il documento ne tiene conto nel confronto con il file, così
    /// Annulla fino allo stato salvato toglie ancora "Modificato". Mai per Individua…, che è una
    /// modifica e chiama `onPersistentChange`.
    var onReferencesRefreshed: (@MainActor (_ ids: [PhotoItem.ID], _ includesURL: Bool) -> Void)?
    /// Vero mentre l'editor carica uno stato che non è una modifica: cambio foto, editor vuoto,
    /// `restore(from:)`. Non pubblicato.
    private var isApplyingState = false
    /// Modifica e preset all'inizio di un gesto continuo: alla fine si segnala solo se cambiati.
    private var interactionStart: EditorSnapshot?

    private func persistentStateDidChange() {
        guard !isApplyingState else { return }
        onPersistentChange?()
    }

    /// Modifica o preset della foto attiva cambiati. Durante un gesto si aspetta `endInteraction`.
    private func editDidChange() {
        guard !isApplyingState, !isInteracting else { return }
        persistentStateDidChange()
    }

    /// Fotografia di valori di ciò che il progetto salva. Sul MainActor, solo copie: le miniature
    /// e i segnalibri sono già pronti; codifica JSON e scrittura avvengono fuori. Legge la foto
    /// attiva dalle proprietà dell'editor, senza `stashActive` (vale anche durante import, export
    /// o apertura di un'altra foto). La foto attiva si salva anche se il filtro la nasconde.
    func projectSnapshot() -> ProjectSnapshot {
        let photos = items.map { item -> PhotoSnapshot in
            let active = item.id == selectedItemID
            return PhotoSnapshot(id: item.id, url: item.url, origin: item.origin, bookmark: item.bookmark,
                                 current: active ? Snapshot(edit: edit, preset: preset) : item.snapshot,
                                 preserved: active ? preservedSnapshot ?? item.preservedSnapshot : item.preservedSnapshot,
                                 exported: active ? exportedSnapshot : item.exportedSnapshot,
                                 rating: item.rating, thumbnailJPEG: item.thumbnailJPEG)
        }
        return ProjectSnapshot(activePhotoID: selectedItemID, settings: projectSettings, photos: photos)
    }

    var projectSettings: ProjectSettings {
        ProjectSettings(png: png, jpegQuality: jpegQuality, gridStyle: gridStyle, gridOpacity: gridOpacity,
                        showDestinationGuides: showDestinationGuides)
    }

    /// Riapre un progetto letto: foto, ordine, modifiche, valutazioni, snapshot e impostazioni;
    /// cronologia vuota e filtro azzerato. La foto attiva si prepara subito nell'editor (miniatura e
    /// modifica); gli originali si cercano fuori dal MainActor (`resolveOriginal`, prima quello
    /// della foto attiva, che poi si decodifica) e un originale che non si trova resta non
    /// disponibile (F-16). Non chiama `onPersistentChange`.
    func restore(from contents: ProjectContents) {
        importTask?.cancel(); importTask = nil
        selectTask?.cancel(); selectTask = nil
        copyTask?.cancel(); copyTask = nil
        resolveTask?.cancel(); resolveTask = nil
        restoreGeneration += 1
        isImporting = false; isCopying = false
        isInteracting = false; interactionStart = nil
        cancelPendingImport(); cancelRemoval(); cancelExportAll(); resetLocate()
        isApplyingState = true
        defer { isApplyingState = false }
        let snapshot = contents.snapshot
        png = snapshot.settings.png
        jpegQuality = snapshot.settings.jpegQuality
        gridStyle = snapshot.settings.gridStyle
        gridOpacity = snapshot.settings.gridOpacity
        showDestinationGuides = snapshot.settings.showDestinationGuides
        items = []
        filmstripFilter = .all
        clearEditor()
        isLoading = false
        errorMessage = nil
        var seen = Set<UUID>()
        var requests: [OriginalRequest] = []
        items = snapshot.photos.compactMap { photo in
            guard seen.insert(photo.id).inserted else { return nil }
            let locations = contents.locations[photo.id] ?? PhotoLocations(absolute: photo.url)
            requests.append(OriginalRequest(id: photo.id, url: photo.url, absoluteURL: locations.absolute,
                                            relativeURL: locations.relative, bookmark: photo.bookmark, origin: photo.origin))
            var item = PhotoItem(id: photo.id, url: photo.url, preset: photo.current.preset)
            item.edit = photo.current.edit
            item.preservedSnapshot = photo.preserved
            item.exportedSnapshot = photo.exported
            item.rating = photo.rating
            item.origin = photo.origin
            item.bookmark = photo.bookmark
            item.thumbnailJPEG = photo.thumbnailJPEG
            item.thumbnail = contents.thumbnails[photo.id].map { NSImage(thumbnail: $0) }
            return item
        }
        guard let active = items.first(where: { $0.id == snapshot.activePhotoID }) ?? items.first else { return }
        // L'editor mostra subito la foto attiva: una fotografia presa prima della decodifica
        // legge già i suoi valori, e `activate` li ritrova uguali.
        selectedItemID = active.id
        sourceURL = active.url
        preset = active.preset
        edit = active.edit
        preservedSnapshot = active.preservedSnapshot
        exportedSnapshot = active.exportedSnapshot
        preview = active.thumbnail
        isLoading = true
        status = L10n.text("Ricerca degli originali…")
        resolveOriginals(requests, activeID: active.id)
    }

    /// Chiusura del progetto (C-05): ferma import, copia, apertura di una foto, ricerca degli
    /// originali e anteprima, senza aspettarli. Cambia la generazione come `restore`, così una
    /// copia cancellata non è scambiata per Interrompi e non importa nel model orfano. Un export
    /// in corso finisce: il file scritto è valido e il model resta in memoria solo fino ad allora.
    func cancelBackgroundWork() {
        restoreGeneration += 1
        importTask?.cancel(); importTask = nil
        copyTask?.cancel(); copyTask = nil
        selectTask?.cancel(); selectTask = nil
        resolveTask?.cancel(); resolveTask = nil
        // Il worker dell'anteprima si azzera da sé nel suo `defer` (ADR-008).
        previewTask?.cancel()
    }

    // MARK: - Originali alla riapertura (#37)

    private var resolveTask: Task<Void, Never>?
    /// Cresce a ogni `restore` e alla chiusura del progetto: i risultati di una ricerca, una
    /// copia o un export precedenti si scartano.
    private var restoreGeneration = 0

    /// Cerca gli originali fuori dal MainActor: prima quello della foto attiva, che poi si apre,
    /// quindi gli altri in un solo passaggio. Aggiorna percorso, identità, segnalibro rigenerato e
    /// disponibilità senza segnalare modifiche: il nuovo riferimento si salva con la modifica
    /// successiva.
    private func resolveOriginals(_ requests: [OriginalRequest], activeID: PhotoItem.ID) {
        let generation = restoreGeneration, resolve = resolveOriginal
        let first = requests.filter { $0.id == activeID }
        let others = requests.filter { $0.id != activeID }
        resolveTask = Task {
            let active = await Task.detached(priority: .userInitiated) { first.map { ($0.id, resolve($0)) } }.value
            guard !Task.isCancelled, generation == restoreGeneration else { return }
            apply(active)
            if selectedItemID == activeID, let index = selectedIndex {
                if items[index].availability.isAvailable {
                    load(items[index])
                } else {
                    isLoading = false
                    activate(items[index], document: nil)
                }
            }
            let rest = await Task.detached(priority: .utility) { others.map { ($0.id, resolve($0)) } }.value
            guard !Task.isCancelled, generation == restoreGeneration else { return }
            apply(rest)
            resolveTask = nil
        }
    }

    /// Esito della ricerca nelle foto ancora nel set. La foto attiva già aperta non cambia file.
    private func apply(_ results: [(PhotoItem.ID, OriginalResolution)]) {
        guard !results.isEmpty else { return }
        var updated = items
        for (id, result) in results {
            guard let index = updated.firstIndex(where: { $0.id == id }) else { continue }
            updated[index].url = result.url
            if let origin = result.origin { updated[index].origin = origin }
            if let bookmark = result.bookmark { updated[index].bookmark = bookmark }
            updated[index].availability = result.availability
            updated[index].modifiedElsewhere = result.modifiedElsewhere
            if id == selectedItemID { sourceURL = result.url }
        }
        // Una sola assegnazione: `items` si pubblica una volta (ADR-016).
        items = updated
        onReferencesRefreshed?(results.map(\.0), true)
        // La foto attiva aperta prima della ricerca (scelta nella pellicola) e trovata altrove.
        if document == nil, !isLoading, let index = selectedIndex, items[index].availability.isAvailable,
           results.contains(where: { $0.0 == items[index].id }) {
            load(items[index])
        }
    }

    /// Avviso della barra di stato per un originale cambiato dopo l'ultimo salvataggio del
    /// progetto (decisione del 3 dicembre 2026): la foto resta disponibile.
    func modifiedElsewhereWarning(for item: PhotoItem) -> String? {
        item.modifiedElsewhere ? L10n.format("«%@» è cambiato dopo l’ultimo salvataggio del progetto.", item.url.lastPathComponent) : nil
    }

    // MARK: - Individua… (#39)

    /// File scelto con Individua… per una foto non disponibile, con identità e segnalibro letti
    /// fuori dal MainActor; in attesa della risposta a "Usa questo file?" se l'identità è diversa.
    struct LocatedOriginal: Equatable {
        let itemID: PhotoItem.ID
        let url: URL
        let origin: FileOrigin?
        let bookmark: Data?
        fileprivate let context: LocateContext
    }

    /// Stato della foto all'avvio di Individua…: se cambia mentre pannello, controllo o domanda
    /// sono aperti (foto rimossa, ritrovata, progetto riaperto) il risultato si scarta.
    fileprivate struct LocateContext: Equatable {
        let generation: Int
        let restoreGeneration: Int
        let itemID: PhotoItem.ID
        let url: URL
        let origin: FileOrigin?
        let bookmark: Data?
    }

    /// Scelta del file: `nil` usa il pannello di sistema; i test la sostituiscono. Riceve il
    /// percorso salvato dell'originale.
    var locatePicker: ((_ original: URL, _ completion: @escaping (URL?) -> Void) -> Void)?
    /// Un Individua… alla volta: dal pannello fino alla risposta alla domanda.
    @Published private(set) var isLocating = false
    /// Domanda "Usa questo file?". Esc passa dal pulsante Annulla (ruolo `.cancel`). Chiuderla
    /// non annulla da sé: SwiftUI può chiuderla prima di eseguire l'azione di Usa questo file.
    /// Una scelta rimasta senza domanda non blocca il prossimo Individua… (`canLocate`).
    @Published var showLocateConfirmation = false
    @Published private(set) var pendingLocate: LocatedOriginal?
    private var locateGeneration = 0

    /// Individua… si offre per una foto non disponibile, anche non selezionata (pellicola). Non
    /// dipende da `canEdit`, che è falso proprio per queste foto.
    func canLocate(_ id: PhotoItem.ID) -> Bool {
        guard !isLocating || isAbandonedLocate, !isExporting, let item = items.first(where: { $0.id == id }) else { return false }
        return !item.availability.isAvailable
    }

    /// Scelta in attesa con la domanda già chiusa senza risposta.
    private var isAbandonedLocate: Bool { pendingLocate != nil && !showLocateConfirmation }

    var canLocateSelection: Bool { selectedItemID.map(canLocate) ?? false }

    private func locateContext(for id: PhotoItem.ID) -> LocateContext? {
        guard let item = items.first(where: { $0.id == id }) else { return nil }
        return LocateContext(generation: locateGeneration, restoreGeneration: restoreGeneration, itemID: id,
                             url: item.url, origin: item.origin, bookmark: item.bookmark)
    }

    /// Il risultato vale ancora: stesso Individua…, stessa apertura del progetto, foto ancora nel
    /// set, non disponibile e con lo stesso riferimento.
    private func isCurrent(_ context: LocateContext) -> Bool {
        guard let current = locateContext(for: context.itemID), current == context,
              let item = items.first(where: { $0.id == context.itemID }) else { return false }
        return !item.availability.isAvailable
    }

    /// Individua… (canvas, pellicola, menu Immagine): pannello attaccato alla finestra del
    /// progetto, controllo d'identità fuori dal MainActor, poi riassegnazione delle modifiche al
    /// file scelto. Con un'identità diversa chiede prima "Usa questo file?". Annullato, nulla cambia.
    func locate(_ id: PhotoItem.ID) {
        guard canLocate(id), let item = items.first(where: { $0.id == id }) else { return }
        pendingLocate = nil
        locateGeneration += 1
        guard let context = locateContext(for: id) else { return }
        isLocating = true
        let completion: (URL?) -> Void = { [weak self] url in
            guard let self else { return }
            guard let url, self.isCurrent(context) else { self.finishLocate(context); return }
            self.checkLocated(url, context: context)
        }
        if let locatePicker {
            locatePicker(item.url, completion)
            return
        }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        // Cartella del percorso salvato, senza controllarne l'esistenza sul MainActor: il
        // pannello ripiega da solo se non c'è.
        panel.directoryURL = item.url.deletingLastPathComponent()
        panel.prompt = L10n.text("Scegli")
        panel.message = L10n.format("Individua l’originale di «%@».", item.url.lastPathComponent)
        present(panel) { response in completion(response == .OK ? panel.url : nil) }
    }

    /// Legge identità e segnalibro del file scelto fuori dal MainActor e li confronta con
    /// l'identità salvata (`OriginalResolver.sameOriginal`, lo stesso confronto della riapertura).
    private func checkLocated(_ url: URL, context: LocateContext) {
        let readOrigin = readOrigin
        let others = items.filter { $0.id != context.itemID }.map(\.url)
        Task {
            let (origin, bookmark, duplicate) = await Task.detached(priority: .userInitiated) { () -> (FileOrigin?, Data?, Bool) in
                let key = ExportPlan.fileKey(url)
                let duplicate = others.contains { ExportPlan.fileKey($0) == key }
                return (readOrigin(url), duplicate ? nil : SourceRecord.makeBookmark(for: url), duplicate)
            }.value
            guard isCurrent(context) else { finishLocate(context); return }
            if duplicate {
                // Un originale appartiene a una sola foto del progetto, come all'import.
                status = L10n.format("«%@» è già nel progetto.", url.lastPathComponent)
                finishLocate(context)
                return
            }
            let located = LocatedOriginal(itemID: context.itemID, url: url, origin: origin, bookmark: bookmark, context: context)
            if OriginalResolver.sameOriginal(origin, saved: context.origin) {
                applyLocated(located)
                finishLocate(context)
                return
            }
            pendingLocate = located
            // La domanda è un foglio della finestra: aperta mentre il pannello si sta ancora
            // chiudendo, AppKit la scarterebbe (come in ADR-021).
            for _ in 0..<50 where hostWindow?.attachedSheet != nil {
                try? await Task.sleep(for: .milliseconds(20))
            }
            guard pendingLocate == located, isCurrent(context) else { return }
            showLocateConfirmation = true
        }
    }

    /// "Usa questo file": riassegna le modifiche al file scelto se nulla è cambiato nel frattempo.
    func confirmLocate() {
        showLocateConfirmation = false
        guard let located = pendingLocate else { return }
        pendingLocate = nil
        if isCurrent(located.context) { applyLocated(located) }
        finishLocate(located.context)
    }

    /// Annulla (o domanda chiusa): nulla cambia.
    func cancelLocate() {
        showLocateConfirmation = false
        guard let located = pendingLocate else { return }
        pendingLocate = nil
        finishLocate(located.context)
    }

    private func finishLocate(_ context: LocateContext) {
        if context.generation == locateGeneration { isLocating = false }
    }

    /// Nuovo riferimento della foto: percorso, identità letta ora e segnalibro nuovo (anche
    /// `nil`: quello vecchio riporterebbe al file di prima alla riapertura). Si salva nel progetto
    /// e lo segna come modificato. La foto selezionata si riapre dal nuovo file anche se il
    /// documento è ancora in memoria (foto attiva al momento dell'espulsione): canvas ed export
    /// non devono restare sui pixel del file di prima. Modifiche e cronologia restano.
    private func applyLocated(_ located: LocatedOriginal) {
        guard let index = items.firstIndex(where: { $0.id == located.itemID }) else { return }
        var item = items[index]
        item.url = located.url
        item.origin = located.origin
        item.bookmark = located.bookmark
        item.availability = .available
        item.modifiedElsewhere = false
        items[index] = item
        persistentStateDidChange()
        status = L10n.format("Originale individuato: «%@».", located.url.lastPathComponent)
        guard located.itemID == selectedItemID else { return }
        sourceURL = located.url
        // `load` riprende modifica e cronologia dalla foto: prima vi si salva lo stato dell'editor,
        // che per la foto attiva è più recente.
        stashActive()
        load(items[index])
    }

    /// Una riapertura del progetto scarta ogni Individua… in corso.
    private func resetLocate() {
        locateGeneration += 1
        isLocating = false
        pendingLocate = nil
        showLocateConfirmation = false
    }

    // MARK: - Copia all'import (F-17, ADR-021)

    /// Volumi, spazio e copia dei file: iniettati per i test.
    private let importEnvironment: ImportEnvironment
    /// Foglio d'import per foto su un disco esterno o rimovibile, con la spunta di copia.
    @Published var showExternalImport = false
    /// Spunta "Copia le foto sul Mac prima di importarle": selezionata in partenza, mai ricordata.
    @Published var copyBeforeImport = true
    @Published private(set) var isCopying = false
    /// La scelta della spunta viaggia con l'import in attesa fino all'ultima conferma.
    private var pendingCopy = false
    private var copyTask: Task<Void, Never>?
    /// Scelta della cartella: `nil` usa il pannello di sistema; i test la sostituiscono.
    var copyFolderPicker: ((_ initial: URL, _ completion: @escaping (URL?) -> Void) -> Void)?
    static let lastCopyFolderKey = "lastCopyFolder"

    /// Almeno un file sta su un disco esterno o rimovibile. Legge solo le proprietà del volume
    /// dei file e delle cartelle scelti, non il loro contenuto.
    private func offersCopy(_ urls: [URL]) -> Bool {
        urls.contains { importEnvironment.volume($0)?.isExternal == true }
    }

    /// Scelta fatta nel foglio, eseguita quando il foglio è chiuso del tutto.
    private var externalChoice: ImportMode?

    /// Pulsante del foglio: chiude il foglio e ricorda la scelta. Il pannello della cartella è a
    /// sua volta un foglio: aperto mentre questo si chiude, AppKit lo scarterebbe senza errori e
    /// l'import resterebbe sospeso.
    func chooseExternalImport(_ mode: ImportMode) {
        externalChoice = mode
        showExternalImport = false
    }

    /// `onDismiss` del foglio: esegue la scelta o, senza scelta (Annulla, Esc), annulla l'import.
    func externalImportSheetDidClose() {
        guard let mode = externalChoice else { cancelPendingImport(); return }
        externalChoice = nil
        importExternal(mode)
    }

    /// Risposta del foglio: Aggiungi al progetto (o Importa, in un progetto vuoto) oppure Nuovo
    /// progetto, con la spunta di copia.
    func importExternal(_ mode: ImportMode) {
        guard !pendingImportURLs.isEmpty else { return }
        showExternalImport = false
        pendingCopy = copyBeforeImport
        if mode == .append {
            addPendingImport()
        } else {
            newProjectWithPendingImport()
        }
    }

    /// Prima importazione in un progetto appena creato con Nuovo progetto: la domanda è già stata
    /// fatta nel progetto di partenza. Con la spunta di F-17 la cartella si chiede in questa
    /// finestra e la copia avviene qui; il progetto di partenza non cambia mai.
    func importIntoNewProject(_ urls: [URL], copy: Bool) {
        guard !urls.isEmpty, !isCopying else { return }
        cancelPendingImport()
        pendingCopy = copy && offersCopy(urls)
        proceedImport(urls, mode: .append)
    }

    /// Ultimo passo prima dell'import: con la spunta chiede la cartella e copia.
    private func proceedImport(_ urls: [URL], mode: ImportMode) {
        guard pendingCopy else { startImport(urls, mode: mode); return }
        pendingCopy = false
        let initial = initialCopyFolder
        let completion: (URL?) -> Void = { [weak self] folder in
            guard let self else { return }
            if let folder { self.copyImport(urls, to: folder, mode: mode) } else { self.cancelPendingImport() }
        }
        if let copyFolderPicker {
            copyFolderPicker(initial, completion)
            return
        }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        // Senza cartella iniziale il pannello riparte dall'ultima visitata, cioè la scheda.
        panel.directoryURL = initial
        panel.prompt = L10n.text("Copia qui")
        panel.message = L10n.text("Scegli la cartella del Mac in cui copiare le foto. Gli originali restano sul disco.")
        // Mai `keyWindow`: subito dopo il foglio d'import è ancora la finestra del foglio, che
        // si sta chiudendo, e il pannello attaccato a lei non comparirebbe.
        present(panel) { response in completion(response == .OK ? panel.url : nil) }
    }

    /// Mostra un pannello come foglio della finestra del progetto (`hostWindow`), letta ora,
    /// all'avvio dell'azione. Senza finestra il pannello è indipendente: mai la finestra key o
    /// principale, che con più progetti aperti può essere quella di un altro.
    private func present(_ panel: NSSavePanel, completion: @escaping (NSApplication.ModalResponse) -> Void) {
        if let window = hostWindow {
            panel.beginSheetModal(for: window, completionHandler: completion)
        } else {
            panel.begin(completionHandler: completion)
        }
    }

    /// Ultima cartella usata per una copia se esiste ancora e sta sul Mac, altrimenti Immagini.
    private var initialCopyFolder: URL {
        let manager = FileManager.default
        var isDirectory: ObjCBool = false
        if let path = UserDefaults.standard.string(forKey: Self.lastCopyFolderKey),
           manager.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue {
            let url = URL(fileURLWithPath: path, isDirectory: true)
            if importEnvironment.volume(url)?.isExternal != true { return url }
        }
        return manager.urls(for: .picturesDirectory, in: .userDomainMask).first ?? manager.homeDirectoryForCurrentUser
    }

    private enum CopyPreparation {
        case ready([CopyPlan.Entry], tooLarge: [String])
        case sameVolume
        case notEnoughSpace(needed: Int64, available: Int64)
    }

    /// Copia nella cartella i file che stanno su un disco esterno o rimovibile, poi importa le
    /// copie (e gli altri file dalla loro posizione) con il modo scelto. Mai sovrascritture; i
    /// file identici già presenti si riusano. Fuori dal MainActor, interrompibile tra un file e
    /// l'altro: le copie complete entrano comunque nel set.
    func copyImport(_ urls: [URL], to folder: URL, mode: ImportMode) {
        guard !isCopying else { return }
        importTask?.cancel()
        pendingImportURLs = []
        showImportChoice = false; showExternalImport = false
        isImporting = true
        isCopying = true
        status = L10n.text("Preparazione della copia…")
        let environment = importEnvironment
        // Ripristina (`restore`) e la chiusura del progetto cambiano la generazione: la copia
        // esce dopo il primo `await` senza toccare il progetto ripristinato, nemmeno `copyTask`
        // o `isCopying`, che potrebbero già essere di una copia nuova. Interrompi la lascia uguale.
        let generation = restoreGeneration
        copyTask = Task {
            let preparation = await Task.detached(priority: .userInitiated) { () -> CopyPreparation in
                let files = PhotoImport.expand(urls)
                let destination = environment.volume(folder)
                var volumes: [URL: VolumeInfo] = [:]
                for file in files { volumes[file] = environment.volume(file) }
                let external = { (url: URL) in volumes[url]?.isExternal == true }
                if let destination, files.contains(where: { external($0) && volumes[$0]?.id == destination.id }) {
                    return .sameVolume
                }
                var tooLarge: [String] = []
                let plan = CopyPlan.make(files: files, into: folder, isExternal: external,
                                         fileExists: { FileManager.default.fileExists(atPath: $0.path) },
                                         sameContents: CopyPlan.sameContents).filter { entry in
                    // Oltre il limite di F-01 il file non si aprirebbe: non si copia.
                    guard case .copy(let source, _) = entry,
                          let size = (try? source.resourceValues(forKeys: [.fileSizeKey]))?.fileSize,
                          size > 512_000_000 else { return true }
                    tooLarge.append(source.lastPathComponent)
                    return false
                }
                let needed = plan.reduce(Int64(0)) { total, entry in
                    guard case .copy(let source, _) = entry else { return total }
                    return total + Int64((try? source.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0)
                }
                if let available = environment.availableCapacity(folder), needed > available {
                    return .notEnoughSpace(needed: needed, available: available)
                }
                return .ready(plan, tooLarge: tooLarge)
            }.value
            guard generation == restoreGeneration else { return }
            let entries: [CopyPlan.Entry], tooLarge: [String]
            switch preparation {
            case .ready(let plan, let large): entries = plan; tooLarge = large
            case .sameVolume:
                finishCopy(L10n.text("Scegli una cartella sul Mac: quella scelta sta sullo stesso disco delle foto."))
                return
            case .notEnoughSpace(let needed, let available):
                let format = ByteCountFormatter.string(fromByteCount:countStyle:)
                finishCopy(L10n.format("Spazio insufficiente nella cartella scelta: servono %@, disponibili %@.",
                                       format(needed, .file), format(available, .file)))
                return
            }
            UserDefaults.standard.set(folder.path, forKey: Self.lastCopyFolderKey)
            let total = entries.filter { if case .copy = $0 { true } else { false } }.count
            var imported: [URL] = []
            var failures = tooLarge.map { (name: $0, message: SocialCoreError.tooLarge.localizedDescription) }
            var copied = 0, interrupted = false
            for entry in entries {
                guard case .copy(let source, let destination) = entry else { imported.append(entry.importedURL); continue }
                guard generation == restoreGeneration else { return }
                if Task.isCancelled { interrupted = true; break }
                status = L10n.format("Copia %d di %d…", copied + 1, total)
                do {
                    let result = try await Task.detached(priority: .userInitiated) {
                        let access = source.startAccessingSecurityScopedResource()
                        defer { if access { source.stopAccessingSecurityScopedResource() } }
                        return try CopyPlan.perform(source, to: destination, using: environment.copyFile)
                    }.value
                    guard generation == restoreGeneration else { return }
                    imported.append(result)
                    copied += 1
                } catch {
                    guard generation == restoreGeneration else { return }
                    failures.append((name: source.lastPathComponent, message: error.localizedDescription))
                }
            }
            isCopying = false
            copyTask = nil
            let note = interrupted ? L10n.format("Copia interrotta: %d di %d file copiati.", copied, total) : nil
            guard !imported.isEmpty else {
                finishCopy(note ?? (failures.isEmpty ? L10n.text("Nessuna immagine trovata.")
                    : L10n.format("%d file non importati:", failures.count) + "\n"
                        + failures.map { $0.name + ": " + $0.message }.joined(separator: "\n")))
                return
            }
            startImport(imported, mode: mode, earlierFailures: failures, note: note)
        }
    }

    /// Chiude una copia che non importa nulla, con il messaggio indicato.
    private func finishCopy(_ message: String) {
        isCopying = false
        isImporting = false
        copyTask = nil
        errorMessage = message
        status = L10n.text("Nessuna foto importata.")
    }

    /// Interrompi copia: il file in corso finisce, i successivi non si copiano.
    func cancelCopy() {
        guard isCopying else { return }
        copyTask?.cancel()
        status = L10n.text("Interruzione della copia…")
    }
    private typealias Snapshot = EditorSnapshot
    struct PendingExportAll {
        let folder: URL
        let conflictCount: Int
        let afterSuccess: (() -> Void)?
    }
    @Published private var undoStack: [Snapshot] = []
    @Published private var redoStack: [Snapshot] = []
    @Published private var preservedSnapshot: Snapshot?
    @Published private var exportedSnapshot: Snapshot?
    /// La foto aperta ha modifiche non esportate (badge della pellicola, conferma di rimozione).
    var hasUnexportedChanges: Bool {
        document != nil && Snapshot(edit: edit, preset: preset) != preservedSnapshot
    }
    private var previewTask: Task<Void, Never>?
    private var importTask: Task<Void, Never>?
    private var selectTask: Task<Void, Never>?
    private var revision = 0
    private let renderer = ImageRenderer()
    /// Una foto non disponibile (F-16) può essere selezionata senza documento: la sua modifica
    /// resta intatta finché torna raggiungibile, e nessun comando la cambia. Senza set il
    /// comportamento resta quello di prima (i comandi della UI sono già disattivati).
    var canEdit: Bool { !isLoading && (document != nil || selectedItemID == nil) }
    var canUndo: Bool { canEdit && !undoStack.isEmpty }
    var canRedo: Bool { canEdit && !redoStack.isEmpty }
    var imageDescription: String {
        guard let document else { return L10n.text("Nessuna immagine") }
        return "\(document.pixelWidth) × \(document.pixelHeight) px"
    }

    func chooseImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        // Il pulsante nomina il compito (H-15, HIG File management).
        panel.prompt = L10n.text("Importa")
        panel.message = L10n.text("Scegli una o più foto, oppure una cartella.")
        present(panel) { [weak self] response in
            if response == .OK { self?.route(panel.urls) }
        }
    }

    /// File aperti da questo progetto (pannello, trascinamento sulla finestra): passano
    /// dall'instradamento unico, che apre i progetti nella loro finestra e porta qui le foto.
    func route(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        if let routeOpenedURLs { routeOpenedURLs(urls) } else { open(urls) }
    }

    func open(_ url: URL) { open([url]) }

    /// Importa file o cartelle. Con foto già nel progetto chiede se aggiungerle o aprirle in un
    /// nuovo progetto.
    func open(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        guard !isCopying else {
            status = L10n.text("Attendi la fine della copia o interrompila.")
            return
        }
        if offersCopy(urls) {
            // Una sola domanda: Aggiungi al progetto / Nuovo progetto (o Importa) con la spunta di copia.
            pendingImportURLs = urls
            copyBeforeImport = true
            externalChoice = nil
            showImportChoice = false
            showExternalImport = true
            return
        }
        pendingCopy = false
        if items.isEmpty {
            startImport(urls, mode: .append)
        } else {
            pendingImportURLs = urls
            showImportChoice = true
        }
    }

    func addPendingImport() {
        let urls = pendingImportURLs
        guard !urls.isEmpty else { return }
        showImportChoice = false
        proceedImport(urls, mode: .append)
    }

    /// Nuovo progetto (ADR-022): le foto scelte vanno in un progetto nuovo, con la spunta di copia
    /// se c'era; questo progetto resta com'è. Sostituisce "Sostituisci il set", la sua conferma,
    /// "Scarta e apri" ed "Esporta e apri…".
    func newProjectWithPendingImport() {
        let urls = pendingImportURLs, copy = pendingCopy
        guard !urls.isEmpty else { return }
        cancelPendingImport()
        onNewProject?(urls, copy)
    }

    func cancelPendingImport() {
        pendingImportURLs = []
        pendingCopy = false
        showImportChoice = false
        showExternalImport = false
    }

    /// Decodifica i file uno alla volta fuori dal MainActor: aggiunge al progetto quelli
    /// leggibili con la loro miniatura e attiva il primo. Con `.newProject` (dopo una copia
    /// richiesta dal progetto di partenza) le foto vanno al nuovo progetto tramite `onNewProject`.
    private func startImport(_ urls: [URL], mode: ImportMode,
                             earlierFailures: [(name: String, message: String)] = [], note: String? = nil) {
        guard mode == .append else { onNewProject?(urls, false); return }
        importTask?.cancel()
        pendingImportURLs = []
        showImportChoice = false
        let startsEmpty = items.isEmpty
        isImporting = true
        isLoading = startsEmpty || selectTask != nil
        if startsEmpty { autoLevelMessage = nil }
        status = urls.count == 1 ? L10n.format("Apertura di %@…", urls[0].lastPathComponent) : L10n.text("Importazione…")
        let existing = Set(items.map { ExportPlan.fileKey($0.url) })
        let renderer = renderer, readOrigin = readOrigin
        importTask = Task {
            let files = await Task.detached(priority: .userInitiated) { PhotoImport.expand(urls) }.value
            guard !Task.isCancelled else { return }
            var seen = existing
            var failures = earlierFailures
            var added = 0, duplicates = 0
            var activated = false
            for (index, url) in files.enumerated() {
                guard seen.insert(ExportPlan.fileKey(url)).inserted else { duplicates += 1; continue }
                if files.count > 1 { status = L10n.format("Importazione %d di %d…", index + 1, files.count) }
                let preset = self.preset
                // Solo la prima foto entra nell'editor; per le altre serve la miniatura, senza
                // sviluppare il RAW né preparare il proxy (ADR-015).
                let forEditing = !activated
                do {
                    let (document, thumbnail, origin, encoded, bookmark) = try await Task.detached(priority: .userInitiated) { () throws -> (ImageDocument, CGImage?, FileOrigin?, Data?, Data?) in
                        let access = url.startAccessingSecurityScopedResource()
                        defer { if access { url.stopAccessingSecurityScopedResource() } }
                        let origin = readOrigin(url)
                        let document = try ImageDocument(url: url, preparesForEditing: forEditing)
                        let rendered = try? renderer.render(document: document, preset: preset, edit: EditState(), maxPixelSize: 320)
                        let thumbnail = rendered.flatMap { PhotoImport.thumbnail(from: $0) }
                        // Miniatura e segnalibro pronti per il progetto (#36): il salvataggio li copia.
                        return (document, thumbnail, origin, thumbnail.flatMap(ProjectThumbnail.encode),
                                SourceRecord.makeBookmark(for: url))
                    }.value
                    guard !Task.isCancelled else { return }
                    var item = PhotoItem(url: url, preset: preset)
                    item.thumbnail = thumbnail.map { NSImage(thumbnail: $0) }
                    item.thumbnailJPEG = encoded
                    item.bookmark = bookmark
                    item.origin = origin
                    items.append(item)
                    added += 1
                    persistentStateDidChange()
                    if !activated {
                        activated = true
                        // La foto nuova non ha valutazione: un filtro la nasconderebbe (ADR-018).
                        if filmstripFilter != .all { filmstripFilter = .all }
                        selectTask?.cancel(); selectTask = nil
                        activate(item, document: document)
                        isLoading = false
                    }
                } catch {
                    guard !Task.isCancelled else { return }
                    failures.append((name: url.lastPathComponent, message: error.localizedDescription))
                }
            }
            isImporting = false
            // Una foto scelta nella pellicola durante l'import si sta ancora aprendo: il suo
            // `load` azzera `isLoading`, altrimenti `canEdit` tornerebbe vero sulla foto lasciata.
            if !activated, selectTask == nil { isLoading = false }
            if files.isEmpty {
                errorMessage = L10n.text("Nessuna immagine trovata.")
            } else if files.count == 1, earlierFailures.isEmpty, let failure = failures.first {
                errorMessage = failure.message
            } else if !failures.isEmpty {
                errorMessage = L10n.format("%d file non importati:", failures.count) + "\n"
                    + failures.map { $0.name + ": " + $0.message }.joined(separator: "\n")
            }
            if added == 0 {
                status = duplicates > 0 && failures.isEmpty ? L10n.text("Le foto scelte sono già nel progetto.")
                    : L10n.text("Impossibile aprire l’immagine.")
            } else if items.count > 1 {
                status = L10n.format("Foto nel progetto: %d · aggiunte: %d", items.count, added)
            }
            if let note { status += " · " + note }
            // Con una sola foto aperta l'esito è la foto stessa sul canvas; senza foto aggiunte un
            // errore arriva già con l'avviso.
            if added > 0 ? (items.count > 1 || note != nil) : errorMessage == nil { announce(status) }
        }
    }

    // MARK: - Set di foto

    var selectedIndex: Int? { items.firstIndex { $0.id == selectedItemID } }
    var canSelectPrevious: Bool { selectedIndex.flatMap { neighbor(of: $0, step: -1) } != nil }
    var canSelectNext: Bool { selectedIndex.flatMap { neighbor(of: $0, step: 1) } != nil }

    /// Foto che il filtro lascia nella pellicola, nell'ordine del set.
    var visibleItems: [PhotoItem] { items.filter { filmstripFilter.includes($0.rating) } }

    /// Prima foto visibile prima (`step` -1) o dopo (+1) la posizione indicata, anche se la
    /// foto in quella posizione è nascosta dal filtro.
    private func neighbor(of index: Int, step: Int) -> PhotoItem? {
        var position = index + step
        while items.indices.contains(position) {
            if filmstripFilter.includes(items[position].rating) { return items[position] }
            position += step
        }
        return nil
    }

    var selectedRating: PhotoRating? { selectedIndex.map { items[$0].rating } }
    /// La valutazione non è una modifica: resta disponibile con Mostra originale, ma non
    /// mentre la foto scelta si sta aprendo, perché andrebbe a quella lasciata.
    var canRate: Bool { selectedItemID != nil && !isLoading }

    /// Valuta una foto del set (#16, ADR-018). Non entra in cronologia, snapshot o stato di
    /// esportazione. Con `advance` passa alla foto successiva visibile; se il filtro nasconde
    /// la foto attiva, passa comunque a una visibile.
    func setRating(_ rating: PhotoRating, for id: PhotoItem.ID? = nil, advance: Bool = false) {
        let target = id ?? selectedItemID
        guard let target, let index = items.firstIndex(where: { $0.id == target }),
              target != selectedItemID || canRate else { return }
        if items[index].rating != rating {
            items[index].rating = rating
            persistentStateDidChange()
        }
        guard target == selectedItemID else { return }
        if advance, let next = neighbor(of: index, step: 1) {
            select(next.id)
        } else {
            revealSelection()
        }
    }

    /// Se il filtro nasconde la foto attiva passa alla successiva visibile, altrimenti alla
    /// precedente. Senza foto visibili l'editor resta sulla foto attiva.
    private func revealSelection() {
        guard let index = selectedIndex, !filmstripFilter.includes(items[index].rating),
              let next = neighbor(of: index, step: 1) ?? neighbor(of: index, step: -1) else { return }
        select(next.id)
    }

    /// Modifiche che la conferma di rimozione protegge. Le foto "Non mi piace" non sono
    /// protette: Esporta tutto le salta (ADR-018). Con i progetti (ADR-022) nulla si perde
    /// chiudendo o uscendo: l'avviso di uscita e la conferma di sostituzione non esistono più.
    private func isProtected(_ item: PhotoItem) -> Bool {
        item.rating != .rejected && photoStatus(of: item) == .edited
    }

    func photoStatus(of item: PhotoItem) -> PhotoStatus {
        if item.id == selectedItemID {
            return .of(current: Snapshot(edit: edit, preset: preset), preserved: preservedSnapshot, exported: exportedSnapshot)
        }
        return .of(current: item.snapshot, preserved: item.preservedSnapshot, exported: item.exportedSnapshot)
    }

    func selectPrevious() { if let index = selectedIndex, let item = neighbor(of: index, step: -1) { select(item.id) } }
    func selectNext() { if let index = selectedIndex, let item = neighbor(of: index, step: 1) { select(item.id) } }

    /// Apre nell'editor una foto del set, conservando modifiche e cronologia di quella
    /// lasciata. Nessuna conferma: nulla va perso.
    func select(_ id: PhotoItem.ID) {
        guard id != selectedItemID, let item = items.first(where: { $0.id == id }) else { return }
        editorSignposter.emitEvent("Selezione foto")
        load(item)
    }

    /// Esito della lettura di un originale del set.
    private enum LoadOutcome {
        case loaded(ImageDocument, FileOrigin?)
        case unavailable(PhotoAvailability)
    }

    /// Motivo per cui un originale che non si trova non è disponibile (F-16): volume non più
    /// montato oppure file spostato o eliminato. Fuori dal MainActor.
    nonisolated private static func missingReason(_ url: URL, origin: FileOrigin?) -> PhotoAvailability? {
        let manager = FileManager.default
        guard !manager.fileExists(atPath: url.path) else { return nil }
        if let origin, !manager.fileExists(atPath: origin.volumeURL.path) { return .volumeEjected(name: origin.volumeName) }
        return .missing
    }

    /// Apre nell'editor una foto del set. Una foto non disponibile si seleziona comunque, senza
    /// documento: la sua modifica resta e il canvas spiega cosa manca (F-16).
    private func load(_ item: PhotoItem) {
        selectTask?.cancel()
        isLoading = true
        status = L10n.format("Apertura di %@…", item.url.lastPathComponent)
        let id = item.id, url = item.url, origin = item.origin, readOrigin = readOrigin
        // Una foto tornata raggiungibile si riapre solo se è lo stesso file; per le altre vale il
        // contenuto attuale, come prima di F-16.
        let checksIdentity = !item.availability.isAvailable
        selectTask = Task {
            do {
                let outcome = try await Task.detached(priority: .userInitiated) { () throws -> LoadOutcome in
                    let access = url.startAccessingSecurityScopedResource()
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    if let reason = Self.missingReason(url, origin: origin) { return .unavailable(reason) }
                    let current = checksIdentity ? readOrigin(url) : nil
                    if let origin, let current, !current.sameVolume(as: origin) || !current.sameFile(as: origin) {
                        return .unavailable(.different)
                    }
                    do {
                        return .loaded(try ImageDocument(url: url), current)
                    } catch {
                        if let reason = Self.missingReason(url, origin: origin) { return .unavailable(reason) }
                        throw error
                    }
                }.value
                guard !Task.isCancelled else { return }
                selectTask = nil
                isLoading = false
                // La foto può essere stata rimossa mentre si apriva.
                guard let index = items.firstIndex(where: { $0.id == id }) else { return }
                switch outcome {
                case .loaded(let document, let current):
                    items[index].availability = .available
                    if let current, items[index].origin != current {
                        items[index].origin = current
                        onReferencesRefreshed?([id], false)
                    }
                    activate(items[index], document: document)
                case .unavailable(let reason):
                    items[index].availability = reason
                    activate(items[index], document: nil)
                }
            } catch {
                guard !Task.isCancelled else { return }
                selectTask = nil
                isLoading = false
                errorMessage = error.localizedDescription
                status = L10n.text("Impossibile aprire l’immagine.")
                // Senza selezione l'editor si svuota; una foto non disponibile selezionata resta.
                if selectedItemID == nil || items.first(where: { $0.id == selectedItemID }) == nil { clearEditor() }
            }
        }
    }

    /// Salva lo stato dell'editor nella foto attiva del set.
    private func stashActive() {
        guard let index = selectedIndex else { return }
        items[index].edit = edit
        items[index].preset = preset
        items[index].undoStack = undoStack
        items[index].redoStack = redoStack
        if let preservedSnapshot { items[index].preservedSnapshot = preservedSnapshot }
        items[index].exportedSnapshot = exportedSnapshot
    }

    private func activate(_ item: PhotoItem, document: ImageDocument?) {
        // Un gesto interrotto dal cambio foto ha già cambiato la foto lasciata.
        let interrupted = isInteracting && interactionStart.map { $0 != Snapshot(edit: edit, preset: preset) } == true
        let changesSelection = selectedItemID != item.id
        let applying = isApplyingState
        isApplyingState = true
        defer {
            isApplyingState = applying
            if interrupted || changesSelection { persistentStateDidChange() }
        }
        stashActive()
        cancelCrop()
        revision += 1
        self.document = document
        documentGeneration += 1
        originalPreview = nil; originalGeneration = nil
        sourceURL = item.url
        selectedItemID = item.id
        undoStack = item.undoStack
        redoStack = item.redoStack
        preset = item.preset
        edit = item.edit
        preservedSnapshot = item.preservedSnapshot
        exportedSnapshot = item.exportedSnapshot
        // Il canvas non torna mai vuoto cambiando foto (#11): finché arriva il primo
        // fotogramma mostra la miniatura della foto scelta, che ha già le proporzioni del
        // suo formato e le sue modifiche. Senza miniatura resta l'ultima immagine.
        if let thumbnail = items.first(where: { $0.id == item.id })?.thumbnail { preview = thumbnail }
        editorSignposter.emitEvent("Segnaposto")
        lastFrame = nil
        isInteracting = false; interactionStart = nil
        autoLevelMessage = nil
        if document == nil {
            // Foto non disponibile (F-16): resta la miniatura con il messaggio sul canvas.
            preview = item.thumbnail
            status = item.availability.message(for: item.url) ?? L10n.text("Impossibile aprire l’immagine.")
        } else {
            status = items.first(where: { $0.id == item.id }).flatMap(modifiedElsewhereWarning)
                ?? L10n.format("Originale caricato · %@", imageDescription)
        }
        requestPreview()
    }

    // MARK: - Foto non disponibili (F-16)

    /// Messaggio del canvas per la foto selezionata senza documento perché non disponibile.
    var unavailableMessage: String? {
        guard document == nil, !isLoading, let index = selectedIndex else { return nil }
        return items[index].availability.message(for: items[index].url)
    }

    /// Eventi per volume: un controllo al montaggio arrivato dopo un altro evento dello stesso
    /// volume è obsoleto.
    private var volumeEvents: [VolumeKey: Int] = [:]

    private func bumpVolume(_ key: VolumeKey) { volumeEvents[key, default: 0] += 1 }

    /// La foto sta sul volume indicato: per origine registrata, altrimenti per percorso.
    private func item(_ item: PhotoItem, isOn key: VolumeKey) -> Bool {
        if let origin = item.origin { return VolumeKey(origin.volumeURL) == key }
        return item.url.standardizedFileURL.pathComponents.starts(with: key.components)
    }

    /// Smontaggio (scheda espulsa o tolta): le foto di quel volume diventano non disponibili.
    /// La foto attiva con il documento in memoria resta modificabile ed esportabile.
    func volumeDidUnmount(at volume: URL) {
        let key = VolumeKey(volume)
        bumpVolume(key)
        var name: String?
        var updated = items
        for index in updated.indices where self.item(updated[index], isOn: key) {
            let volumeName = updated[index].origin?.volumeName ?? volume.lastPathComponent
            updated[index].availability = .volumeEjected(name: volumeName)
            name = volumeName
        }
        // Una sola assegnazione: `items` si pubblica una volta per evento (ADR-016).
        if name != nil { items = updated }
        guard let name, let index = selectedIndex, self.item(items[index], isOn: key) else { return }
        status = document != nil
            ? L10n.format("«%@» espulso: la foto aperta resta modificabile finché non cambi foto.", name)
            : unavailableMessage ?? status
    }

    /// Montaggio: tornano disponibili le foto il cui file è di nuovo raggiungibile sullo stesso
    /// volume (per UUID, anche con un altro percorso) ed è lo stesso file.
    func volumeDidMount(at volume: URL) {
        let key = VolumeKey(volume)
        bumpVolume(key)
        let event = volumeEvents[key]
        let candidates = items.filter { !$0.availability.isAvailable && $0.origin != nil }
            .map { (id: $0.id, origin: $0.origin!) }
        guard !candidates.isEmpty else { return }
        let readOrigin = readOrigin
        Task {
            let results = await Task.detached(priority: .utility) { () -> [(PhotoItem.ID, FileOrigin, PhotoAvailability, URL?, FileOrigin?)] in
                guard let mounted = readOrigin(volume) else { return [] }
                return candidates.compactMap { candidate in
                    let origin = candidate.origin
                    let sameVolume = mounted.sameVolume(as: origin)
                    guard sameVolume || VolumeKey(origin.volumeURL) == key,
                          let file = origin.fileURL(onVolume: volume) else { return nil }
                    let exists = FileManager.default.fileExists(atPath: file.path)
                    guard sameVolume else {
                        // Altro volume con lo stesso nome: un file allo stesso percorso è un altro file.
                        return exists ? (candidate.id, origin, .different, nil, nil) : nil
                    }
                    guard exists else { return (candidate.id, origin, .missing, nil, nil) }
                    guard let current = readOrigin(file), current.sameFile(as: origin) else {
                        return (candidate.id, origin, .different, nil, nil)
                    }
                    return (candidate.id, origin, .available, file, current)
                }
            }.value
            guard volumeEvents[key] == event else { return }
            var reopen = false, changed = false
            var refreshed: [PhotoItem.ID] = []
            var updated = items
            for (id, expected, availability, url, current) in results {
                guard let index = updated.firstIndex(where: { $0.id == id }), updated[index].origin == expected,
                      !updated[index].availability.isAvailable else { continue }
                updated[index].availability = availability
                changed = true
                if let url, let current {
                    updated[index].url = url
                    updated[index].origin = current
                    refreshed.append(id)
                    if id == selectedItemID {
                        sourceURL = url
                        if document == nil && !isLoading { reopen = true }
                    }
                }
            }
            // Una sola assegnazione: `items` si pubblica una volta per evento (ADR-016).
            if changed { items = updated }
            if !refreshed.isEmpty { onReferencesRefreshed?(refreshed, true) }
            if reopen, let index = selectedIndex { load(items[index]) }
        }
    }

    /// Rinomina del volume nel Finder: i percorsi delle foto seguono il nuovo nome.
    func volumeDidRename(from old: URL, to new: URL) {
        let key = VolumeKey(old)
        bumpVolume(key); bumpVolume(VolumeKey(new))
        var refreshed: [PhotoItem.ID] = []
        var updated = items
        for index in updated.indices where item(updated[index], isOn: key) {
            refreshed.append(updated[index].id)
            if var origin = updated[index].origin {
                let moved = origin.fileURL(onVolume: new)
                origin.volumeURL = new
                origin.volumeName = new.lastPathComponent
                updated[index].origin = origin
                if let moved { updated[index].url = moved }
            } else {
                let tail = updated[index].url.standardizedFileURL.pathComponents.dropFirst(key.components.count)
                updated[index].url = tail.reduce(new) { $0.appendingPathComponent($1) }
            }
            if updated[index].id == selectedItemID { sourceURL = updated[index].url }
        }
        guard !refreshed.isEmpty else { return }
        // Una sola assegnazione: `items` si pubblica una volta per evento (ADR-016).
        items = updated
        onReferencesRefreshed?(refreshed, true)
    }

    private func clearEditor() {
        let applying = isApplyingState
        isApplyingState = true
        defer { isApplyingState = applying }
        revision += 1
        cancelCrop()
        document = nil
        documentGeneration += 1
        originalPreview = nil; originalGeneration = nil
        sourceURL = nil
        selectedItemID = nil
        undoStack = []; redoStack = []
        edit = EditState()
        preservedSnapshot = nil; exportedSnapshot = nil
        preview = nil
        lastFrame = nil
        autoLevelMessage = nil
        status = L10n.text("Tutto sul tuo Mac. I tuoi originali restano intatti.")
    }

    /// Chiede conferma solo se la foto ha modifiche non esportate.
    func requestRemoval(of id: PhotoItem.ID) {
        guard !isExporting, let item = items.first(where: { $0.id == id }) else { return }
        if isProtected(item) {
            pendingRemovalID = id
            showRemovalConfirmation = true
        } else {
            remove(id)
        }
    }

    func confirmRemoval() {
        showRemovalConfirmation = false
        if let id = pendingRemovalID { remove(id) }
        pendingRemovalID = nil
    }

    func cancelRemoval() {
        showRemovalConfirmation = false
        pendingRemovalID = nil
    }

    /// Toglie la foto dal set; il file su disco non viene toccato.
    func remove(_ id: PhotoItem.ID) {
        guard !isExporting, let index = items.firstIndex(where: { $0.id == id }) else { return }
        let wasSelected = id == selectedItemID
        items.remove(at: index)
        persistentStateDidChange()
        guard wasSelected else { return }
        selectTask?.cancel(); selectTask = nil
        // La foto rimossa non va salvata: si lascia l'editor senza selezione.
        selectedItemID = nil
        if items.isEmpty {
            isLoading = false
            clearEditor()
        } else {
            // Prima la foto che prende il posto di quella rimossa, se il filtro la mostra.
            let next = neighbor(of: index - 1, step: 1) ?? neighbor(of: index, step: -1) ?? items[min(index, items.count - 1)]
            select(next.id)
        }
    }

    /// Passo di cronologia prima di una modifica. Come ogni comando del model non agisce su una
    /// foto non modificabile (F-16, ADR-020): un gesto su una miniatura non svuota il Ripristina.
    func checkpoint() {
        guard canEdit else { return }
        let snapshot = Snapshot(edit: edit, preset: preset)
        if undoStack.last != snapshot { undoStack.append(snapshot) }
        if undoStack.count > 100 { undoStack.removeFirst() }
        redoStack = []
    }
    func undo() {
        guard canEdit else { return }
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(Snapshot(edit: edit, preset: preset)); preset = previous.preset; edit = previous.edit
    }
    func redo() {
        guard canEdit else { return }
        guard let next = redoStack.popLast() else { return }
        undoStack.append(Snapshot(edit: edit, preset: preset)); preset = next.preset; edit = next.edit
    }
    func selectPreset(_ newPreset: Preset) {
        guard canEdit, preset != newPreset else { return }
        checkpoint()
        clearCloneStrokes()
        preset = newPreset
    }
    /// L'inquadratura che la selezione `rect` (origine in basso a sinistra) produrrebbe
    /// applicando il ritaglio in corso; `nil` fuori dal ritaglio.
    func cropTarget(for rect: CGRect) -> EditState? {
        guard let document, let base = cropBase else { return nil }
        return try? renderer.cropped(document: document, preset: preset, edit: base, rect: rect)
    }

    /// Avvia il ritaglio sull'inquadratura corrente. Con `keeping` la selezione iniziale
    /// riproduce quell'inquadratura (per esempio quella trascinata prima di cambiare
    /// Livella) con la rotazione attuale, se entra nel nuovo contesto.
    func beginCrop(keeping target: EditState? = nil) {
        guard let document, !isLoading else { return }
        cropRevision += 1
        let token = cropRevision, generation = documentGeneration, original = edit, preset = preset
        guard let context = try? renderer.cropContext(document: document, preset: preset, edit: edit) else { return }
        var selection = context.selection
        if var target {
            target.straightenDegrees = edit.straightenDegrees
            target.quarterTurns = edit.quarterTurns
            // Il limite del pan con la nuova rotazione può spingere l'inquadratura fuori dal
            // contesto di una frazione: entro lo 0,5% la selezione si sposta dentro.
            let slack = 0.005
            if let clamped = try? renderer.panned(document: document, preset: preset, edit: target, translationX: 0, translationY: 0) {
                let r = renderer.selection(document: document, preset: preset, of: clamped, in: context.edit)
                if r.width <= 1, r.width >= minimumSide(for: context.edit),
                   r.minX >= -slack, r.minY >= -slack, r.maxX <= 1 + slack, r.maxY <= 1 + slack {
                    selection = CGRect(x: min(max(0, r.minX), 1 - r.width), y: min(max(0, r.minY), 1 - r.height),
                                       width: r.width, height: r.height)
                }
            }
        }
        cropBase = context.edit; cropPreview = nil; cropSelection = selection
        let renderer = renderer
        Task {
            do {
                let image = try await Task.detached(priority: .userInitiated) {
                    try renderer.render(document: document, preset: preset, edit: context.edit, maxPixelSize: 1400, allowProxy: true)
                }.value
                guard token == cropRevision, generation == documentGeneration, original == edit, preset == self.preset else { return }
                cropPreview = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
            } catch { if token == cropRevision { errorMessage = error.localizedDescription } }
        }
    }
    func cancelCrop() { cropRevision += 1; cropBase = nil; cropPreview = nil }

    /// Prepara l'originale intero della foto attiva fuori dal MainActor, una volta per
    /// documento. Usa il proxy quando basta (ADR-015); un risultato arrivato dopo un cambio di
    /// foto viene scartato.
    func prepareOriginalPreview() {
        guard let document, originalGeneration != documentGeneration else { return }
        let generation = documentGeneration, renderer = renderer
        originalGeneration = generation
        Task {
            do {
                let image = try await Task.detached(priority: .userInitiated) {
                    try renderer.renderOriginal(document: document, maxPixelSize: 1400, allowProxy: true)
                }.value
                guard generation == documentGeneration, self.document === document else { return }
                originalPreview = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
            } catch {
                guard generation == documentGeneration else { return }
                originalGeneration = nil
                errorMessage = error.localizedDescription
            }
        }
    }
    func applyCrop(_ rect: CGRect) {
        guard let document, let base = cropBase, let result = try? renderer.cropped(document: document, preset: preset, edit: base, rect: rect) else { return }
        if abs(result.zoom - edit.zoom) < 1e-9, abs(result.panX - edit.panX) < 1e-9, abs(result.panY - edit.panY) < 1e-9 { cancelCrop(); return }
        _ = applyGeometry(result)
        cancelCrop()
    }

    func setSharpening(_ value: OutputSharpening) {
        guard canEdit, value != edit.outputSharpening else { return }
        checkpoint(); edit.outputSharpening = value
    }

    func reset() { guard canEdit else { return }; checkpoint(); edit = EditState() }
    func rotate() { guard canEdit else { return }; checkpoint(); clearCloneStrokes(); edit.quarterTurns = (edit.quarterTurns + 1) % 4 }

    /// Zoom limitato a 1…8, con `canEdit` (`applyGeometry`). Il pizzico lo chiama a ogni evento
    /// con `recordUndo: false`, dopo `beginInteraction(); checkpoint(); clearCloneStrokes()`
    /// all'inizio del gesto, e chiude con `endInteraction()`: un solo passo di cronologia, nessun
    /// debounce (ADR-008).
    @discardableResult
    func setZoom(_ value: Double, recordUndo: Bool = true) -> Bool {
        guard value.isFinite else { return false }
        var adjusted = edit
        adjusted.zoom = min(8, max(1, value))
        return applyGeometry(adjusted, recordUndo: recordUndo)
    }

    @discardableResult
    func setStraighten(_ value: Double, recordUndo: Bool = true) -> Bool {
        guard value.isFinite else { return false }
        var adjusted = edit
        adjusted.straightenDegrees = min(45, max(-45, value))
        return applyGeometry(adjusted, recordUndo: recordUndo)
    }

    @discardableResult
    private func applyGeometry(_ adjusted: EditState, recordUndo: Bool = true) -> Bool {
        guard canEdit else { return false }
        var adjusted = adjusted
        // The pan helper returns cleared stamps even if it clamps to the same
        // position. Only an actual geometry change should invalidate them.
        adjusted.cloneStrokes = edit.cloneStrokes
        guard adjusted != edit else { return false }
        if recordUndo { checkpoint() }
        adjusted.cloneStrokes = []
        edit = adjusted
        return true
    }

    func nudge(horizontal: Double, vertical: Double) {
        guard let document,
              let adjusted = try? renderer.panned(document: document, preset: preset, edit: edit,
                  translationX: horizontal, translationY: vertical) else { return }
        applyGeometry(adjusted)
    }

    func pan(from origin: EditState, translationX: Double, translationY: Double) {
        guard !isLoading, let document else { return }
        editorSignposter.emitEvent("Pan")
        if let panned = try? renderer.panned(document: document, preset: preset, edit: origin,
                                            translationX: translationX, translationY: translationY) {
            edit = panned
        }
    }

    func clearCloneStrokes() { if canEdit && !edit.cloneStrokes.isEmpty { edit.cloneStrokes = [] } }
    func addClone(source: CGPoint, target: CGPoint, radius: Double) {
        guard canEdit else { return }
        checkpoint()
        edit.cloneStrokes.append(CloneStroke(sourceX: source.x, sourceY: source.y, targetX: target.x, targetY: target.y, radius: radius))
    }

    func autoLevel() {
        guard let document, !isAutoLeveling, !isLoading else { return }
        let preset = preset, edit = edit, requestedRevision = revision
        isAutoLeveling = true
        autoLevelMessage = L10n.text("Analisi dell’orizzonte…")
        Task {
            defer { isAutoLeveling = false }
            do {
                let suggestion = try await estimateLevel(document, preset, edit)
                guard self.document === document, revision == requestedRevision, !isLoading else {
                    finishAutoLevel(L10n.text("Inquadratura cambiata: ripeti l’autolivellamento."))
                    return
                }
                guard let suggestion, suggestion.straightenDegrees.isFinite,
                      (-45...45).contains(suggestion.straightenDegrees),
                      suggestion.confidence.isFinite, suggestion.confidence >= 0.6 else {
                    finishAutoLevel(L10n.text("Orizzonte non riconosciuto con sufficiente affidabilità. Usa Livella."))
                    return
                }
                guard abs(suggestion.straightenDegrees - self.edit.straightenDegrees) >= 0.05 else {
                    finishAutoLevel(L10n.text("L’immagine risulta già livellata."))
                    return
                }
                checkpoint()
                var adjusted = self.edit
                adjusted.cloneStrokes = []
                adjusted.straightenDegrees = suggestion.straightenDegrees
                self.edit = adjusted
                finishAutoLevel(L10n.format("Livellamento applicato: %.1f°. Puoi annullare con ⌘Z.", suggestion.straightenDegrees))
            } catch {
                guard self.document === document, revision == requestedRevision else { return }
                finishAutoLevel(L10n.text("Analisi non disponibile. Usa Livella per la correzione manuale."))
            }
        }
    }

    /// Esito di Autolivella: nell'inspector e annunciato a VoiceOver (A-03).
    private func finishAutoLevel(_ message: String) {
        autoLevelMessage = message
        announce(message)
    }

    func requestPreview() {
        revision += 1
        // A single worker drains the latest state. Never debounce or cancel a
        // useful frame because the next slider event arrived while rendering.
        guard document != nil, previewTask == nil else { return }
        isRendering = true
        // Durante un trascinamento il worker parte e finisce a ogni evento: l'indicatore
        // compare solo se il rendering dura davvero, senza ritardare i fotogrammi.
        let progress = Task {
            try? await Task.sleep(for: .milliseconds(200))
            if !Task.isCancelled, isRendering, !showsRenderProgress { showsRenderProgress = true }
        }
        previewTask = Task {
            defer {
                previewTask = nil; isRendering = false; progress.cancel()
                if showsRenderProgress { showsRenderProgress = false }
            }
            // Cancellato solo alla chiusura del progetto (`cancelBackgroundWork`), mai per un fotogramma.
            while !Task.isCancelled, let document = self.document {
                let requestedRevision = revision
                let preset = self.preset, edit = self.edit, renderer = renderer
                let maxPixelSize: Int? = fullResolutionPreview ? nil : 1400
                do {
                    let image = try await Task.detached(priority: .userInitiated) { () throws -> CGImage in
                        let interval = editorSignposter.beginInterval("Rendering")
                        defer { editorSignposter.endInterval("Rendering", interval) }
                        return try renderer.render(document: document, preset: preset, edit: edit, maxPixelSize: maxPixelSize, allowProxy: true)
                    }.value
                    // Intermediate edits are useful during a continuous gesture;
                    // a frame from a different document or preset is never shown.
                    if self.document === document, self.preset == preset {
                        preview = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
                        lastFrame = Frame(image: image, revision: requestedRevision, document: document)
                        editorSignposter.emitEvent("Fotogramma")
                    }
                } catch {
                    if revision == requestedRevision { errorMessage = error.localizedDescription }
                }
                if revision == requestedRevision { break }
            }
            // La miniatura della pellicola segue l'ultimo fotogramma, ma solo a gesto concluso.
            refreshThumbnail()
        }
    }

    // MARK: - Miniatura della foto attiva (#11)

    /// Ultimo fotogramma mostrato, con la revisione e il documento che lo hanno prodotto.
    private struct Frame {
        let image: CGImage
        let revision: Int
        let document: ImageDocument
    }
    private var lastFrame: Frame?
    /// Vero durante un gesto continuo (trascinamento, pizzico, slider). Non pubblicato:
    /// la miniatura e la pellicola non cambiano a ogni evento, solo alla fine del gesto.
    private(set) var isInteracting = false

    func beginInteraction() {
        if !isInteracting { interactionStart = Snapshot(edit: edit, preset: preset) }
        isInteracting = true
    }

    func endInteraction() {
        guard isInteracting else { return }
        isInteracting = false
        // Il pan in corso non segnala nulla: solo il risultato del gesto, se diverso dall'inizio.
        if let start = interactionStart, start != Snapshot(edit: edit, preset: preset) { persistentStateDidChange() }
        interactionStart = nil
        // Se il worker sta ancora renderizzando, la miniatura arriva con l'ultimo fotogramma.
        if previewTask == nil { refreshThumbnail() }
    }

    /// Riduce l'ultimo fotogramma fuori dal MainActor e lo assegna alla foto attiva solo se
    /// nel frattempo non sono arrivate altre modifiche (ADR-014: nessun rendering aggiuntivo).
    private func refreshThumbnail() {
        guard !isInteracting, let frame = lastFrame, frame.revision == revision, frame.document === document,
              let itemID = selectedItemID else { return }
        let image = frame.image, requestedRevision = revision
        Task {
            let (thumbnail, encoded) = await Task.detached(priority: .utility) { () -> (CGImage?, Data?) in
                let thumbnail = PhotoImport.thumbnail(from: image)
                return (thumbnail, thumbnail.flatMap(ProjectThumbnail.encode))
            }.value
            guard let thumbnail, !isInteracting, revision == requestedRevision, selectedItemID == itemID,
                  let index = selectedIndex else { return }
            // Una sola assegnazione: `items` si pubblica una volta (ADR-016).
            var item = items[index]
            item.thumbnail = NSImage(thumbnail: thumbnail)
            item.thumbnailJPEG = encoded
            items[index] = item
            editorSignposter.emitEvent("Miniatura")
        }
    }

    func export() {
        showExportPanel()
    }

    private func showExportPanel(afterSuccess: (() -> Void)? = nil) {
        guard document != nil, !isExporting, !isLoading else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = png ? [.png] : [.jpeg]
        let name = sourceURL?.deletingPathExtension().lastPathComponent ?? L10n.text("Immagine")
        panel.nameFieldStringValue = "\(name)-\(preset.id).\(png ? "png" : "jpg")"
        panel.prompt = L10n.text("Esporta")
        present(panel) { [weak self] response in
            if response == .OK, let url = panel.url { self?.export(to: url, afterSuccess: afterSuccess) }
        }
    }

    func export(to url: URL, afterSuccess: (() -> Void)? = nil) {
        guard let document, !isExporting, !isLoading else { return }
        if protectedOriginals.contains(ExportPlan.fileKey(url)) {
            errorMessage = L10n.text("Scegli un nome diverso: l’originale deve restare intatto.")
            return
        }
        let preset = preset, edit = edit, renderer = renderer, itemID = selectedItemID
        let format: ExportFormat = png ? .png : .jpeg(quality: jpegQuality)
        let generation = restoreGeneration
        isExporting = true
        Task {
            do {
                try await Task.detached(priority: .userInitiated) {
                    try renderer.export(document: document, preset: preset, edit: edit, format: format, to: url)
                }.value
                // Dopo Ripristina il file esportato resta valido, ma lo stato di prima non si
                // assegna al progetto ripristinato e non lo segna come modificato.
                let current = generation == restoreGeneration
                if current, let itemID {
                    markExported(itemID, Snapshot(edit: edit, preset: preset))
                } else if current, self.document === document {
                    preservedSnapshot = Snapshot(edit: edit, preset: preset)
                    exportedSnapshot = preservedSnapshot
                    persistentStateDidChange()
                }
                status = L10n.format("Esportato %@ · %@", url.lastPathComponent, preset.sizeDescription)
                announce(status)
                isExporting = false
                afterSuccess?()
            } catch { errorMessage = error.localizedDescription }
            isExporting = false
        }
    }

    // MARK: - Esporta tutto (F-13)

    /// Originali di questo progetto e di tutti gli altri progetti aperti (#37), più la foto
    /// aperta: non si sovrascrivono mai.
    private var originalURLs: [URL] {
        items.map(\.url) + [sourceURL].compactMap { $0 } + (otherProjectOriginals?() ?? [])
    }

    private var protectedOriginals: Set<String> { Set(originalURLs.map(ExportPlan.fileKey)) }

    private func markExported(_ id: PhotoItem.ID, _ snapshot: Snapshot) {
        if id == selectedItemID {
            preservedSnapshot = snapshot
            exportedSnapshot = snapshot
        } else if let index = items.firstIndex(where: { $0.id == id }) {
            items[index].preservedSnapshot = snapshot
            items[index].exportedSnapshot = snapshot
        } else {
            return
        }
        persistentStateDidChange()
    }

    /// La foto si può leggere per l'export: disponibile, oppure attiva con il documento in
    /// memoria anche dopo l'espulsione (F-16).
    private func isExportable(_ item: PhotoItem) -> Bool {
        item.availability.isAvailable || (item.id == selectedItemID && document != nil)
    }

    /// Disabilitato anche quando tutte le foto sono "Non mi piace" (#16) o non disponibili (F-16).
    var canExportAll: Bool {
        !isExporting && !isLoading && !isImporting && items.contains { $0.rating != .rejected && isExportable($0) }
    }

    func exportAll() { chooseExportFolder() }

    private func chooseExportFolder(afterSuccess: (() -> Void)? = nil) {
        guard canExportAll else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = L10n.text("Esporta qui")
        let plan = ExportPlan.included(allExportRequests)
        panel.message = L10n.format("Esporta %d foto, ciascuna con il proprio formato social.", plan.requests.count)
        if plan.skipped > 0 { panel.message += " " + L10n.format("%d foto “Non mi piace” saltate.", plan.skipped) }
        if plan.unavailable > 0 { panel.message += " " + L10n.format("%d foto non disponibili saltate.", plan.unavailable) }
        present(panel) { [weak self] response in
            if response == .OK, let url = panel.url { self?.exportAll(to: url, afterSuccess: afterSuccess) }
        }
    }

    private var allExportRequests: [ExportPlan.Request] {
        items.map { item in
            ExportPlan.Request(itemID: item.id, source: item.url,
                               preset: item.id == selectedItemID ? preset : item.preset, rating: item.rating,
                               available: isExportable(item))
        }
    }

    /// Esporta tutto salta le foto "Non mi piace" (#16).
    private var exportRequests: [ExportPlan.Request] { ExportPlan.included(allExportRequests).requests }

    private var exportExtension: String { png ? "png" : "jpg" }

    /// Esporta tutte le foto nella cartella. Senza `resolution`, se esistono già file
    /// con gli stessi nomi chiede una sola volta se sostituirli o mantenerli entrambi.
    func exportAll(to folder: URL, resolution: ExportConflictResolution? = nil, afterSuccess: (() -> Void)? = nil) {
        guard canExportAll else { return }
        let fileExists = { (url: URL) in FileManager.default.fileExists(atPath: url.path) }
        if resolution == nil {
            let conflicts = ExportPlan.conflictCount(for: exportRequests, in: folder, fileExtension: exportExtension,
                                                     protected: protectedOriginals, fileExists: fileExists)
            if conflicts > 0 {
                pendingExportAll = PendingExportAll(folder: folder, conflictCount: conflicts, afterSuccess: afterSuccess)
                showExportConflicts = true
                return
            }
        }
        stashActive()
        let entries = ExportPlan.destinations(for: exportRequests, in: folder, fileExtension: exportExtension,
                                              resolution: resolution ?? .keepBoth, protected: protectedOriginals,
                                              fileExists: fileExists)
        // Lo stato di ogni foto si fissa ora: modifiche successive non entrano in queste copie.
        let jobs: [(entry: ExportPlan.Entry, item: PhotoItem, document: ImageDocument?)] = entries.compactMap { entry in
            guard let item = items.first(where: { $0.id == entry.itemID }) else { return nil }
            return (entry: entry, item: item, document: item.id == selectedItemID ? document : nil)
        }
        let plan = ExportPlan.included(allExportRequests)
        let skipped = plan.skipped
        let originals = originalURLs
        let format: ExportFormat = png ? .png : .jpeg(quality: jpegQuality)
        let renderer = renderer
        let generation = restoreGeneration
        isExporting = true
        Task {
            var failures: [String] = []
            var exported = 0, unavailable = plan.unavailable
            for (index, job) in jobs.enumerated() {
                status = L10n.format("Esportazione %d di %d…", index + 1, jobs.count)
                let source = job.item.url, edit = job.item.edit, preset = job.item.preset
                let destination = job.entry.destination, loaded = job.document, origin = job.item.origin
                do {
                    try await Task.detached(priority: .userInitiated) {
                        // Anche un hard link a un altro originale del set va protetto.
                        if FileManager.default.fileExists(atPath: destination.path) {
                            let target = try? destination.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier as? NSObject
                            for original in originals {
                                let id = try? original.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier as? NSObject
                                if let target, let id, target == id { throw SocialCoreError.wouldOverwriteOriginal }
                            }
                        }
                        let access = source.startAccessingSecurityScopedResource()
                        defer { if access { source.stopAccessingSecurityScopedResource() } }
                        if loaded == nil, let reason = Self.missingReason(source, origin: origin) {
                            throw UnavailableOriginal(availability: reason)
                        }
                        let document = try loaded ?? ImageDocument(url: source)
                        try renderer.export(document: document, preset: preset, edit: edit, format: format, to: destination)
                    }.value
                    // Dopo Ripristina le copie restano valide ma non segnano il progetto ripristinato.
                    if generation == restoreGeneration { markExported(job.item.id, Snapshot(edit: edit, preset: preset)) }
                    exported += 1
                } catch let error as UnavailableOriginal {
                    // Volume espulso durante l'export: la foto resta protetta, non è un errore.
                    if generation == restoreGeneration, let index = items.firstIndex(where: { $0.id == job.item.id }) {
                        items[index].availability = error.availability
                    }
                    unavailable += 1
                } catch {
                    failures.append(source.lastPathComponent + ": " + error.localizedDescription)
                }
            }
            isExporting = false
            status = L10n.format("Esportate %d foto su %d in %@", exported, jobs.count, folder.lastPathComponent)
            if skipped > 0 { status += " · " + L10n.format("%d foto “Non mi piace” saltate.", skipped) }
            if unavailable > 0 { status += " · " + L10n.format("%d foto non disponibili saltate.", unavailable) }
            announce(status)
            if failures.isEmpty {
                afterSuccess?()
            } else {
                errorMessage = L10n.format("%d foto non esportate:", failures.count) + "\n" + failures.joined(separator: "\n")
            }
        }
    }

    func resolveExportConflicts(_ resolution: ExportConflictResolution) {
        showExportConflicts = false
        guard let pending = pendingExportAll else { return }
        pendingExportAll = nil
        exportAll(to: pending.folder, resolution: resolution, afterSuccess: pending.afterSuccess)
    }

    func cancelExportAll() {
        showExportConflicts = false
        pendingExportAll = nil
    }
}

/// Originale non raggiungibile durante Esporta tutto (F-16).
private struct UnavailableOriginal: Error {
    let availability: PhotoAvailability
}
