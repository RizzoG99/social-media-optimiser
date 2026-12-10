import XCTest
@testable import SocialFrame

/// Regole plurali di `Localizable.stringsdict`: le due lingue devono avere le stesse chiavi e il
/// riepilogo di Esporta tutto deve accordarsi al numero delle foto esportate.
final class ExportSummaryLocalizationTests: XCTestCase {
    private func stringsdictKeys(_ language: String) throws -> Set<String> {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let url = root.appendingPathComponent("Sources/SocialFrame/Resources/\(language).lproj/Localizable.stringsdict")
        let plist = try XCTUnwrap(PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: Any])
        return Set(plist.keys)
    }

    func testStringsdictKeysMatchBetweenItalianAndEnglish() throws {
        let it = try stringsdictKeys("it"), en = try stringsdictKeys("en")
        XCTAssertEqual(it.subtracting(en), [], "solo in it")
        XCTAssertEqual(en.subtracting(it), [], "solo in en")
    }

    func testItalianExportSummaryAgreesWithTheExportedCount() throws {
        let path = try XCTUnwrap(Bundle.module.path(forResource: "it", ofType: "lproj"))
        let format = try XCTUnwrap(Bundle(path: path)).localizedString(forKey: "Esportate %d foto su %d in %@", value: nil, table: nil)
        let locale = Locale(identifier: "it")
        XCTAssertEqual(String(format: format, locale: locale, 1, 1, "out"), "Esportata 1 foto su 1 in out")
        XCTAssertEqual(String(format: format, locale: locale, 1, 5, "out"), "Esportata 1 foto su 5 in out")
        XCTAssertEqual(String(format: format, locale: locale, 2, 5, "out"), "Esportate 2 foto su 5 in out")
        XCTAssertEqual(String(format: format, locale: locale, 0, 3, "out"), "Esportate 0 foto su 3 in out")
    }
}
