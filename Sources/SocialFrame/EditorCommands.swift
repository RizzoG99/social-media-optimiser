import SwiftUI
import AppKit
import Combine
import SocialCore

/// Scorciatoie che in un campo di testo hanno un comando proprio (↩ conferma, ⎋ annulla, ⌘⌫
/// cancella fino all'inizio della riga). AppKit controlla le scorciatoie di menu e pulsanti
/// prima del campo a fuoco, in qualunque finestra dell'app: pannelli Esporta e Salva con nome,
/// rinomina dal titolo, campi dell'inspector. Se il tasto arriva dalla tastiera mentre un testo
/// è in modifica nella finestra key, va al campo con il suo comando e la voce non agisce; scelta
/// con il mouse, la voce agisce sempre. Qui serve `keyWindow`: il campo può stare in un
/// pannello, non nella finestra del progetto (`hostWindow`).
@MainActor
enum TextKeyForwarding {
    static func forwardedToText(_ command: Selector) -> Bool {
        guard NSApp.currentEvent?.type == .keyDown,
              let text = NSApp.keyWindow?.firstResponder as? NSTextView, text.isEditable else { return false }
        text.doCommand(by: command)
        return true
    }

    /// Esegue `action` se il tasto non va a un campo di testo in modifica.
    static func perform(unlessTextHandles command: Selector, _ action: () -> Void) {
        if !forwardedToText(command) { action() }
    }
}

/// Solo ciò che decide titoli e disabilitazione dei menu. I comandi osservavano l'intero
/// `EditorModel`: ogni evento di trascinamento e ogni fotogramma dell'anteprima ricostruivano
/// la scena e la barra dei menu. Ora si pubblica solo quando questi valori cambiano.
@MainActor
final class EditorMenuState: ObservableObject {
    struct Values: Equatable {
        var hasDocument = false, isLoading = false, isExporting = false
        var canUndo = false, canRedo = false, isAutoLeveling = false
        var canExportAll = false, canSelectPrevious = false, canSelectNext = false, hasSelection = false
        var gridStyle = CompositionGrid.thirds
        var canRate = false, rating: PhotoRating?
        var filmstripFilter = FilmstripFilter.all
        /// Individua… per la foto selezionata non disponibile (#39).
        var canLocate = false
        /// Ritaglio e timbro (H-01): i comandi dell'inspector esistono anche nel menu Immagine,
        /// per l'inspector nascosto.
        var cropping = false, hasCropPreview = false
        /// Un campo di testo dell'inspector ha il focus: Invio ed Esc restano al campo.
        var editingText = false
        var cloneMode = false, hasCloneSource = false, hasCloneStrokes = false
        /// Guide della destinazione (menu Vista): solo per i formati che le hanno.
        var hasDestinationGuides = false, showDestinationGuides = false
        /// Interrompi copia (H-02).
        var isCopying = false
    }
    @Published private(set) var values = Values()
    private var observation: AnyCancellable?
    /// Trattenuto qui: senza `tools` dal chiamante (test) questo è l'unico riferimento.
    private let tools: EditorToolState

    /// `tools` è lo stato di ritaglio e timbro del progetto; i test che non lo usano ne ricevono
    /// uno proprio.
    init(model: EditorModel, tools: EditorToolState? = nil) {
        let tools = tools ?? EditorToolState(model: model, viewState: EditorViewState())
        self.tools = tools
        values = Self.values(of: model, tools: tools)
        // `objectWillChange` precede la modifica: la lettura avviene al giro successivo. Il
        // timbro pubblica a ogni freccia (destinazione) e il raggio a ogni evento dello slider:
        // i menu cambiano solo se cambiano questi valori (ADR-016).
        observation = model.objectWillChange.merge(with: tools.objectWillChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak model, weak tools] _ in
                guard let self, let model, let tools else { return }
                let current = Self.values(of: model, tools: tools)
                if current != self.values { self.values = current }
            }
    }

    private static func values(of model: EditorModel, tools: EditorToolState) -> Values {
        Values(hasDocument: model.document != nil, isLoading: model.isLoading, isExporting: model.isExporting,
               canUndo: model.canUndo, canRedo: model.canRedo, isAutoLeveling: model.isAutoLeveling,
               canExportAll: model.canExportAll, canSelectPrevious: model.canSelectPrevious,
               canSelectNext: model.canSelectNext, hasSelection: model.selectedItemID != nil,
               gridStyle: model.gridStyle, canRate: model.canRate, rating: model.selectedRating,
               filmstripFilter: model.filmstripFilter, canLocate: model.canLocateSelection,
               cropping: tools.cropping, hasCropPreview: model.cropPreview != nil,
               editingText: tools.editingText,
               cloneMode: tools.cloneMode, hasCloneSource: tools.cloneSource != nil,
               hasCloneStrokes: !model.edit.cloneStrokes.isEmpty,
               hasDestinationGuides: model.preset.hasDestinationGuides,
               showDestinationGuides: model.showDestinationGuides, isCopying: model.isCopying)
    }
}

/// Ogni comando della toolbar esiste anche nella barra dei menu, perché la
/// toolbar si può personalizzare o nascondere. Le condizioni di disabilitazione
/// coincidono con quelle dei controlli della finestra. Con più progetti aperti i comandi
/// agiscono sul progetto della finestra principale (`ActiveProject`, #37); senza progetto
/// davanti i comandi di progetto sono disattivati, mentre Nuovo progetto e Apri… funzionano
/// anche senza finestre.
struct EditorCommands: Commands {
    @ObservedObject var active: ActiveProject
    @AppStorage("filmstripVisible") private var filmstripVisible = true

    private var model: EditorModel { active.model }
    private var viewState: EditorViewState { active.viewState }
    private var noProject: Bool { active.project == nil }
    private var state: EditorMenuState.Values { active.menu.values }
    private var editingDisabled: Bool { noProject || !state.hasDocument || state.isLoading }
    /// Mostra originale sospende le modifiche: restano attivi strumenti, foto e formato, che
    /// lo chiudono.
    private var changesDisabled: Bool { editingDisabled || viewState.showsOriginal }
    /// L'originale è sempre adattato alla finestra.
    private var viewZoomDisabled: Bool { changesDisabled || viewState.tool == .crop }

    private func documentButton(_ title: LocalizedStringKey, _ command: DocumentCommands.Command) -> some View {
        Button(title) { active.perform(command) }
            .disabled(!active.documentCommands.isEnabled(command))
    }

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Nuovo progetto") { NSDocumentController.shared.newDocument(nil) }
                .keyboardShortcut("n")
            Button("Apri…") { ProjectOpener.showOpenPanel(for: active.project) }
                .keyboardShortcut("o")
        }
        // Con il ciclo di vita SwiftUI AppKit non inserisce le voci dei documenti: si inviano
        // al progetto attivo i comandi di `NSDocument`, abilitati come li abilita AppKit.
        CommandGroup(replacing: .saveItem) {
            Button("Chiudi") { NSApp.sendAction(#selector(NSWindow.performClose(_:)), to: nil, from: nil) }
                .keyboardShortcut("w")
            documentButton("Salva…", .save)
                .keyboardShortcut("s")
            documentButton("Duplica", .duplicate)
                .keyboardShortcut("s", modifiers: [.command, .shift])
            documentButton("Salva con nome…", .saveAs)
                .keyboardShortcut("s", modifiers: [.command, .shift, .option])
            documentButton("Rinomina…", .rename)
            documentButton("Sposta in…", .move)
            Menu("Ripristina a") {
                documentButton("Ultimo salvataggio", .revert)
                Divider()
                documentButton("Sfoglia tutte le versioni…", .browseVersions)
            }
            .disabled(!active.documentCommands.isEnabled(.revert) && !active.documentCommands.isEnabled(.browseVersions))
        }
        CommandGroup(replacing: .undoRedo) {
            Button(action: model.undo) { Label("Annulla modifica", systemImage: "arrow.uturn.backward") }
                .keyboardShortcut("z").disabled(noProject || !state.canUndo || viewState.showsOriginal)
            Button(action: model.redo) { Label("Ripristina", systemImage: "arrow.uturn.forward") }
                .keyboardShortcut("z", modifiers: [.command, .shift]).disabled(noProject || !state.canRedo || viewState.showsOriginal)
        }
        CommandGroup(replacing: .importExport) {
            Button(action: model.export) { Label("Esporta…", systemImage: "square.and.arrow.up") }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .disabled(noProject || !state.hasDocument || state.isExporting || state.isLoading)
            Button { model.exportAll() } label: { Label("Esporta tutto…", systemImage: "square.and.arrow.up.on.square") }
                .keyboardShortcut("e", modifiers: [.command, .shift, .option])
                .disabled(noProject || !state.canExportAll)
            // H-02: ⌘. annulla l'operazione in corso (HIG Keyboards). Esc resta al ritaglio: la
            // barra di stato lo usa per la copia solo fuori da Ritaglia.
            Button("Interrompi copia", action: model.cancelCopy)
                .keyboardShortcut(".", modifiers: .command)
                .disabled(noProject || !state.isCopying)
        }
        SidebarCommands()
        // `InspectorCommands` mostra "Inspector Hide" in italiano: comando proprio
        // con titolo localizzato e la stessa scorciatoia di sistema (⌃⌘I).
        CommandGroup(after: .sidebar) {
            Button(viewState.inspectorVisible ? L10n.text("Nascondi inspector") : L10n.text("Mostra inspector")) {
                viewState.inspectorVisible.toggle()
            }
            .keyboardShortcut("i", modifiers: [.command, .control])
            .disabled(noProject)
            // Preferenza dell'app, non del progetto (decisione del 3 dicembre 2026).
            Button(filmstripVisible ? L10n.text("Nascondi pellicola") : L10n.text("Mostra pellicola")) {
                filmstripVisible.toggle()
            }
            .disabled(noProject)
        }
        CommandGroup(before: .toolbar) {
            // ⇧⌘O: libera, e non scatta mentre si scrive nei campi dell'inspector (#15).
            Toggle(L10n.text("Mostra originale"), isOn: Binding(get: { viewState.showsOriginal }, set: { viewState.showsOriginal = $0 }))
                .keyboardShortcut("o", modifiers: [.command, .shift])
                .disabled(editingDisabled)
            Divider()
            Button("Adatta alla finestra", action: viewState.fit)
                .keyboardShortcut("9").disabled(viewZoomDisabled)
            Button("Dimensioni reali", action: viewState.actualSize)
                .keyboardShortcut("0").disabled(viewZoomDisabled)
            Button("Ingrandisci", action: viewState.zoomIn)
                .keyboardShortcut("+").disabled(viewZoomDisabled || !viewState.canZoomIn)
            Button("Riduci", action: viewState.zoomOut)
                .keyboardShortcut("-").disabled(viewZoomDisabled || !viewState.canZoomOut)
            Divider()
            CanvasBackgroundPicker()
            Picker("Pellicola", selection: Binding(get: { state.filmstripFilter }, set: { model.filmstripFilter = $0 })) {
                ForEach(FilmstripFilter.allCases) { filter in Text(filter.title).tag(filter) }
            }
            .disabled(noProject)
            Picker("Griglia del ritaglio", selection: Binding(get: { state.gridStyle }, set: { model.gridStyle = $0 })) {
                ForEach(CompositionGrid.allCases) { grid in Text(grid.title).tag(grid) }
            }
            .disabled(noProject)
            // Come l'interruttore della sezione Guide dell'inspector (H-01).
            Toggle(L10n.text("Guide della destinazione"), isOn: Binding(get: { state.showDestinationGuides },
                                                                       set: { model.showDestinationGuides = $0 }))
                .disabled(changesDisabled || !state.hasDestinationGuides)
            Divider()
        }
        CommandMenu("Immagine") {
            ForEach(EditorTool.allCases) { tool in
                Toggle(tool.title, isOn: Binding(get: { viewState.tool == tool }, set: { if $0 { viewState.tool = tool } }))
                    .keyboardShortcut(KeyEquivalent(Character(String(tool.rawValue + 1))))
                    .disabled(editingDisabled)
            }
            Divider()
            ToolMenuItems(tools: active.tools, state: state, disabled: changesDisabled)
            Divider()
            Button(action: model.rotate) { Label("Ruota 90°", systemImage: "rotate.left") }
                .keyboardShortcut("l").disabled(changesDisabled)
            Button(action: model.autoLevel) { Label("Autolivella", systemImage: "level") }
                .disabled(changesDisabled || state.isAutoLeveling)
            Divider()
            Button("Azzera modifiche", action: model.reset).disabled(changesDisabled)
            Divider()
            // ⌘← / ⌘→: le frecce semplici spostano l'inquadratura nel canvas.
            Button("Foto precedente", action: model.selectPrevious)
                .keyboardShortcut(.leftArrow, modifiers: .command)
                .disabled(noProject || !state.canSelectPrevious)
            Button("Foto successiva", action: model.selectNext)
                .keyboardShortcut(.rightArrow, modifiers: .command)
                .disabled(noProject || !state.canSelectNext)
            Divider()
            // Tasti di Lightroom Classic senza modificatori (#16, ADR-018). Una voce di menu con
            // un tasto semplice scatta solo se nessuna vista lo usa: nei campi di testo si scrive.
            Button("Mi piace") { model.setRating(.liked) }
                .keyboardShortcut("p", modifiers: []).disabled(noProject || !state.canRate)
            Button("Non mi piace") { model.setRating(.rejected) }
                .keyboardShortcut("x", modifiers: []).disabled(noProject || !state.canRate)
            Button("Togli valutazione") { model.setRating(.none) }
                .keyboardShortcut("u", modifiers: []).disabled(noProject || !state.canRate || state.rating == PhotoRating.none)
            Button("Mi piace e vai alla successiva") { model.setRating(.liked, advance: true) }
                .keyboardShortcut("p", modifiers: .shift).disabled(noProject || !state.canRate)
            Button("Non mi piace e vai alla successiva") { model.setRating(.rejected, advance: true) }
                .keyboardShortcut("x", modifiers: .shift).disabled(noProject || !state.canRate)
            Divider()
            // Stesse condizioni del pulsante dell'avviso sul canvas (#39).
            Button("Individua…") { if let id = model.selectedItemID { model.locate(id) } }
                .disabled(noProject || !state.canLocate)
            // H-09, ADR-018: ⌘⌫ dal menu, ovunque; ⌫ semplice solo con la pellicola a fuoco
            // (`onDeleteCommand`), legato alla selezione che si vede. Un solo ⌫ sulla foto o nella
            // sidebar toglieva la foto senza conferma né Annulla. AppKit controlla ⌘⌫ prima di un
            // campo di testo, dove cancella fino all'inizio della riga: lì la scorciatoia si toglie.
            Button("Rimuovi dal progetto") {
                TextKeyForwarding.perform(unlessTextHandles: #selector(NSResponder.deleteToBeginningOfLine(_:))) {
                    if let id = model.selectedItemID { model.requestRemoval(of: id) }
                }
            }
                .keyboardShortcut(state.editingText ? nil : KeyboardShortcut(.delete, modifiers: .command))
                .disabled(noProject || !state.hasSelection || state.isExporting)
        }
    }
}

/// Comandi di ritaglio e timbro del menu Immagine (H-01): gli stessi dell'inspector, raggiungibili
/// anche con l'inspector nascosto, con le stesse condizioni. Vista propria: il corpo di
/// `EditorCommands` resta leggibile per il type checker.
private struct ToolMenuItems: View {
    let tools: EditorToolState
    let state: EditorMenuState.Values
    /// Nessun progetto, nessuna foto modificabile o Mostra originale.
    let disabled: Bool

    var body: some View {
        // Invio ed Esc senza modificatori. Con l'inspector aperto anche i suoi pulsanti
        // Applica/Annulla li usano; il ritaglio si applica comunque una volta sola
        // (`EditorToolState.applyCrop`). Con il focus in un campo di testo (Livella) le
        // scorciatoie si tolgono: AppKit le controlla prima del campo, che altrimenti non
        // riceverebbe Invio per confermare il valore. Le voci restano cliccabili.
        Button("Applica ritaglio") {
            TextKeyForwarding.perform(unlessTextHandles: #selector(NSResponder.insertNewline(_:)), tools.applyCrop)
        }
            .keyboardShortcut(state.editingText ? nil : KeyboardShortcut(.return, modifiers: []))
            .disabled(disabled || !state.cropping || !state.hasCropPreview)
        Button("Annulla ritaglio") {
            TextKeyForwarding.perform(unlessTextHandles: #selector(NSResponder.cancelOperation(_:)), tools.cancelCrop)
        }
            .keyboardShortcut(state.editingText ? nil : KeyboardShortcut(.escape, modifiers: []))
            .disabled(disabled || !state.cropping)
        Divider()
        Toggle(L10n.text("Strumento clone"), isOn: Binding(get: { state.cloneMode }, set: tools.setCloneMode))
            .disabled(disabled)
        Button("Cambia sorgente del timbro", action: tools.clearCloneSource)
            .disabled(disabled || !state.cloneMode || !state.hasCloneSource)
        Button("Elimina timbri", action: tools.deleteCloneStrokes)
            .disabled(disabled || !state.hasCloneStrokes)
    }
}
