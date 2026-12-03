import XCTest
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
@testable import SocialCore

/// Mostra originale (#15): la foto intera, orientata, nel suo rapporto d'aspetto, senza alcuna
/// modifica, e con il proxy quando basta (ADR-015).
final class OriginalRenderTests: XCTestCase {
    /// Metà sinistra rossa, destra blu; `orientation` è il valore EXIF scritto nel file.
    private func document(width: Int, height: Int, orientation: Int = 1, stripes: Bool = false) throws -> ImageDocument {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let pixels = context.data!.bindMemory(to: UInt8.self, capacity: context.bytesPerRow * height)
        for y in 0..<height { for x in 0..<width {
            let o = y * context.bytesPerRow + x * 4
            if stripes {
                let v: UInt8 = x % 2 == 0 ? 20 : 235
                pixels[o] = v; pixels[o + 1] = v; pixels[o + 2] = v
            } else {
                let left = x < width / 2
                pixels[o] = left ? 255 : 0; pixels[o + 1] = 0; pixels[o + 2] = left ? 0 : 255
            }
            pixels[o + 3] = 255
        }}
        let data = NSMutableData()
        let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, context.makeImage()!, [kCGImagePropertyOrientation: orientation] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return try ImageDocument(data: data as Data)
    }

    private func pixel(_ image: CGImage, x: Int, y: Int) -> (r: UInt8, g: UInt8, b: UInt8) {
        let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let p = context.data!.bindMemory(to: UInt8.self, capacity: image.width * image.height * 4)
        let o = y * image.width * 4 + x * 4
        return (p[o], p[o + 1], p[o + 2])
    }

    func testWholeImageInItsOwnAspectFittedWithoutUpscaling() throws {
        let renderer = ImageRenderer()
        let small = try document(width: 400, height: 300)
        let same = try renderer.renderOriginal(document: small, maxPixelSize: 1400)
        XCTAssertEqual([same.width, same.height], [400, 300], "Nessun ingrandimento oltre i pixel dell'originale")
        XCTAssertEqual(pixel(same, x: 10, y: 150).r, 255, "Il bordo sinistro dell'originale resta visibile")
        XCTAssertEqual(pixel(same, x: 390, y: 150).b, 255, "Il bordo destro dell'originale resta visibile")
        let fitted = try renderer.renderOriginal(document: small, maxPixelSize: 200)
        XCTAssertEqual([fitted.width, fitted.height], [200, 150])
        XCTAssertThrowsError(try renderer.renderOriginal(document: small, maxPixelSize: 0))
    }

    func testExifOrientationIsAppliedOnce() throws {
        // EXIF 6: il file 400×300 si mostra ruotato di 90° in senso orario, quindi verticale;
        // la metà sinistra rossa finisce in alto.
        let rotated = try document(width: 400, height: 300, orientation: 6)
        let image = try ImageRenderer().renderOriginal(document: rotated, maxPixelSize: 1400)
        XCTAssertEqual([image.width, image.height], [300, 400])
        XCTAssertEqual(pixel(image, x: 150, y: 20).r, 255)
        XCTAssertEqual(pixel(image, x: 150, y: 380).b, 255)
    }

    func testUsesProxyOnlyWhenItIsDenseEnough() throws {
        // Righe di un pixel: il proxy le fonde in grigio, l'originale no.
        let large = try document(width: 3200, height: 2400, stripes: true)
        let renderer = ImageRenderer()
        // 1400 px sul lato lungo: densità 0,44, il proxy (0,96) basta.
        XCTAssertTrue(ImageRenderer.source(for: large, density: 1400.0 / 3200) === large.proxy)
        let proxied = try renderer.renderOriginal(document: large, maxPixelSize: 1400, allowProxy: true)
        XCTAssertEqual([proxied.width, proxied.height], [1400, 1050])
        // Piena risoluzione: il proxy non basta e si torna all'originale.
        let fullWithProxy = try renderer.renderOriginal(document: large, maxPixelSize: 3200, allowProxy: true)
        let full = try renderer.renderOriginal(document: large, maxPixelSize: 3200)
        XCTAssertEqual(pixel(fullWithProxy, x: 100, y: 100).r, pixel(full, x: 100, y: 100).r)
        XCTAssertEqual(pixel(fullWithProxy, x: 101, y: 100).r, pixel(full, x: 101, y: 100).r)
        XCTAssertNotEqual(pixel(full, x: 100, y: 100).r, pixel(full, x: 101, y: 100).r, "Le righe dell'originale restano distinte")
    }
}
