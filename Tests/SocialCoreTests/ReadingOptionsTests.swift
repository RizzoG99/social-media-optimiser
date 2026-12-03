import XCTest
@testable import SocialCore

/// Lettura degli originali (ADR-020): mai mappati fuori da un disco interno fisso, perché un
/// file mappato su un volume rimosso termina l'app al rendering successivo.
final class ReadingOptionsTests: XCTestCase {
    func testOnlyAFixedInternalDiskIsMapped() {
        XCTAssertEqual(ImageDocument.readingOptions(isInternal: true, isRemovable: false, isEjectable: false), .mappedIfSafe)
    }

    func testCardsExternalDisksAndUnknownVolumesAreReadIntoMemory() {
        // Scheda SD nel lettore integrato: interna ma rimovibile ed espellibile (misurato).
        XCTAssertEqual(ImageDocument.readingOptions(isInternal: true, isRemovable: true, isEjectable: true), [])
        // SSD esterno: espellibile ma non rimovibile.
        XCTAssertEqual(ImageDocument.readingOptions(isInternal: false, isRemovable: false, isEjectable: true), [])
        // Immagine disco: `volumeIsInternal` assente.
        XCTAssertEqual(ImageDocument.readingOptions(isInternal: nil, isRemovable: true, isEjectable: true), [])
        // Valori sconosciuti (rete, errori di lettura delle proprietà).
        XCTAssertEqual(ImageDocument.readingOptions(isInternal: true, isRemovable: nil, isEjectable: false), [])
        XCTAssertEqual(ImageDocument.readingOptions(isInternal: nil, isRemovable: nil, isEjectable: nil), [])
    }
}
