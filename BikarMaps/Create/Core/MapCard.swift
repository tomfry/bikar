import CoreGraphics
import CoreText
import Foundation
import ImageIO
import simd
import BikarCore

/// The picture on a new map's card (`preview.png`, 512 px): the ground from above (shaded hills from the height grid, or
/// the regions' colours), the route with its climbs in red and sprints in green, the start, and underneath the lap's
/// profile with the map's name and numbers. CoreGraphics and CoreText only.
enum MapCard {
    struct Input: Sendable {
        var name: String
        /// The drawn road round the lap (metres), from the start line.
        var road: [SIMD2<Double>]
        var legs: [ProfileFitter.Leg]
        var grid: HeightGrid?
        var regions: [(centre: SIMD2<Double>, radius: Double, biome: String)] = []
        var lakes: [[SIMD2<Double>]] = []
        var startHeight: Double = 0
    }

    static func png(_ input: Input, side: Int = 512) -> Data? {
        guard let image = draw(input, side: side) else { return nil }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, "public.png" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return out as Data
    }

    static func draw(_ input: Input, side: Int) -> CGImage? {
        let s = Double(side)
        guard let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        // The view: the route's bounds, square, with a margin, leaving the bottom quarter for the profile.
        var lo = SIMD2(repeating: Double.greatestFiniteMagnitude), hi = -lo
        for p in input.road { lo = simd_min(lo, p); hi = simd_max(hi, p) }
        let mapH = s * 0.74
        let span = max(hi.x - lo.x, (hi.y - lo.y) * s / mapH, 300) * 1.16
        let mid = (lo + hi) / 2
        let px = s / span
        func pt(_ m: SIMD2<Double>) -> CGPoint {
            // y south in the map, up in CoreGraphics; the map's middle sits in the upper part.
            CGPoint(x: s / 2 + (m.x - mid.x) * px, y: s - mapH / 2 - (m.y - mid.y) * px)
        }
        func metres(_ x: Double, _ y: Double) -> SIMD2<Double> {
            SIMD2(mid.x + (x - s / 2) / px, mid.y - (y - (s - mapH / 2)) / px)
        }

        // The ground.
        if let grid = input.grid {
            var pixels = [UInt8](repeating: 255, count: side * side * 4)
            let lightDir = simd_normalize(SIMD3<Double>(-1, -1, 1.3))
            let e = 1 / px
            for row in 0..<side {
                let y = Double(side - 1 - row) + 0.5
                for col in 0..<side {
                    let x = Double(col) + 0.5
                    let m = metres(x, y)
                    let h = grid.height(atMetres: m)
                    let hx = grid.height(atMetres: m + SIMD2(e, 0)) - grid.height(atMetres: m - SIMD2(e, 0))
                    let hy = grid.height(atMetres: m + SIMD2(0, e)) - grid.height(atMetres: m - SIMD2(0, e))
                    // Exaggerated a little so gentle country still reads.
                    let n = simd_normalize(SIMD3(-hx * 1.8 / (2 * e), hy * 1.8 / (2 * e), 1))
                    let shade = min(max(simd_dot(n, lightDir) / lightDir.z * 0.85 + 0.15, 0.35), 1.25)
                    var c = heightColour(h)
                    if h <= 0.2 { c = SIMD3(0.20, 0.45, 0.70) }
                    let k = (row * side + col) * 4
                    let v = h <= 0.2 ? c : c * shade
                    pixels[k] = UInt8(min(max(v.x * 255, 0), 255))
                    pixels[k + 1] = UInt8(min(max(v.y * 255, 0), 255))
                    pixels[k + 2] = UInt8(min(max(v.z * 255, 0), 255))
                }
            }
            if let provider = CGDataProvider(data: Data(pixels) as CFData),
               let img = CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4,
                                 space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                                 provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent) {
                ctx.draw(img, in: CGRect(x: 0, y: 0, width: side, height: side))
            }
        } else {
            ctx.setFillColor(colour(0x4E7A3E, 1))
            ctx.fill(CGRect(x: 0, y: 0, width: side, height: side))
            for g in input.regions {
                let c = pt(g.centre), r = g.radius * px
                if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [colour(biomeColour(g.biome), 0.8), colour(biomeColour(g.biome), 0)] as CFArray, locations: [0, 1]) {
                    ctx.drawRadialGradient(grad, startCenter: c, startRadius: 0, endCenter: c, endRadius: r, options: [])
                }
            }
        }
        for lake in input.lakes where lake.count >= 3 {
            ctx.addLines(between: lake.map(pt))
            ctx.closePath()
            ctx.setFillColor(colour(0x3A7FC0, 1))
            ctx.fillPath()
        }

        // The route: a dark edge, the road in Bikar's yellow, climbs red and sprints green over it.
        let road = input.road + (input.road.first.map { [$0] } ?? [])
        ctx.setLineJoin(.round)
        ctx.setLineCap(.round)
        ctx.setStrokeColor(colour(0x101418, 0.75))
        ctx.setLineWidth(7)
        ctx.addLines(between: road.map(pt))
        ctx.strokePath()
        ctx.setStrokeColor(colour(0xFFC83C, 1))
        ctx.setLineWidth(3.6)
        ctx.addLines(between: road.map(pt))
        ctx.strokePath()
        let lap = input.legs.reduce(0) { $0 + $1.length }
        func roadAt(_ d: Double) -> SIMD2<Double> {
            guard !input.road.isEmpty, lap > 0 else { return .zero }
            let x = (d / lap).clamped(0, 1) * Double(input.road.count)
            let i = min(Int(x), input.road.count - 1), j = (i + 1) % input.road.count
            return input.road[i] + (input.road[j] - input.road[i]) * (x - Double(i))
        }
        func stroke(_ a: Double, _ b: Double, _ rgb: UInt32) {
            var pts: [CGPoint] = []
            var d = a
            while d <= b { pts.append(pt(roadAt(d))); d += max(lap / 2000, 5) }
            pts.append(pt(roadAt(b)))
            ctx.setStrokeColor(colour(rgb, 1))
            ctx.setLineWidth(4.2)
            ctx.addLines(between: pts)
            ctx.strokePath()
        }
        for c in ProfileFitter.climbs(input.legs) { stroke(c.start, c.end, 0xFF4A3A) }
        var at = 0.0
        for l in input.legs {
            if l.sprint { stroke(at, at + l.length, 0x3AE070) }
            at += l.length
        }
        if let start = input.road.first {
            let p = pt(start)
            ctx.setFillColor(colour(0x101418, 1))
            ctx.fillEllipse(in: CGRect(x: p.x - 8, y: p.y - 8, width: 16, height: 16))
            ctx.setFillColor(colour(0xFFFFFF, 1))
            ctx.fillEllipse(in: CGRect(x: p.x - 5.5, y: p.y - 5.5, width: 11, height: 11))
        }

        // The profile, and the name over it.
        let band = s - mapH + 10
        if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [colour(0x0B0E14, 0.94), colour(0x0B0E14, 0.0)] as CFArray, locations: [0, 1]) {
            ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: band + 40), options: [.drawsBeforeStartLocation])
        }
        let (ss, hh) = ProfileFitter.heights(input.legs)
        let hLo = hh.min() ?? 0, hHi = max(hh.max() ?? 1, hLo + 30)
        let x0 = 16.0, x1 = s - 16, y0 = 14.0, y1 = band * 0.55
        func pp(_ i: Int) -> CGPoint {
            CGPoint(x: x0 + (x1 - x0) * ss[i] / max(lap, 1), y: y0 + (y1 - y0) * (hh[i] - hLo) / (hHi - hLo))
        }
        let area = CGMutablePath()
        area.move(to: CGPoint(x: x0, y: y0))
        for i in ss.indices { area.addLine(to: pp(i)) }
        area.addLine(to: CGPoint(x: x1, y: y0))
        area.closeSubpath()
        ctx.addPath(area)
        ctx.setFillColor(colour(0xFF8A3D, 0.45))
        ctx.fillPath()
        ctx.setStrokeColor(colour(0xFFC83C, 1))
        ctx.setLineWidth(2)
        ctx.addLines(between: ss.indices.map(pp))
        ctx.strokePath()
        let ascent = zip(hh, hh.dropFirst()).reduce(0) { $0 + max($1.1 - $1.0, 0) }
        text(ctx, input.name, at: CGPoint(x: 18, y: band * 0.55 + 30), size: 30, colour: 0xFFFFFF, bold: true, maxWidth: s - 36)
        text(ctx, String(format: "%.1f km lap · %.0f m up", lap / 1000, ascent), at: CGPoint(x: 18, y: band * 0.55 + 8), size: 17, colour: 0xE8E8E8, bold: false, maxWidth: s - 36)
        return ctx.makeImage()
    }

    /// The ground's colour by height: green lowlands, olive and brown hills, grey rock, then snow.
    static func heightColour(_ h: Double) -> SIMD3<Double> {
        let stops: [(Double, SIMD3<Double>)] = [(0, SIMD3(0.42, 0.60, 0.33)), (300, SIMD3(0.50, 0.62, 0.36)), (900, SIMD3(0.60, 0.58, 0.40)),
                                               (1600, SIMD3(0.55, 0.50, 0.44)), (2300, SIMD3(0.62, 0.62, 0.62)), (2900, SIMD3(0.95, 0.96, 0.98))]
        guard h > stops[0].0 else { return stops[0].1 }
        for k in 1..<stops.count where h <= stops[k].0 {
            let t = (h - stops[k - 1].0) / (stops[k].0 - stops[k - 1].0)
            return stops[k - 1].1 + (stops[k].1 - stops[k - 1].1) * t
        }
        return stops[stops.count - 1].1
    }

    static func biomeColour(_ b: String) -> UInt32 {
        switch b {
        case "coast": 0xC8B27A
        case "forest": 0x2D5A2A
        case "desert": 0xC89A5A
        case "alpine": 0x8A9AA0
        case "snow": 0xE8EEF2
        case "city": 0x6A6A78
        default: 0x5A8A3A
        }
    }

    static func colour(_ rgb: UInt32, _ a: Double) -> CGColor {
        CGColor(red: Double((rgb >> 16) & 0xFF) / 255, green: Double((rgb >> 8) & 0xFF) / 255, blue: Double(rgb & 0xFF) / 255, alpha: a)
    }

    static func text(_ ctx: CGContext, _ s: String, at p: CGPoint, size: Double, colour c: UInt32, bold: Bool, maxWidth: Double) {
        var size = size
        var line: CTLine
        repeat {
            let font = CTFontCreateUIFontForLanguage(bold ? .emphasizedSystem : .system, size, nil) ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
            let attrs: [NSAttributedString.Key: Any] = [NSAttributedString.Key(kCTFontAttributeName as String): font,
                                                         NSAttributedString.Key(kCTForegroundColorAttributeName as String): colour(c, 1)]
            line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: attrs))
            size -= 1
        } while CTLineGetTypographicBounds(line, nil, nil, nil) > maxWidth && size > 10
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -1), blur: 3, color: colour(0x000000, 0.8))
        ctx.textPosition = p
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }
}
