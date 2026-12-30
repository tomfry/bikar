// Draws Bikar's app icon as layers for Icon Composer (the `.icon` format of iOS 26 and macOS 26, Liquid Glass): a
// synthwave sunset, its striped sun, neon ridges, a pink grid floor and a road to the horizon, drawn close, so the sun
// and the road fill most of the tile. Each layer has a light and a dark version; the tinted and clear looks are made
// from the same layers (icon.json says how).
//
// Usage, from anywhere: swift Tools/icons/bikar-icon.swift [<resources folder>]
// It writes, in Bikar/Resources (or the folder given):
//   AppIcon.icon/icon.json and AppIcon.icon/Assets/*.png   the layered icon Xcode builds the app's icon from
//   Assets.xcassets/AppIcon.appiconset/icon-1024.png       the flat picture, opaque (no alpha): Xcode makes the Mac
//                                                           icon for macOS before 26 from it (iOS 18's from the layers)
// Open AppIcon.icon in Icon Composer (Xcode > Open Developer Tool) to preview it on every platform and appearance.
import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let size = 1024
let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
let resources = CommandLine.arguments.count > 1 ? URL(fileURLWithPath: CommandLine.arguments[1])
    : repo.appendingPathComponent("Bikar/Resources")
let iconDir = resources.appendingPathComponent("AppIcon.icon")
let assetsDir = iconDir.appendingPathComponent("Assets")
let cs = CGColorSpace(name: CGColorSpace.sRGB)!

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}
func gradient(_ stops: [(CGFloat, UInt32, CGFloat)]) -> CGGradient {
    CGGradient(colorsSpace: cs, colors: stops.map { rgb($0.1, $0.2) } as CFArray, locations: stops.map(\.0))!
}

// MARK: The scene, on a 1024 square, y down

// Its horizon, sun and road. The layers draw it 1.2 times as big about (512, 560), so the tile shows x 85–939 and
// y 93–947 of it.
let zoom = 1.2, pivot = CGPoint(x: 512, y: 560)
let horizon = 601.0
let sunC = CGPoint(x: 512, y: 528), sunR = 270.0
// The road's edges meet a little above the horizon; the grid's lines meet on it.
let roadVP = CGPoint(x: 512, y: 579), roadSlope = 0.674
let gridVP = CGPoint(x: 512, y: 599), gridSpread = 0.4

// The ridges' tops, a point every 8–24 px: the far range (pink rim) and the near one (cyan rim).
let farRidge: [(Double, Double)] = [
    (-20, 500), (0, 496), (16, 501), (40, 535), (56, 526), (72, 507), (88, 493), (104, 499), (120, 530), (140, 566),
    (176, 552), (200, 527), (224, 549), (240, 547), (264, 509), (288, 479), (304, 490), (320, 519), (336, 556),
    (352, 535), (376, 508), (392, 517), (408, 549), (430, 572), (456, 551), (472, 518), (488, 509), (504, 519),
    (528, 533), (544, 528), (560, 498), (576, 490), (592, 502), (608, 525), (630, 572), (648, 553), (664, 546),
    (680, 558), (696, 574), (712, 559), (736, 536), (760, 518), (784, 514), (808, 511), (832, 501), (848, 512),
    (872, 530), (888, 542), (904, 556), (920, 543), (944, 566), (960, 575), (976, 563), (1000, 526), (1016, 502),
    (1044, 496)]
let nearRidge: [(Double, Double)] = [
    (-20, 562), (0, 562), (24, 560), (48, 552), (72, 540), (96, 547), (120, 552), (144, 554), (168, 565), (192, 579),
    (208, 585), (224, 572), (248, 563), (264, 566), (288, 559), (312, 543), (332, 535), (352, 546), (368, 560),
    (392, 560), (420, 551), (440, 561), (456, 585), (468, 593), (480, 590), (496, 569), (512, 549), (528, 542),
    (544, 549), (568, 569), (592, 546), (616, 529), (640, 546), (664, 579), (672, 582), (696, 565), (712, 562),
    (744, 577), (764, 585), (784, 559), (808, 534), (824, 536), (848, 554), (868, 562), (896, 541), (912, 543),
    (936, 566), (960, 585), (976, 590), (992, 569), (1016, 561), (1044, 560)]
// The grid's cross lines (their spacing grows by about 9 px a line towards you) and the road's dashes (from, to).
let gridRows: [Double] = [617, 638, 668, 706, 752, 807, 871, 945, 1028, 1120]
let dashes: [(Double, Double)] = [(601, 605), (618, 632), (659, 683), (724, 758), (812, 856), (924, 977), (1052, 1118)]

// MARK: Looks

struct Look {
    var sky: [(CGFloat, UInt32)]        // down the sky, as y from 0 to the horizon
    var glow: UInt32, glowAlpha: CGFloat
    var stars: CGFloat
    var sunTop: UInt32, sunBottom: UInt32
    var farFill: UInt32, farRim: UInt32, nearFill: UInt32, nearRim: UInt32
    var floorTop: UInt32, floorBottom: UInt32, grid: UInt32, gridAlpha: CGFloat, horizonLine: UInt32
    var road: UInt32, roadEdge: UInt32, dash: UInt32
    var neon: CGFloat                   // how far the neon lines glow
}
// Light: the sky's top and the floor's foot are lifted a little, so the tile's edges don't sink into a dark wallpaper.
let light = Look(
    sky: [(0, 0x0E0628), (100, 0x1A0B36), (250, 0x351856), (400, 0x5A2770), (480, 0x71307C), (601, 0x8C3B86)],
    glow: 0xD8509A, glowAlpha: 0.78, stars: 1,
    sunTop: 0xFFF29C, sunBottom: 0xFFA85E,
    farFill: 0x4C2876, farRim: 0xF664A6, nearFill: 0x2B1452, nearRim: 0x12CFEA,
    floorTop: 0x4A2269, floorBottom: 0x211046, grid: 0xD4559A, gridAlpha: 0.95, horizonLine: 0xFF69AA,
    road: 0x150D38, roadEdge: 0x00EBFF, dash: 0xE6E3EA,
    neon: 1)
// Dark: a night sky nearer black, the hills darker, and the sun, the rims, the grid and the road's edges glowing on it.
let dark = Look(
    sky: [(0, 0x05020F), (100, 0x0A0520), (250, 0x170A30), (400, 0x2A1145), (480, 0x3A1653), (601, 0x521C62)],
    glow: 0xE0469A, glowAlpha: 0.62, stars: 1,
    sunTop: 0xFFF6B0, sunBottom: 0xFF9A55,
    farFill: 0x2A1248, farRim: 0xFF6AB4, nearFill: 0x150A2E, nearRim: 0x2BE6FF,
    floorTop: 0x26103E, floorBottom: 0x0A0520, grid: 0xF0609F, gridAlpha: 1, horizonLine: 0xFF7AB8,
    road: 0x0A0620, roadEdge: 0x3AF2FF, dash: 0xF2F0F5,
    neon: 1.6)

// MARK: Drawing

func context(opaque: Bool = false, scene: Bool = true) -> CGContext {
    let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                        bitmapInfo: (opaque ? CGImageAlphaInfo.noneSkipLast : .premultipliedLast).rawValue)!
    guard scene else { return ctx }
    // y down, then the zoom.
    ctx.translateBy(x: 0, y: CGFloat(size)); ctx.scaleBy(x: 1, y: -1)
    ctx.translateBy(x: pivot.x, y: pivot.y); ctx.scaleBy(x: zoom, y: zoom); ctx.translateBy(x: -pivot.x, y: -pivot.y)
    ctx.setShouldAntialias(true); ctx.interpolationQuality = .high
    return ctx
}

func write(_ ctx: CGContext, to url: URL) {
    let image = ctx.makeImage()!
    let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, image, nil)
    CGImageDestinationFinalize(dest)
}

/// A neon line: a wide soft glow under the line itself.
func neon(_ ctx: CGContext, _ path: CGPath, _ color: UInt32, width: CGFloat, glow: CGFloat) {
    ctx.saveGState()
    ctx.setLineJoin(.round); ctx.setLineCap(.round)
    if glow > 0 {
        ctx.setShadow(offset: .zero, blur: width * 2.2 * glow * CGFloat(zoom), color: rgb(color, 0.9))
    }
    ctx.addPath(path); ctx.setStrokeColor(rgb(color)); ctx.setLineWidth(width); ctx.strokePath()
    ctx.restoreGState()
}

/// A smooth curve through the points (Catmull-Rom as Béziers).
func smooth(_ pts: [(Double, Double)]) -> CGMutablePath {
    let p = pts.map { CGPoint(x: $0.0, y: $0.1) }
    let path = CGMutablePath()
    path.move(to: p[0])
    for i in 0..<(p.count - 1) {
        let p0 = p[max(i - 1, 0)], p1 = p[i], p2 = p[i + 1], p3 = p[min(i + 2, p.count - 1)]
        let c1 = CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6)
        let c2 = CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6)
        path.addCurve(to: p2, control1: c1, control2: c2)
    }
    return path
}

// The sky: its gradient, and the sun's glow (behind the sun, so it shows through the sun's stripes).
func drawSky(_ ctx: CGContext, _ l: Look) {
    let stops = l.sky.map { (CGFloat($0.0 / horizon), $0.1, CGFloat(1)) }
    ctx.drawLinearGradient(gradient(stops), start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: horizon),
                           options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    let r0 = sunR / 620
    ctx.drawRadialGradient(gradient([(0, l.glow, l.glowAlpha * 0.55), (r0 * 0.7, l.glow, l.glowAlpha * 0.62),
                                     (r0, l.glow, l.glowAlpha), (r0 + 0.1, l.glow, l.glowAlpha * 0.62),
                                     (0.62, l.glow, l.glowAlpha * 0.26), (1, l.glow, 0)]),
                           startCenter: sunC, startRadius: 0, endCenter: sunC, endRadius: 620, options: [])
}

// The stars: small, a few brighter with a soft halo, spread evenly over the sky (one in each cell of a grid, at random
// in it), never on the sun or its glow's brightest ring.
func drawStars(_ ctx: CGContext, _ l: Look) {
    var seed: UInt64 = 2025
    func rand() -> Double { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Double(seed >> 11) / Double(1 << 53) }
    for cell in 0..<(9 * 6) {
        let cx = Double(cell % 9), cy = Double(cell / 9)
        let x = 90 + (cx + rand()) * 94, y = 96 + (cy + rand()) * 66, r = 1.3 + pow(rand(), 3) * 2.8, a = 0.45 + rand() * 0.55
        if hypot(x - sunC.x, y - sunC.y) < sunR + 40 || y > 480 || rand() < 0.2 { continue }
        if r > 2.4 {
            ctx.drawRadialGradient(gradient([(0, 0xFFFFFF, 0.5 * a * l.stars), (1, 0xFFFFFF, 0)]),
                                   startCenter: CGPoint(x: x, y: y), startRadius: 0, endCenter: CGPoint(x: x, y: y),
                                   endRadius: r * 4, options: [])
        }
        ctx.setFillColor(rgb(0xFFFFFF, a * l.stars))
        ctx.fillEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
    }
}

// The sun: yellow to orange, cut by slats that thicken towards the horizon (gaps of 5, 10, 15... px, every 35 px).
func sunGaps() -> [CGRect] {
    (0..<6).map { k in CGRect(x: sunC.x - sunR - 4, y: 416.5 + 35 * Double(k), width: 2 * sunR + 8, height: 5 + 5 * Double(k)) }
}
func drawSun(_ ctx: CGContext, _ l: Look) {
    ctx.saveGState()
    ctx.addEllipse(in: CGRect(x: sunC.x - sunR, y: sunC.y - sunR, width: 2 * sunR, height: 2 * sunR)); ctx.clip()
    // Down to just under the horizon: the rest is behind the hills and the floor.
    ctx.addRect(CGRect(x: 0, y: 0, width: 1024, height: horizon + 4)); ctx.clip()
    ctx.drawLinearGradient(gradient([(0, l.sunTop, 1), (0.25, l.sunTop, 1), (0.84, l.sunBottom, 1), (1, l.sunBottom, 1)]),
                           start: CGPoint(x: 0, y: sunC.y - sunR), end: CGPoint(x: 0, y: horizon), options: [])
    ctx.restoreGState()
    ctx.saveGState()
    ctx.setBlendMode(.clear)
    for g in sunGaps() { ctx.fill(g) }
    ctx.restoreGState()
}

// The hills: the far range with its pink rim, the near one with its cyan rim, both down to the horizon.
func ridgeShape(_ pts: [(Double, Double)]) -> CGPath {
    let p = smooth(pts)
    p.addLine(to: CGPoint(x: 1044, y: horizon + 6)); p.addLine(to: CGPoint(x: -20, y: horizon + 6)); p.closeSubpath()
    return p
}
func drawRidges(_ ctx: CGContext, _ l: Look) {
    ctx.addPath(ridgeShape(farRidge)); ctx.setFillColor(rgb(l.farFill)); ctx.fillPath()
    neon(ctx, smooth(farRidge), l.farRim, width: 5.5, glow: 0.8 * l.neon)
    ctx.addPath(ridgeShape(nearRidge)); ctx.setFillColor(rgb(l.nearFill)); ctx.fillPath()
    neon(ctx, smooth(nearRidge), l.nearRim, width: 4.5, glow: 0.8 * l.neon)
}

// The floor: dark violet, a pink grid in perspective, and the horizon's bright line along its top.
func drawFloor(_ ctx: CGContext, _ l: Look) {
    let floor = CGRect(x: -40, y: horizon - 3, width: 1104, height: 600)
    ctx.saveGState()
    ctx.addRect(floor); ctx.clip()
    ctx.drawLinearGradient(gradient([(0, l.floorTop, 1), (0.08, l.floorTop, 1), (0.6, l.floorBottom, 1), (1, l.floorBottom, 1)]),
                           start: CGPoint(x: 0, y: horizon), end: CGPoint(x: 0, y: 960), options: [])
    let lines = CGMutablePath()
    for y in gridRows { lines.move(to: CGPoint(x: -40, y: y)); lines.addLine(to: CGPoint(x: 1064, y: y)) }
    for k in -16...16 where k != 0 {
        let far = CGPoint(x: gridVP.x, y: gridVP.y), y1 = 1200.0
        lines.move(to: far); lines.addLine(to: CGPoint(x: gridVP.x + Double(k) * gridSpread * (y1 - gridVP.y), y: y1))
    }
    ctx.setAlpha(l.gridAlpha)
    neon(ctx, lines, l.grid, width: 3.6, glow: 0.45 * l.neon)
    ctx.setAlpha(1)
    // The horizon's haze, then its line.
    ctx.drawLinearGradient(gradient([(0, l.horizonLine, 0.55), (1, l.horizonLine, 0)]),
                           start: CGPoint(x: 0, y: horizon), end: CGPoint(x: 0, y: horizon + 26), options: [])
    ctx.restoreGState()
    let line = CGMutablePath(); line.move(to: CGPoint(x: -40, y: horizon)); line.addLine(to: CGPoint(x: 1064, y: horizon))
    neon(ctx, line, l.horizonLine, width: 6, glow: 0.9 * l.neon)
}

// The road: dark tarmac to the horizon between two glowing cyan edges, white dashes down the middle.
func roadX(_ y: Double, _ side: Double) -> Double { roadVP.x + side * roadSlope * (y - roadVP.y) }
func drawRoad(_ ctx: CGContext, _ l: Look) {
    let top = horizon - 2, foot = 1200.0
    let surface = CGMutablePath()
    surface.addLines(between: [CGPoint(x: roadX(top, -1), y: top), CGPoint(x: roadX(top, 1), y: top),
                               CGPoint(x: roadX(foot, 1), y: foot), CGPoint(x: roadX(foot, -1), y: foot)])
    surface.closeSubpath()
    ctx.addPath(surface); ctx.setFillColor(rgb(l.road)); ctx.fillPath()
    // Each dash widens towards you, as the road does.
    func dashWidth(_ y: Double) -> Double { 6 + 0.065 * (y - roadVP.y) }
    for (a, b) in dashes {
        let d = CGMutablePath()
        d.addLines(between: [CGPoint(x: 512 - dashWidth(a) / 2, y: a), CGPoint(x: 512 + dashWidth(a) / 2, y: a),
                             CGPoint(x: 512 + dashWidth(b) / 2, y: b), CGPoint(x: 512 - dashWidth(b) / 2, y: b)])
        d.closeSubpath()
        ctx.addPath(d); ctx.setFillColor(rgb(l.dash)); ctx.fillPath()
    }
    for side in [-1.0, 1.0] {
        let edge = CGMutablePath()
        edge.move(to: CGPoint(x: roadX(top, side), y: top)); edge.addLine(to: CGPoint(x: roadX(foot, side), y: foot))
        neon(ctx, edge, l.roadEdge, width: 10, glow: 0.7 * l.neon)
    }
}

// MARK: The layers and icon.json

struct Layer { let name: String; let draw: (CGContext, Look) -> Void }
let layers = [Layer(name: "sky", draw: drawSky), Layer(name: "stars", draw: drawStars), Layer(name: "sun", draw: drawSun),
              Layer(name: "ridges", draw: drawRidges), Layer(name: "floor", draw: drawFloor), Layer(name: "road", draw: drawRoad)]

try? FileManager.default.removeItem(at: iconDir)
try! FileManager.default.createDirectory(at: assetsDir, withIntermediateDirectories: true)
// The flat picture for systems before Liquid Glass: the light layers, back to front, on one opaque square.
let flat = context(opaque: true, scene: false)
for layer in layers {
    for (suffix, look) in [("", light), ("-dark", dark)] {
        if layer.name == "stars" && suffix == "-dark" { continue }   // the same stars at night
        let ctx = context(opaque: layer.name == "sky")
        layer.draw(ctx, look)
        write(ctx, to: assetsDir.appendingPathComponent("\(layer.name)\(suffix).png"))
        if suffix == "" { flat.draw(ctx.makeImage()!, in: CGRect(x: 0, y: 0, width: size, height: size)) }
    }
}

// Groups are listed front to back, and so are the layers in each. Four groups, the most Icon Composer suggests:
// the road; the land (floor and hills); the sun; the sky with its stars.
func layerJSON(_ name: String, glass: Bool, dark: Bool = true, extra: [String: Any] = [:]) -> [String: Any] {
    var j: [String: Any] = ["name": name, "glass": glass]
    if dark {
        j["image-name-specializations"] = [["value": "\(name).png"], ["appearance": "dark", "value": "\(name)-dark.png"]]
    } else {
        j["image-name"] = "\(name).png"
    }
    return j.merging(extra) { $1 }
}
// Each group is opaque (no translucency: the scene behind shouldn't show through the road or the sun). Its shadow falls
// on the groups behind it: a plain one under the road and the hills, a glow of its own colour round the sun ("layer-color").
func group(_ name: String, _ layers: [[String: Any]], shadow: String, _ opacity: Double, specular: Bool) -> [String: Any] {
    ["name": name, "layers": layers, "lighting": "individual", "specular": specular,
     "shadow": ["kind": shadow, "opacity": opacity], "translucency": ["enabled": false, "value": 0.5]]
}
// The glass (specular edges, depth) is on the road, the hills and the sun; the sky, the stars and the floor are flat.
// In the tinted and clear looks the sky goes (the system's own glass shows instead) and the rest is drawn by its light.
let hiddenWhenTinted: [String: Any] = ["hidden-specializations": [["appearance": "tinted", "value": true]]]
let icon: [String: Any] = [
    "fill": ["solid": "srgb:0.10196,0.04314,0.21176,1.00000"],
    "groups": [
        group("Road", [layerJSON("road", glass: true)], shadow: "neutral", 0.5, specular: true),
        group("Land", [layerJSON("floor", glass: false), layerJSON("ridges", glass: true)], shadow: "neutral", 0.35, specular: true),
        group("Sun", [layerJSON("sun", glass: true)], shadow: "layer-color", 0.6, specular: true),
        group("Sky", [layerJSON("stars", glass: false, dark: false), layerJSON("sky", glass: false, extra: hiddenWhenTinted)],
              shadow: "none", 0.5, specular: false),
    ],
    "supported-platforms": ["squares": "shared"],
]
let json = try! JSONSerialization.data(withJSONObject: icon, options: [.prettyPrinted, .sortedKeys])
try! json.write(to: iconDir.appendingPathComponent("icon.json"))

let appiconset = resources.appendingPathComponent("Assets.xcassets/AppIcon.appiconset")
if FileManager.default.fileExists(atPath: appiconset.path) {
    write(flat, to: appiconset.appendingPathComponent("icon-1024.png"))
}
print(iconDir.path)
