import BikarCore
import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers
import simd

/// The drawn map (AGENTS.md, "chart.json: the drawn map"): a picture of the map's box from OpenStreetMap's data, north
/// up, flat (the card shades it for the hills): the sea and the land, its land use, water, woods, the buildings near the
/// routes, the roads and railways, and the routes themselves; with chart.json naming it and its villages.
enum OSMChart {
    struct Drawn: Sendable {
        var png: Data
        var json: Data
        var side: Int
    }

    static func colour(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: a)
    }

    static func areaColour(_ k: OSMWorld.AreaKind) -> UInt32 {
        switch k {
        case .wood: 0xA9C99A
        case .scrub, .heath: 0xCFDDB0
        case .park, .grass, .meadow, .allotments, .cemetery: 0xC8E2AE
        case .farmland, .orchard, .vineyard: 0xE9EBD2
        case .residential: 0xE6E0D8
        case .commercial: 0xEAD9D6
        case .industrial: 0xE0D8E2
        case .water: 0x9FCBE2
        case .wetland: 0xBFDCD6
        case .beach: 0xF2E7C2
        case .rock: 0xDAD6CE
        case .glacier: 0xF4F8FB
        }
    }

    static func order(_ k: OSMWorld.AreaKind) -> Int {
        switch k {
        case .farmland, .orchard, .vineyard: 0
        case .meadow, .grass, .heath, .scrub, .allotments: 1
        case .residential, .commercial, .industrial: 2
        case .park, .cemetery: 3
        case .wood: 4
        case .wetland, .beach, .rock, .glacier: 5
        case .water: 6
        }
    }

    /// The picture's side: 2,048 px for a box up to 10 km across, 4,096 beyond.
    static func side(_ box: MapFile.Box) -> Int { box.size <= 10_000 ? 2048 : 4096 }

    static func draw(_ w: OSMWorld, box: MapFile.Box, coasts: [[P2]], lakes: [MapFile.Lake], routes: [[P2]],
                     title: String, places: [(name: String, kind: String, at: P2)]) -> Drawn? {
        let side = side(box)
        guard let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let k = Double(side) / box.size
        // y down (north up): the map's metres straight onto the picture.
        ctx.saveGState()
        ctx.translateBy(x: 0, y: CGFloat(side))
        ctx.scaleBy(x: 1, y: -1)
        func pt(_ p: P2) -> CGPoint { CGPoint(x: (p.x - box.origin.x) * k, y: (p.y - box.origin.y) * k) }
        func path(_ rings: [[P2]]) -> CGPath {
            let p = CGMutablePath()
            for r in rings where r.count >= 3 { p.addLines(between: r.map(pt)); p.closeSubpath() }
            return p
        }
        func line(_ pts: [P2]) -> CGPath {
            let p = CGMutablePath()
            p.addLines(between: pts.map(pt))
            return p
        }
        ctx.setLineJoin(.round)
        ctx.setLineCap(.round)
        let land: UInt32 = 0xEEEBDF
        if coasts.isEmpty {
            ctx.setFillColor(colour(land))
            ctx.fill(CGRect(x: 0, y: 0, width: side, height: side))
        } else {
            ctx.setFillColor(colour(0xA6CFE2))
            ctx.fill(CGRect(x: 0, y: 0, width: side, height: side))
            ctx.addPath(path(coasts))
            ctx.setFillColor(colour(land))
            ctx.fillPath()
        }
        // Land use, quiet colours first.
        for a in w.areas.sorted(by: { order($0.kind) < order($1.kind) }) {
            ctx.addPath(path(a.outers + a.holes))
            ctx.setFillColor(colour(areaColour(a.kind)))
            ctx.fillPath(using: .evenOdd)
        }
        // Lakes as the map has them (kept off the road), over OpenStreetMap's own water.
        if !lakes.isEmpty {
            ctx.addPath(path(lakes.map(\.points)))
            ctx.setFillColor(colour(0x9FCBE2))
            ctx.fillPath()
        }
        // Rivers and streams.
        for r in w.waterways {
            let width: Double = switch r.kind { case "river": 14; case "canal": 9; default: 3 }
            ctx.addPath(line(r.pts))
            ctx.setStrokeColor(colour(0x8FC0DA))
            ctx.setLineWidth(max(width * k, r.kind == "stream" ? 0.8 : 1.5))
            ctx.strokePath()
        }
        // Buildings.
        let houses = path(w.buildings.map(\.ring))
        ctx.addPath(houses)
        ctx.setFillColor(colour(0xCDBDAE))
        ctx.fillPath()
        if k > 0.25 {
            ctx.addPath(houses)
            ctx.setStrokeColor(colour(0xB0A090))
            ctx.setLineWidth(0.6)
            ctx.strokePath()
        }
        // Roads: the near ones (every kind) and the main ones over the whole box, each way once.
        var seen = Set<Int64>()
        let roads = (w.highways + w.mainRoads).filter { seen.insert($0.id).inserted }
        func roadStyle(_ kind: String) -> (width: Double, fill: UInt32, casing: UInt32?, minPx: Double, rank: Int, dash: Bool)? {
            switch kind {
            case "motorway", "motorway_link": (16, 0xE892A2, 0xC06070, 2.6, 9, false)
            case "trunk", "trunk_link": (14, 0xF9B29C, 0xC07860, 2.4, 8, false)
            case "primary", "primary_link": (12, 0xFCD6A4, 0xB89060, 2.2, 7, false)
            case "secondary", "secondary_link": (10, 0xF7FABF, 0xA8A870, 2, 6, false)
            case "tertiary", "tertiary_link": (9, 0xFFFFFF, 0xA8A8A8, 1.8, 5, false)
            case "unclassified", "residential", "living_street", "road", "busway": (7, 0xFFFFFF, 0xB8B4AE, 1.4, 4, false)
            case "pedestrian": (6, 0xEDEDED, 0xB8B4AE, 1.2, 3, false)
            case "service": (4, 0xFFFFFF, 0xC0BCB6, 0.9, 2, false)
            case "track": (3, 0xA88A5A, nil, 0.9, 1, true)
            case "cycleway": (2.5, 0x5A7AE0, nil, 0.8, 1, true)
            case "footway", "path", "bridleway", "steps": (2, 0xC07A6A, nil, 0.7, 0, true)
            default: nil
            }
        }
        let styled = roads.compactMap { r in roadStyle(r.kind).map { (r, $0) } }.sorted { $0.1.rank < $1.1.rank }
        for (r, s) in styled where s.casing != nil {
            ctx.addPath(line(r.pts))
            ctx.setStrokeColor(colour(s.casing!))
            ctx.setLineWidth(max(s.width * k, s.minPx) + 1.4)
            ctx.strokePath()
        }
        for (r, s) in styled {
            ctx.addPath(line(r.pts))
            ctx.setStrokeColor(colour(s.fill))
            ctx.setLineWidth(max(s.width * k, s.minPx))
            if s.dash { ctx.setLineDash(phase: 0, lengths: [CGFloat(max(4, 6 * k)), CGFloat(max(3, 4 * k))]) }
            ctx.strokePath()
            ctx.setLineDash(phase: 0, lengths: [])
        }
        // Railways.
        for r in w.railways {
            ctx.addPath(line(r.pts))
            ctx.setStrokeColor(colour(0x8A8A8A))
            ctx.setLineWidth(max(3 * k, 2))
            ctx.strokePath()
            ctx.addPath(line(r.pts))
            ctx.setStrokeColor(colour(0xFFFFFF))
            ctx.setLineWidth(max(1.6 * k, 1))
            ctx.setLineDash(phase: 0, lengths: [CGFloat(max(6, 10 * k)), CGFloat(max(6, 10 * k))])
            ctx.strokePath()
            ctx.setLineDash(phase: 0, lengths: [])
        }
        // The routes, over everything.
        for r in routes where r.count >= 2 {
            let p = CGMutablePath()
            p.addLines(between: r.map(pt))
            p.closeSubpath()
            ctx.addPath(p)
            ctx.setStrokeColor(colour(0xFFFFFF, 0.9))
            ctx.setLineWidth(max(10 * k, 3) + 3)
            ctx.strokePath()
            ctx.addPath(p)
            ctx.setStrokeColor(colour(0xE8502A))
            ctx.setLineWidth(max(10 * k, 3))
            ctx.strokePath()
        }
        ctx.restoreGState()
        // The places' names, in the picture itself (the map table names a map file's villages from nowhere else).
        let scale = Double(side) / 2048
        for p in places {
            let size: Double = switch p.kind {
            case "city": 34
            case "town": 28
            case "suburb", "village": 22
            default: 17
            }
            let font = CTFontCreateWithName("Avenir Next Demi Bold" as CFString, CGFloat(size * scale), nil)
            let x = (p.at.x - box.origin.x) * k, y = Double(side) - (p.at.y - box.origin.y) * k
            guard x > 0, y > 0, x < Double(side), y < Double(side) else { continue }
            for (stroke, ink) in [(CGFloat(5), colour(0xFFFFFF, 0.85)), (CGFloat(0), colour(0x2A3240))] {
                var attrs: [CFString: Any] = [kCTFontAttributeName: font, kCTForegroundColorAttributeName: ink]
                if stroke > 0 { attrs[kCTStrokeWidthAttributeName] = stroke; attrs[kCTStrokeColorAttributeName] = ink }
                let line = CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, p.name as CFString, attrs as CFDictionary))
                let w = CTLineGetTypographicBounds(line, nil, nil, nil)
                ctx.textPosition = CGPoint(x: x - w / 2, y: y - size * scale * 0.35)
                CTLineDraw(line, ctx)
            }
        }
        guard let image = ctx.makeImage() else { return nil }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out as CFMutableData, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }

        // chart.json: the name over it (the places are named in the picture).
        var t = title.uppercased()
        if t.count > 24 { t = String(t.prefix(24)).trimmingCharacters(in: .whitespaces) }
        if OSMNames.label(t, max: 24) == nil { t = "MAP" }
        let card: JSONLike = ["shade": .b(true)]
        let fields: [(String, JSONLike)] = [("title", .s(OSMNames.label(t, max: 24) ?? "MAP")), ("subtitle", .s("{route}")),
                                            ("picture", .s("chart.png")), ("card", card)]
        let json = JSONLike.o(fields).text + "\n"
        return Drawn(png: out as Data, json: Data(json.utf8), side: side)
    }
}
