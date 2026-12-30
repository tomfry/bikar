// Draws the Bikar Maps app icon: a folded map in Bikar's synthwave dusk (violet panels with a pink grid, a teal sea),
// a neon cyan route looping across its folds, and a pin in the striped sun's colours standing at the start line.
// macOS style: a rounded square with a margin and a soft shadow.
// Usage: swift maps-icon.swift <out.png>; Tools/icons/make-maps-icon.sh draws it and writes every size the app's asset
// catalogue needs (BikarMaps/Assets.xcassets: MapsIcon.appiconset, and WelcomeIcon.imageset for the welcome screen).
import AppKit
import CoreGraphics

let size = 1024.0
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "maps-1024.png"
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}
func gradient(_ stops: [(CGFloat, UInt32, CGFloat)]) -> CGGradient {
    CGGradient(colorsSpace: cs, colors: stops.map { rgb($0.1, $0.2) } as CFArray, locations: stops.map(\.0))!
}
func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }

// The tile: an 824 pt rounded square, centred, with a soft drop shadow (the Big Sur icon grid). CoreGraphics' y is up.
let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
let corner = 185.0
let tilePath = CGPath(roundedRect: tile, cornerWidth: corner, cornerHeight: corner, transform: nil)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 28, color: rgb(0x000000, 0.45))
ctx.addPath(tilePath); ctx.setFillColor(rgb(0x14082E)); ctx.fillPath()
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(tilePath); ctx.clip()
// Bikar's dusk: deep violet at the top to magenta at the foot, with a glow where the sun would be.
ctx.drawLinearGradient(gradient([(0, 0x1A0B36, 1), (0.45, 0x351856, 1), (0.8, 0x71307C, 1), (1, 0x8C3B86, 1)]),
                       start: CGPoint(x: 0, y: tile.maxY), end: CGPoint(x: 0, y: tile.minY), options: [])
let glowC = CGPoint(x: tile.midX, y: tile.minY + 120)
ctx.drawRadialGradient(gradient([(0, 0xD8509A, 0.55), (1, 0xD8509A, 0)]), startCenter: glowC, startRadius: 0,
                       endCenter: glowC, endRadius: 520, options: [])
// A few stars.
var seed: UInt64 = 11
func rand() -> Double { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Double(seed >> 33) / Double(1 << 31) }
for _ in 0..<40 {
    let x = tile.minX + rand() * tile.width, y = tile.minY + 640 + rand() * 180
    let r = 1.2 + rand() * 2
    ctx.setFillColor(rgb(0xFFFFFF, 0.3 + rand() * 0.45))
    ctx.fillEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
}

// The map: three panels folded like a road map, their tops and feet zig-zagging at the folds.
let xs = [184.0, 402, 622, 840]
let tops = [748.0, 790, 748, 790]
let feet = [224.0, 266, 224, 266]
/// A point on the map (u across, v up, each 0–1) where it lies on the folded paper.
func onMap(_ u: Double, _ v: Double) -> CGPoint {
    let k = min(2, max(0, Int(u * 3)))
    let t = u * 3 - Double(k)
    let x = lerp(xs[k], xs[k + 1], t)
    let top = lerp(tops[k], tops[k + 1], t), foot = lerp(feet[k], feet[k + 1], t)
    return CGPoint(x: x, y: lerp(foot, top, v))
}
func mapPath(_ pts: [(Double, Double)], closed: Bool) -> CGPath {
    let p = CGMutablePath()
    for (i, q) in pts.enumerated() {
        let c = onMap(q.0, q.1)
        if i == 0 { p.move(to: c) } else { p.addLine(to: c) }
    }
    if closed { p.closeSubpath() }
    return p
}
// Its shadow on the tile.
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -16), blur: 30, color: rgb(0x000000, 0.5))
let outline = CGMutablePath()
outline.move(to: CGPoint(x: xs[0], y: feet[0]))
for k in 0..<4 { outline.addLine(to: CGPoint(x: xs[k], y: feet[k])) }
for k in (0..<4).reversed() { outline.addLine(to: CGPoint(x: xs[k], y: tops[k])) }
outline.closeSubpath()
ctx.addPath(outline); ctx.setFillColor(rgb(0x2B1452)); ctx.fillPath()
ctx.restoreGState()
// Each panel: lit or in shade by which way it faces.
let panelFill: [(UInt32, UInt32)] = [(0x4C2876, 0x3A1C60), (0x2B1452, 0x211046), (0x4C2876, 0x3A1C60)]
for k in 0..<3 {
    let p = CGMutablePath()
    p.move(to: CGPoint(x: xs[k], y: feet[k])); p.addLine(to: CGPoint(x: xs[k + 1], y: feet[k + 1]))
    p.addLine(to: CGPoint(x: xs[k + 1], y: tops[k + 1])); p.addLine(to: CGPoint(x: xs[k], y: tops[k])); p.closeSubpath()
    ctx.saveGState()
    ctx.addPath(p); ctx.clip()
    ctx.drawLinearGradient(gradient([(0, panelFill[k].0, 1), (1, panelFill[k].1, 1)]),
                           start: CGPoint(x: 0, y: 800), end: CGPoint(x: 0, y: 200), options: [])
    ctx.restoreGState()
}
// The sea in the top-left corner, its shore a wandering curve with a pale line of surf.
let shore: [(Double, Double)] = stride(from: 0.0, through: 0.42, by: 0.005).map { u in
    let rise: Double = pow(u / 0.42, 1.7) * 0.4
    let wobble: Double = 0.03 * sin(u * 24) + 0.008 * sin(u * 61)
    return (u, 0.6 + rise + wobble)
}
ctx.addPath(mapPath([(0, 1)] + shore + [(0.42, 1)], closed: true)); ctx.setFillColor(rgb(0x12CFEA, 0.42)); ctx.fillPath()
ctx.addPath(mapPath(shore, closed: false))
ctx.setStrokeColor(rgb(0x9FF6FF, 0.75)); ctx.setLineWidth(4); ctx.strokePath()
// A wood in the bottom-right corner.
for (u, v, r) in [(0.84, 0.16, 26.0), (0.9, 0.24, 22.0), (0.78, 0.09, 20.0), (0.93, 0.1, 18.0), (0.72, 0.18, 16.0)] {
    let c = onMap(u, v)
    ctx.setFillColor(rgb(0x3DFF9A, 0.32)); ctx.fillEllipse(in: CGRect(x: c.x - r, y: c.y - r * 0.8, width: 2 * r, height: 1.6 * r))
}
// The grid, faint pink, as Bikar's floor.
ctx.setLineWidth(2.5)
for i in 1..<12 {
    let u = Double(i) / 12
    ctx.addPath(mapPath(stride(from: 0.0, through: 1.0, by: 0.05).map { (u, $0) }, closed: false))
    ctx.setStrokeColor(rgb(0xF664A6, 0.28)); ctx.strokePath()
}
for i in 1..<9 {
    let v = Double(i) / 9
    ctx.addPath(mapPath(stride(from: 0.0, through: 1.0, by: 0.01).map { ($0, v) }, closed: false))
    ctx.setStrokeColor(rgb(0xF664A6, 0.28)); ctx.strokePath()
}
// The folds: a light crease on the lit side of each.
for k in 1..<3 {
    ctx.setStrokeColor(rgb(0xFFFFFF, 0.22)); ctx.setLineWidth(3)
    ctx.move(to: CGPoint(x: xs[k], y: feet[k])); ctx.addLine(to: CGPoint(x: xs[k], y: tops[k])); ctx.strokePath()
}

// The route: a loop across the folds, neon cyan with a glow.
/// The loop at `t` (0–2π), in the map's u and v.
func loopAt(_ t: Double) -> (Double, Double) {
    let u: Double = 0.52 + 0.33 * cos(t) + 0.05 * cos(3 * t)
    let v: Double = 0.44 + 0.27 * sin(t) + 0.07 * sin(2 * t)
    return (u, v)
}
let loop: [(Double, Double)] = stride(from: 0.0, through: 2 * Double.pi + 0.001, by: 0.02).map(loopAt)
let route = mapPath(loop, closed: true)
for (w, a) in [(40.0, 0.12), (22.0, 0.3), (11.0, 1.0)] {
    ctx.addPath(route); ctx.setStrokeColor(rgb(0x22E4FF, a)); ctx.setLineWidth(w)
    ctx.setLineJoin(.round); ctx.setLineCap(.round); ctx.strokePath()
}
ctx.addPath(route); ctx.setStrokeColor(rgb(0xE6FDFF, 0.9)); ctx.setLineWidth(3.5); ctx.strokePath()

// The pin, at the start line (on the loop, upper left), in the sun's colours.
let ts = 2.35
let tip = onMap(loopAt(ts).0, loopAt(ts).1)
// Its shadow, and a ring where it stands.
ctx.saveGState()
ctx.translateBy(x: tip.x, y: tip.y); ctx.scaleBy(x: 1, y: 0.36)
ctx.drawRadialGradient(gradient([(0, 0x000000, 0.55), (1, 0x000000, 0)]), startCenter: .zero, startRadius: 0,
                       endCenter: .zero, endRadius: 70, options: [])
ctx.setStrokeColor(rgb(0xFFF29C, 0.9)); ctx.setLineWidth(7)
ctx.strokeEllipse(in: CGRect(x: -46, y: -46, width: 92, height: 92))
ctx.restoreGState()
let headR = 92.0
let headC = CGPoint(x: tip.x, y: tip.y + 200)
let pin = CGMutablePath()
// The teardrop: tangents from the tip to the head's circle.
let d = headC.y - tip.y
let angle = asin(headR / d)
let leftT = CGPoint(x: headC.x - headR * cos(angle), y: headC.y - headR * sin(angle))
pin.move(to: tip)
pin.addLine(to: leftT)
pin.addArc(center: headC, radius: headR, startAngle: .pi + angle, endAngle: -angle, clockwise: true)
pin.closeSubpath()
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 6, height: -10), blur: 18, color: rgb(0x000000, 0.45))
ctx.addPath(pin); ctx.setFillColor(rgb(0xFF4F8B)); ctx.fillPath()
ctx.restoreGState()
ctx.saveGState()
ctx.addPath(pin); ctx.clip()
ctx.drawLinearGradient(gradient([(0, 0xFFF29C, 1), (0.45, 0xFFA85E, 1), (1, 0xFF4F8B, 1)]),
                       start: CGPoint(x: 0, y: headC.y + headR), end: CGPoint(x: 0, y: tip.y), options: [])
// A soft highlight on the head.
ctx.drawRadialGradient(gradient([(0, 0xFFFFFF, 0.55), (1, 0xFFFFFF, 0)]), startCenter: CGPoint(x: headC.x - 34, y: headC.y + 38),
                       startRadius: 0, endCenter: CGPoint(x: headC.x - 34, y: headC.y + 38), endRadius: 70, options: [])
ctx.restoreGState()
ctx.addPath(pin); ctx.setStrokeColor(rgb(0xFFFFFF, 0.35)); ctx.setLineWidth(3); ctx.strokePath()
// The hole in its head: Bikar's violet, ringed in white.
let holeR = 36.0
ctx.setFillColor(rgb(0x2B1452)); ctx.fillEllipse(in: CGRect(x: headC.x - holeR, y: headC.y - holeR, width: 2 * holeR, height: 2 * holeR))
ctx.setStrokeColor(rgb(0xFFFFFF, 0.9)); ctx.setLineWidth(7)
ctx.strokeEllipse(in: CGRect(x: headC.x - holeR, y: headC.y - holeR, width: 2 * holeR, height: 2 * holeR))
ctx.restoreGState()

// A thin bright edge round the tile.
ctx.addPath(tilePath); ctx.setStrokeColor(rgb(0xFFFFFF, 0.12)); ctx.setLineWidth(3); ctx.strokePath()

let image = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: image)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print(out)
