import UIKit
import BikarCore
import BikarModelKit

/// A picture of the ride as its view drew it, for whatever takes the ride's screenshots (`SceneShots`, the app's
/// `RideShots`). It only lays pictures together: the ride's figures over it are drawn by the screens' side, in their
/// own style and colours (`SceneOverlay`; BikarUI's `PhotoCaption`).
struct ScenePhoto: ScenePicture {
    /// Its size in pixels.
    private let px: CGSize
    /// The picture, which may still be on its way from the GPU: asked for only as it's encoded, off the main thread.
    private let image: @Sendable () -> UIImage?

    init(image: UIImage) {
        px = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        self.image = { image }
    }

    init(_ capture: SceneUpscaler.Capture) {
        px = CGSize(width: capture.pixels.x, height: capture.pixels.y)
        image = { capture.image() }
    }

    func size(longestSide: Double) -> (width: Double, height: Double) {
        guard px.width > 0, px.height > 0 else { return (0, 0) }
        let k = min(1, CGFloat(longestSide) / max(px.width, px.height))
        return (Double((px.width * k).rounded()), Double((px.height * k).rounded()))
    }

    func jpeg(longestSide: Double, overlay: SceneOverlay?) -> Data? {
        let (w, h) = size(longestSide: longestSide)
        // In the picture's own colours, and its JPEG says which: P3 where the ride is drawn in it. (UIKit's renderer keeps
        // a picture in P3 inside sRGB, whatever range it's asked for.)
        guard w > 0, h > 0, let image = image()?.cgImage,
              let space = WideColour.space(image.colorSpace?.name == CGColorSpace.displayP3 ? .p3 : .srgb),
              let out = CGContext(data: nil, width: Int(w), height: Int(h), bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        out.interpolationQuality = .high
        out.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        // What's laid over it, from the top left.
        if let overlay, CFGetTypeID(overlay.picture) == CGImage.typeID {
            out.draw(overlay.picture as! CGImage, in: CGRect(x: overlay.x, y: h - overlay.y - overlay.height, width: overlay.width, height: overlay.height))
        }
        return out.makeImage().flatMap { UIImage(cgImage: $0).jpegData(compressionQuality: 0.85) }
    }
}

extension BudgetedSCNView: SceneCamera {
    func picture() -> (any ScenePicture)? {
        guard bounds.width > 0, window != nil else { return nil }
        // Without waiting for the GPU here: a ride's picture would cost the ride a frame or two (`ScenePhoto` waits).
        if let upscaler { return upscaler.capture().map { ScenePhoto($0) } }
        return ScenePhoto(image: snapshot())
    }
}
