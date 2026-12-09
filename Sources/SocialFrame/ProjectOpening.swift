import AppKit
import UniformTypeIdentifiers

// Instradamento unico dei file aperti (#37, ADR-022): Finder e Dock (`application(_:open:)`),
// File › Apri…, pannello e trascinamento sulla finestra di un progetto. Un `.socialframe` si apre
// nella sua finestra; immagini e cartelle vanno al progetto destinatario, fissato prima di aprire
// qualunque progetto, oppure a un nuovo progetto.

enum OpenRouting {
    /// Progetto SocialFrame, riconosciuto dall'estensione: nei test e prima della registrazione
    /// del tipo né `UTType` né `isPackage` riconoscono un `.socialframe`.
    static func isProject(_ url: URL) -> Bool {
        url.pathExtension.lowercased() == ProjectFile.fileExtension
    }

    /// Pacchetto (progetto, libreria, bundle): non è una cartella di foto. Legge solo le
    /// proprietà del file.
    static func isPackage(_ url: URL) -> Bool {
        isProject(url) || (try? url.resourceValues(forKeys: [.isPackageKey]))?.isPackage == true
    }

    /// Divide i file ricevuti insieme in progetti e foto (o cartelle), nell'ordine. Funzione
    /// pura: decide solo dall'estensione.
    static func split(_ urls: [URL]) -> (projects: [URL], photos: [URL]) {
        (urls.filter(isProject), urls.filter { !isProject($0) })
    }

    /// File che il trascinamento sulla finestra di un progetto accetta (H-04): progetti, immagini
    /// (RAW compresi) e cartelle non pacchetto, come il pannello Apri…. Legge solo le proprietà
    /// del file; un elenco vuoto fa rifiutare il rilascio.
    static func droppable(_ urls: [URL]) -> [URL] {
        urls.filter { url in
            guard url.isFileURL else { return false }
            if isProject(url) { return true }
            if isPackage(url) { return false }
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .contentTypeKey])
            if values?.isDirectory == true { return true }
            let type = values?.contentType ?? UTType(filenameExtension: url.pathExtension)
            return type?.conforms(to: .image) == true
        }
    }
}

/// Esegue l'instradamento. Le due operazioni sui documenti sono iniettate: i test controllano
/// ordine e destinatario senza `NSDocumentController`.
@MainActor
struct ProjectOpener {
    /// Apre un progetto nella sua finestra (o porta in primo piano quella già aperta).
    var openProject: (URL) -> Void
    /// Crea un nuovo progetto "Senza titolo" con la sua finestra e ne restituisce il model.
    var newProject: () -> EditorModel?

    /// Le foto vanno a `target`, letto dal chiamante prima dell'apertura dei progetti, che può
    /// cambiare la finestra principale; senza destinatario a un nuovo progetto. Un solo import per
    /// tutte le foto ricevute insieme.
    func open(_ urls: [URL], photosInto target: EditorModel?) {
        let (projects, photos) = OpenRouting.split(urls)
        let target = target
        projects.forEach(openProject)
        guard !photos.isEmpty else { return }
        (target ?? newProject())?.open(photos)
    }

    /// Nuovo progetto con foto già scelte in un altro progetto (Aggiungi al progetto / Nuovo
    /// progetto): nessuna seconda domanda, la copia di F-17 avviene nel nuovo progetto.
    func newProject(with urls: [URL], copy: Bool) {
        newProject()?.importIntoNewProject(urls, copy: copy)
    }

    static let system = ProjectOpener(
        openProject: { url in
            NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, error in
                guard let error, !Self.isCancellation(error) else { return }
                NSDocumentController.shared.presentError(error)
            }
        },
        newProject: {
            do {
                return (try NSDocumentController.shared.openUntitledDocumentAndDisplay(true) as? SocialFrameProject)?.model
            } catch {
                NSDocumentController.shared.presentError(error)
                return nil
            }
        })

    private static func isCancellation(_ error: Error) -> Bool {
        (error as? CocoaError)?.code == .userCancelled
    }

    /// File › Apri…: progetti, foto e cartelle. Il destinatario delle foto è il progetto della
    /// finestra principale all'avvio del comando; il pannello si attacca alla sua finestra, o è
    /// indipendente senza progetti.
    static func showOpenPanel(for project: SocialFrameProject?) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image, .folder, UTType(exportedAs: SocialFrameProject.typeIdentifier)]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.prompt = L10n.text("Apri")
        panel.message = L10n.text("Scegli un progetto, una o più foto, oppure una cartella.")
        let target = project?.model
        let completion: (NSApplication.ModalResponse) -> Void = { [weak target] response in
            guard response == .OK else { return }
            ProjectOpener.system.open(panel.urls, photosInto: target)
        }
        if let window = target?.hostWindow {
            panel.beginSheetModal(for: window, completionHandler: completion)
        } else {
            panel.begin(completionHandler: completion)
        }
    }
}
