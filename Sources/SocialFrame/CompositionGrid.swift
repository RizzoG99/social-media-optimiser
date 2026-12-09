import Foundation

/// Preview-only guides in normalized coordinates, with origin at top left.
/// They never affect the image pipeline or exported pixels.
enum CompositionGrid: String, CaseIterable, Identifiable {
    case none, thirds, goldenRatio, center, diagonals, fine
    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: return L10n.text("Nessuna")
        case .thirds: return L10n.text("Regola dei terzi")
        case .goldenRatio: return L10n.text("Sezione aurea")
        case .center: return L10n.text("Centro")
        case .diagonals: return L10n.text("Diagonali")
        case .fine: return L10n.text("Griglia fitta")
        }
    }
    struct Line: Equatable {
        let start: CGPoint
        let end: CGPoint
    }
    var lines: [Line] {
        let fractions: [CGFloat]
        switch self {
        case .none: return []
        case .thirds: fractions = [1 / 3.0, 2 / 3.0]
        case .goldenRatio: fractions = [0.38196601125, 0.61803398875]
        case .center: fractions = [0.5]
        case .fine: fractions = (1..<8).map { CGFloat($0) / 8 }
        case .diagonals:
            return [.init(start: .zero, end: CGPoint(x: 1, y: 1)),
                    .init(start: CGPoint(x: 1, y: 0), end: CGPoint(x: 0, y: 1))]
        }
        return fractions.flatMap { value in
            [Line(start: CGPoint(x: value, y: 0), end: CGPoint(x: value, y: 1)),
             Line(start: CGPoint(x: 0, y: value), end: CGPoint(x: 1, y: value))]
        }
    }

    /// Le stesse linee dentro `rect`, normalizzato con origine in alto a sinistra. Nel
    /// ritaglio la griglia segue la selezione, non il contesto più ampio (#10).
    func lines(in rect: CGRect) -> [Line] {
        func map(_ point: CGPoint) -> CGPoint {
            CGPoint(x: rect.minX + point.x * rect.width, y: rect.minY + point.y * rect.height)
        }
        return lines.map { Line(start: map($0.start), end: map($0.end)) }
    }
}

/// Spostamento della selezione del ritaglio (#14), in coordinate normalizzate del contesto
/// con origine in alto a sinistra. Il contesto è già l'area più ampia senza bordi vuoti:
/// tenere la selezione al suo interno basta a non scoprire bordi.
enum CropSelectionGeometry {
    static func moved(_ rect: CGRect, dx: CGFloat, dy: CGFloat) -> CGRect {
        let x = min(max(0, rect.minX + dx), max(0, 1 - rect.width))
        let y = min(max(0, rect.minY + dy), max(0, 1 - rect.height))
        return CGRect(x: x, y: y, width: rect.width, height: rect.height)
    }

    /// Ridimensionamento da tastiera e VoiceOver (A-02): il lato cresce o cala di `delta`
    /// (frazione del contesto) attorno al centro, tra `minimum` e il contesto intero; vicino a un
    /// bordo la selezione si sposta quanto basta per restare dentro. Il rapporto della selezione
    /// resta quello di partenza, come con le maniglie.
    static func resized(_ rect: CGRect, by delta: CGFloat, minimum: CGFloat) -> CGRect {
        guard rect.width > 0, rect.height > 0 else { return rect }
        let ratio = rect.height / rect.width
        let largest = min(1, 1 / ratio)
        let width = min(largest, max(min(minimum, largest), rect.width + delta))
        let height = width * ratio
        let centered = CGRect(x: rect.midX - width / 2, y: rect.midY - height / 2, width: width, height: height)
        return moved(centered, dx: 0, dy: 0)
    }
}
