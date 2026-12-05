import SwiftUI
import Combine
import SocialCore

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
    }
    @Published private(set) var values = Values()
    private var observation: AnyCancellable?

    init(model: EditorModel) {
        values = Self.values(of: model)
        // `objectWillChange` precede la modifica: la lettura avviene al giro successivo.
        observation = model.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak model] _ in
                guard let self, let model else { return }
                let current = Self.values(of: model)
                if current != self.values { self.values = current }
            }
    }

    private static func values(of model: EditorModel) -> Values {
        Values(hasDocument: model.document != nil, isLoading: model.isLoading, isExporting: model.isExporting,
               canUndo: model.canUndo, canRedo: model.canRedo, isAutoLeveling: model.isAutoLeveling,
               canExportAll: model.canExportAll, canSelectPrevious: model.canSelectPrevious,
               canSelectNext: model.canSelectNext, hasSelection: model.selectedItemID != nil,
               gridStyle: model.gridStyle, canRate: model.canRate, rating: model.selectedRating,
               filmstripFilter: model.filmstripFilter, canLocate: model.canLocateSelection)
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
            Divider()
        }
        CommandMenu("Immagine") {
            ForEach(EditorTool.allCases) { tool in
                Toggle(tool.title, isOn: Binding(get: { viewState.tool == tool }, set: { if $0 { viewState.tool = tool } }))
                    .keyboardShortcut(KeyEquivalent(Character(String(tool.rawValue + 1))))
                    .disabled(editingDisabled)
            }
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
            Button("Rimuovi dal progetto") { if let id = model.selectedItemID { model.requestRemoval(of: id) } }
                .disabled(noProject || !state.hasSelection || state.isExporting)
        }
    }
}
