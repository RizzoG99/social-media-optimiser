import SwiftUI
import SocialCore
import UniformTypeIdentifiers

/// Shell dell'editor secondo HIG macOS: titolo = file aperto, preset nel
/// sottotitolo, toolbar di sistema, sidebar `List`, inspector `Form`.
/// Il vetro arriva dai container di sistema; la foto resta nel livello contenuto.
///
/// La radice non osserva `EditorModel` (ADR-016): legge `ShellValues`, che non cambiano
/// durante un trascinamento. Canvas, inspector, pellicola e barra di stato sono viste
/// separate con le proprie osservazioni, così un evento di pan non ricostruisce toolbar,
/// sidebar e layout della finestra.
struct EditorView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let model: EditorModel
    @ObservedObject var viewState: EditorViewState
    @StateObject private var shell: ModelSlice<ShellValues>
    /// Posseduto dal documento come `viewState` (H-01): la radice non lo osserva, lo osservano
    /// canvas e inspector; i menu ne leggono i valori da `EditorMenuState`.
    private let tools: EditorToolState
    @AppStorage("filmstripVisible") private var filmstripVisible = true
    @State private var expandedPlatforms: Set<Platform> = []
    @State private var isDropTargeted = false

    init(model: EditorModel, viewState: EditorViewState, tools: EditorToolState) {
        self.model = model
        _viewState = ObservedObject(wrappedValue: viewState)
        _shell = StateObject(wrappedValue: ModelSlice(model: model, read: ShellValues.init))
        self.tools = tools
    }

    private var state: ShellValues { shell.values }

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            VStack(spacing: 0) {
                EditorCanvas(model: model, viewState: viewState, offset: viewState.offset, tools: tools)
                if filmstripVisible && state.hasItems {
                    Divider()
                    FilmstripView(model: model)
                }
                Divider()
                EditorStatusBar(model: model, viewState: viewState)
            }
            .frame(minWidth: 460)
            // Destinazione evidenziata solo mentre i file sono sopra la finestra (H-04), come nel
            // benvenuto.
            .overlay {
                if isDropTargeted {
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(Color.accentColor, lineWidth: 3)
                        .padding(4)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .inspector(isPresented: $viewState.inspectorVisible) {
                EditorInspector(model: model, tools: tools, tool: viewState.tool,
                                locked: viewState.showsOriginal)
                    .inspectorColumnWidth(min: 260, ideal: 300, max: 360)
            }
        }
        .toolbar { toolbarContent }
        // Instradamento unico (#37): un progetto trascinato si apre nella sua finestra, le foto
        // vengono in questo progetto. Solo immagini, cartelle e progetti (H-04): altrimenti il
        // rilascio viene rifiutato.
        .dropDestination(for: URL.self) { urls, _ in
            let accepted = OpenRouting.droppable(urls)
            guard !accepted.isEmpty else { return false }
            model.route(accepted); return true
        } isTargeted: { isDropTargeted = $0 }
        .alert("Impossibile completare l’operazione", isPresented: Binding(get: { state.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })) {
            Button("OK") { model.errorMessage = nil }
        } message: { Text(state.errorMessage ?? "") }
        // ADR-022: le foto vanno in questo progetto o in uno nuovo, che lascia intatto questo.
        .confirmationDialog("Aggiungere le foto al progetto?", isPresented: model.binding(\.showImportChoice), titleVisibility: .visible) {
            Button("Aggiungi al progetto", action: model.addPendingImport)
            Button("Nuovo progetto", action: model.newProjectWithPendingImport)
            Button("Annulla", role: .cancel, action: model.cancelPendingImport)
        } message: {
            Text("Puoi aggiungerle a questo progetto oppure aprirle in un nuovo progetto. Questo progetto resta com’è.")
        }
        .sheet(isPresented: Binding(get: { state.showExternalImport }, set: { model.showExternalImport = $0 }),
               onDismiss: model.externalImportSheetDidClose) {
            ExternalImportSheet(model: model, hasItems: state.hasItems, copy: state.copyBeforeImport)
        }
        .confirmationDialog("Rimuovere la foto dal progetto?", isPresented: model.binding(\.showRemovalConfirmation), titleVisibility: .visible) {
            Button("Rimuovi", role: .destructive, action: model.confirmRemoval)
            Button("Annulla", role: .cancel, action: model.cancelRemoval)
        } message: {
            Text("Le modifiche non esportate andranno perse. Il file sul Mac resta dov’è.")
        }
        .confirmationDialog(Text(L10n.format("%d file esistono già nella cartella.", state.exportConflictCount)), isPresented: model.binding(\.showExportConflicts), titleVisibility: .visible) {
            Button("Sostituisci", role: .destructive) { model.resolveExportConflicts(.replace) }
            Button("Mantieni entrambi") { model.resolveExportConflicts(.keepBoth) }
            Button("Annulla", role: .cancel, action: model.cancelExportAll)
        } message: {
            Text("Mantieni entrambi aggiunge un numero al nome delle nuove copie. Gli originali non vengono mai sostituiti.")
        }
        // Individua… con un file di identità diversa (#39).
        .confirmationDialog("Usa questo file?", isPresented: model.binding(\.showLocateConfirmation), titleVisibility: .visible) {
            Button("Usa questo file", action: model.confirmLocate)
            Button("Annulla", role: .cancel, action: model.cancelLocate)
        } message: {
            Text(L10n.format("«%@» ha dimensione o data diverse dall’originale salvato nel progetto. Le modifiche della foto passeranno a questo file.",
                             state.locateFileName ?? ""))
        }
        .transaction { transaction in
            if reduceMotion { transaction.animation = nil; transaction.disablesAnimations = true }
        }
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        List(selection: Binding(get: { state.presetID }, set: { id in
            if let p = Preset.all.first(where: { $0.id == id }) { model.selectPreset(p) }
        })) {
            ForEach(Platform.allCases, id: \.self) { platform in
                Section(isExpanded: expansion(for: platform)) {
                    ForEach(Preset.all.filter { $0.platform == platform }) { preset in
                        presetRow(preset)
                    }
                } header: {
                    Text(L10n.text(platform.rawValue))
                }
            }
        }
        .disabled(state.isLoading)
        // La selezione deve restare visibile: si apre il gruppo del formato attivo, anche quando
        // cambia con la foto, Annulla o Ripristina (C-03).
        .onAppear { expandedPlatforms.insert(state.platform) }
        .onChange(of: state.platform) { _, platform in expandedPlatforms.insert(platform) }
        .navigationSplitViewColumnWidth(min: 200, ideal: 240, max: 320)
    }

    private func expansion(for platform: Platform) -> Binding<Bool> {
        Binding(get: { expandedPlatforms.contains(platform) },
                set: { if $0 { expandedPlatforms.insert(platform) } else { expandedPlatforms.remove(platform) } })
    }

    private func presetRow(_ preset: Preset) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 1) {
                Text(preset.localizedName)
                Text(preset.sizeDescription).font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
            }
        } icon: {
            Image(systemName: preset.aspectSymbol)
        }
        .tag(preset.id)
        .accessibilityIdentifier("preset-\(preset.id)")
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            Picker(L10n.text("Strumento"), selection: $viewState.tool) {
                ForEach(EditorTool.allCases) { tool in Text(tool.title).tag(tool) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .disabled(state.editingDisabled)
            .help(L10n.text("Strumento"))
            .accessibilityIdentifier("editor-mode")
        }
        // Comandi frequenti e inspector in un gruppo; Esporta, unica azione
        // prominente, da sola sul bordo trailing (massimo tre gruppi).
        ToolbarItemGroup(placement: .primaryAction) {
            // Interruttore di sistema: VoiceOver annuncia nome e stato (#15).
            Toggle(isOn: $viewState.showsOriginal) {
                Label(L10n.text("Mostra originale"), systemImage: "photo")
            }
            .help(L10n.text("Mostra l’originale intero, senza modifiche (⇧⌘O)"))
            .accessibilityIdentifier("show-original")
            .disabled(state.editingDisabled)
            // Valutazione (#16): interruttori di sistema, VoiceOver annuncia nome e stato.
            Toggle(isOn: ratingBinding(.liked)) {
                Label(L10n.text("Mi piace"), systemImage: "hand.thumbsup")
            }
            .help(L10n.text("Mi piace (P)"))
            .accessibilityIdentifier("rate-liked")
            .disabled(!state.canRate)
            Toggle(isOn: ratingBinding(.rejected)) {
                Label(L10n.text("Non mi piace"), systemImage: "hand.thumbsdown")
            }
            .help(L10n.text("Non mi piace (X)"))
            .accessibilityIdentifier("rate-rejected")
            .disabled(!state.canRate)
            Button(L10n.text("Ruota 90°"), systemImage: "rotate.left", action: model.rotate)
                .help(L10n.text("Ruota 90° (⌘L)"))
                .accessibilityIdentifier("rotate-image")
                .disabled(state.editingDisabled || viewState.showsOriginal)
            Button(L10n.text("Inspector"), systemImage: "sidebar.trailing") { viewState.inspectorVisible.toggle() }
                .help(L10n.text("Mostra o nascondi inspector"))
                .accessibilityIdentifier("toggle-inspector")
        }
        #if compiler(>=6.2)
        EditorToolbarSeparator()
        #endif
        ToolbarItem(placement: .primaryAction) {
            Button(L10n.text("Esporta…"), systemImage: "square.and.arrow.up", action: model.export)
                .editorPrimaryAction()
                .help(L10n.text("Esporta una copia (⇧⌘E)"))
                .accessibilityIdentifier("export-image")
                .disabled(!state.hasDocument || state.isExporting || state.isLoading)
        }
    }
}

extension EditorView {
    /// Acceso se la foto attiva ha questa valutazione; spegnerlo la toglie.
    fileprivate func ratingBinding(_ rating: PhotoRating) -> Binding<Bool> {
        Binding(get: { state.rating == rating }, set: { model.setRating($0 ? rating : .none) })
    }
}

// MARK: - Barra di stato

/// Solo stato breve, come la barra di stato del Finder: nessun controllo.
struct EditorStatusBar: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let model: EditorModel
    @ObservedObject var viewState: EditorViewState
    @StateObject private var slice: ModelSlice<StatusValues>

    init(model: EditorModel, viewState: EditorViewState) {
        self.model = model
        _viewState = ObservedObject(wrappedValue: viewState)
        _slice = StateObject(wrappedValue: ModelSlice(model: model, read: StatusValues.init))
    }

    var body: some View {
        let state = slice.values
        HStack(spacing: 8) {
            // Posto fisso: comparendo e scomparendo, l'indicatore cambiava l'altezza della
            // barra e quindi del canvas, rifacendo il layout dell'intera finestra a ogni fotogramma.
            ProgressView().controlSize(.small)
                .opacity(state.busy ? 1 : 0)
                .accessibilityHidden(!state.busy)
            Text(state.status).lineLimit(1).truncationMode(.middle)
                .contentTransition(.opacity)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: state.status)
            if state.isCopying {
                // Anche in File › Interrompi copia (⌘.). Esc qui solo fuori da Ritaglia, dove
                // annulla il ritaglio (H-02).
                // Esc in un campo di testo (Livella) resta al campo e non interrompe la copia.
                Button("Interrompi copia") {
                    TextKeyForwarding.perform(unlessTextHandles: #selector(NSResponder.cancelOperation(_:)), model.cancelCopy)
                }
                    .buttonStyle(.link)
                    .keyboardShortcut(viewState.tool == .crop ? nil : .cancelAction)
                    .help("Le foto già copiate entrano nel progetto; le altre restano sul disco.")
            }
            Spacer(minLength: 12)
            if let position = state.position {
                Text(position).monospacedDigit()
            }
            if viewState.showsOriginal, let size = state.originalSize {
                // La scala della vista riguarda il risultato, non l'originale.
                Text(L10n.format("Originale · %@", size)).monospacedDigit()
            } else if state.hasDocument {
                Text(L10n.format("Vista %d%%", Int((viewState.currentScale * 100).rounded()))).monospacedDigit()
            }
            Text("sRGB").monospaced()
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }
}

// MARK: - Import da disco esterno

/// Unica domanda dell'import da scheda, chiavetta o disco esterno (F-17): Aggiungi al progetto /
/// Nuovo progetto (o Importa, in un progetto vuoto) con la spunta per copiare prima le foto sul
/// Mac. Un foglio e non un `confirmationDialog`, che non può contenere una spunta.
struct ExternalImportSheet: View {
    let model: EditorModel
    let hasItems: Bool
    let copy: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label {
                Text(hasItems ? "Aggiungere le foto al progetto?" : "Importare le foto dal disco esterno?")
                    .font(.headline)
            } icon: {
                Image(systemName: "externaldrive").foregroundStyle(.secondary)
            }
            Text(hasItems ? "Le foto stanno su una scheda o un disco esterno. Puoi aggiungerle a questo progetto oppure aprirle in un nuovo progetto."
                          : "Le foto stanno su una scheda o un disco esterno. Copiandole sul Mac puoi continuare a modificarle anche dopo averlo espulso.")
                .fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(.secondary)
            Toggle("Copia le foto sul Mac prima di importarle", isOn: model.binding(\.copyBeforeImport))
                .toggleStyle(.checkbox)
            if copy {
                Text("Dopo sceglierai la cartella. Gli originali restano sul disco.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                // Annulla chiude solo il foglio: `onDismiss` senza scelta annulla l'import.
                Button("Annulla", role: .cancel) { model.showExternalImport = false }
                    .keyboardShortcut(.cancelAction)
                if hasItems {
                    Button("Nuovo progetto") { model.chooseExternalImport(.newProject) }
                    Button("Aggiungi al progetto") { model.chooseExternalImport(.append) }
                        .keyboardShortcut(.defaultAction)
                } else {
                    Button("Importa") { model.chooseExternalImport(.append) }
                        .keyboardShortcut(.defaultAction)
                }
            }
            .padding(.top, 4)
        }
        .padding(20)
        .frame(width: 420)
    }
}

// MARK: - Canvas

/// Unica vista che osserva il model a ogni evento: foto, guide, gesti e ritaglio.
/// Contiene anche gli effetti delle modifiche (cambio strumento, foto, formato) che
/// riguardano vista, ritaglio e clone.
struct EditorCanvas: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Scala dello schermo che ospita la finestra (C-04): `NSScreen.main` è quello della finestra
    /// key, sbagliato con due schermi di densità diversa.
    @Environment(\.displayScale) private var displayScale
    @Environment(\.colorSchemeContrast) private var contrast
    @ObservedObject var model: EditorModel
    @ObservedObject var viewState: EditorViewState
    /// Spazio + trascinamento al 100%: solo il canvas si aggiorna a ogni evento.
    @ObservedObject var offset: ViewOffset
    @ObservedObject var tools: EditorToolState
    @AppStorage(CanvasBackground.storageKey) private var canvasBackground = CanvasBackground.standard
    @State private var dragOrigin: EditState?
    @State private var magnifyOrigin: Double?
    @State private var viewDragOrigin: CGSize?
    @State private var hoverPoint: CGPoint?
    @FocusState private var canvasFocused: Bool

    // Scope animations to interface state; rendered pixels and gesture geometry
    // must always represent the current edit immediately.
    private var interfaceAnimation: Animation? {
        reduceMotion ? nil : .easeInOut(duration: 0.18)
    }

    var body: some View {
        content
            .disabled(model.isLoading)
            .allowsHitTesting(!model.isLoading)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(canvasBackground.color)
            .clipped()
            // Sfondo raggiungibile dalla finestra (#12): clic destro su foto o sfondo, stessa
            // preferenza di Vista › Sfondo.
            .contentShape(Rectangle())
            .contextMenu { CanvasBackgroundPicker().pickerStyle(.inline) }
            .animation(interfaceAnimation, value: model.preview != nil)
            .onChange(of: model.sourceURL) { _, _ in tools.cloneSource = nil; hoverPoint = nil; viewState.closeOriginal() }
            .onChange(of: viewState.showsOriginal) { _, showing in
                guard showing else { return }
                // Un gesto in corso appartiene alla foto modificata, che ora non è più a schermo.
                if dragOrigin != nil || magnifyOrigin != nil { model.endInteraction() }
                dragOrigin = nil; magnifyOrigin = nil; viewDragOrigin = nil; hoverPoint = nil
                model.prepareOriginalPreview()
            }
            // Se l'originale non si può preparare, l'errore compare e il canvas torna al risultato
            // invece di restare sull'indicatore sotto l'etichetta "Originale".
            .onChange(of: model.errorMessage) { _, message in
                if message != nil, model.originalPreview == nil { viewState.closeOriginal() }
            }
            .onChange(of: viewState.tool) { _, tool in
                if tool == .crop { tools.startCropMode() }
                else { tools.cropping = false; model.cancelCrop() }
                if tool != .tools { tools.cloneMode = false }
            }
            .onChange(of: viewState.viewAt100) { _, value in model.fullResolutionPreview = value }
            .onChange(of: model.documentGeneration) { _, _ in
                tools.cloneSource = nil; hoverPoint = nil; tools.cloneTarget = CGPoint(x: 0.5, y: 0.5)
                viewState.closeOriginal(); tools.resetView(); viewState.tool = .composition
            }
            .onChange(of: tools.cloneTarget) { _, _ in hoverPoint = nil }
            .onChange(of: model.preset) { _, _ in
                viewState.closeOriginal(); tools.cloneSource = nil; tools.resetView(); viewState.tool = .composition
            }
            .onChange(of: model.edit) { old, new in
                if viewState.tool == .crop {
                    // Livella e Autolivella cambiano solo la rotazione: la selezione trascinata
                    // resta, riportata nel nuovo contesto. Ogni altra modifica (annulla, ripristina)
                    // riparte dall'inquadratura corrente.
                    let onlyStraighten = old.straightenDegrees != new.straightenDegrees &&
                        old.zoom == new.zoom && old.quarterTurns == new.quarterTurns
                    tools.startCropMode(keeping: onlyStraighten ? model.cropTarget(for: tools.bottomOriginCropRect) : nil)
                }
                if tools.cloneSource != nil && (old.panX != new.panX || old.panY != new.panY || old.zoom != new.zoom ||
                    old.straightenDegrees != new.straightenDegrees || old.quarterTurns != new.quarterTurns) {
                    tools.cloneSource = nil
                }
            }
            .onChange(of: tools.cloneMode) { _, enabled in
                hoverPoint = nil
                if enabled && tools.cropping { tools.resetView() }
            }
            .onChange(of: model.isLoading) { _, loading in
                guard loading else { return }
                if dragOrigin != nil || magnifyOrigin != nil { model.endInteraction() }
                dragOrigin = nil; magnifyOrigin = nil; hoverPoint = nil
                viewState.closeOriginal(); tools.resetView(); viewState.tool = .composition
            }
    }

    @ViewBuilder private var content: some View {
        if viewState.showsOriginal, let document = model.document {
            originalCanvas(document: document)
                .transition(reduceMotion ? .identity : .opacity)
        } else if let image = model.preview {
            GeometryReader { proxy in
                let fitted = fittedCanvasSize(in: proxy.size)
                let backing = displayScale
                let fitScale = min(4, max(0.1, Double(fitted.width * backing / CGFloat(model.preset.width))))
                let size = viewState.viewAt100 ? CGSize(width: CGFloat(model.preset.width) * viewState.viewScale / backing, height: CGFloat(model.preset.height) * viewState.viewScale / backing) : fitted
                accessibleCanvas(image: tools.cropping ? (model.cropPreview ?? image) : image, size: size, container: proxy.size)
                    .offset(offset.value)
                    .overlay {
                        if tools.cropping, model.cropPreview != nil {
                            CropOverlayHost(selection: tools.crop, minimum: model.minimumCropSide,
                                            grid: viewState.showsCompositionGrid(model.gridStyle) ? model.gridStyle : .none,
                                            gridOpacity: model.gridOpacity)
                                // La selezione sta sopra il canvas: anche qui un clic dà il focus.
                                .simultaneousGesture(DragGesture(minimumDistance: 0).onChanged { _ in focusCanvas() })
                                .frame(width: size.width, height: size.height)
                                .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
                        }
                    }
                    .onAppear { updateFittedScale(fitScale) }
                    .onChange(of: fitScale) { _, scale in updateFittedScale(scale) }
            }
            .overlay { if let message = model.unavailableMessage { UnavailableNotice(message: message, locate: locateAction) } }
            .transition(reduceMotion ? .identity : .opacity)
        } else if let message = model.unavailableMessage {
            // Foto non disponibile senza miniatura (F-16): mai l'invito ad aprire foto.
            UnavailableNotice(message: message, locate: locateAction)
        } else if model.document == nil {
            ContentUnavailableView {
                Label("Dai spazio alle tue foto", systemImage: "crop.rotate")
            } description: {
                Text("Trascina qui una o più foto oppure aprile dal Mac.\nScegli un formato e trova la tua inquadratura.")
            } actions: {
                Button("Apri immagini…", action: model.chooseImage).controlSize(.large)
            }
            .transition(reduceMotion ? .identity : .opacity)
        } else {
            // Documento aperto senza ancora un fotogramma né una miniatura: solo lo sfondo,
            // mai l'invito ad aprire foto.
            Color.clear
        }
    }

    /// Mostra originale (#15): la foto intera nel suo rapporto d'aspetto, adattata alla finestra,
    /// senza gesti né guide. Finché l'originale non è pronto si vede solo un indicatore, mai
    /// il risultato modificato sotto l'etichetta "Originale".
    private func originalCanvas(document: ImageDocument) -> some View {
        GeometryReader { proxy in
            let ratio = CGFloat(document.pixelWidth) / CGFloat(document.pixelHeight)
            let available = CGSize(width: max(1, proxy.size.width - 64), height: max(1, proxy.size.height - 64))
            let width = min(available.width, available.height * ratio)
            let size = CGSize(width: width, height: width / ratio)
            Group {
                if let image = model.originalPreview {
                    Image(nsImage: image).resizable().interpolation(.high)
                        .frame(width: size.width, height: size.height)
                        .overlay(Rectangle().stroke(.white.opacity(0.2), lineWidth: 1))
                        .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
                } else {
                    ProgressView().controlSize(.small)
                }
            }
            .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(L10n.text("Originale"))
            .accessibilityValue(L10n.format("%d × %d px, senza modifiche", document.pixelWidth, document.pixelHeight))
            .accessibilityIdentifier("original-preview")
        }
        .overlay(alignment: .topLeading) {
            // Etichetta nel livello contenuto: fondo pieno, non vetro (ADR-013).
            Text("Originale")
                .font(.callout.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(.black.opacity(0.6), in: Capsule())
                .padding(12)
                .accessibilityHidden(true)
        }
    }

    /// Scrive la scala adattata solo quando cambia: `EditorViewState` è osservato anche da
    /// finestra e menu.
    /// Individua… per la foto selezionata non disponibile (#39), se si può avviare ora.
    private var locateAction: (() -> Void)? {
        guard let id = model.selectedItemID, model.canLocate(id) else { return nil }
        return { model.locate(id) }
    }

    private func updateFittedScale(_ scale: Double) {
        guard viewState.fittedViewScale != scale else { return }
        editorSignposter.emitEvent("Scala adattata")
        viewState.fittedViewScale = scale
    }

    // Opaque return types give the Swift 6.1 type checker a boundary between
    // rendering, decoration, gestures and accessibility, without AnyView.
    private func fittedCanvasSize(in container: CGSize) -> CGSize {
        let available = CGSize(width: max(1, container.width - 64), height: max(1, container.height - 64))
        let ratio = CGFloat(model.preset.width) / CGFloat(model.preset.height)
        let width = min(available.width, available.height * ratio)
        return CGSize(width: width, height: width / ratio)
    }

    private func canvasLayers(image: NSImage, size: CGSize) -> some View {
        ZStack {
            Image(nsImage: image).resizable().interpolation(.high)
            bannerGuide(size: size)
            if !tools.cropping { cloneOverlay(size: size) }
            if model.showDestinationGuides && model.preset.id.hasSuffix("-profile") {
                Circle().stroke(.white.opacity(0.75), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                    .allowsHitTesting(false)
            }
        }
    }

    @ViewBuilder private func bannerGuide(size: CGSize) -> some View {
        if model.showDestinationGuides && model.preset.id == "youtube-banner" {
            Rectangle().stroke(.white.opacity(0.85), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                .frame(width: size.width * 1235 / 2048, height: size.height * 338 / 1152)
                .overlay(alignment: .bottom) {
                    Text("Area sicura indicativa").font(.caption2).padding(3)
                        .background(.black.opacity(0.5)).foregroundStyle(.white)
                }
                .allowsHitTesting(false)
        }
    }

    @ViewBuilder private func cloneOverlay(size: CGSize) -> some View {
        if tools.cloneMode, let source = tools.cloneSource {
            Image(systemName: "plus.circle")
                .font(.system(size: 22)).foregroundStyle(.white)
                .shadow(color: .black, radius: 2)
                .position(x: source.x * size.width, y: (1 - source.y) * size.height)
                .allowsHitTesting(false)
        }
        if tools.cloneMode {
            let point = hoverPoint ?? tools.cloneTarget
            let diameter = min(size.width, size.height) * CGFloat(tools.cloneRadius * 2)
            Circle().stroke(.black, lineWidth: 3)
                .overlay(Circle().stroke(.white, lineWidth: 1))
                .frame(width: diameter, height: diameter)
                .position(x: point.x * size.width, y: (1 - point.y) * size.height)
                .allowsHitTesting(false)
        }
    }

    private func decoratedCanvas(image: NSImage, size: CGSize) -> some View {
        canvasLayers(image: image, size: size)
            .frame(width: size.width, height: size.height)
            .clipped()
            .overlay(Rectangle().stroke(.white.opacity(0.2), lineWidth: 1))
            .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
            .contentShape(Rectangle())
    }

    private func interactiveCanvas(image: NSImage, size: CGSize) -> some View {
        decoratedCanvas(image: image, size: size)
            .canvasCursor(canvasCursor)
            .gesture(panGesture(size: size))
            .onContinuousHover { phase in
                switch phase {
                case .active(let location):
                    if tools.cloneMode && !tools.cropping { hoverPoint = normalizedPoint(location, in: size) }
                case .ended: hoverPoint = nil
                }
            }
            .simultaneousGesture(cloneGesture(size: size))
            .simultaneousGesture(magnifyGesture)
            .simultaneousGesture(SpatialTapGesture(count: 2).onEnded { tap in
                guard model.canEdit, !tools.cloneMode, !tools.cropping else { return }
                let scale = CGFloat(model.preset.width) / displayScale / size.width
                viewState.viewOffset = viewState.viewAt100 ? .zero : CGSize(width: (size.width / 2 - tap.location.x) * scale, height: (size.height / 2 - tap.location.y) * scale)
                viewState.viewScale = 1
                viewState.viewAt100.toggle()
            })
    }

    /// Nel ritaglio il cursore lo decide la selezione (`CropOverlay`); fuori resta la freccia.
    private var canvasCursor: CanvasCursor {
        // Miniatura di una foto non disponibile: niente da trascinare.
        if tools.cropping || model.unavailableMessage != nil { return .arrow }
        if tools.cloneMode { return .crosshair }
        return dragOrigin == nil && viewDragOrigin == nil ? .openHand : .closedHand
    }

    private func panGesture(size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 1).onChanged { value in
            // Una foto non disponibile (F-16) mostra solo la miniatura: nessun gesto (C-01).
            guard model.canEdit, !tools.cloneMode, !tools.cropping else { return }
            if viewState.viewAt100 && CGEventSource.keyState(.combinedSessionState, key: 49) {
                if viewDragOrigin == nil { viewDragOrigin = viewState.viewOffset }
                viewState.viewOffset = CGSize(width: viewDragOrigin!.width + value.translation.width, height: viewDragOrigin!.height + value.translation.height)
                return
            }
            if dragOrigin == nil {
                model.beginInteraction()
                model.checkpoint(); model.clearCloneStrokes(); tools.cloneSource = nil; dragOrigin = model.edit
            }
            guard let origin = dragOrigin else { return }
            model.pan(from: origin, translationX: Double(value.translation.width / size.width),
                      translationY: -Double(value.translation.height / size.height))
        }.onEnded { _ in
            if dragOrigin != nil { model.endInteraction() }
            dragOrigin = nil; viewDragOrigin = nil
        }
    }

    private func cloneGesture(size: CGSize) -> some Gesture {
        SpatialTapGesture().onEnded { value in
            guard model.canEdit, tools.cloneMode, !tools.cropping else { return }
            canvasFocused = true
            let point = normalizedPoint(value.location, in: size)
            tools.cloneTarget = point
            if NSEvent.modifierFlags.contains(.option) || tools.cloneSource == nil {
                tools.cloneSource = point
            } else if let source = tools.cloneSource {
                model.addClone(source: source, target: point, radius: tools.cloneRadius)
            }
        }
    }

    private var magnifyGesture: some Gesture {
        MagnifyGesture().onChanged { value in
            guard model.canEdit, !tools.cropping, !tools.cloneMode else { return }
            if magnifyOrigin == nil {
                model.beginInteraction()
                model.checkpoint(); model.clearCloneStrokes(); tools.cloneSource = nil; magnifyOrigin = model.edit.zoom
            }
            // Dal model, con i suoi limiti e `canEdit` (C-01): un solo passo di cronologia,
            // preso all'inizio del gesto, e nessun debounce (ADR-008).
            model.setZoom((magnifyOrigin ?? 1) * value.magnification, recordUndo: false)
        }.onEnded { _ in
            if magnifyOrigin != nil { model.endInteraction() }
            magnifyOrigin = nil
        }
    }

    private func normalizedPoint(_ point: CGPoint, in size: CGSize) -> CGPoint {
        CGPoint(x: min(1, max(0, point.x / size.width)), y: min(1, max(0, 1 - point.y / size.height)))
    }

    /// Focus al canvas. Un campo dell'inspector in modifica (editor di campo di AppKit) resta
    /// first responder anche se `canvasFocused` diventa vero: si chiude prima la modifica, che
    /// conferma il valore scritto, poi il focus torna al canvas al giro successivo.
    private func focusCanvas() {
        if let window = model.hostWindow, let editor = window.firstResponder as? NSTextView, editor.isFieldEditor {
            window.makeFirstResponder(nil)
            canvasFocused = false
            DispatchQueue.main.async { canvasFocused = true }
        } else if !canvasFocused {
            canvasFocused = true
        }
    }

    private func accessibleCanvas(image: NSImage, size: CGSize, container: CGSize) -> some View {
        interactiveCanvas(image: image, size: size)
            // Un clic o un trascinamento sulla foto (anche sulla selezione del ritaglio) le dà il
            // focus e lo toglie a un campo dell'inspector: dopo aver scritto Livella, Invio
            // torna ad applicare il ritaglio.
            .simultaneousGesture(DragGesture(minimumDistance: 0).onChanged { _ in focusCanvas() })
            // Anello di focus attorno alla foto, fuori dai pixel (A-01): l'anello di sistema
            // seguirebbe l'intera area del canvas. Più marcato con Aumenta contrasto. Solo con la
            // navigazione da tastiera di sistema attiva, come gli anelli dei controlli: con il
            // mouse il focus arriva dal clic sulla foto e l'anello sembrerebbe una selezione.
            // Si rilegge a ogni cambio di focus, quando il corpo si ricalcola.
            .overlay {
                RoundedRectangle(cornerRadius: 4)
                    .strokeBorder(Color.accentColor.opacity(contrast == .increased ? 1 : 0.6), lineWidth: 3)
                    .padding(-6)
                    .opacity(canvasFocused && NSApp.isFullKeyboardAccessEnabled ? 1 : 0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .position(x: container.width / 2, y: container.height / 2)
            .focusable()
            .focusEffectDisabled()
            .focused($canvasFocused)
            // ⇧ + frecce nel ritaglio ingrandiscono o riducono la selezione (A-02); prima di
            // `onMoveCommand`, che altrimenti la sposterebbe.
            .onKeyPress(keys: [.upArrow, .downArrow, .leftArrow, .rightArrow]) { press in
                guard tools.cropping, press.modifiers.contains(.shift) else { return .ignored }
                let grow = press.key == .upArrow || press.key == .rightArrow
                tools.resizeCrop(by: grow ? 0.01 : -0.01)
                return .handled
            }
            .onMoveCommand(perform: moveCanvas)
            .onKeyPress(characters: RatingKeys.characters) { RatingKeys.handle($0, model: model) }
            .onKeyPress(.space) {
                guard tools.cloneMode else { return .ignored }
                hoverPoint = nil
                tools.applyCloneAtTarget()
                return .handled
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Anteprima dell’immagine")
            .accessibilityHint(canvasAccessibilityHint)
            .accessibilityActions { canvasAccessibilityActions }
            .accessibilityIdentifier("image-preview")
    }

    /// Azioni VoiceOver del canvas (A-04): il nome di Sposta dice cosa si sposta nello strumento
    /// attivo; timbro e dimensione della selezione solo dove agiscono.
    @ViewBuilder private var canvasAccessibilityActions: some View {
        let target = tools.cropping ? CanvasMoveTarget.selection : tools.cloneMode ? .cloneTarget : .framing
        Button(target.title(.left)) { move(horizontal: -0.01, vertical: 0) }
        Button(target.title(.right)) { move(horizontal: 0.01, vertical: 0) }
        Button(target.title(.up)) { move(horizontal: 0, vertical: 0.01) }
        Button(target.title(.down)) { move(horizontal: 0, vertical: -0.01) }
        if tools.cloneMode && !tools.cropping {
            Button(L10n.text("Scegli sorgente o applica timbro")) { hoverPoint = nil; tools.applyCloneAtTarget() }
        }
        if tools.cropping {
            Button(L10n.text("Ingrandisci selezione")) { tools.resizeCrop(by: 0.01) }
            Button(L10n.text("Riduci selezione")) { tools.resizeCrop(by: -0.01) }
        }
    }

    private var canvasAccessibilityHint: String {
        if tools.cropping {
            return L10n.text("Usa le frecce per spostare la selezione e Maiuscole con le frecce per ingrandirla o ridurla. Invio applica il ritaglio, Esc lo annulla.")
        }
        return tools.cloneMode
            ? L10n.text("Usa le frecce per spostare la destinazione e Spazio per scegliere la sorgente o applicare un timbro. Le coordinate sono disponibili nei controlli del clone.")
            : L10n.text("Usa le frecce o i pulsanti Sposta foto per spostare l’inquadratura. Usa Zoom per ingrandire.")
    }

    private func move(horizontal: Double, vertical: Double) {
        hoverPoint = nil
        tools.move(horizontal: horizontal, vertical: vertical)
    }

    private func moveCanvas(_ direction: MoveCommandDirection) {
        switch direction {
        case .left: move(horizontal: -0.01, vertical: 0)
        case .right: move(horizontal: 0.01, vertical: 0)
        case .up: move(horizontal: 0, vertical: 0.01)
        case .down: move(horizontal: 0, vertical: -0.01)
        @unknown default: break
        }
    }
}

/// Cosa spostano frecce e azioni Sposta del canvas nello strumento attivo (A-04).
private enum CanvasMoveTarget {
    case framing, selection, cloneTarget

    func title(_ direction: MoveCommandDirection) -> String {
        switch (self, direction) {
        case (.framing, .left): return L10n.text("Sposta a sinistra")
        case (.framing, .right): return L10n.text("Sposta a destra")
        case (.framing, .up): return L10n.text("Sposta in alto")
        case (.framing, _): return L10n.text("Sposta in basso")
        case (.selection, .left): return L10n.text("Sposta selezione a sinistra")
        case (.selection, .right): return L10n.text("Sposta selezione a destra")
        case (.selection, .up): return L10n.text("Sposta selezione in alto")
        case (.selection, _): return L10n.text("Sposta selezione in basso")
        case (.cloneTarget, .left): return L10n.text("Sposta destinazione a sinistra")
        case (.cloneTarget, .right): return L10n.text("Sposta destinazione a destra")
        case (.cloneTarget, .up): return L10n.text("Sposta destinazione in alto")
        case (.cloneTarget, _): return L10n.text("Sposta destinazione in basso")
        }
    }
}

/// Rettangolo del ritaglio: l'unica vista che si aggiorna a ogni movimento di una maniglia.
private struct CropOverlayHost: View {
    @ObservedObject var selection: CropSelectionState
    let minimum: CGFloat
    let grid: CompositionGrid
    let gridOpacity: Double

    var body: some View {
        CropOverlay(rect: $selection.rect, minimum: minimum, grid: grid, gridOpacity: gridOpacity)
    }
}

// MARK: - Inspector

/// Inspector `Form`: legge `InspectorValues`, che il pan non cambia. Riceve lo strumento
/// come valore dalla radice, così lo spostamento della vista non lo ricalcola.
struct EditorInspector: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let model: EditorModel
    @ObservedObject var tools: EditorToolState
    let tool: EditorTool
    /// Mostra originale (#15): le modifiche sono sospese finché si vede l'originale.
    let locked: Bool
    @StateObject private var slice: ModelSlice<InspectorValues>
    @State private var showSourceDetails = false
    @State private var showExportDetails = false

    /// Righe di Dettagli esportazione, chiavi di `Localizable.strings`.
    private static let exportDetails = [
        "JPEG: compressione con perdita, qualità iniziale 95%",
        "PNG: pixel del risultato senza perdita",
        "Colori sRGB",
        "Trasparenza su bianco",
        "Ingrandire non aggiunge dettaglio",
        "I social possono ricomprimere il file",
    ]

    init(model: EditorModel, tools: EditorToolState, tool: EditorTool, locked: Bool = false) {
        self.model = model
        _tools = ObservedObject(wrappedValue: tools)
        self.tool = tool
        self.locked = locked
        _slice = StateObject(wrappedValue: ModelSlice(model: model, read: InspectorValues.init))
    }

    private var state: InspectorValues { slice.values }
    private var editingDisabled: Bool { state.editingDisabled || locked }
    private var interfaceAnimation: Animation? { reduceMotion ? nil : .easeInOut(duration: 0.18) }

    var body: some View {
        Form {
            formatSection
            switch tool {
            case .composition: compositionSection
            case .crop: cropSection
            case .tools: cloneSection
            }
            if tool != .tools && hasDestinationGuides { guidesSection }
            exportSection
        }
        .formStyle(.grouped)
        .animation(interfaceAnimation, value: tools.cloneMode)
        .animation(interfaceAnimation, value: state.cloneStrokeCount == 0)
    }

    private var formatSection: some View {
        Section(L10n.text("Formato social")) {
            LabeledContent(L10n.text("Piattaforma"), value: L10n.text(state.preset.platform.rawValue))
            LabeledContent(L10n.text("Dimensioni"), value: state.preset.sizeDescription)
            DisclosureGroup(L10n.text("Fonte del formato"), isExpanded: $showSourceDetails) {
                Text(state.preset.referenceNote).font(.callout)
                Text(state.preset.verificationNote).font(.caption).foregroundStyle(.secondary)
                Link(L10n.text("Specifiche della piattaforma ↗"), destination: state.preset.referenceURL)
            }
        }
    }

    private var straightenAdjustment: some View {
        PrecisionAdjustment(title: L10n.text("Livella"), value: state.straighten, range: EditState.straightenRange, step: 0.1, initial: 0, digits: 1, unit: "°",
                            update: model.setStraighten, begin: model.beginInteraction, end: model.endInteraction,
                            textFocus: tools.setTextFocus)
    }

    @ViewBuilder private var autoLevelControls: some View {
        Button(state.isAutoLeveling ? L10n.text("Analisi…") : L10n.text("Autolivella"), systemImage: "level", action: model.autoLevel)
            .disabled(state.isAutoLeveling || state.isLoading)
            .accessibilityIdentifier("auto-level")
            .help(L10n.text("Stima l’orizzonte sul Mac. Controlla il risultato; puoi annullare con ⌘Z."))
        if let message = state.autoLevelMessage {
            Text(message).font(.caption).foregroundStyle(.secondary)
                .accessibilityIdentifier("auto-level-result")
        }
    }

    private var compositionSection: some View {
        Section(L10n.text("Inquadratura")) {
            PrecisionAdjustment(title: L10n.text("Zoom"), value: state.zoom, range: EditState.zoomRange, step: 0.01, initial: 1, digits: 0, unit: "×",
                                update: model.setZoom, begin: model.beginInteraction, end: model.endInteraction,
                                textFocus: tools.setTextFocus)
            straightenAdjustment
            autoLevelControls
            DisclosureGroup(L10n.text("Sposta foto")) {
                HStack {
                    Button(L10n.text("Sposta a sinistra"), systemImage: "arrow.left") { tools.move(horizontal: -0.01, vertical: 0) }
                    Button(L10n.text("Sposta a destra"), systemImage: "arrow.right") { tools.move(horizontal: 0.01, vertical: 0) }
                    Button(L10n.text("Sposta in alto"), systemImage: "arrow.up") { tools.move(horizontal: 0, vertical: 0.01) }
                    Button(L10n.text("Sposta in basso"), systemImage: "arrow.down") { tools.move(horizontal: 0, vertical: -0.01) }
                }
                .labelStyle(.iconOnly)
                Text("Passi dell’1% della tela. Puoi anche trascinare la foto o usare le frecce quando l’anteprima ha il focus.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Button(L10n.text("Azzera modifiche"), systemImage: "arrow.counterclockwise", action: model.reset)
                .help(L10n.text("Ripristina l’inquadratura iniziale ed elimina i timbri. Puoi annullare con ⌘Z."))
        }
        .disabled(editingDisabled)
    }

    private var hasDestinationGuides: Bool { state.preset.hasDestinationGuides }

    private var cropSection: some View {
        Section(L10n.text("Ritaglia")) {
            straightenAdjustment
            autoLevelControls
            // La griglia guida la scelta del ritaglio: compare solo qui, dentro la selezione (#13).
            Picker(L10n.text("Griglia"), selection: model.binding(\.gridStyle)) {
                ForEach(CompositionGrid.allCases) { grid in Text(grid.title).tag(grid) }
            }
            .accessibilityIdentifier("composition-grid")
            if state.gridStyle != .none {
                LabeledContent(L10n.text("Opacità griglia")) {
                    ResettableSlider(value: model.binding(\.gridOpacity), range: 0.2...1, initial: 0.75)
                        .accessibilityLabel(L10n.text("Opacità griglia"))
                }
            }
            Text("Trascina dentro la selezione per spostarla; le frecce la spostano dell’1%.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Spacer()
                // Con il focus nel campo Livella Invio ed Esc restano al campo (come nel menu).
                // Rinomina dal titolo: anche quel campo riceve Invio ed Esc (`TextKeyForwarding`).
                Button(L10n.text("Annulla")) {
                    TextKeyForwarding.perform(unlessTextHandles: #selector(NSResponder.cancelOperation(_:)), tools.cancelCrop)
                }
                    .keyboardShortcut(tools.editingText ? nil : .cancelAction)
                Button(L10n.text("Applica")) {
                    TextKeyForwarding.perform(unlessTextHandles: #selector(NSResponder.insertNewline(_:)), tools.applyCrop)
                }
                    .keyboardShortcut(tools.editingText ? nil : .defaultAction)
                    .disabled(!state.hasCropPreview)
            }
        }
        .disabled(editingDisabled)
    }

    private var guidesSection: some View {
        // Le guide della destinazione restano indipendenti dalla griglia e visibili anche in Inquadratura.
        Section(L10n.text("Guide")) {
            Toggle(L10n.text("Guide della destinazione"), isOn: model.binding(\.showDestinationGuides))
                .help(L10n.text("Mostra guide indicative del ritaglio. Non vengono esportate."))
        }
        .disabled(editingDisabled)
    }

    private var cloneSection: some View {
        Section(L10n.text("Timbro clone")) {
            // Pulsante che resta acceso mentre lo strumento è attivo, come negli editor: VoiceOver
            // lo legge come interruttore con il suo stato.
            Toggle(isOn: $tools.cloneMode) {
                Label { Text("Strumento clone") } icon: { CloneToolIcon().frame(width: 16, height: 16) }
            }
            .toggleStyle(.button)
            .controlSize(.large)
            .help(L10n.text("Strumento clone"))
            .accessibilityIdentifier("clone-mode")
            if tools.cloneMode {
                Text(tools.cloneSource == nil ? L10n.text("Fai clic nella foto per scegliere la sorgente.") : L10n.text("Fai clic sull’area da coprire. Tieni premuto Opzione e fai clic per cambiare sorgente."))
                    .font(.callout).foregroundStyle(.secondary)
                LabeledContent(L10n.text("Raggio del timbro")) {
                    HStack {
                        ResettableSlider(value: $tools.cloneRadius, range: 0.005...0.15, initial: 0.035)
                            .accessibilityLabel(L10n.text("Raggio del timbro"))
                        Text(tools.cloneRadius.formatted(.percent.precision(.fractionLength(1)))).monospacedDigit()
                    }
                }
                Text("Percentuale del lato corto dell’immagine.").font(.caption).foregroundStyle(.secondary)
                Button(L10n.text("Cambia sorgente"), action: tools.clearCloneSource)
                    .disabled(tools.cloneSource == nil)
                DisclosureGroup(L10n.text("Posizione del timbro")) {
                    Text("Coordinate in percentuale, dall’angolo in basso a sinistra.").font(.caption).foregroundStyle(.secondary)
                    coordinateFields(title: L10n.text("Destinazione"), point: $tools.cloneTarget)
                    if let source = tools.cloneSource {
                        coordinateFields(title: L10n.text("Sorgente"), point: Binding(get: { source }, set: { tools.cloneSource = $0 }))
                    }
                    HStack {
                        Button(L10n.text("Usa destinazione come sorgente")) { tools.cloneSource = tools.cloneTarget }
                        Button(L10n.text("Applica timbro"), action: tools.applyCloneAtTarget).disabled(tools.cloneSource == nil)
                    }
                }
            }
            if state.cloneStrokeCount > 0 {
                Button(L10n.format("Elimina timbri (%d)", state.cloneStrokeCount), action: tools.deleteCloneStrokes)
            }
            Text("Cambiare inquadratura o formato elimina i timbri. Premi ⌘Z per annullare la modifica e recuperarli.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .disabled(editingDisabled)
    }

    private var exportSection: some View {
        Section {
            Picker(L10n.text("Nitidezza schermo"), selection: Binding(get: { state.sharpening }, set: model.setSharpening)) {
                Text("Nessuna").tag(OutputSharpening.none)
                Text("Bassa").tag(OutputSharpening.low)
                Text("Standard").tag(OutputSharpening.standard)
                Text("Alta").tag(OutputSharpening.high)
            }
            .disabled(editingDisabled)
            Picker(L10n.text("Formato file"), selection: model.binding(\.png)) {
                Text("JPEG").tag(false)
                Text("PNG").tag(true)
            }
            .pickerStyle(.segmented)
            if !state.png {
                LabeledContent(L10n.text("Qualità JPEG")) {
                    HStack {
                        ResettableSlider(value: model.binding(\.jpegQuality), range: 0.6...1, initial: 0.95)
                            .accessibilityLabel(L10n.text("Qualità JPEG"))
                        Text(state.jpegQuality.formatted(.percent.precision(.fractionLength(0)))).monospacedDigit()
                    }
                }
            }
            DisclosureGroup(L10n.text("Dettagli esportazione"), isExpanded: $showExportDetails) {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Self.exportDetails, id: \.self) { key in
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(verbatim: "•").accessibilityHidden(true)
                            Text(L10n.text(key))
                        }
                    }
                }
                .font(.caption).foregroundStyle(.secondary)
                .accessibilityElement(children: .combine)
            }
        } header: {
            Text(L10n.text("Esportazione"))
        } footer: {
            Text("Gli originali restano intatti. Le modifiche si salvano nel progetto.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func coordinateFields(title: String, point: Binding<CGPoint>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption.bold())
            HStack {
                ForEach([true, false], id: \.self) { isX in
                    let axis = isX ? "X" : "Y"
                    Text(axis)
                    TextField(axis, value: Binding(get: { (isX ? point.wrappedValue.x : point.wrappedValue.y) * 100 }, set: { value in
                        guard value.isFinite else { return }
                        var updated = point.wrappedValue
                        if isX { updated.x = min(100, max(0, value)) / 100 } else { updated.y = min(100, max(0, value)) / 100 }
                        point.wrappedValue = updated
                    }), format: .number.precision(.fractionLength(1)))
                    .textFieldStyle(.roundedBorder)
                    .labelsHidden()
                    .accessibilityLabel(L10n.format("%@, coordinata %@ in percentuale", title, axis))
                    .modifier(TextFocusReport(report: tools.setTextFocus))
                }
            }
        }
    }
}

/// Segnala a `EditorToolState` il focus di un campo di testo dell'inspector: finché si scrive,
/// le scorciatoie dei menu che il campo usa (↩, ⎋, ⌘⌫) restano al campo, perché AppKit le
/// controlla prima del campo.
private struct TextFocusReport: ViewModifier {
    let report: (Bool, UUID) -> Void
    @FocusState private var focused: Bool
    @State private var field = UUID()

    func body(content: Content) -> some View {
        content
            .focused($focused)
            .onChange(of: focused) { _, value in report(value, field) }
            // Applica o un cambio di strumento tolgono il campo ancora a fuoco: il focus non
            // torna falso da solo.
            .onDisappear { if focused { report(false, field) } }
    }
}

/// Sliders keep one undo step per drag; typed values and buttons are discrete edits.
/// `begin`/`end` delimitano il trascinamento dello slider: la miniatura della pellicola si
/// aggiorna solo alla fine.
private struct PrecisionAdjustment: View {
    let title: String
    let value: Double
    let range: ClosedRange<Double>
    let step: Double
    let initial: Double
    let digits: Int
    let unit: String
    let update: (Double, Bool) -> Bool
    var begin: () -> Void = {}
    var end: () -> Void = {}
    /// Focus del campo di testo: Invio, Esc e ⌘⌫ dei menu si tolgono mentre si scrive.
    var textFocus: (Bool, UUID) -> Void = { _, _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(title)
                Spacer()
                TextField(title, value: Binding(get: { unit == "×" ? value * 100 : value }, set: { _ = update(unit == "×" ? $0 / 100 : $0, true) }), format: .number.precision(.fractionLength(digits)))
                    .textFieldStyle(.roundedBorder).frame(width: 65).monospacedDigit().labelsHidden()
                    .accessibilityLabel(title)
                    .modifier(TextFocusReport(report: textFocus))
                Text(unit == "×" ? "%" : unit).foregroundStyle(.secondary).padding(.trailing, 12)
                Button { _ = update(initial, true) } label: { Image(systemName: "arrow.counterclockwise") }
                    .help(L10n.format("Reimposta %@", title)).accessibilityLabel(L10n.format("Reimposta %@", title))
                    .disabled(value == initial)
            }
            HStack(spacing: 6) {
                Button { _ = update(value - step, true) } label: { StepperSymbol(name: "minus") }
                    .accessibilityLabel(L10n.format("Riduci %@", title)).disabled(value <= range.lowerBound)
                ResettableSlider(value: Binding(get: { value }, set: { _ = update($0, false) }), range: range, initial: initial,
                                 begin: begin, checkpoint: { _ = update($0, true) }, end: end)
                    .accessibilityLabel(title)
                Button { _ = update(value + step, true) } label: { StepperSymbol(name: "plus") }
                    .accessibilityLabel(L10n.format("Aumenta %@", title)).disabled(value >= range.upperBound)
            }.controlSize(.small)
        }
    }
}

/// Simbolo dei pulsanti −/+ in un riquadro fisso: il glifo "minus" è più basso di "plus"
/// e senza riquadro il pulsante − risulterebbe meno alto del +.
private struct StepperSymbol: View {
    let name: String

    var body: some View {
        Image(systemName: name).frame(width: 12, height: 12)
    }
}

/// Messaggio sul canvas per una foto selezionata il cui originale non è raggiungibile (F-16).
/// Nel livello contenuto: fondo pieno come l'etichetta "Originale", non vetro (ADR-013).
struct UnavailableNotice: View {
    let message: String
    /// Individua… (#39); `nil` se non si può avviare ora (pannello già aperto, export in corso).
    var locate: (() -> Void)?

    var body: some View {
        VStack(spacing: 10) {
            VStack(spacing: 10) {
                Image(systemName: "externaldrive.badge.xmark")
                    .font(.system(size: 30))
                    .accessibilityHidden(true)
                Text(message)
                    .font(.callout.weight(.medium))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("unavailable-notice")
            if let locate {
                Button("Individua…", action: locate)
                    .accessibilityIdentifier("locate-original")
            }
        }
        .foregroundStyle(.white)
        // Pulsante leggibile sul fondo scuro dell'avviso in entrambi gli aspetti.
        .environment(\.colorScheme, .dark)
        .padding(.horizontal, 20).padding(.vertical, 16)
        .frame(maxWidth: 360)
        .background(.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 12))
    }
}
