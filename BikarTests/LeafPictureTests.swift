import CoreGraphics
import Foundation
import ImageIO
import Metal
import Testing
@testable import BikarApp
import BikarCore
@testable import BikarEngine

/// Base's leaf picture: read as plain numbers, never multiplied by its alpha, and as leafy far off as near.
@MainActor
struct LeafPictureTests {
    /// A picture of thin leaves, light on a clear ground just as light, denser from quarter to quarter; its top left
    /// corner alone is solid and dark.
    private static func picture(side n: Int = 256) throws -> URL {
        var bytes = [UInt8](repeating: 200, count: n * n * 4)
        for y in 0..<n { for x in 0..<n {
            let q = y * 2 / n * 2 + x * 2 / n
            bytes[(y * n + x) * 4 + 3] = (x * 7 + y * 3) % 16 < 3 + q ? 255 : 0
        } }
        for y in 0..<8 { for x in 0..<8 { for c in 0..<3 { bytes[(y * n + x) * 4 + c] = 20 }; bytes[(y * n + x) * 4 + 3] = 255 } }
        let provider = try #require(CGDataProvider(data: Data(bytes) as CFData))
        let image = try #require(CGImage(width: n, height: n, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: n * 4,
                                         space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                                         provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("leaves-\(UUID().uuidString).png")
        let out = try #require(CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(out, image, nil)
        try #require(CGImageDestinationFinalize(out))
        return url
    }

    @Test func farLeavesAreAsThickAndAsLightAsNear() throws {
        let url = try Self.picture()
        defer { try? FileManager.default.removeItem(at: url) }
        let levels = try #require(LeafPicture.levels(of: url, side: 1024))
        #expect(levels.map(\.side) == [256, 128, 64, 32, 16, 8, 4, 2])
        // Straight alpha: the clear ground keeps the leaves' shade, so no size of it goes dark. The top row comes first.
        #expect(abs(levels[0].light[0] - 20.0 / 255) < 0.02 && levels[0].light[255 * 256] > 0.75)
        for l in levels where l.side >= 32 { #expect(l.light[l.side * l.side - 1] > 0.75) }
        for q in 0..<4 {
            let near = levels[0].leaf(q), averaged = levels[0].halved.halved.halved.leaf(q)
            print("[leaves] quarter \(q): \(near) leaf near, \(averaged) if only averaged, \(levels.map { $0.leaf(q) })")
            for l in levels { #expect(l.leaf(q) >= near - 0.001) }
        }
        // Only averaged, it would all but go from the thinnest quarter.
        #expect(levels[0].halved.halved.halved.leaf(1) < levels[0].leaf(1) / 2)
    }

    @Test func aSmallerSizeForTheLowerLevels() throws {
        let url = try Self.picture()
        defer { try? FileManager.default.removeItem(at: url) }
        let device = try #require(MTLCreateSystemDefaultDevice())
        let t = try #require(LeafPicture.texture(of: url, side: 128, device: device))
        #expect(t.width == 128 && t.mipmapLevelCount == 7 && t.pixelFormat == .rg8Unorm)
        #expect(LeafPicture.levels(of: URL(fileURLWithPath: "/no-such-picture.png"), side: 512) == nil)
    }

    /// The picture in the app, read the way a ride reads it (`LeafPicture.texture(side:)`): it's worn, not quietly left for
    /// the drawn leaves.
    @Test func theAppWearsItsOwnPicture() throws {
        let url = try #require(Bundle.main.url(forResource: "leaves", withExtension: "png", subdirectory: BaseFolder.textures), "the app has no leaves.png")
        for side in [512, 1024] {
            let t = try #require(LeafPicture.texture(side: side))
            #expect(t !== RetroTextures.leaves && t.pixelFormat == .rg8Unorm && t.width == side && t.mipmapLevelCount > 8)
        }
        let levels = try #require(LeafPicture.levels(of: url, side: 1024))
        for q in 0..<4 { #expect((0.2...0.95).contains(levels[0].leaf(q)), "quarter \(q) is empty or solid") }
    }

    /// Another leaf picture, where a test run is given one (`TEST_RUNNER_BIKAR_LEAVES=<file>`).
    @Test(.enabled(if: ProcessInfo.processInfo.environment["BIKAR_LEAVES"] != nil)) func thePictureItself() throws {
        let url = URL(fileURLWithPath: ProcessInfo.processInfo.environment["BIKAR_LEAVES"]!)
        let levels = try #require(LeafPicture.levels(of: url, side: 1024))
        for q in 0..<4 {
            var far = levels[0]
            for _ in 0..<4 { far = far.halved }
            print("[leaves] the picture's quarter \(q): \(levels.map { $0.leaf(q) }); 64 px only averaged \(far.leaf(q))")
            for l in levels where l.side >= 16 { #expect(abs(l.leaf(q) - levels[0].leaf(q)) < 0.08) }
        }
    }
}
