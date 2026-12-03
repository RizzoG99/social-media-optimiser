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
    var title: String
    var subtitle: String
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
    var showReplacementConfirmation: Bool
    /// Foto modificate non disponibili, citate dalla conferma di sostituzione (F-16).
    var unavailableProtectedCount: Int
    /// "Esporta e apri…" ha foto protette leggibili da esportare (F-16).
    var canExportBeforeReplacing: Bool
    var showRemovalConfirmation: Bool
    var showExportConflicts: Bool
    var exportConflictCount: Int
    /// Valutazione della foto attiva per gli interruttori della toolbar (#16).
    var rating: PhotoRating?
    var canRate: Bool

    @MainActor init(_ model: EditorModel) {
        title = model.windowTitle
        subtitle = model.preset.windowSubtitle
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
        showReplacementConfirmation = model.showReplacementConfirmation
        unavailableProtectedCount = model.unavailableProtectedCount
        canExportBeforeReplacing = model.canExportBeforeReplacing
        showRemovalConfirmation = model.showRemovalConfirmation
        showExportConflicts = model.showExportConflicts
        exportConflictCount = model.pendingExportAll?.conflictCount ?? 0
        rating = model.selectedRating
        canRate = model.canRate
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

/// Celle della pellicola. La miniatura si confronta per identità: cambia solo quando il
/// model ne assegna una nuova, a gesto concluso.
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

        static func == (lhs: Cell, rhs: Cell) -> Bool {
            lhs.id == rhs.id && lhs.url == rhs.url && lhs.thumbnail === rhs.thumbnail &&
                lhs.status == rhs.status && lhs.rating == rhs.rating && lhs.availability == rhs.availability &&
                lhs.aspect == rhs.aspect
        }
    }
    /// Solo le foto che il filtro lascia visibili (#16).
    var cells: [Cell]
    var selectedID: PhotoItem.ID?
    var isExporting: Bool
    var filter: FilmstripFilter
    var canRate: Bool

    @MainActor init(_ model: EditorModel) {
        cells = model.visibleItems.map { item in
            // Il formato della foto attiva vive nell'editor, non ancora nell'item.
            let preset = item.id == model.selectedItemID ? model.preset : item.preset
            return Cell(id: item.id, url: item.url, thumbnail: item.thumbnail, status: model.photoStatus(of: item),
                        rating: item.rating, availability: item.availability, aspect: CGFloat(preset.width) / CGFloat(preset.height))
        }
        selectedID = model.selectedItemID
        isExporting = model.isExporting
        filter = model.filmstripFilter
        canRate = model.canRate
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

    func cancelCrop() {
        cropping = false
        model.cancelCrop()
        viewState.tool = .composition
    }

    func applyCrop() {
        model.applyCrop(bottomOriginCropRect)
        cropping = false
        viewState.tool = .composition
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
