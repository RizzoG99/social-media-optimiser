import SwiftUI
import SocialCore

/// Strumento attivo dell'editor, scelto dal selettore in toolbar o dal menu Immagine.
enum EditorTool: Int, CaseIterable, Identifiable {
    case composition, crop, tools
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .composition: return L10n.text("Inquadratura")
        case .crop: return L10n.text("Ritaglia")
        case .tools: return L10n.text("Strumenti")
        }
    }
}

/// Colore dietro la foto nel canvas. Solo presentazione: non entra mai nell'export.
/// Vista › Sfondo e il menu contestuale del canvas scrivono la stessa preferenza; i valori
/// grezzi sono quelli già salvati dalle versioni precedenti e non vanno rinominati.
enum CanvasBackground: String, CaseIterable, Identifiable {
    case white, gray, black
    static let storageKey = "canvasBackground"
    static let standard = CanvasBackground.gray
    var id: String { rawValue }
    var title: String {
        switch self {
        case .white: return L10n.text("Bianco")
        case .gray: return L10n.text("Grigio")
        case .black: return L10n.text("Nero")
        }
    }
    var color: Color {
        switch self {
        case .white: return .white
        case .gray: return Color(white: 0.45)
        case .black: return .black
        }
    }
}

/// Selettore dello sfondo, uguale nella barra dei menu e nel menu contestuale del canvas.
struct CanvasBackgroundPicker: View {
    @AppStorage(CanvasBackground.storageKey) private var background = CanvasBackground.standard

    var body: some View {
        Picker("Sfondo", selection: $background) {
            ForEach(CanvasBackground.allCases) { option in Text(option.title).tag(option) }
        }
    }
}

/// Stato di presentazione condiviso tra finestra e barra dei menu.
/// Non fa parte di `EditState`: non entra in cronologia, snapshot o export.
@MainActor
final class EditorViewState: ObservableObject {
    /// Cambiare strumento chiude Mostra originale: toolbar e menu passano entrambi da qui.
    @Published var tool: EditorTool = .composition { didSet { if tool != oldValue { closeOriginal() } } }
    /// Mostra originale (#15): il canvas mostra la foto intera nel suo rapporto d'aspetto,
    /// senza modifiche, e le modifiche sono sospese. Si chiude cambiando foto, strumento o
    /// formato.
    @Published var showsOriginal = false
    /// `true` quando la vista usa una scala esplicita invece di Adatta.
    @Published var viewAt100 = false
    @Published var viewScale = 1.0
    @Published var fittedViewScale = 1.0
    @Published var inspectorVisible = true
    /// Scostamento della vista al 100%, osservato solo dal canvas (ADR-016): Spazio +
    /// trascinamento lo cambia a ogni evento, e finestra e menu osservano questo stato.
    let offset = ViewOffset()
    var viewOffset: CGSize {
        get { offset.value }
        set { if offset.value != newValue { offset.value = newValue } }
    }

    /// Scale della vista rispetto ai pixel esportati, come i livelli di Anteprima.
    static let zoomSteps: [Double] = [0.1, 0.25, 0.5, 0.75, 1, 1.5, 2, 3, 4]

    var currentScale: Double { viewAt100 ? viewScale : fittedViewScale }
    /// La griglia di composizione serve a scegliere il ritaglio: compare solo in Ritaglia,
    /// dentro la selezione (#13). Tipo e opacità restano memorizzati negli altri strumenti.
    func showsCompositionGrid(_ style: CompositionGrid) -> Bool { tool == .crop && style != .none }
    var canZoomIn: Bool { currentScale < Self.zoomSteps.last! - 0.001 }
    var canZoomOut: Bool { currentScale > Self.zoomSteps.first! + 0.001 }

    // Assegnano solo valori diversi: finestra e menu osservano questo stato e un'assegnazione
    // uguale pubblicherebbe comunque (#11).
    func fit() { set(\.viewAt100, false); set(\.viewOffset, .zero) }
    func actualSize() { viewScale = 1; viewAt100 = true; viewOffset = .zero }
    func zoomIn() { setScale(Self.step(after: currentScale)) }
    func zoomOut() { setScale(Self.step(before: currentScale)) }
    func resetView() { set(\.viewAt100, false); set(\.viewScale, 1); set(\.viewOffset, .zero) }
    func closeOriginal() { set(\.showsOriginal, false) }

    private func set<Value: Equatable>(_ keyPath: ReferenceWritableKeyPath<EditorViewState, Value>, _ value: Value) {
        if self[keyPath: keyPath] != value { self[keyPath: keyPath] = value }
    }

    private func setScale(_ scale: Double) { viewScale = scale; viewAt100 = true }

    static func step(after scale: Double) -> Double {
        zoomSteps.first { $0 > scale + 0.001 } ?? zoomSteps.last!
    }
    static func step(before scale: Double) -> Double {
        zoomSteps.last { $0 < scale - 0.001 } ?? zoomSteps.first!
    }
}

/// Scostamento della vista al 100%, fuori dai valori pubblicati di `EditorViewState`.
@MainActor
final class ViewOffset: ObservableObject {
    @Published var value = CGSize.zero
}

extension EditorModel {
    /// Sottotitolo della finestra del progetto (ADR-022, emenda ADR-013): foto aperta e formato,
    /// "DSCF0897.RAF · Post verticale · 1080 × 1350". Il titolo è il nome del progetto.
    var windowSubtitle: String {
        guard let sourceURL else { return L10n.text("Nessuna foto") }
        return sourceURL.lastPathComponent + " · " + preset.windowSubtitle
    }
}

extension Preset {
    /// Pixel senza separatore delle migliaia, come Anteprima e il sottotitolo.
    var pixelSize: String { "\(width) × \(height)" }
    var sizeDescription: String { pixelSize + " px" }
    /// Contesto secondario della finestra: formato e pixel esportati. La piattaforma
    /// resta nella sidebar e nell'inspector: accanto al selettore centrale lo spazio
    /// del sottotitolo è stretto e i pixel non devono essere troncati.
    var windowSubtitle: String { localizedName + " · " + pixelSize }
    /// Guide della destinazione disegnate sul canvas: area sicura del banner YouTube e cerchio
    /// dei profili. Decide la sezione Guide dell'inspector e la voce del menu Vista.
    var hasDestinationGuides: Bool { id == "youtube-banner" || id.hasSuffix("-profile") }
    /// Simbolo SF che richiama il rapporto d'aspetto nella sidebar.
    var aspectSymbol: String {
        if id.hasSuffix("-profile") { return "person.crop.circle" }
        let ratio = Double(width) / Double(height)
        if ratio > 1.05 { return "rectangle" }
        if ratio < 0.95 { return "rectangle.portrait" }
        return "square"
    }
}
