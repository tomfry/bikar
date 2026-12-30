// Draws the launch screen's wordmark: "BIKAR" as the home screen's header draws it (`Wordmark` in
// Packages/BikarApp/Sources/BikarUI/Components/Theme.swift): heavy and wide, in the neon sunset gradient (yellow,
// orange, magenta, violet) with chrome slats cut across its lower half and a magenta glow, on a clear background. iOS
// shows it centred on the LaunchBackground colour while the app starts, and the app's own startup screen
// (StartupView) draws the same image in the same place, so one hands over to the other without a jump.
//
// Writes Bikar/Resources/Assets.xcassets/LaunchLogo.imageset: 1x, 2x and 3x for iPhone, and 1x and 2x a size up
// for iPad (as the app's type is, `Theme.textScale`).
//
// Usage, from the project root:  swift Tools/launch/launch-logo.swift
import AppKit
import CoreGraphics
import CoreText

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let folder = root.appendingPathComponent("Bikar/Resources/Assets.xcassets/LaunchLogo.imageset")
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

let cs = CGColorSpace(name: CGColorSpace.sRGB)!
func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}
// Theme's palette.
let bg: UInt32 = 0x0A0618, yellow: UInt32 = 0xFFE45E, orange: UInt32 = 0xFF8A3D, magenta: UInt32 = 0xFF2E88, violet: UInt32 = 0x8B5CFF

/// The display face: the system font at its heaviest and expanded (`Theme.display`). Theme asks for it italic too,
/// but the expanded face has no italic, so the app draws it upright, and so does this.
func displayFont(_ size: CGFloat) -> CTFont {
    NSFont.systemFont(ofSize: size, weight: .black, width: .expanded) as CTFont
}

/// The word's outline, its baseline at y = 0, and the text's line box (what SwiftUI spans the gradient over).
func wordPath(_ font: CTFont) -> (path: CGPath, ascent: CGFloat, descent: CGFloat) {
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: "BIKAR", attributes: [.font: font]))
    let path = CGMutablePath()
    for run in CTLineGetGlyphRuns(line) as! [CTRun] {
        let n = CTRunGetGlyphCount(run)
        var glyphs = [CGGlyph](repeating: 0, count: n)
        var positions = [CGPoint](repeating: .zero, count: n)
        CTRunGetGlyphs(run, CFRange(location: 0, length: n), &glyphs)
        CTRunGetPositions(run, CFRange(location: 0, length: n), &positions)
        for (g, p) in zip(glyphs, positions) {
            if let glyph = CTFontCreatePathForGlyph(font, g, nil) {
                path.addPath(glyph, transform: CGAffineTransform(translationX: p.x, y: p.y))
            }
        }
    }
    return (path, CTFontGetAscent(font), CTFontGetDescent(font))
}

/// One PNG of the wordmark at `size` points, drawn at `scale` pixels a point. The image is the word's ink plus room
/// for the glow, with the ink centred, so the word sits in the middle of the screen.
func render(size: CGFloat, scale: CGFloat, to name: String) throws -> CGSize {
    let font = displayFont(size)
    let (path, ascent, descent) = wordPath(font)
    let ink = path.boundingBoxOfPath
    let glow = size * 0.25
    let margin = (glow * 2.2).rounded(.up)
    let pts = CGSize(width: (ink.width + 2 * margin).rounded(.up), height: (ink.height + 2 * margin).rounded(.up))
    let px = (w: Int(pts.width * scale), h: Int(pts.height * scale))
    let ctx = CGContext(data: nil, width: px.w, height: px.h, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.scaleBy(x: scale, y: scale)
    // The ink's centre to the image's centre (y up, as CoreGraphics has it).
    ctx.translateBy(x: pts.width / 2 - ink.midX, y: pts.height / 2 - ink.midY)
    let top = ascent, bottom = -descent, lineHeight = ascent + descent

    // The letters in the sunset gradient over the line box, glowing magenta.
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: glow * 2, color: rgb(magenta, 0.8))
    ctx.beginTransparencyLayer(auxiliaryInfo: nil)
    ctx.addPath(path)
    ctx.clip()
    let gradient = CGGradient(colorsSpace: cs, colors: [rgb(yellow), rgb(orange), rgb(magenta), rgb(violet)] as CFArray,
                              locations: [0, 0.45, 0.55, 1])!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: top), end: CGPoint(x: 0, y: bottom), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    ctx.endTransparencyLayer()
    ctx.restoreGState()

    // The chrome slats: four thin bands in the background colour, laid out as `Wordmark` lays them (from half the
    // size down, centred in the rest of the line box), cut through the letters only.
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()
    let band = max(1, size * 0.035), gap = size * 0.09
    let stack = 4 * band + 3 * gap
    var y = top - size * 0.5 - (lineHeight - size * 0.5 - stack) / 2
    ctx.setFillColor(rgb(bg, 0.55))
    for _ in 0..<4 {
        ctx.fill(CGRect(x: ink.minX - 10, y: y - band, width: ink.width + 20, height: band))
        y -= band + gap
    }
    ctx.restoreGState()

    let image = ctx.makeImage()!
    let rep = NSBitmapImageRep(cgImage: image)
    try rep.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(name))
    return pts
}

// iPhone: 56 points (the home header's is 40); iPad a size up, as the app's type is there.
let phone = 56.0, pad = phone * 1.25
var images: [String] = []
for scale in [1, 2, 3] {
    let name = "launch-logo@\(scale)x.png"
    let s = try render(size: phone, scale: CGFloat(scale), to: name)
    print("\(name): \(Int(s.width))×\(Int(s.height)) pt")
    images.append(#"{ "idiom" : "universal", "filename" : "\#(name)", "scale" : "\#(scale)x" }"#)
}
for scale in [1, 2] {
    let name = "launch-logo-ipad@\(scale)x.png"
    let s = try render(size: pad, scale: CGFloat(scale), to: name)
    print("\(name): \(Int(s.width))×\(Int(s.height)) pt")
    images.append(#"{ "idiom" : "ipad", "filename" : "\#(name)", "scale" : "\#(scale)x" }"#)
}
let contents = """
{
  "images" : [
    \(images.joined(separator: ",\n    "))
  ],
  "info" : { "author" : "xcode", "version" : 1 }
}

"""
try Data(contents.utf8).write(to: folder.appendingPathComponent("Contents.json"))
print("font: \(CTFontCopyFullName(displayFont(phone)) as String)")
print("wrote \(folder.path)")
