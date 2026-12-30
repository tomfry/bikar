import CoreGraphics
import Metal
import QuartzCore
import UIKit
import BikarCore

/// The ride in Display P3, the colours an iPhone's, an iPad's and a Mac's screen can show past sRGB's.
///
/// The world is made and lit in sRGB (SceneKit's working space), and stays so: a white, a grey, skin, stone and a dull
/// green are the same colours either way. Only colours already at sRGB's edge (a deep sky, the sea, flowers, kit, neon)
/// are carried on past it, each towards the strongest of its own hue P3 has, as the last thing done to the picture
/// (`WorldShaders.gradeDecl`): once a pixel, in the table the camera's effects already look each colour up in
/// (`GradeTable`). Basic has no table and stays in sRGB. It takes no more pixels, bigger buffers or extra passes: 8
/// bits a colour with sRGB's curve, which is P3's too, and the layer says which of the two they are. On a screen
/// without P3, nothing changes.
enum WideColour {
    /// What the picture's numbers mean.
    enum Numbers: Float {
        /// sRGB's own: a screen without P3.
        case srgb = 0
        /// sRGB's, going under 0 and over 1 for a colour outside it: SceneKit's own view, where it draws into pixels that
        /// hold them.
        case extended = 1
        /// P3's, on a layer that says so.
        case p3 = 2
    }

    /// Whether a screen shows P3 (`-bikar-wide off` says none does).
    static func shown(on traits: UITraitCollection) -> Bool { LaunchFlags.wideColour && traits.displayGamut == .P3 }

    /// Whether pixels hold a colour outside sRGB as `extended` has it. (MetalFX's spatial scaler takes none of the 32-bit
    /// ones, so a picture it brings up is in `p3`.)
    static func holds(_ format: MTLPixelFormat) -> Bool {
        [.bgr10_xr, .bgr10_xr_srgb, .bgra10_xr, .bgra10_xr_srgb, .rgba16Float].contains(format)
    }

    /// The space a layer of 8-bit pixels is in.
    static func space(_ numbers: Numbers) -> CGColorSpace? {
        CGColorSpace(name: numbers == .p3 ? CGColorSpace.displayP3 : CGColorSpace.sRGB)
    }

    /// `bkWide(c, to)`: linear sRGB in; out, the colour in linear P3 (`to` 2) or extended sRGB (1), always inside P3. How
    /// far it's carried on is how near sRGB's edge it is: not at all up to four fifths of the way (skin, brick, grass), all
    /// the way at the edge itself.
    ///
    /// The edge goes to sRGB's numbers read as P3's, but for red, a tenth of which comes from green: read as they are, deep
    /// blues turn by up to 7 degrees of hue (OKLab's); so, no colour by more than 3. A grey's numbers are the same in both.
    /// (No `max3` or `min3`: SceneKit's shaders are in a Metal older than theirs, and draw magenta.)
    static let decl = """
    inline float3 bkWide(float3 c, float to) {
        float top = max(c.r, max(c.g, c.b));
        float w = smoothstep(0.8, 1.0, saturate((top - min(c.r, min(c.g, c.b))) / max(top, 0.00001)));
        float3 same = float3(0.822462 * c.r + 0.177538 * c.g, 0.033194 * c.r + 0.966806 * c.g,
                             0.017083 * c.r + 0.072397 * c.g + 0.910520 * c.b);
        float3 p = mix(same, float3(0.9 * c.r + 0.1 * c.g, c.gb), w);
        if (to > 1.5) { return p; }
        return float3(1.224940 * p.r - 0.224940 * p.g, 1.042057 * p.g - 0.042057 * p.r,
                      1.098274 * p.b - 0.078636 * p.g - 0.019638 * p.r);
    }
    """
}

extension BudgetedSCNView {
    /// What the picture's numbers are to be on the screen it's on now, wherever it's drawn.
    var colourNumbers: WideColour.Numbers {
        guard WideColour.shown(on: window?.traitCollection ?? UIScreen.main.traitCollection) else { return .srgb }
        if upscaler != nil { return .p3 }
        if WideColour.holds(colorPixelFormat) { return .extended }
        return layer is CAMetalLayer ? .p3 : .srgb
    }

    /// Says so on the layer that shows it. (SceneKit has seen to its own pixels past sRGB.)
    func tag(_ numbers: WideColour.Numbers) {
        if let upscaler { return upscaler.setP3(numbers == .p3) }
        guard numbers != .extended, let metal = layer as? CAMetalLayer, !WideColour.holds(metal.pixelFormat) else { return }
        metal.colorspace = WideColour.space(numbers)
        inP3 = numbers == .p3
    }
}

extension UIImage {
    /// The same numbers, said to be P3's.
    var readAsP3: UIImage {
        guard let space = WideColour.space(.p3), let cg = cgImage?.copy(colorSpace: space) else { return self }
        return UIImage(cgImage: cg, scale: scale, orientation: imageOrientation)
    }
}
