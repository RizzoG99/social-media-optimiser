import SwiftUI

/// Pellicola del set (F-12): miniature del risultato modificato, nel livello
/// contenuto come la striscia di Foto. Nessun vetro: solo controlli di sistema.
/// Legge `FilmstripStore` (ADR-016, #47): il corpo dipende solo dall'elenco delle foto visibili
/// e ogni cella osserva i propri valori, quindi trascinare, cambiare foto o valutare
/// ricalcolano solo le celle coinvolte. Le celle ricevono solo riferimenti, mai chiusure, così
/// SwiftUI salta quelle che non cambiano.
struct FilmstripView: View {
    let model: EditorModel
    @StateObject private var store: FilmstripStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focused: Bool

    init(model: EditorModel) {
        self.model = model
        _store = StateObject(wrappedValue: FilmstripStore(model: model))
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                LazyHStack(spacing: 8) {
                    ForEach(store.ids, id: \.self) { id in
                        FilmstripItem(state: store.cell(id), store: store, model: model)
                            .id(id)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
            // Solo la cella attiva legge il focus (anello d'accento).
            .environment(\.filmstripFocused, focused)
            .overlay {
                if store.ids.isEmpty {
                    // Il filtro nasconde tutte le foto: l'editor resta sulla foto attiva.
                    HStack(spacing: 8) {
                        Text(L10n.text("Nessuna foto con questo filtro."))
                            .foregroundStyle(.secondary)
                        Button(L10n.text("Mostra tutte")) { model.filmstripFilter = .all }
                    }
                }
            }
            .frame(height: 92)
            // Come il canvas: niente miniature sotto l'inspector flottante.
            .clipped()
            .focusable()
            // L'anello di sistema seguirebbe la vista di scorrimento sotto
            // l'inspector: il focus si mostra sulla miniatura selezionata.
            .focusEffectDisabled()
            .focused($focused)
            .onMoveCommand { direction in
                switch direction {
                case .left: model.selectPrevious()
                case .right: model.selectNext()
                default: break
                }
            }
            .onKeyPress(characters: RatingKeys.characters) { RatingKeys.handle($0, model: model) }
            .onDeleteCommand {
                if let id = model.selectedItemID { model.requestRemoval(of: id) }
            }
            .onReceive(store.selection) { id in
                guard let id else { return }
                // Al giro successivo: una foto appena aggiunta o mostrata dal filtro ha già la
                // sua cella (l'elenco si pubblica nello stesso passaggio della selezione).
                DispatchQueue.main.async {
                    if reduceMotion { proxy.scrollTo(id, anchor: .center) }
                    else { withAnimation(.easeInOut(duration: 0.18)) { proxy.scrollTo(id, anchor: .center) } }
                }
            }
            .onAppear { store.requestFocus = { focused = true } }
            .contextMenu { FilmstripFilterPicker(model: model, filter: store.filter) }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(L10n.text("Pellicola"))
            .accessibilityIdentifier("filmstrip")
        }
    }
}

/// Selettore Mostra dei menu contestuali. `filter` non serve al disegno (il binding legge il
/// model) ma fa ricostruire il menu quando il filtro cambia: né la pellicola né le celle
/// dipendono altrimenti dal filtro (#47).
private struct FilmstripFilterPicker: View {
    let model: EditorModel
    let filter: FilmstripFilter

    var body: some View {
        Picker(L10n.text("Mostra"), selection: model.binding(\.filmstripFilter)) {
            ForEach(FilmstripFilter.allCases) { filter in Text(filter.title).tag(filter) }
        }
    }
}

private struct FilmstripFocusedKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Vero mentre la pellicola ha il focus: lo legge solo l'anello della cella attiva.
    var filmstripFocused: Bool {
        get { self[FilmstripFocusedKey.self] }
        set { self[FilmstripFocusedKey.self] = newValue }
    }
}

/// Una cella con il suo menu contestuale. Osserva solo i propri valori (#47).
private struct FilmstripItem: View {
    @ObservedObject var state: FilmstripCellState
    let store: FilmstripStore
    let model: EditorModel

    var body: some View {
        let cell = state.values
        FilmstripCell(cell: cell) {
            store.requestFocus()
            model.select(cell.id)
        }
        .contextMenu {
            Button(L10n.text("Mi piace"), systemImage: "hand.thumbsup") { model.setRating(.liked, for: cell.id) }
                .disabled(cell.rating == .liked || !cell.canRate)
            Button(L10n.text("Non mi piace"), systemImage: "hand.thumbsdown") { model.setRating(.rejected, for: cell.id) }
                .disabled(cell.rating == .rejected || !cell.canRate)
            Button(L10n.text("Togli valutazione")) { model.setRating(.none, for: cell.id) }
                .disabled(cell.rating == .none || !cell.canRate)
            Divider()
            FilmstripFilterPicker(model: model, filter: cell.filter)
            Divider()
            // Solo per una foto non disponibile (#39); il model ricontrolla.
            if !cell.availability.isAvailable {
                Button(L10n.text("Individua…")) { model.locate(cell.id) }
                    .disabled(cell.isExporting)
            }
            Button(L10n.text("Rimuovi dal progetto"), systemImage: "minus.circle", role: .destructive) {
                model.requestRemoval(of: cell.id)
            }
            .disabled(cell.isExporting)
        }
    }
}

/// Anello d'accento della cella attiva mentre la pellicola ha il focus. Vista propria: solo
/// la cella attiva dipende dal focus.
private struct FilmstripFocusRing: View {
    @Environment(\.filmstripFocused) private var focused
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        if focused {
            // Pieno con Aumenta contrasto (A-01), come l'anello del canvas.
            RoundedRectangle(cornerRadius: 9)
                .strokeBorder(Color.accentColor.opacity(contrast == .increased ? 1 : 0.5), lineWidth: 3)
        }
    }
}

/// Tasti di valutazione di Lightroom Classic (#16): P Mi piace, X Non mi piace, U togli
/// valutazione; con ⇧ P e X passano alla foto successiva. Solo su canvas e pellicola: nei
/// campi di testo si scrive (ADR-018).
enum RatingKeys {
    static let characters = CharacterSet(charactersIn: "pPxXuU")

    @MainActor static func handle(_ press: KeyPress, model: EditorModel) -> KeyPress.Result {
        // ⌘X, ⌥P e simili restano ai comandi di sistema.
        guard press.modifiers.subtracting([.shift, .capsLock]).isEmpty else { return .ignored }
        let advance = press.modifiers.contains(.shift)
        switch press.characters.lowercased() {
        case "p": model.setRating(.liked, advance: advance)
        case "x": model.setRating(.rejected, advance: advance)
        case "u" where !advance: model.setRating(.none)
        default: return .ignored
        }
        return .handled
    }
}

struct FilmstripCell: View {
    let cell: FilmstripValues.Cell
    let action: () -> Void
    private var selected: Bool { cell.selected }

#if DEBUG
    /// Solo per i test (#47): chiamata a ogni valutazione del corpo di una cella.
    @MainActor static var bodyEvaluated: ((PhotoItem.ID) -> Void)?
#endif

    static let thumbnailHeight: CGFloat = 64
    @Environment(\.colorSchemeContrast) private var contrast

    /// Opacità della miniatura: le foto "Non mi piace" sono attenuate, meno con Aumenta
    /// contrasto. L'attenuazione non è mai l'unico segnale: c'è anche il badge (#16).
    static func thumbnailOpacity(rating: PhotoRating, increasedContrast: Bool) -> Double {
        guard rating == .rejected else { return 1 }
        return increasedContrast ? 0.6 : 0.4
    }

    /// Larghezza dal formato della foto, non dalla miniatura: la cella non cambia quando
    /// la miniatura arriva o si aggiorna, e la pellicola non si ridispone (#11).
    static func thumbnailWidth(aspect: CGFloat) -> CGFloat {
        min(140, max(48, (thumbnailHeight * aspect).rounded()))
    }

    private var status: PhotoStatus { cell.status }
    var body: some View {
#if DEBUG
        let _ = Self.bodyEvaluated?(cell.id)
#endif
        Button(action: action) {
            thumbnail
                .frame(width: Self.thumbnailWidth(aspect: cell.aspect), height: Self.thumbnailHeight)
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .opacity(Self.thumbnailOpacity(rating: cell.rating, increasedContrast: contrast == .increased))
                .padding(3)
                .overlay {
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(selected ? Color.accentColor : Color.secondary.opacity(0.25),
                                      lineWidth: selected ? 3 : 1)
                }
                .overlay(alignment: .topTrailing) { badge.padding(6) }
                .overlay(alignment: .bottomLeading) { ratingBadge.padding(6) }
                .overlay(alignment: .bottomTrailing) { availabilityBadge.padding(6) }
                .padding(3)
                .overlay {
                    if selected { FilmstripFocusRing() }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(cell.url.lastPathComponent)
        .accessibilityLabel(cell.url.lastPathComponent)
        .accessibilityValue(Self.accessibilityValue(rating: cell.rating, status: status, availability: cell.availability))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("filmstrip-\(cell.url.lastPathComponent)")
    }

    @ViewBuilder private var thumbnail: some View {
        if let image = cell.thumbnail {
            Image(nsImage: image).resizable().interpolation(.medium).aspectRatio(contentMode: .fit)
        } else {
            RoundedRectangle(cornerRadius: 4).fill(.quaternary)
                .overlay { ProgressView().controlSize(.small) }
        }
    }

    @ViewBuilder private var badge: some View {
        switch status {
        case .edited:
            Image(systemName: "pencil.circle.fill")
                .symbolRenderingMode(.palette)
                .foregroundStyle(.white, .orange)
                .font(.system(size: 13))
                .shadow(color: .black.opacity(0.4), radius: 1)
                .help(L10n.text("Modificata, non esportata"))
        case .exported:
            Image(systemName: "checkmark.circle.fill")
                .symbolRenderingMode(.palette)
                .foregroundStyle(.white, .green)
                .font(.system(size: 13))
                .shadow(color: .black.opacity(0.4), radius: 1)
                .help(L10n.text("Esportata"))
        case .unedited:
            EmptyView()
        }
    }

    @ViewBuilder private var ratingBadge: some View {
        switch cell.rating {
        case .liked:
            Image(systemName: "hand.thumbsup.circle.fill")
                .symbolRenderingMode(.palette)
                .foregroundStyle(.white, .blue)
                .font(.system(size: 13))
                .shadow(color: .black.opacity(0.4), radius: 1)
                .help(L10n.text("Mi piace"))
        case .rejected:
            Image(systemName: "hand.thumbsdown.circle.fill")
                .symbolRenderingMode(.palette)
                .foregroundStyle(.white, .red)
                .font(.system(size: 13))
                .shadow(color: .black.opacity(0.4), radius: 1)
                .help(L10n.text("Non mi piace"))
        case .none:
            EmptyView()
        }
    }

    /// Foto non disponibile (F-16): badge proprio, distinto dall'attenuazione di "Non mi piace".
    @ViewBuilder private var availabilityBadge: some View {
        if let description = cell.availability.shortDescription {
            Image(systemName: "externaldrive.badge.xmark")
                .symbolRenderingMode(.palette)
                .foregroundStyle(.white, .gray)
                .font(.system(size: 12, weight: .semibold))
                .padding(2)
                .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 4))
                .help(description)
        }
    }

    /// Valore letto da VoiceOver: disponibilità, se manca l'originale, valutazione, se c'è, e
    /// stato di esportazione. Il badge non è mai l'unico segnale.
    static func accessibilityValue(rating: PhotoRating, status: PhotoStatus,
                                   availability: PhotoAvailability = .available) -> String {
        let rated: String? = switch rating {
        case .liked: L10n.text("Mi piace")
        case .rejected: L10n.text("Non mi piace")
        case .none: nil
        }
        return [availability.shortDescription, rated, statusDescription(status)].compactMap { $0 }.joined(separator: ", ")
    }

    private static func statusDescription(_ status: PhotoStatus) -> String {
        switch status {
        case .edited: return L10n.text("Modificata, non esportata")
        case .exported: return L10n.text("Esportata")
        case .unedited: return L10n.text("Nessuna modifica")
        }
    }
}
