// Draws the Bikar Models app icon: Bikar's synthwave sunset over a neon grid (as Bikar Server's icon), with a glowing
// wireframe cube on a turntable over the grid where the Bikar icon has its road: a model being looked at.
// macOS style: a rounded square with a margin.
// Usage: swift models-icon.swift <out.png>; Tools/icons/make-models-icns.sh turns it into Tools/ModelViewer/AppIcon.icns.
import AppKit
import CoreGraphics

let size = 1024.0
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "models-1024.png"
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}
extension Int { var cgFloat: CGFloat { CGFloat(self) } }
func gradient(_ stops:[(CGFloat, UInt32)]) -> CGGradient {
    CGGradient(colorsSpace: cs, colors: stops.map { rgb($0.1) } as CFArray, locations: stops.map(\.0))!
}

// The tile: 824 pt rounded square, centred, with a soft drop shadow (Big Sur icon grid).
let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
let corner = 185.0
let tilePath = CGPath(roundedRect: tile, cornerWidth: corner, cornerHeight: corner, transform: nil)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 28, color: rgb(0x000000, 0.45))
ctx.addPath(tilePath); ctx.setFillColor(rgb(0x14082E)); ctx.fillPath()
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(tilePath); ctx.clip()
// CoreGraphics' y goes up: the horizon sits a little below the middle.
let horizon = tile.minY + tile.height * 0.40
// Sky: deep violet at the top to magenta at the horizon.
ctx.drawLinearGradient(gradient([(0, 0x2A0B4F), (0.55, 0x4A1270), (0.85, 0x9A1E7E), (1, 0xD2367A)]),
                       start: CGPoint(x: 0, y: tile.maxY), end: CGPoint(x: 0, y: horizon), options: [])
// Stars.
var seed: UInt64 = 7
func rand() -> Double { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Double(seed >> 33) / Double(1 << 31) }
for _ in 0..<70 {
    let x = tile.minX + rand() * tile.width, y = horizon + 180 + rand() * (tile.maxY - horizon - 180)
    let r = 1.2 + rand() * 2.2
    ctx.setFillColor(rgb(0xFFFFFF, 0.35 + rand() * 0.5))
    ctx.fillEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
}
// Glow behind the sun.
let sunC = CGPoint(x: tile.midX, y: horizon + 150)
ctx.drawRadialGradient(gradient([(0, 0xFF5FA8), (1, 0x4A1270)]), startCenter: sunC, startRadius: 0, endCenter: sunC, endRadius: 420,
                       options: [])
ctx.setBlendMode(.normal)
// The sun: yellow to pink, with the synthwave slats cut through its lower half.
let sunR = 225.0
ctx.saveGState()
ctx.addEllipse(in: CGRect(x: sunC.x - sunR, y: sunC.y - sunR, width: 2 * sunR, height: 2 * sunR))
var slats: [CGRect] = []
var gapY = sunC.y - 10.0, gapH = 6.0
// Slats get thicker and closer together towards the bottom of the sun.
while gapY > sunC.y - sunR && slats.count < 12 {
    slats.append(CGRect(x: sunC.x - sunR - 2, y: gapY - gapH, width: 2 * sunR + 4, height: gapH))
    gapY -= max(gapH + 30 - slats.count.cgFloat * 2, gapH + 12)
    gapH += 3
}
ctx.clip()
ctx.drawLinearGradient(gradient([(0, 0xFFE45E), (0.5, 0xFFA43A), (1, 0xFF4F8B)]),
                       start: CGPoint(x: 0, y: sunC.y + sunR), end: CGPoint(x: 0, y: sunC.y - sunR), options: [])
ctx.restoreGState()
for s in slats { ctx.setFillColor(rgb(0x9A1E7E)); ctx.fill(s) }

// Mountains along the horizon, with a neon rim.
func ridge(_ pts: [(Double, Double)], fill: UInt32, rim: UInt32) {
    let p = CGMutablePath()
    p.move(to: CGPoint(x: tile.minX, y: horizon))
    for (u, h) in pts { p.addLine(to: CGPoint(x: tile.minX + u * tile.width, y: horizon + h)) }
    p.addLine(to: CGPoint(x: tile.maxX, y: horizon))
    p.closeSubpath()
    ctx.addPath(p); ctx.setFillColor(rgb(fill)); ctx.fillPath()
    ctx.addPath(p); ctx.setStrokeColor(rgb(rim, 0.9)); ctx.setLineWidth(3); ctx.strokePath()
}
ridge([(0, 30), (0.08, 70), (0.16, 40), (0.24, 95), (0.31, 50), (0.38, 75), (0.45, 35), (0.55, 45), (0.63, 85), (0.7, 45),
       (0.78, 100), (0.86, 55), (0.93, 80), (1, 40)], fill: 0x2B0F4A, rim: 0x22E4FF)

// The grid floor: dark, with magenta lines in perspective.
ctx.setFillColor(rgb(0x12062A)); ctx.fill(CGRect(x: tile.minX, y: tile.minY, width: tile.width, height: horizon - tile.minY))
ctx.setStrokeColor(rgb(0xFF2E9A, 0.85)); ctx.setLineWidth(3)
let vp = CGPoint(x: tile.midX, y: horizon)
for k in -12...12 {
    let x = tile.midX + Double(k) * 120
    ctx.move(to: vp); ctx.addLine(to: CGPoint(x: x, y: tile.minY)); ctx.strokePath()
}
var t = 0.0
for i in 0..<14 {
    t = pow(Double(i + 1) / 14, 2.2)
    let y = horizon - t * (horizon - tile.minY)
    ctx.move(to: CGPoint(x: tile.minX, y: y)); ctx.addLine(to: CGPoint(x: tile.maxX, y: y)); ctx.strokePath()
}
// Horizon glow line.
ctx.setStrokeColor(rgb(0xFF7AC8)); ctx.setLineWidth(4)
ctx.move(to: CGPoint(x: tile.minX, y: horizon)); ctx.addLine(to: CGPoint(x: tile.maxX, y: horizon)); ctx.strokePath()

// The model: a wireframe cube in isometric view, its far edges dim, its top face lit, on a turntable ring.
func glowLine(_ a: CGPoint, _ b: CGPoint, _ color: UInt32, _ w: CGFloat, _ k: CGFloat = 1) {
    for (width, alpha) in [(w * 5, 0.12 * k), (w * 2.4, 0.3 * k), (w, 1.0 * k)] {
        ctx.setStrokeColor(rgb(color, alpha)); ctx.setLineWidth(width); ctx.setLineCap(.round)
        ctx.move(to: a); ctx.addLine(to: b); ctx.strokePath()
    }
}
func glowDot(_ c: CGPoint, _ r: CGFloat, _ color: UInt32) {
    ctx.drawRadialGradient(CGGradient(colorsSpace: cs, colors: [rgb(color, 0.75), rgb(color, 0)] as CFArray, locations: [0, 1])!,
                           startCenter: c, startRadius: 0, endCenter: c, endRadius: r * 3.2, options: [])
    ctx.setFillColor(rgb(color)); ctx.fillEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
    ctx.setFillColor(rgb(0xFFFFFF, 0.9)); ctx.fillEllipse(in: CGRect(x: c.x - r * 0.45, y: c.y - r * 0.45, width: r * 0.9, height: r * 0.9))
}
let side = 178.0
let centre = CGPoint(x: tile.midX, y: tile.minY + 238)
// Isometric: x runs down to the right, z down to the left, y up.
func p(_ x: Double, _ y: Double, _ z: Double) -> CGPoint {
    let c = cos(Double.pi / 6) * side, s = sin(Double.pi / 6) * side
    return CGPoint(x: centre.x + (x - z) * c, y: centre.y + (y - 0.5) * side * 1.05 - (x + z - 1) * s)
}
// The turntable under it: two rings in perspective, as Bikar Server's hub.
let base = p(0.5, 0, 0.5)
// A soft pool of light on the grid, squashed to the turntable's perspective, then its rings.
ctx.saveGState()
ctx.translateBy(x: base.x, y: base.y - 10); ctx.scaleBy(x: 1, y: 0.32)
ctx.drawRadialGradient(CGGradient(colorsSpace: cs, colors: [rgb(0xFF4FD8, 0.7), rgb(0xFF4FD8, 0)] as CFArray, locations: [0, 1])!,
                       startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 300, options: [])
ctx.restoreGState()
for (rx, ry, color, a, w) in [(275.0, 86.0, 0xFF4FD8 as UInt32, 0.7, 5.0), (235.0, 72.0, 0xFFFFFF as UInt32, 0.9, 6.0)] {
    ctx.setStrokeColor(rgb(color, a)); ctx.setLineWidth(w)
    ctx.strokeEllipse(in: CGRect(x: base.x - rx, y: base.y - ry - 10, width: 2 * rx, height: 2 * ry))
}
// Corners: (x, y, z) in 0...1.
let v = [(0.0, 0.0, 0.0), (1, 0, 0), (1, 0, 1), (0, 0, 1), (0, 1, 0), (1, 1, 0), (1, 1, 1), (0, 1, 1)].map { p($0.0, $0.1, $0.2) }
// The lit top face and the two front faces, faintly filled so it reads as a solid.
func face(_ i: [Int], _ color: UInt32, _ a: CGFloat) {
    let path = CGMutablePath(); path.addLines(between: i.map { v[$0] }); path.closeSubpath()
    ctx.addPath(path); ctx.setFillColor(rgb(color, a)); ctx.fillPath()
}
face([4, 5, 6, 7], 0x22E4FF, 0.42)
face([1, 2, 6, 5], 0x8B5CFF, 0.45)
face([2, 3, 7, 6], 0xFF4FD8, 0.32)
// The edges hidden behind it (round the far corner, 0), dim; then the rest bright.
for (a, b) in [(0, 1), (0, 3), (0, 4)] { glowLine(v[a], v[b], 0x22E4FF, 3, 0.35) }
for (a, b) in [(1, 2), (2, 3), (4, 5), (5, 6), (6, 7), (7, 4), (1, 5), (2, 6), (3, 7)] { glowLine(v[a], v[b], 0x22E4FF, 5) }
// Its corners glow like the server's riders.
let colours: [UInt32] = [0x22E4FF, 0xFFE45E, 0x3DFF9A, 0xFFE45E, 0x22E4FF, 0x3DFF9A, 0xFF4FD8, 0x22E4FF]
for i in 1..<8 { glowDot(v[i], i == 6 ? 22 : 15, colours[i]) }
ctx.restoreGState()

// A thin bright edge round the tile.
ctx.addPath(tilePath); ctx.setStrokeColor(rgb(0xFFFFFF, 0.12)); ctx.setLineWidth(3); ctx.strokePath()

let image = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: image)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print(out)
