import SwiftUI
import Combine
import SocialCore

/// Porzione del model letta da una vista (ADR-016). `EditorModel` ha un solo
/// `objectWillChange`: chi lo osserva direttamente si ricalcola a ogni evento di
/// trascinamento, fotogramma e miniatura. Una porzione ricalcola i propri valori al giro
/// successivo del run loop e pubblica solo se sono cambiati. Solo il canvas osserva il model
/// direttamente, perché deve seguire ogni modifica.
@MainActor
final class ModelSlice<Values: Equatable>: ObservableObject {
    @Published private(set) var values: Values
    private var observation: AnyCancellable?

    init(model: EditorModel, read: @escaping @MainActor (EditorModel) -> Values) {
        values = read(model)
        // `objectWillChange` precede la modifica: la lettura avviene al giro successivo.
        observation = model.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak model] _ in
                MainActor.assumeIsolated {
                    guard let self, let model else { return }
                    let current = read(model)
                    if current != self.values { self.values = current }
                }
            }
    }
}

/// Ciò che decide finestra, toolbar, sidebar e dialoghi. Nessun valore cambia durante un
/// trascinamento: la radice non ricostruisce toolbar e layout della finestra a ogni evento.
struct ShellValues: Equatable {
    var presetID: String
    var platform: Platform
    var hasDocument: Bool
    var isLoading: Bool
    var isExporting: Bool
    var hasItems: Bool
    var errorMessage: String?
    var showImportChoice: Bool
    /// Foglio d'import da un disco esterno con la spunta di copia (F-17).
    var showExternalImport: Bool
    var copyBeforeImport: Bool
    var showRemovalConfirmation: Bool
    var showExportConflicts: Bool
    var exportConflictCount: Int
    /// Valutazione della foto attiva per gli interruttori della toolbar (#16).
    var rating: PhotoRating?
    var canRate: Bool
    /// Domanda "Usa questo file?" di Individua… (#39) e nome del file scelto.
    var showLocateConfirmation: Bool
    var locateFileName: String?

    @MainActor init(_ model: EditorModel) {
        presetID = model.preset.id
        platform = model.preset.platform
        hasDocument = model.document != nil
        isLoading = model.isLoading
        isExporting = model.isExporting
        hasItems = !model.items.isEmpty
        errorMessage = model.errorMessage
        showImportChoice = model.showImportChoice
        showExternalImport = model.showExternalImport
        copyBeforeImport = model.copyBeforeImport
        showRemovalConfirmation = model.showRemovalConfirmation
        showExportConflicts = model.showExportConflicts
        exportConflictCount = model.pendingExportAll?.conflictCount ?? 0
        rating = model.selectedRating
        canRate = model.canRate
        showLocateConfirmation = model.showLocateConfirmation
        locateFileName = model.pendingLocate?.url.lastPathComponent
    }

    var editingDisabled: Bool { !hasDocument || isLoading }
}

/// Valori dell'inspector. Il pan non ne cambia nessuno; zoom e livellamento sì, perché
/// i rispettivi controlli devono seguire il valore.
struct InspectorValues: Equatable {
    var preset: Preset
    var zoom: Double
    var straighten: Double
    var sharpening: OutputSharpening
    var cloneStrokeCount: Int
    var gridStyle: CompositionGrid
    var gridOpacity: Double
    var showDestinationGuides: Bool
    var png: Bool
    var jpegQuality: Double
    var isAutoLeveling: Bool
    var autoLevelMessage: String?
    var hasCropPreview: Bool
    var hasDocument: Bool
    var isLoading: Bool

    @MainActor init(_ model: EditorModel) {
        preset = model.preset
        zoom = model.edit.zoom
        straighten = model.edit.straightenDegrees
        sharpening = model.edit.outputSharpening
        cloneStrokeCount = model.edit.cloneStrokes.count
        gridStyle = model.gridStyle
        gridOpacity = model.gridOpacity
        showDestinationGuides = model.showDestinationGuides
        png = model.png
        jpegQuality = model.jpegQuality
        isAutoLeveling = model.isAutoLeveling
        autoLevelMessage = model.autoLevelMessage
        hasCropPreview = model.cropPreview != nil
        hasDocument = model.document != nil
        isLoading = model.isLoading
    }

    var editingDisabled: Bool { !hasDocument || isLoading }
}

/// Lettura completa della pellicola: tutte le celle visibili in un passaggio. La vista non la
/// usa a ogni evento (`FilmstripStore`, #47); resta il riferimento di ciò che ogni cella mostra.
/// La miniatura si confronta per identità: cambia solo quando il model ne assegna una nuova, a
/// gesto concluso.
struct FilmstripValues: Equatable {
    struct Cell: Equatable, Identifiable {
        let id: PhotoItem.ID
        let url: URL
        let thumbnail: NSImage?
        let status: PhotoStatus
        let rating: PhotoRating
        /// Originale raggiungibile o no (F-16).
        let availability: PhotoAvailability
        /// Larghezza su altezza del formato della foto: decide la larghezza della cella
        /// prima e dopo l'arrivo della miniatura.
        let aspect: CGFloat
        /// Foto attiva: bordo d'accento e anello di focus.
        let selected: Bool
        /// Voci di valutazione del menu contestuale: la foto attiva non si valuta mentre si apre
        /// (`EditorModel.canRate`).
        let canRate: Bool
        /// Individua… e Rimuovi dal progetto sono disattivati durante un'esportazione.
        let isExporting: Bool
        /// Filtro scelto, mostrato dal selettore Mostra del menu contestuale.
        let filter: FilmstripFilter

        /// Valori dell'editor comuni a tutte le celle, letti una volta per passaggio.
        struct Context {
            let selectedID: PhotoItem.ID?
            let preset: Preset
            let canRate: Bool
            let isExporting: Bool
            let filter: FilmstripFilter

            @MainActor init(_ model: EditorModel) {
                selectedID = model.selectedItemID
                preset = model.preset
                canRate = model.canRate
                isExporting = model.isExporting
                filter = model.filmstripFilter
            }
        }

        @MainActor init(_ item: PhotoItem, model: EditorModel) {
            self.init(item, context: Context(model), model: model)
        }

        @MainActor init(_ item: PhotoItem, context: Context, model: EditorModel) {
            let selected = item.id == context.selectedID
            // Il formato della foto attiva vive nell'editor, non ancora nell'item.
            let preset = selected ? context.preset : item.preset
            id = item.id
            url = item.url
            thumbnail = item.thumbnail
            status = model.photoStatus(of: item)
            rating = item.rating
            availability = item.availability
            aspect = CGFloat(preset.width) / CGFloat(preset.height)
            self.selected = selected
            canRate = !selected || context.canRate
            isExporting = context.isExporting
            filter = context.filter
        }

        /// Cella di una foto appena tolta dal progetto, chiesta da una vista che non si è ancora
        /// aggiornata: segnaposto senza azioni.
        init(removed id: PhotoItem.ID) {
            self.id = id
            url = URL(fileURLWithPath: "/")
            thumbnail = nil
            status = .unedited
            rating = .none
            availability = .available
            aspect = 1
            selected = false
            canRate = false
            isExporting = true
            filter = .all
        }

        static func == (lhs: Cell, rhs: Cell) -> Bool {
            lhs.id == rhs.id && lhs.url == rhs.url && lhs.thumbnail === rhs.thumbnail &&
                lhs.status == rhs.status && lhs.rating == rhs.rating && lhs.availability == rhs.availability &&
                lhs.aspect == rhs.aspect && lhs.selected == rhs.selected && lhs.canRate == rhs.canRate &&
                lhs.isExporting == rhs.isExporting && lhs.filter == rhs.filter
        }
    }
    /// Solo le foto che il filtro lascia visibili (#16).
    var cells: [Cell]
    var selectedID: PhotoItem.ID?
    var isExporting: Bool
    var filter: FilmstripFilter
    var canRate: Bool

    @MainActor init(_ model: EditorModel) {
        let context = Cell.Context(model)
        cells = model.visibleItems.map { Cell($0, context: context, model: model) }
        selectedID = model.selectedItemID
        isExporting = model.isExporting
        filter = model.filmstripFilter
        canRate = model.canRate
    }
}

/// Valori di una cella della pellicola, osservati solo dalla sua vista (#47).
@MainActor
final class FilmstripCellState: ObservableObject {
    @Published private(set) var values: FilmstripValues.Cell

    init(_ values: FilmstripValues.Cell) { self.values = values }

    func update(_ new: FilmstripValues.Cell) {
        if new != values { values = new }
    }
}

/// Pellicola osservata cella per cella (#47, ADR-016). Come `ModelSlice` legge il model al giro
/// successivo del run loop, ma a ogni evento rilegge solo la foto attiva (e quella lasciata, se
/// è cambiata): le altre celle dipendono solo dall'elenco `items`, dal filtro e
/// dall'esportazione, e si rileggono tutte solo quando uno di questi cambia. Ogni cella pubblica
/// solo se i suoi valori cambiano; l'elenco delle foto visibili pubblica solo quando cambia,
/// quindi trascinare, cambiare foto o valutare non ricalcolano il corpo della pellicola.
@MainActor
final class FilmstripStore: ObservableObject {
    /// Foto che il filtro lascia visibili, nell'ordine del set.
    @Published private(set) var ids: [PhotoItem.ID] = []
    /// Foto attiva, segnalata a ogni cambio: la pellicola scorre fino alla cella senza che il
    /// suo corpo dipenda dalla selezione.
    let selection = PassthroughSubject<PhotoItem.ID?, Never>()
    private(set) var selectedID: PhotoItem.ID?
    /// Chiamata dal clic su una cella: la pellicola prende il focus.
    var requestFocus: () -> Void = {}

    private weak var model: EditorModel?
    /// Stato di ogni foto del set, anche di quelle nascoste dal filtro (create alla prima
    /// apparizione), per identificativo e nell'ordine di `items`.
    private var states: [PhotoItem.ID: FilmstripCellState] = [:]
    private var order: [PhotoItem.ID] = []
    private var slots: [FilmstripCellState?] = []
    /// Posizione di ogni foto in `items` all'ultima lettura completa.
    private var indices: [PhotoItem.ID: Int] = [:]
    private var itemsChanged = true
    /// Filtro della pellicola: il selettore Mostra del menu della pellicola lo segue.
    @Published private(set) var filter = FilmstripFilter.all
    private var readFilter: FilmstripFilter?
    private var isExporting: Bool?
    private var observations: [AnyCancellable] = []
    /// Numero di letture complete (tutte le celle), per i test e le misure.
    private(set) var fullReads = 0

    init(model: EditorModel) {
        self.model = model
        update()
        observations = [
            // `$items` precede la modifica come `objectWillChange`: la lettura del giro
            // successivo vede il nuovo elenco.
            model.$items.dropFirst().sink { [weak self] _ in
                MainActor.assumeIsolated { self?.itemsChanged = true }
            },
            model.objectWillChange
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in MainActor.assumeIsolated { self?.update() } },
        ]
    }

    /// Stato della cella di una foto visibile. Esiste sempre per gli identificativi di `ids`.
    func cell(_ id: PhotoItem.ID) -> FilmstripCellState {
        if let state = states[id] { return state }
        // Solo per sicurezza: `ids` si pubblica dopo aver creato gli stati.
        let state = FilmstripCellState(model.flatMap { model in
            model.items.first { $0.id == id }.map { FilmstripValues.Cell($0, model: model) }
        } ?? FilmstripValues.Cell(removed: id))
        states[id] = state
        if let index = indices[id], order.indices.contains(index), order[index] == id { slots[index] = state }
        return state
    }

    func update() {
        guard let model else { return }
        let selected = model.selectedItemID
        if itemsChanged || model.filmstripFilter != readFilter || model.isExporting != isExporting {
            readAll(model)
        } else {
            // Solo la foto attiva dipende dall'editor (modifica, formato, `canRate`); cambiando
            // foto anche quella lasciata perde il bordo.
            refresh(selected, model: model)
            if selected != selectedID { refresh(selectedID, model: model) }
        }
        if selected != selectedID {
            selectedID = selected
            selection.send(selected)
        }
    }

    private func readAll(_ model: EditorModel) {
        fullReads += 1
        itemsChanged = false
        readFilter = model.filmstripFilter
        if filter != model.filmstripFilter { filter = model.filmstripFilter }
        isExporting = model.isExporting
        let items = model.items
        // Valutazioni, miniature e stati cambiano più spesso dell'elenco: senza foto aggiunte,
        // tolte o spostate posizioni e stati restano quelli già calcolati.
        if !items.elementsEqual(order, by: { $0.id == $1 }) {
            order = items.map(\.id)
            indices = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
            slots = order.map { states[$0] }
            states = Dictionary(zip(order, slots).compactMap { id, state in state.map { (id, $0) } },
                                uniquingKeysWith: { first, _ in first })
        }
        let context = FilmstripValues.Cell.Context(model)
        let filter = model.filmstripFilter
        var visible: [PhotoItem.ID] = []
        visible.reserveCapacity(items.count)
        for index in items.indices where filter.includes(items[index].rating) {
            let values = FilmstripValues.Cell(items[index], context: context, model: model)
            visible.append(values.id)
            if let state = slots[index] {
                state.update(values)
            } else {
                let state = FilmstripCellState(values)
                slots[index] = state
                states[values.id] = state
            }
        }
        if visible != ids { ids = visible }
    }

    private func refresh(_ id: PhotoItem.ID?, model: EditorModel) {
        guard let id, let index = indices[id], let state = slots[index] else { return }
        let items = model.items
        guard items.indices.contains(index), items[index].id == id else { return }
        state.update(FilmstripValues.Cell(items[index], model: model))
    }
}

/// Barra di stato: testo breve e indicatore di attività.
struct StatusValues: Equatable {
    var status: String
    var busy: Bool
    var position: String?
    var hasDocument: Bool
    /// Pixel dell'originale con l'orientamento applicato, per Mostra originale (#15).
    var originalSize: String?
    /// Copia all'import in corso (F-17): la barra offre Interrompi copia.
    var isCopying: Bool

    @MainActor init(_ model: EditorModel) {
        status = model.status
        busy = model.isLoading || model.isImporting || model.isExporting || model.showsRenderProgress
        if model.items.count > 1, let index = model.selectedIndex {
            position = L10n.format("Foto %d di %d", index + 1, model.items.count)
        } else {
            position = nil
        }
        hasDocument = model.document != nil
        originalSize = model.document.map { "\($0.pixelWidth) × \($0.pixelHeight) px" }
        isCopying = model.isCopying
    }
}

/// Selezione del ritaglio in corso, osservata solo dal rettangolo sopra il canvas: cambia a
/// ogni movimento di una maniglia.
@MainActor
final class CropSelectionState: ObservableObject {
    /// Rettangolo normalizzato con origine in alto a sinistra.
    @Published var rect = CGRect(x: 0, y: 0, width: 1, height: 1)
}

/// Stato di presentazione condiviso da canvas e inspector (ritaglio e timbro clone).
/// La radice lo possiede senza osservarlo; non entra in `EditState`, cronologia o export.
@MainActor
final class EditorToolState: ObservableObject {
    let model: EditorModel
    let viewState: EditorViewState
    let crop = CropSelectionState()
    @Published var cropping = false
    @Published var cloneMode = false
    @Published var cloneSource: CGPoint?
    @Published var cloneRadius = 0.035
    @Published var cloneTarget = CGPoint(x: 0.5, y: 0.5)
    /// Un campo di testo dell'inspector ha il focus: Invio, Esc e ⌘⌫ restano al campo (confermano
    /// il valore, cancellano il testo) e non agiscono su ritaglio o pellicola, dal menu o dai pulsanti.
    @Published private(set) var editingText = false
    /// Campi con il focus: passando da un campo all'altro il nuovo può segnalarsi prima che il
    /// vecchio lo perda, quindi non basta l'ultimo valore ricevuto.
    private var focusedFields: Set<UUID> = []

    init(model: EditorModel, viewState: EditorViewState) {
        self.model = model
        self.viewState = viewState
    }

    var bottomOriginCropRect: CGRect {
        let rect = crop.rect
        return CGRect(x: rect.minX, y: 1 - rect.maxY, width: rect.width, height: rect.height)
    }

    func resetView() {
        editorSignposter.emitEvent("Reset vista")
        viewState.resetView()
        if cropping { cropping = false }
        model.cancelCrop()
    }

    func startCropMode(keeping target: EditState? = nil) {
        resetView()
        if cloneMode { cloneMode = false }
        model.beginCrop(keeping: target)
        let selection = model.cropSelection
        crop.rect = CGRect(x: selection.minX, y: 1 - selection.maxY, width: selection.width, height: selection.height)
        cropping = true
    }

    // Invio ed Esc arrivano dal menu Immagine e, con l'inspector aperto, anche dai suoi pulsanti
    // predefiniti (H-01): fuori dal ritaglio non fanno nulla, e il ritaglio si applica una volta.
    func cancelCrop() {
        guard cropping else { return }
        cropping = false
        model.cancelCrop()
        viewState.tool = .composition
    }

    func applyCrop() {
        guard cropping else { return }
        model.applyCrop(bottomOriginCropRect)
        cropping = false
        viewState.tool = .composition
    }

    /// Focus di un campo di testo dell'inspector; assegna solo valori diversi (i menu osservano).
    func setTextFocus(_ focused: Bool, field: UUID) {
        if focused { focusedFields.insert(field) } else { focusedFields.remove(field) }
        let editing = !focusedFields.isEmpty
        if editingText != editing { editingText = editing }
    }

    /// Strumento clone dal menu Immagine (H-01): attivarlo porta allo strumento Strumenti, perché
    /// cambiando strumento il canvas spegne il clone.
    func setCloneMode(_ enabled: Bool) {
        if enabled && viewState.tool != .tools { viewState.tool = .tools }
        if cloneMode != enabled { cloneMode = enabled }
    }

    /// Cambia sorgente: il prossimo clic (o Spazio) sceglie una nuova sorgente.
    func clearCloneSource() { if cloneSource != nil { cloneSource = nil } }

    /// Elimina timbri: un passo di cronologia, come il pulsante dell'inspector.
    func deleteCloneStrokes() {
        guard model.canEdit, !model.edit.cloneStrokes.isEmpty else { return }
        model.checkpoint(); model.clearCloneStrokes()
    }

    /// Ritaglio da tastiera e VoiceOver (A-02): ingrandisce o riduce la selezione attorno al
    /// centro, entro il contesto e il lato minimo.
    func resizeCrop(by delta: Double) {
        guard cropping, !model.isLoading else { return }
        crop.rect = CropSelectionGeometry.resized(crop.rect, by: delta, minimum: model.minimumCropSide)
    }

    func move(horizontal: Double, vertical: Double) {
        guard !model.isLoading else { return }
        if cropping {
            // Nel ritaglio frecce e azioni accessibili spostano la selezione (#14).
            crop.rect = CropSelectionGeometry.moved(crop.rect, dx: horizontal, dy: -vertical)
        } else if cloneMode {
            cloneTarget = CGPoint(x: min(1, max(0, cloneTarget.x + horizontal)), y: min(1, max(0, cloneTarget.y + vertical)))
        } else {
            model.nudge(horizontal: horizontal, vertical: vertical)
        }
    }

    func applyCloneAtTarget() {
        guard !model.isLoading else { return }
        if let source = cloneSource {
            model.addClone(source: source, target: cloneTarget, radius: cloneRadius)
        } else {
            cloneSource = cloneTarget
        }
    }
}

extension EditorModel {
    /// Binding a una proprietà del model per viste che non lo osservano direttamente:
    /// la vista si aggiorna tramite la propria porzione.
    func binding<Value>(_ keyPath: ReferenceWritableKeyPath<EditorModel, Value>) -> Binding<Value> {
        Binding(get: { self[keyPath: keyPath] }, set: { self[keyPath: keyPath] = $0 })
    }
}
