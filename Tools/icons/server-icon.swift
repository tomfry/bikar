// Draws the Bikar Server app icon: Bikar's synthwave sunset over a neon grid, with a network of linked riders
// and bots glowing over the grid where the Bikar icon has its road. macOS style: a rounded square with a margin.
// Usage: swift server-icon.swift <out.png>
import AppKit
import CoreGraphics

let size = 1024.0
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "server-1024.png"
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

// The network: riders and bots as glowing nodes on the grid, linked to a hub and to each other.
let hub = CGPoint(x: tile.midX, y: tile.minY + 205)
let nodes: [(CGPoint, CGFloat, UInt32)] = [
    (CGPoint(x: tile.midX - 250, y: tile.minY + 120), 26, 0x22E4FF),
    (CGPoint(x: tile.midX + 255, y: tile.minY + 135), 26, 0xFFE45E),
    (CGPoint(x: tile.midX - 300, y: tile.minY + 300), 20, 0xFFE45E),
    (CGPoint(x: tile.midX + 290, y: tile.minY + 290), 20, 0x22E4FF),
    (CGPoint(x: tile.midX - 120, y: tile.minY + 345), 16, 0x3DFF9A),
    (CGPoint(x: tile.midX + 130, y: tile.minY + 350), 16, 0x22E4FF),
    (CGPoint(x: tile.midX, y: tile.minY + 60), 22, 0x3DFF9A),
]
func glowLine(_ a: CGPoint, _ b: CGPoint, _ color: UInt32, _ w: CGFloat) {
    for (width, alpha) in [(w * 5, 0.12), (w * 2.4, 0.3), (w, 1.0)] {
        ctx.setStrokeColor(rgb(color, alpha)); ctx.setLineWidth(width); ctx.setLineCap(.round)
        ctx.move(to: a); ctx.addLine(to: b); ctx.strokePath()
    }
}
let ring = [0, 6, 1, 3, 5, 4, 2, 0]
for k in 0..<(ring.count - 1) { glowLine(nodes[ring[k]].0, nodes[ring[k + 1]].0, 0x8B5CFF, 3) }
for n in nodes { glowLine(hub, n.0, 0x22E4FF, 5) }
func glowDot(_ c: CGPoint, _ r: CGFloat, _ color: UInt32) {
    ctx.drawRadialGradient(CGGradient(colorsSpace: cs, colors: [rgb(color, 0.75), rgb(color, 0)] as CFArray, locations: [0, 1])!,
                           startCenter: c, startRadius: 0, endCenter: c, endRadius: r * 3.2, options: [])
    ctx.setFillColor(rgb(color)); ctx.fillEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
    ctx.setFillColor(rgb(0xFFFFFF, 0.9)); ctx.fillEllipse(in: CGRect(x: c.x - r * 0.45, y: c.y - r * 0.45, width: r * 0.9, height: r * 0.9))
}
for n in nodes { glowDot(n.0, n.1, n.2) }
// The hub: a bigger node with a ring, the server itself.
glowDot(hub, 46, 0xFF4FD8)
ctx.setStrokeColor(rgb(0xFFFFFF, 0.9)); ctx.setLineWidth(6)
ctx.strokeEllipse(in: CGRect(x: hub.x - 72, y: hub.y - 72, width: 144, height: 144))
ctx.setStrokeColor(rgb(0xFF4FD8, 0.6)); ctx.setLineWidth(4)
ctx.strokeEllipse(in: CGRect(x: hub.x - 96, y: hub.y - 96, width: 192, height: 192))
ctx.restoreGState()

// A thin bright edge round the tile.
ctx.addPath(tilePath); ctx.setStrokeColor(rgb(0xFFFFFF, 0.12)); ctx.setLineWidth(3); ctx.strokePath()

let image = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: image)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print(out)
