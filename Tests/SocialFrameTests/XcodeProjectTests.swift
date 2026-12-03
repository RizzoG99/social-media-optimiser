import Foundation
import XCTest

/// `SocialFrame.xcodeproj` è scritto a mano e non viene costruito da `swift test` (ADR-019).
/// Questi controlli colgono le divergenze dal package che la build Xcode non segnalerebbe:
/// una lingua nuova assente dal bundle principale, sorgenti duplicati, prodotto o
/// deployment target non allineati.
final class XcodeProjectTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private struct Project {
        let objects: [String: [String: Any]]
        let root: [String: Any]

        init() throws {
            let url = XcodeProjectTests.root.appendingPathComponent("SocialFrame.xcodeproj/project.pbxproj")
            let plist = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil)
            let dictionary = try XCTUnwrap(plist as? [String: Any])
            objects = try XCTUnwrap(dictionary["objects"] as? [String: [String: Any]])
            root = try XCTUnwrap(objects[XCTUnwrap(dictionary["rootObject"] as? String)])
        }

        func object(_ id: String) throws -> [String: Any] { try XCTUnwrap(objects[id], id) }
        func ids(_ object: [String: Any], _ key: String) -> [String] { object[key] as? [String] ?? [] }

        func appTarget() throws -> [String: Any] {
            let targets = try ids(root, "targets").map(object)
            XCTAssertEqual(targets.count, 1)
            return try XCTUnwrap(targets.first { $0["productType"] as? String == "com.apple.product-type.application" })
        }

        func phase(_ isa: String, of target: [String: Any]) throws -> [String: Any] {
            try XCTUnwrap(ids(target, "buildPhases").map(object).first { $0["isa"] as? String == isa }, isa)
        }

        /// Percorso dal livello del progetto, risalendo i gruppi.
        func path(of id: String) throws -> String {
            var components: [String] = []
            var current = id
            while true {
                let item = try object(current)
                if let path = item["path"] as? String { components.insert(path, at: 0) }
                guard let parent = objects.first(where: { ($0.value["children"] as? [String])?.contains(current) == true })?.key else { break }
                current = parent
            }
            return components.joined(separator: "/")
        }

        func buildSettings(of target: [String: Any]) throws -> [[String: Any]] {
            let list = try object(XCTUnwrap(target["buildConfigurationList"] as? String))
            return try ids(list, "buildConfigurations").map { try XCTUnwrap(object($0)["buildSettings"] as? [String: Any]) }
        }
    }

    private func languages() throws -> Set<String> {
        let resources = Self.root.appendingPathComponent("Sources/SocialFrame/Resources")
        let names = try FileManager.default.contentsOfDirectory(atPath: resources.path)
        return Set(names.filter { $0.hasSuffix(".lproj") }.map { String($0.dropLast(".lproj".count)) })
    }

    /// Il target app compila solo il punto d'ingresso condiviso con SwiftPM: le altre sorgenti
    /// arrivano dal prodotto del package, non da riferimenti duplicati.
    func testAppTargetCompilesOnlyTheSharedEntryPoint() throws {
        let project = try Project()
        let target = try project.appTarget()
        let files = try project.ids(project.phase("PBXSourcesBuildPhase", of: target), "files").map(project.object)
        let paths = try files.map { try project.path(of: XCTUnwrap($0["fileRef"] as? String)) }
        XCTAssertEqual(paths, ["App/SocialFrameMain.swift"])

        let products = try project.ids(target, "packageProductDependencies").map(project.object)
        XCTAssertEqual(products.compactMap { $0["productName"] as? String }, ["SocialFrameKit"])
        let manifest = try String(contentsOf: Self.root.appendingPathComponent("Package.swift"), encoding: .utf8)
        XCTAssertTrue(manifest.contains(#".library(name: "SocialFrameKit", targets: ["SocialFrame"])"#))
        XCTAssertTrue(manifest.contains(#"path: "App""#))
    }

    /// Le etichette SwiftUI letterali leggono il bundle principale: ogni file di ogni lingua
    /// del target `SocialFrame` deve arrivare anche nell'app costruita da Xcode, come fa
    /// `build-app.sh` copiando le cartelle `.lproj`.
    func testEveryUILocalizationIsCopiedIntoTheAppBundle() throws {
        let project = try Project()
        let target = try project.appTarget()
        let resources = try project.ids(project.phase("PBXResourcesBuildPhase", of: target), "files").map(project.object)
        var referenced: Set<String> = []
        for file in resources {
            let reference = try project.object(XCTUnwrap(file["fileRef"] as? String))
            let id = try XCTUnwrap(file["fileRef"] as? String)
            let children = project.ids(reference, "children")
            for child in children.isEmpty ? [id] : children {
                referenced.insert(try project.path(of: child))
            }
        }

        let languages = try languages()
        let resourcesDirectory = Self.root.appendingPathComponent("Sources/SocialFrame/Resources")
        var expected: Set<String> = []
        for language in languages {
            let folder = resourcesDirectory.appendingPathComponent("\(language).lproj")
            for name in try FileManager.default.contentsOfDirectory(atPath: folder.path) where !name.hasPrefix(".") {
                expected.insert("Sources/SocialFrame/Resources/\(language).lproj/\(name)")
            }
        }
        XCTAssertEqual(referenced.filter { $0.contains(".lproj/") }, expected)
        for path in referenced {
            XCTAssertTrue(FileManager.default.fileExists(atPath: Self.root.appendingPathComponent(path).path), path)
        }
        XCTAssertTrue(languages.isSubset(of: Set(project.root["knownRegions"] as? [String] ?? [])))
        XCTAssertEqual(project.root["developmentRegion"] as? String, "it")
    }

    /// Xcode usa `Resources/Info.plist` così com'è (`build-app.sh` invece riscrive le lingue):
    /// lingue, versione minima e identificatore devono già coincidere.
    func testBuildSettingsMatchInfoPlistAndPackage() throws {
        let project = try Project()
        let target = try project.appTarget()
        let info = try XCTUnwrap(NSDictionary(contentsOf: Self.root.appendingPathComponent("Resources/Info.plist")) as? [String: Any])
        XCTAssertEqual(Set(info["CFBundleLocalizations"] as? [String] ?? []), try languages())

        let projectList = try project.object(XCTUnwrap(project.root["buildConfigurationList"] as? String))
        let projectSettings = try project.ids(projectList, "buildConfigurations").map { try XCTUnwrap(project.object($0)["buildSettings"] as? [String: Any]) }
        let all = try zip(projectSettings, project.buildSettings(of: target)).map { $0.0.merging($0.1) { _, target in target } }
        XCTAssertEqual(all.count, 2)
        for settings in all {
            XCTAssertEqual(settings["INFOPLIST_FILE"] as? String, "Resources/Info.plist")
            XCTAssertEqual(settings["GENERATE_INFOPLIST_FILE"] as? String, "NO")
            XCTAssertEqual(settings["MACOSX_DEPLOYMENT_TARGET"] as? String, info["LSMinimumSystemVersion"] as? String)
            XCTAssertEqual(settings["PRODUCT_BUNDLE_IDENTIFIER"] as? String, info["CFBundleIdentifier"] as? String)
            XCTAssertEqual(settings["PRODUCT_NAME"] as? String, info["CFBundleExecutable"] as? String)
            XCTAssertEqual(settings["SWIFT_VERSION"] as? String, "5.0")
            // Con il nome predefinito il modulo dell'app si chiamerebbe `SocialFrame`, come la libreria che importa.
            XCTAssertEqual(settings["PRODUCT_MODULE_NAME"] as? String, "SocialFrameApp")
        }
    }

    func testSharedSchemeBuildsAndRunsTheAppTarget() throws {
        let project = try Project()
        let targetID = try XCTUnwrap(project.ids(project.root, "targets").first)
        let scheme = Self.root.appendingPathComponent("SocialFrame.xcodeproj/xcshareddata/xcschemes/SocialFrame.xcscheme")
        let document = try XMLDocument(contentsOf: scheme)
        let runnable = try document.nodes(forXPath: "//LaunchAction/BuildableProductRunnable/BuildableReference/@BlueprintIdentifier")
        XCTAssertEqual(runnable.compactMap(\.stringValue), [targetID])
        let built = try document.nodes(forXPath: "//BuildActionEntry/BuildableReference/@BlueprintIdentifier")
        XCTAssertEqual(built.compactMap(\.stringValue), [targetID])
    }
}
