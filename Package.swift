// swift-tools-version: 6.0
import PackageDescription
// `SocialFrame` è una libreria: la usano il punto d'ingresso `App/` (prodotto eseguibile
// `SocialFrame`, costruito da build-app.sh) e il target app di SocialFrame.xcodeproj (ADR-019).
let package = Package(
    name: "SocialFrame",
    defaultLocalization: "it",
    platforms: [.macOS(.v14)],
    products: [.library(name: "SocialCore", targets: ["SocialCore"]), .library(name: "SocialFrameKit", targets: ["SocialFrame"]), .executable(name: "SocialFrame", targets: ["SocialFrameApp"])],
    targets: [.target(name: "SocialCore", resources: [.process("Resources")]), .target(name: "SocialFrame", dependencies: ["SocialCore"], resources: [.process("Resources")]), .executableTarget(name: "SocialFrameApp", dependencies: ["SocialFrame"], path: "App"), .testTarget(name: "SocialCoreTests", dependencies: ["SocialCore"], resources: [.copy("Fixtures")]), .testTarget(name: "SocialFrameTests", dependencies: ["SocialFrame", "SocialCore"], exclude: ["Fixtures"])],
    swiftLanguageModes: [.v5]
)
