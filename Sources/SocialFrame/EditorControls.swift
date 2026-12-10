import SwiftUI

/// Native tracking keeps dragging responsive; a delayed single click lets a
/// double click reset without committing the first click to document history.
struct ResettableSlider: NSViewRepresentable {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let initial: Double
    var begin: () -> Void = {}
    var checkpoint: ((Double) -> Void)? = nil
    /// Fine di un trascinamento (non di un clic): la pellicola aggiorna la miniatura solo ora.
    var end: () -> Void = {}
    func makeNSView(context: Context) -> ResetSlider {
        let slider = ResetSlider()
        slider.target = slider; slider.action = #selector(ResetSlider.changed)
        slider.isContinuous = true
        return slider
    }
    func updateNSView(_ slider: ResetSlider, context: Context) {
        slider.minValue = range.lowerBound; slider.maxValue = range.upperBound
        if !slider.tracking { slider.doubleValue = value }
        slider.commit = { newValue, first in
            if first, let checkpoint { checkpoint(newValue) } else { value = newValue }
        }
        slider.resetValue = initial
        slider.onBegin = begin
        slider.onEnd = end
    }
}
final class ResetSlider: NSSlider {
    var commit: ((Double, Bool) -> Void)?
    var onBegin: () -> Void = {}
    var onEnd: () -> Void = {}
    var resetValue = 0.0
    var tracking = false
    private var dragged = false
    private var pending: DispatchWorkItem?
    @objc func changed() {
        if NSApp.currentEvent?.type == .leftMouseDragged {
            commit?(doubleValue, !dragged); dragged = true
        } else if !tracking { commit?(doubleValue, true) }
    }
    override func mouseDown(with event: NSEvent) {
        pending?.cancel()
        if event.clickCount == 2 {
            doubleValue = resetValue; commit?(resetValue, true)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.doubleValue = self.resetValue
            }
            return
        }
        tracking = true; dragged = false
        var pointerEvent = event
        while true {
            let point = convert(pointerEvent.locationInWindow, from: nil)
            // Reserve half a knob at either end, matching the native track.
            let fraction = min(1, max(0, (point.x - 8) / max(1, bounds.width - 16)))
            doubleValue = minValue + fraction * (maxValue - minValue)
            if pointerEvent.type == .leftMouseDragged {
                if !dragged { onBegin() }
                commit?(doubleValue, !dragged); dragged = true
            }
            guard let next = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) else { break }
            if next.type == .leftMouseUp { break }
            pointerEvent = next
        }
        tracking = false
        let result = doubleValue
        if dragged { commit?(result, false); onEnd() }
        else {
            let work = DispatchWorkItem { [weak self] in self?.commit?(result, true) }
            pending = work
            DispatchQueue.main.asyncAfter(deadline: .now() + NSEvent.doubleClickInterval, execute: work)
        }
    }
    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil { pending?.cancel() }
        super.viewWillMove(toWindow: newWindow)
    }
}

/// Cursore di una zona del canvas. Si dichiara con `canvasCursor`, mai con `NSCursor.set()`:
/// durante gli aggiornamenti della finestra (per esempio un import) AppKit richiama
/// `NSHostingView.cursorUpdate` anche a mouse fermo e sostituisce il cursore imposto a mano
/// con quello che SwiftUI conosce, cioè la freccia (#53).
enum CanvasCursor: Equatable {
    case arrow, openHand, closedHand, crosshair
    /// Ridimensionamento di un lato o di un angolo; `x` e `y` sono 0, 0.5 o 1 dall'alto a sinistra.
    case resize(x: CGFloat, y: CGFloat)

    @available(macOS 15.0, *)
    var pointerStyle: PointerStyle {
        switch self {
        case .arrow: .default
        case .openHand: .grabIdle
        case .closedHand: .grabActive
        case .crosshair: .rectSelection
        case let .resize(x, y): .frameResize(position: Self.position(x: x, y: y))
        }
    }

    @available(macOS 15.0, *)
    static func position(x: CGFloat, y: CGFloat) -> FrameResizePosition {
        if x == 0.5 { return y == 0 ? .top : .bottom }
        if y == 0.5 { return x == 0 ? .leading : .trailing }
        if y == 0 { return x == 0 ? .topLeading : .topTrailing }
        return x == 0 ? .bottomLeading : .bottomTrailing
    }

    /// Solo macOS 14, che non ha `pointerStyle`.
    var fallback: NSCursor {
        switch self {
        case .arrow: .arrow
        case .openHand: .openHand
        case .closedHand: .closedHand
        case .crosshair: .crosshair
        case let .resize(x, _): x == 0.5 ? .resizeUpDown : .resizeLeftRight
        }
    }
}

extension View {
    @ViewBuilder func canvasCursor(_ cursor: CanvasCursor) -> some View {
        if #available(macOS 15.0, *) {
            pointerStyle(cursor.pointerStyle)
        } else {
            onContinuousHover { phase in
                // La freccia è il cursore di partenza: imporla qui contenderebbe il puntatore alle
                // zone sovrapposte (selezione del ritaglio sopra il canvas).
                guard cursor != .arrow else { return }
                if case .active = phase { cursor.fallback.set() } else { NSCursor.arrow.set() }
            }
        }
    }
}

struct CloneToolIcon: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.addRoundedRect(in: CGRect(x: r.width * 0.32, y: 0, width: r.width * 0.36, height: r.height * 0.55), cornerSize: CGSize(width: 3, height: 3))
        p.addRoundedRect(in: CGRect(x: r.width * 0.08, y: r.height * 0.55, width: r.width * 0.84, height: r.height * 0.22), cornerSize: CGSize(width: 2, height: 2))
        p.addRect(CGRect(x: 0, y: r.height * 0.88, width: r.width, height: r.height * 0.1))
        return p
    }
}

/// Selezione del ritaglio sopra il contesto: oscuramento esterno, griglia di composizione
/// dentro la selezione (#10), trascinamento interno per spostarla (#14), 8 maniglie e
/// quattro lati trascinabili per ridimensionarla.
struct CropOverlay: View {
    @Binding var rect: CGRect
    let minimum: CGFloat
    var grid: CompositionGrid = .none
    var gridOpacity: Double = 0.75
    @State private var origin: CGRect?
    @State private var moveOrigin: CGRect?
    var body: some View {
        GeometryReader { proxy in
            let s = proxy.size
            Path { p in
                p.addRect(CGRect(origin: .zero, size: s))
                p.addRect(CGRect(x: rect.minX * s.width, y: rect.minY * s.height, width: rect.width * s.width, height: rect.height * s.height))
            }.fill(.black.opacity(0.55), style: FillStyle(eoFill: true)).allowsHitTesting(false)
            if grid != .none {
                // Stesso tratto di F-10: chiaro con bordo scuro. Solo presentazione, mai esportata.
                Canvas { context, size in
                    var path = Path()
                    for line in grid.lines(in: rect) {
                        path.move(to: CGPoint(x: line.start.x * size.width, y: line.start.y * size.height))
                        path.addLine(to: CGPoint(x: line.end.x * size.width, y: line.end.y * size.height))
                    }
                    context.stroke(path, with: .color(.black.opacity(gridOpacity * 0.65)), lineWidth: 1.8)
                    context.stroke(path, with: .color(.white.opacity(gridOpacity)), lineWidth: 0.65)
                }
                .allowsHitTesting(false)
            }
            // Area interna: trascinarla sposta la selezione senza uscire dal ritaglio.
            Rectangle().fill(.clear).contentShape(Rectangle())
                .frame(width: rect.width * s.width, height: rect.height * s.height)
                // Prima di `position`, che occupa l'intera tela: fuori dalla selezione resta la freccia.
                .canvasCursor(moveOrigin == nil ? .openHand : .closedHand)
                .position(x: rect.midX * s.width, y: rect.midY * s.height)
                .gesture(DragGesture(minimumDistance: 1).onChanged { v in
                    if moveOrigin == nil { moveOrigin = rect }
                    guard let o = moveOrigin else { return }
                    rect = CropSelectionGeometry.moved(o, dx: v.translation.width / s.width, dy: v.translation.height / s.height)
                }.onEnded { _ in moveOrigin = nil })
                // A-02: dimensione e centro come valore; regolabile con VoiceOver attorno al centro.
                .accessibilityElement()
                .accessibilityLabel(Text("Selezione ritaglio"))
                .accessibilityValue(Text(selectionDescription))
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: resizeSelection(by: 0.01)
                    case .decrement: resizeSelection(by: -0.01)
                    @unknown default: break
                    }
                }
                .accessibilityAction(named: Text("Ingrandisci selezione")) { resizeSelection(by: 0.01) }
                .accessibilityAction(named: Text("Riduci selezione")) { resizeSelection(by: -0.01) }
            Rectangle().stroke(.white, lineWidth: 1)
                .frame(width: rect.width * s.width, height: rect.height * s.height)
                .position(x: rect.midX * s.width, y: rect.midY * s.height).allowsHitTesting(false)
            // Lati interi, sotto le maniglie: stesso ridimensionamento della maniglia centrale.
            ForEach(0..<4) { index in
                let x: CGFloat = [0.5, 1, 0.5, 0][index]
                let y: CGFloat = [0, 0.5, 1, 0.5][index]
                Rectangle().fill(.clear)
                    .frame(width: x == 0.5 ? rect.width * s.width : 12, height: y == 0.5 ? rect.height * s.height : 12)
                    .contentShape(Rectangle())
                    .canvasCursor(.resize(x: x, y: y))
                    .position(x: (rect.minX + x * rect.width) * s.width, y: (rect.minY + y * rect.height) * s.height)
                    .gesture(resize(x: x, y: y, in: s))
                    .accessibilityHidden(true)
            }
            ForEach(0..<8) { index in
                let x: CGFloat = [0, 0.5, 1, 1, 1, 0.5, 0, 0][index]
                let y: CGFloat = [0, 0, 0, 0.5, 1, 1, 1, 0.5][index]
                Rectangle().fill(.white).frame(width: 12, height: 12)
                    .padding(6).contentShape(Rectangle())
                    .canvasCursor(.resize(x: x, y: y))
                    .position(x: (rect.minX + x * rect.width) * s.width, y: (rect.minY + y * rect.height) * s.height)
                    .gesture(resize(x: x, y: y, in: s))
                    .accessibilityLabel(Text(Self.handleName(index)))
            }
        }
    }

    /// Nomi distinti delle 8 maniglie (A-02), nell'ordine di disegno: dall'angolo in alto a
    /// sinistra in senso orario.
    static func handleName(_ index: Int) -> String {
        let names = ["Maniglia in alto a sinistra", "Maniglia in alto", "Maniglia in alto a destra", "Maniglia a destra",
                     "Maniglia in basso a destra", "Maniglia in basso", "Maniglia in basso a sinistra", "Maniglia a sinistra"]
        return L10n.text(names[index])
    }

    private var selectionDescription: String {
        L10n.format("Lato %d%% del contesto, centro %d%%, %d%%",
                    Int((rect.width * 100).rounded()), Int((rect.midX * 100).rounded()), Int((rect.midY * 100).rounded()))
    }

    private func resizeSelection(by delta: CGFloat) {
        rect = CropSelectionGeometry.resized(rect, by: delta, minimum: minimum)
    }

    private func resize(x: CGFloat, y: CGFloat, in s: CGSize) -> some Gesture {
        DragGesture().onChanged { v in
            if origin == nil { origin = rect }
            guard let o = origin else { return }
            let dx = v.translation.width / s.width, dy = v.translation.height / s.height
            let delta = x == 0.5 ? (y == 0 ? -dy : dy) : y == 0.5 ? (x == 0 ? -dx : dx) : abs(dx) > abs(dy) ? (x == 0 ? -dx : dx) : (y == 0 ? -dy : dy)
            let anchorX = x == 0.5 ? o.midX : x == 0 ? o.maxX : o.minX
            let anchorY = y == 0.5 ? o.midY : y == 0 ? o.maxY : o.minY
            let maxX = x == 0.5 ? 2 * min(anchorX, 1-anchorX) : x == 0 ? anchorX : 1-anchorX
            let maxY = y == 0.5 ? 2 * min(anchorY, 1-anchorY) : y == 0 ? anchorY : 1-anchorY
            let side = min(maxX, maxY, max(minimum, o.width + delta))
            rect = CGRect(x: x == 0.5 ? anchorX-side/2 : x == 0 ? anchorX-side : anchorX,
                          y: y == 0.5 ? anchorY-side/2 : y == 0 ? anchorY-side : anchorY, width: side, height: side)
        }.onEnded { _ in origin = nil }
    }
}
