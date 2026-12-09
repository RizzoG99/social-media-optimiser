import XCTest
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
@testable import SocialCore

/// Invarianti di export di AGENTS.md: sRGB, alpha su bianco, nessun metadato dell'originale.
/// Nessuna fixture RAW: il percorso RAW non è coperto da questi test.
final class ExportInvariantTests: XCTestCase {
    private let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

    private func encode(_ image: CGImage, as type: UTType, properties: [CFString: Any]? = nil) throws -> Data {
        let data = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, properties as CFDictionary?)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return data as Data
    }

    /// 8×4: metà sinistra trasparente (con colore nascosto), metà destra rosso al 50 % di alpha.
    private func translucentSource() throws -> Data {
        let width = 8, height = 4
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        for y in 0..<height { for x in width / 2..<width {
            let i = (y * width + x) * 4
            pixels[i] = 128; pixels[i + 3] = 128   // premoltiplicato: rosso 255 con alpha 128
        }}
        let provider = CGDataProvider(data: Data(pixels) as CFData)!
        let image = try XCTUnwrap(CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: width * 4, space: sRGB,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
        return try encode(image, as: .png)
    }

    private func rgba(_ image: CGImage) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        bytes.withUnsafeMutableBytes { raw in
            let context = CGContext(data: raw.baseAddress, width: image.width, height: image.height,
                bitsPerComponent: 8, bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        return bytes
    }

    private func temporaryURL() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    private let preset = Preset(id: "inv", platform: .instagram, name: "Inv", width: 80, height: 40)

    func testTransparentSourceIsFlattenedOnWhiteInBothFormats() throws {
        let document = try ImageDocument(data: translucentSource())
        for (format, tolerance) in [(ExportFormat.png, 1), (.jpeg(quality: 1), 6)] {
            let url = temporaryURL()
            defer { try? FileManager.default.removeItem(at: url) }
            try ImageRenderer().export(document: document, preset: preset, edit: .init(), format: format, to: url)
            let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
            let exported = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
            let pixels = rgba(exported)
            func pixel(_ x: Int, _ y: Int) -> [Int] { let i = (y * exported.width + x) * 4; return (0..<4).map { Int(pixels[i + $0]) } }
            let transparent = pixel(10, 20), translucent = pixel(70, 20)
            // Trasparenza piena: bianco, non il nero nascosto né un buco.
            XCTAssertTrue(transparent[0...2].allSatisfy { $0 >= 255 - tolerance }, "\(format) \(transparent)")
            // Rosso al 50 %: rosso su bianco = (255, 127, 127).
            XCTAssertGreaterThanOrEqual(translucent[0], 255 - tolerance, "\(format) \(translucent)")
            XCTAssertEqual(translucent[1], 127, accuracy: tolerance + 2, "\(format) \(translucent)")
            XCTAssertEqual(translucent[2], 127, accuracy: tolerance + 2, "\(format) \(translucent)")
            XCTAssertEqual(pixel(10, 20)[3], 255); XCTAssertEqual(translucent[3], 255)
        }
    }

    /// Il PNG esportato è RGB opaco (colore 2), non RGBA con alpha a 255 (ADR-003).
    func testExportedPNGHasNoAlphaChannel() throws {
        let document = try ImageDocument(data: translucentSource())
        let url = temporaryURL()
        defer { try? FileManager.default.removeItem(at: url) }
        try ImageRenderer().export(document: document, preset: preset, edit: .init(), format: .png, to: url)
        let bytes = [UInt8](try Data(contentsOf: url))
        XCTAssertEqual(Array(bytes[12..<16]), Array("IHDR".utf8))
        // Tipo di colore PNG: 2 = RGB, 6 = RGBA.
        XCTAssertEqual(bytes[25], 2, "PNG esportato con canale alpha")
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        XCTAssertTrue([.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo), "\(image.alphaInfo)")
        XCTAssertEqual(image.colorSpace?.model, .rgb)
        XCTAssertNotNil(image.colorSpace?.copyICCData())
    }

    func testExportDoesNotCarryOriginalExifGpsOrTiffMetadata() throws {
        let width = 8, height = 4
        let pixels = [UInt8](repeating: 200, count: width * height * 4)
        let image = try XCTUnwrap(CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: width * 4, space: sRGB, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
            provider: CGDataProvider(data: Data(pixels) as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
        let metadata: [CFString: Any] = [
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifUserComment: "segreto-exif",
                                             kCGImagePropertyExifDateTimeOriginal: "2020:01:02 03:04:05"],
            kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 45.4642, kCGImagePropertyGPSLatitudeRef: "N",
                                            kCGImagePropertyGPSLongitude: 9.19, kCGImagePropertyGPSLongitudeRef: "E"],
            kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFMake: "MarcaSegreta", kCGImagePropertyTIFFModel: "ModelloSegreto"],
        ]
        let input = try encode(image, as: .jpeg, properties: metadata)
        // Precondizione: l'originale contiene davvero i metadati, altrimenti il test non prova nulla.
        let inputProperties = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(try XCTUnwrap(CGImageSourceCreateWithData(input as CFData, nil)), 0, nil) as? [CFString: Any])
        XCTAssertNotNil(inputProperties[kCGImagePropertyGPSDictionary])
        XCTAssertEqual((inputProperties[kCGImagePropertyTIFFDictionary] as? [CFString: Any])?[kCGImagePropertyTIFFMake] as? String, "MarcaSegreta")

        let document = try ImageDocument(data: input)
        for format in [ExportFormat.jpeg(quality: 0.9), .png] {
            let url = temporaryURL()
            defer { try? FileManager.default.removeItem(at: url) }
            try ImageRenderer().export(document: document, preset: preset, edit: .init(), format: format, to: url)
            let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
            let properties = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
            XCTAssertNil(properties[kCGImagePropertyGPSDictionary], "\(format)")
            let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any]
            XCTAssertNil(exif?[kCGImagePropertyExifUserComment], "\(format)")
            XCTAssertNil(exif?[kCGImagePropertyExifDateTimeOriginal], "\(format)")
            let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
            XCTAssertNil(tiff?[kCGImagePropertyTIFFMake], "\(format)")
            XCTAssertNil(tiff?[kCGImagePropertyTIFFModel], "\(format)")
            // Difesa in profondità: nessuna stringa dei metadati nei byte del file.
            let raw = try Data(contentsOf: url)
            for secret in ["segreto-exif", "MarcaSegreta", "ModelloSegreto"] {
                XCTAssertNil(raw.range(of: Data(secret.utf8)), "\(format) \(secret)")
            }
        }
    }

    func testFileSizeLimitIgnoresUnknownSize() {
        XCTAssertFalse(ImageDocument.exceedsFileLimit(size: nil))
        XCTAssertFalse(ImageDocument.exceedsFileLimit(size: 512_000_000))
        XCTAssertTrue(ImageDocument.exceedsFileLimit(size: 512_000_001))
    }
}
