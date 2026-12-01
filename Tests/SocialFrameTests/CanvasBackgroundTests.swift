import XCTest
import SwiftUI
@testable import SocialFrame

/// #12: lo sfondo del canvas si sceglie da Vista › Sfondo e dal menu contestuale del canvas,
/// con la stessa preferenza. Test della preferenza, non XCUITest: il collaudo del menu
/// contestuale è in `docs/verifica.md`.
final class CanvasBackgroundTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suite: String!

    override func setUp() {
        suite = "CanvasBackgroundTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
    }

    /// Le versioni precedenti salvavano "white", "gray" o "black" sotto "canvasBackground":
    /// una scelta già salvata deve restare valida.
    func testStoredValuesMatchEarlierVersions() {
        XCTAssertEqual(CanvasBackground.storageKey, "canvasBackground")
        XCTAssertEqual(CanvasBackground.allCases.map(\.rawValue), ["white", "gray", "black"])
        XCTAssertEqual(CanvasBackground.standard, .gray, "Il grigio resta lo sfondo iniziale")
    }

    func testSavedChoiceIsReadBackAndUnknownValuesFallBackToGray() {
        for option in CanvasBackground.allCases {
            defaults.set(option.rawValue, forKey: CanvasBackground.storageKey)
            let stored = AppStorage(wrappedValue: CanvasBackground.standard, CanvasBackground.storageKey, store: defaults)
            XCTAssertEqual(stored.wrappedValue, option)
        }
        defaults.set("viola", forKey: CanvasBackground.storageKey)
        let unknown = AppStorage(wrappedValue: CanvasBackground.standard, CanvasBackground.storageKey, store: defaults)
        XCTAssertEqual(unknown.wrappedValue, .gray)
    }

    func testOptionsHaveDistinctTitlesAndColors() {
        let titles = Set(CanvasBackground.allCases.map(\.title))
        XCTAssertEqual(titles.count, CanvasBackground.allCases.count, "Voci di menu distinte")
        XCTAssertNotEqual(CanvasBackground.white.color, CanvasBackground.black.color)
        XCTAssertNotEqual(CanvasBackground.gray.color, CanvasBackground.white.color)
    }
}
