import SocialFrame

/// Unico punto d'ingresso dell'app, condiviso da SwiftPM (`swift build`, `build-app.sh`) e dal
/// target app di `SocialFrame.xcodeproj` (ADR-019). Tutto il resto sta nella libreria `SocialFrame`.
@main
enum SocialFrameMain {
    static func main() {
        SocialFrameApp.main()
    }
}
