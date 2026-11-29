import SwiftUI

/// Pellicola del set (F-12): miniature del risultato modificato, nel livello
/// contenuto come la striscia di Foto. Nessun vetro: solo controlli di sistema.
/// Legge `FilmstripValues` (ADR-016): un trascinamento non la ricalcola.
struct FilmstripView: View {
    let model: EditorModel
    @StateObject private var strip: ModelSlice<FilmstripValues>
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focused: Bool

    init(model: EditorModel) {
        self.model = model
        _strip = StateObject(wrappedValue: ModelSlice(model: model, read: FilmstripValues.init))
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                LazyHStack(spacing: 8) {
                    ForEach(strip.values.cells) { cell in
                        FilmstripCell(cell: cell, selected: cell.id == strip.values.selectedID, focused: focused) {
                            focused = true
                            model.select(cell.id)
                        }
                        .id(cell.id)
                        .contextMenu {
                            Button(L10n.text("Rimuovi dal set"), systemImage: "minus.circle", role: .destructive) {
                                model.requestRemoval(of: cell.id)
                            }
                            .disabled(strip.values.isExporting)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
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
            .onDeleteCommand {
                if let id = model.selectedItemID { model.requestRemoval(of: id) }
            }
            .onChange(of: strip.values.selectedID) { _, id in
                guard let id else { return }
                if reduceMotion { proxy.scrollTo(id, anchor: .center) }
                else { withAnimation(.easeInOut(duration: 0.18)) { proxy.scrollTo(id, anchor: .center) } }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(L10n.text("Pellicola"))
            .accessibilityIdentifier("filmstrip")
        }
    }
}

struct FilmstripCell: View {
    let cell: FilmstripValues.Cell
    let selected: Bool
    let focused: Bool
    let action: () -> Void

    static let thumbnailHeight: CGFloat = 64

    /// Larghezza dal formato della foto, non dalla miniatura: la cella non cambia quando
    /// la miniatura arriva o si aggiorna, e la pellicola non si ridispone (#11).
    static func thumbnailWidth(aspect: CGFloat) -> CGFloat {
        min(140, max(48, (thumbnailHeight * aspect).rounded()))
    }

    private var status: PhotoStatus { cell.status }
    var body: some View {
        Button(action: action) {
            thumbnail
                .frame(width: Self.thumbnailWidth(aspect: cell.aspect), height: Self.thumbnailHeight)
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .padding(3)
                .overlay {
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(selected ? Color.accentColor : Color.secondary.opacity(0.25),
                                      lineWidth: selected ? 3 : 1)
                }
                .overlay(alignment: .topTrailing) { badge.padding(6) }
                .padding(3)
                .overlay {
                    if selected && focused {
                        RoundedRectangle(cornerRadius: 9)
                            .strokeBorder(Color.accentColor.opacity(0.5), lineWidth: 3)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(cell.url.lastPathComponent)
        .accessibilityLabel(cell.url.lastPathComponent)
        .accessibilityValue(statusDescription)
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

    private var statusDescription: String {
        switch status {
        case .edited: return L10n.text("Modificata, non esportata")
        case .exported: return L10n.text("Esportata")
        case .unedited: return L10n.text("Nessuna modifica")
        }
    }
}
