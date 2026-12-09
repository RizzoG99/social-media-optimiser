import XCTest
import AppKit
@testable import SocialFrame

// Appoggi comuni ai test del model: attese sul lavoro asincrono e PNG di prova.

/// Controlla la condizione ogni 10 ms, al massimo `attempts` volte (circa 5 s con il valore
/// predefinito), poi segnala il fallimento alla riga del chiamante.
@MainActor
func waitUntil(_ condition: () -> Bool, attempts: Int = 500,
               file: StaticString = #filePath, line: UInt = #line) async throws {
    for _ in 0..<attempts {
        if condition() { return }
        try await Task.sleep(for: .milliseconds(10))
    }
    XCTFail("Timed out waiting for asynchronous operation", file: file, line: line)
}

/// Attende la fine di copia, ricerca dell'originale, decodifica, import ed export; con
/// `extraWait` lascia poi finire il lavoro che parte dopo (anteprima, miniatura).
@MainActor
func settled(_ model: EditorModel, extraWait: Duration = .zero,
             file: StaticString = #filePath, line: UInt = #line) async throws {
    try await waitUntil({
        !model.isCopying && !model.isLocating && !model.isLoading && !model.isImporting && !model.isExporting
    }, file: file, line: line)
    if extraWait > .zero { try await Task.sleep(for: extraWait) }
}

/// Scrive in `url` un PNG RGBA: trasparente, oppure con ogni byte uguale a `gray`.
@discardableResult
func writeTestPNG(to url: URL, width: Int = 40, height: Int = 30, gray: Int32? = nil) throws -> URL {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
                                  bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                  colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    if let gray { memset(bitmap.bitmapData!, gray, bitmap.bytesPerRow * height) }
    try bitmap.representation(using: .png, properties: [:])!.write(to: url)
    return url
}

/// URL di un PNG temporaneo con nome univoco.
func temporaryPNGURL() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
}
