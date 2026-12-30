import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers
import simd
import BikarCore

/// `bikar map preview`: a map's routes from above (`preview-map.png`) and their profiles (`preview-profile.png`), drawn
/// with CoreGraphics from the files alone, so a maker can see a map before riding it. `--card` adds `preview.png`, the
/// 512 px picture on the map's card in the app. Modest on purpose: the app draws the real thing.
enum MapPreview {
    static func write(file: MapFile, report: MapReport, to dir: URL, card: Bool) throws -> [URL] {
        let designs = report.ok && report.wad != nil ? report.wadDesigns : file.designs()
        let theme = report.theme
        var out: [URL] = []
        let map = dir.appendingPathComponent("preview-map.png")
        try save(drawMap(file: file, designs: designs, theme: theme, side: 1024, labels: true), to: map)
        out.append(map)
        let profile = dir.appendingPathComponent("preview-profile.png")
        try save(drawProfiles(file: file, designs: designs), to: profile)
        out.append(profile)
        if card {
            let p = dir.appendingPathComponent("preview.png")
            try save(drawMap(file: file, designs: designs, theme: theme, side: 512, labels: false, title: file.name), to: p)
            out.append(p)
        }
        return out
    }

    // MARK: From above

    static func biomeColour(_ b: String) -> UInt32 {
        switch b {
        case "coast": 0xC8B27A
        case "village": 0x5A8A3A
        case "forest": 0x2D5A2A
        case "desert": 0xC89A5A
        case "alpine": 0x8A9AA0
        case "snow": 0xE8EEF2
        case "city": 0x6A6A78
        case "grid": 0x8B5CFF
        case "mars": 0xA0482A
        default: 0x5A8A3A
        }
    }

    static func drawMap(file: MapFile, designs: [RouteDesign], theme: MapTheme?, side: Int, labels: Bool, title: String? = nil) -> CGImage? {
        guard let ctx = context(side, side) else { return nil }
        let w = file.world
        // Everything in the world's metres: the routes (through their own boxes), lakes and rivers.
        var lines: [(design: RouteDesign, pts: [SIMD2<Double>])] = []
        for (d, r) in zip(designs, file.routes) {
            let box = r.unitBox(in: w)
            lines.append((d, d.polyline(samples: 1200).pts.map { $0 * box.size + box.origin }))
        }
        var lo = SIMD2(repeating: Double.greatestFiniteMagnitude), hi = -lo
        for p in lines.flatMap(\.pts) + (w.terrain?.lakes.flatMap(\.points) ?? []) { lo = simd_min(lo, p); hi = simd_max(hi, p) }
        if lo.x > hi.x { lo = w.box.origin; hi = lo + SIMD2(repeating: w.box.size) }
        let span = max(hi.x - lo.x, hi.y - lo.y, 200) * 1.18
        let mid = (lo + hi) / 2
        let s = Double(side)
        func pt(_ m: SIMD2<Double>) -> CGPoint {
            // y south in the map, y up in CoreGraphics.
            CGPoint(x: s / 2 + (m.x - mid.x) / span * s, y: s / 2 - (m.y - mid.y) / span * s)
        }
        let px = s / span   // pixels a metre

        // The ground: the theme's sky overhead, deepening to its fog or horizon at the edges, under the regions' colours.
        let top = theme?.sky.zenith ?? 0x0E1016, edge = theme?.fog.color ?? theme?.sky.horizon ?? 0x14161E
        ctx.setFillColor(colour(top, 1))
        ctx.fill(CGRect(x: 0, y: 0, width: side, height: side))
        if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [colour(edge, 0), colour(edge, 1)] as CFArray, locations: [0.3, 1]) {
            let c = CGPoint(x: s / 2, y: s / 2)
            ctx.drawRadialGradient(grad, startCenter: c, startRadius: 0, endCenter: c, endRadius: s * 0.75, options: [.drawsAfterEndLocation])
        }
        for g in w.regions {
            let c = pt(g.centre), r = g.radius * px
            let rgb = biomeColour(g.biome)
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [colour(rgb, 0.55), colour(rgb, 0)] as CFArray, locations: [0, 1]) {
                ctx.drawRadialGradient(grad, startCenter: c, startRadius: 0, endCenter: c, endRadius: r, options: [])
            }
        }
        // Lakes (lava glows).
        let water = theme?.water.color ?? 0x3A8FD0
        let glow = theme?.water.glow ?? 0
        for lake in w.terrain?.lakes ?? [] {
            let path = CGMutablePath()
            path.addLines(between: lake.points.map(pt))
            path.closeSubpath()
            ctx.saveGState()
            if glow > 0 { ctx.setShadow(offset: .zero, blur: CGFloat(10 + glow * 8), color: colour(water, 0.9)) }
            ctx.addPath(path)
            ctx.setFillColor(colour(water, 1))
            ctx.fillPath()
            ctx.restoreGState()
        }
        if let river = w.rivers.first, river.points.count >= 2 {
            ctx.setStrokeColor(colour(water, 0.9))
            ctx.setLineWidth(max(CGFloat(river.width * px), 2))
            ctx.setLineCap(.round)
            ctx.addLines(between: river.points.map(pt))
            ctx.strokePath()
        }
        // The routes, the first on top; climbs red, sprints green; forks dashed.
        let palette: [UInt32] = [0xFFC83C, 0x22E4FF, 0xFF2E88, 0xC6FF3D, 0x8B5CFF, 0xFF8A3D]
        for (k, line) in lines.enumerated().reversed() {
            let c = palette[k % palette.count]
            let width = CGFloat(k == 0 ? 5 : 3) * CGFloat(side) / 1024
            ctx.setLineJoin(.round)
            ctx.setLineCap(.round)
            ctx.setStrokeColor(colour(0x000000, 0.6))
            ctx.setLineWidth(width + 3)
            ctx.addLines(between: line.pts.map(pt))
            ctx.strokePath()
            ctx.setStrokeColor(colour(c, 1))
            ctx.setLineWidth(width)
            ctx.addLines(between: line.pts.map(pt))
            ctx.strokePath()
            let d = line.design
            let box = file.routes[k].unitBox(in: w)
            let main = d.polyline()
            ctx.setLineDash(phase: 0, lengths: [6, 5])
            ctx.setLineWidth(max(width - 1, 2))
            for split in d.splits {
                ctx.addLines(between: d.branch(split, main: main).map { pt($0 * box.size + box.origin) })
                ctx.strokePath()
            }
            ctx.setLineDash(phase: 0, lengths: [])
            // Banners, by where they are round the lap.
            let lap = MapLap.of(d)
            for seg in lap.segments {
                var spanPts: [SIMD2<Double>] = []
                var x = seg.start
                while x <= seg.end {
                    spanPts.append(RouteDesign.point(lap.drawn, at: x / lap.length) * box.size + box.origin)
                    x += 10
                }
                ctx.setStrokeColor(colour(seg.kind == .kom ? 0xFF3030 : 0x30FF60, 1))
                ctx.setLineWidth(width + 1)
                ctx.addLines(between: spanPts.map(pt))
                ctx.strokePath()
            }
            if let start = line.pts.first {
                let p = pt(start)
                ctx.setFillColor(colour(0xFFFFFF, 1))
                ctx.fillEllipse(in: CGRect(x: p.x - width * 1.6, y: p.y - width * 1.6, width: width * 3.2, height: width * 3.2))
            }
        }
        // A kilometre, and the names.
        if labels {
            let km = 1000 * px
            ctx.setStrokeColor(colour(0xFFFFFF, 0.9))
            ctx.setLineWidth(3)
            ctx.move(to: CGPoint(x: 24, y: 28)); ctx.addLine(to: CGPoint(x: 24 + km, y: 28)); ctx.strokePath()
            text(ctx, "1 km", at: CGPoint(x: 24, y: 36), size: 16, colour: 0xFFFFFF)
            text(ctx, file.name.uppercased(), at: CGPoint(x: 24, y: s - 44), size: 26, colour: 0xFFFFFF, bold: true)
            for (k, line) in lines.enumerated() {
                let lap = MapLap.of(line.design)
                text(ctx, String(format: "%@  %.2f km · %.0f m up", line.design.name, lap.length / 1000, lap.course.ascent),
                     at: CGPoint(x: 24, y: s - 74 - Double(k) * 24), size: 16, colour: palette[k % palette.count])
            }
        } else if let title {
            ctx.setFillColor(colour(0x000000, 0.55))
            ctx.fill(CGRect(x: 0, y: 0, width: side, height: 64))
            text(ctx, title.uppercased(), at: CGPoint(x: 20, y: 20), size: 28, colour: 0xFFFFFF, bold: true)
        }
        return ctx.makeImage()
    }

    // MARK: Profiles

    static func drawProfiles(file: MapFile, designs: [RouteDesign]) -> CGImage? {
        let rowH = 300, width = 1600
        let rows = max(designs.count, 1)
        guard let ctx = context(width, rowH * rows) else { return nil }
        ctx.setFillColor(colour(0x0A0618, 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: rowH * rows))
        for (k, d) in designs.enumerated() {
            let lap = MapLap.of(d)
            let top = Double(rowH * (rows - k))         // this row's top, CoreGraphics' y up
            let x0 = 70.0, x1 = Double(width) - 30, yBottom = top - Double(rowH) + 40, yTop = top - 60
            var hs: [Double] = []
            var s = 0.0
            while s <= lap.length { hs.append(lap.road.elevation(line: -1, s: s)); s += 10 }
            let lo = hs.min() ?? 0, hi = max(hs.max() ?? 1, lo + 20)
            func p(_ i: Int) -> CGPoint {
                CGPoint(x: x0 + (x1 - x0) * Double(i) / Double(max(hs.count - 1, 1)), y: yBottom + (yTop - yBottom) * (hs[i] - lo) / (hi - lo))
            }
            // Banners behind the line.
            for seg in lap.segments {
                let a = x0 + (x1 - x0) * seg.start / lap.length, b = x0 + (x1 - x0) * seg.end / lap.length
                ctx.setFillColor(colour(seg.kind == .kom ? 0xFF3030 : 0x30FF60, 0.18))
                ctx.fill(CGRect(x: a, y: yBottom, width: b - a, height: yTop - yBottom))
                text(ctx, (seg.kind == .kom ? "KOM " : "SPRINT ") + seg.name, at: CGPoint(x: a + 4, y: yTop + 4), size: 13, colour: seg.kind == .kom ? 0xFF7070 : 0x70FF90)
            }
            let area = CGMutablePath()
            area.move(to: CGPoint(x: x0, y: yBottom))
            for i in hs.indices { area.addLine(to: p(i)) }
            area.addLine(to: CGPoint(x: x1, y: yBottom))
            area.closeSubpath()
            ctx.addPath(area)
            ctx.setFillColor(colour(0xFF8A3D, 0.35))
            ctx.fillPath()
            ctx.setStrokeColor(colour(0xFFC83C, 1))
            ctx.setLineWidth(2.5)
            ctx.addLines(between: hs.indices.map(p))
            ctx.strokePath()
            let steepest = lap.course.segments.map { abs($0.grade) }.max() ?? 0
            text(ctx, String(format: "%@ · %.2f km lap · %.0f m up · steepest %.1f%% · %.0f–%.0f m", d.name.uppercased(), lap.length / 1000,
                             lap.course.ascent, steepest, lo, hi), at: CGPoint(x: x0, y: top - 30), size: 18, colour: 0xFFFFFF, bold: true)
            var km = 0.0
            while km * 1000 <= lap.length {
                let x = x0 + (x1 - x0) * km * 1000 / lap.length
                text(ctx, "\(Int(km))", at: CGPoint(x: x - 4, y: yBottom - 22), size: 12, colour: 0xAAAAAA)
                km += lap.length > 20_000 ? 5 : 1
            }
        }
        return ctx.makeImage()
    }

    // MARK: Drawing

    static func context(_ w: Int, _ h: Int) -> CGContext? {
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        ctx?.setShouldAntialias(true)
        return ctx
    }

    static func colour(_ rgb: UInt32, _ a: Double) -> CGColor {
        CGColor(red: Double((rgb >> 16) & 0xFF) / 255, green: Double((rgb >> 8) & 0xFF) / 255, blue: Double(rgb & 0xFF) / 255, alpha: a)
    }

    static func text(_ ctx: CGContext, _ s: String, at p: CGPoint, size: Double, colour c: UInt32, bold: Bool = false) {
        let font = CTFontCreateWithName((bold ? "Menlo-Bold" : "Menlo-Regular") as CFString, size, nil)
        let attrs: [NSAttributedString.Key: Any] = [NSAttributedString.Key(kCTFontAttributeName as String): font,
                                                     NSAttributedString.Key(kCTForegroundColorAttributeName as String): colour(c, 1)]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: attrs))
        ctx.textPosition = p
        CTLineDraw(line, ctx)
    }

    static func save(_ image: CGImage?, to url: URL) throws {
        guard let image, let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw MapWadError("couldn't draw \(url.lastPathComponent)")
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { throw MapWadError("couldn't write \(url.path)") }
    }
}
