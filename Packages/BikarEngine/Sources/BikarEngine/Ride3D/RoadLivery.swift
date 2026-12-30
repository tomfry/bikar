import Foundation
import simd
import BikarCore
import BikarModelKit
import BikarWorld

/// The race's livery along a course (`Base/furniture.json`, `FurnitureBook.Livery`): the pylon at each kilometre or mile,
/// the paint on the road past it and at a climb's foot, and the boards round the outside of a sharp bend. Everything it
/// looks like is its models'; here is only where they go. It throws none of the chunk's dice, so nothing else moves for it.
extension RouteDressing {
    /// Whether the livery's road paint and bend boards suit the road at `s`: not in the grid country or on Mars, nor on a
    /// map that brings a road or a pixel-art look of its own.
    static func wearsLivery(_ w: WorldModel, _ road: Road, _ s: Double) -> Bool {
        let theme = w.design.theme
        guard theme?.pixelArt != true, theme?.road.texture == nil, theme?.road.color == nil, w.roadSlot(line: road.id, s: s) == 0 else { return false }
        let biome = w.dominant(w.biomeWeights(line: road.id, s: s))
        return biome != .grid && biome != .mars
    }

    // MARK: Figures

    /// `text` in the livery's figures (digits and `%`), or a unit of its own (`km`, `mi`), one mesh in `box`: x across it,
    /// y up it. As wide as the box lets it be, and no figure wider than `digit`.
    static func figures(_ text: String, unit: Bool = false, in box: FurnitureBook.Livery.Box, digit: Float = 10, edges: Bool = false) -> MeshData? {
        let names = unit ? [text] : text.map { $0 == "%" ? "percent" : String($0) }
        var glyphs: [(mesh: MeshData, lo: Float, hi: Float)] = []
        for name in names {
            guard let model = ModelLibrary.model("\(Furniture.book.livery?.figures ?? "")-\(name)", exactly: .near) else { return nil }
            var sink = ModelLibrary.Sink()
            model.add(to: &sink, matrix_identity_float4x4)
            let b = model.bounds
            glyphs.append((sink.props, b.lo.x, b.hi.x))
        }
        let gap: Float = 0.22
        let long = glyphs.reduce(-gap) { $0 + $1.hi - $1.lo + gap }
        guard let widest = glyphs.map({ $0.hi - $0.lo }).max(), widest > 0 else { return nil }
        let k = min(box.width / long, digit / widest)
        var out = MeshData(), x = box.middle + long * k / 2 // read from -z, so its first figure is at +x
        for g in glyphs {
            out.append(g.mesh, simd_float4x4(columns: (SIMD4(k, 0, 0, 0), SIMD4(0, box.height, 0, 0), SIMD4(0, 0, 1, 0), SIMD4(x - g.hi * k, box.foot, 0, 1))))
            x -= (g.hi - g.lo + gap) * k
        }
        if !edges { out.uvs = Array(repeating: .zero, count: out.positions.count) }
        return out
    }

    // MARK: The distances

    /// The pylon at each kilometre or mile, its number on its face. False with content from before it.
    static func distancePylon(_ ch: inout Chunk, _ road: Road, _ s: Double, side: Float, _ number: Int, _ units: Units) -> Bool {
        guard let sign = Furniture.book.livery?.distance, ModelLibrary.model(sign.model, exactly: .far) != nil,
              let digits = figures("\(number)", in: sign.number, digit: sign.digit),
              let unit = figures(units == .metric ? "km" : "mi", unit: true, in: sign.unit) else { return false }
        let f = road.frame(s), p = off(f, side, RouteMap.halfWidth + sign.out)
        let t = simd_float4x4.place(SIMD3(p.x, f.p.y, p.z), yaw: yawFacing(-f.d))
        guard furnish(&ch, sign.model, t) else { return false }
        let face = t * simd_float4x4(columns: (SIMD4(1, 0, 0, 0), SIMD4(0, 1, 0, 0), SIMD4(0, 0, 1, 0), SIMD4(0, 0, -sign.face, 1)))
        ch.props.append(digits, face)
        ch.props.append(unit, face)
        if let b = ModelLibrary.model(sign.model, exactly: .near)?.bounds {
            ch.note(.oblong(.race, "banner", SIMD3(p.x, f.p.y - 0.3, p.z), SIMD3(b.hi.x - b.lo.x, b.hi.y + 0.3, b.hi.z - b.lo.z), yaw: yawFacing(f.d)))
        }
        return true
    }

    /// One place the road is painted: from `s` on, `number` (over `unit`) if it has one; `full` in the race's whole stripes, or
    /// a kilometre's short flash.
    struct Mark: Equatable {
        var s: Double
        var number: String?
        var unit: String?
        var full: Bool
    }

    /// Where the road is painted: the whole stripes past the start, before the finish and at each climb's foot (its steepness
    /// beside them), and the other kilometres' (or miles') numbers, none within `apart` of another's paint.
    static func paintMarks(_ w: WorldModel, _ road: Road, units: Units, race: Race?) -> [Mark] {
        guard let livery = Furniture.book.livery, let whole = livery.road, let model = ModelLibrary.model(whole.model, exactly: .near) else { return [] }
        let len = road.line.length, long = Double(model.bounds.hi.z), apart = 45.0, clear = paintClear + 1
        let wraps = w.route.wraps && road.fork == nil && len > 0
        func s(_ d: Double) -> Double {
            let x = (d - road.offset).truncatingRemainder(dividingBy: wraps ? len : .infinity)
            return wraps && x < 0 ? x + len : x
        }
        var out: [Mark] = []
        func add(_ m: Mark) {
            guard m.s >= 0, m.s < len, !out.contains(where: { abs($0.s - m.s) < long + apart }) else { return }
            out.append(m)
        }
        if road.fork == nil {
            add(Mark(s: s((race?.start ?? 0) + clear), full: true))
            add(Mark(s: s((race?.finish ?? 0) - clear - long), full: true))
        }
        for c in climbs(w, road) { add(Mark(s: s(c.start), number: String(format: "%.0f%%", c.avgGrade), full: true)) }
        if road.fork == nil {
            let step = units == .metric ? 1000.0 : 1609.344
            var k = 1
            while Double(k) * step < (wraps ? len : road.course.totalLength) {
                add(Mark(s: s(Double(k) * step), number: "\(k)", unit: units == .metric ? "km" : "mi", full: false))
                k += 1
            }
        }
        return out
    }

    /// Whether the lamps' banners hang at `s`: by the start, the finish, a climb's foot and top, and a real city's dressed streets.
    static func bannersHang(_ w: WorldModel, _ road: Road, _ s: Double, race: Race?) -> Bool {
        guard let reach = Furniture.book.livery?.banners.map(Double.init) else { return true }
        if w.city != nil, road.fork == nil, RoadsideScenes.level != .smooth, let streets = Furniture.book.livery?.streets {
            let every = Double(streets.every), at = (s / every).rounded() * every
            if at > 0, abs(at - s) <= Double(streets.length) / 2 { return true }
        }
        let len = road.line.length, wraps = w.route.wraps && road.fork == nil && len > 0
        let places = (road.fork == nil ? [race?.start ?? 0, race?.finish ?? 0] : []) + climbs(w, road).flatMap { [$0.start, $0.end] }
        return places.contains {
            var d = abs(($0 - road.offset) - s)
            if wraps { d = d.truncatingRemainder(dividingBy: len); d = min(d, len - d) }
            return d <= reach
        }
    }

    /// The livery painted on the road (`Mark`). Only where the whole of it lies on one road's own tarmac: clear of the lines
    /// raced to, and of the mouths where the road gives way.
    static func roadPaint(_ ch: inout Chunk, _ w: WorldModel, _ road: Road, _ mark: Mark) {
        guard let livery = Furniture.book.livery, let sign = mark.full ? livery.road : livery.flash ?? livery.road, let model = ModelLibrary.model(sign.model, exactly: .near) else { return }
        let s0 = mark.s, s1 = s0 + Double(model.bounds.hi.z), marks = RoadJunctions.of(w).marks(road.id)
        guard paintable(w, road, s0, s1, marks) else { return }
        var sink = ModelLibrary.Sink()
        model.add(to: &sink, matrix_identity_float4x4)
        var plan = sink.props
        let stripes = plan.positions.count
        let lay = simd_float4x4(columns: (SIMD4(1, 0, 0, 0), SIMD4(0, 0, 1, 0), SIMD4(0, 1, 0, 0), SIMD4(0, 0, 0, 1)))
        if let number = mark.number, let m = figures(number, in: sign.number, digit: sign.digit, edges: true) { plan.append(m, lay) }
        if let unit = mark.unit, let m = figures(unit, unit: true, in: sign.unit, edges: true) { plan.append(m, lay) }
        let flat = plan.positions
        for i in plan.positions.indices {
            let q = plan.positions[i], s = min(max(s0 + Double(q.z), 0), road.line.length), f = road.frame(s)
            var p = f.p - SIMD3(f.r.x, 0, f.r.y) * q.x
            p.y += q.y + paintLift - marks.drop(s, -q.x / RouteMap.halfWidth)
            plan.positions[i] = p
        }
        // How far from the middle of the road each corner is, where the wheels wear it in their own lines, and a figure's own edges,
        // which scuff first (`WorldShaders.paint`).
        let edges = plan.uvs
        plan.uvs = flat.indices.map { SIMD2(abs(flat[$0].x), $0 >= stripes && $0 < edges.count ? edges[$0].y : 0) }
        plan.normals = []
        ch.paint.append(plan)
    }

    /// How far over the road its paint lies: as its edge lines do.
    static let paintLift: Float = 0.035

    /// How far it keeps from the lines raced to.
    static let paintClear = 45.0

    static func paintable(_ w: WorldModel, _ road: Road, _ s0: Double, _ s1: Double, _ marks: RoadJunctions.Marks) -> Bool {
        let clear = paintClear
        guard s0 > clear, s1 < road.line.length - clear, !marks.noLine.contains(where: { $0.s1 > s0 && $0.s0 < s1 }) else { return false }
        for seg in road.course.raceSegments where seg.kind == .sprint {
            let line = seg.end - road.offset
            if line > s0 - clear, line < s1 + clear { return false }
        }
        return stride(from: s0, through: s1, by: 6).allSatisfy { s in
            let p = road.frame(s).p, made = w.roadSurface(at: SIMD2(p.x, p.z), height: p.y)
            return (made == .tarmac || made == .concrete) && tube(w, road, s) == nil && road.site?.isMall(s) != true && wearsLivery(w, road, s)
        }
    }

    // MARK: Bends

    /// A sharp bend: where along the road it turns, and which way (1 to the right).
    struct Bend: Sendable, Equatable {
        var from: Double
        var to: Double
        var way: Float
    }

    private static let bendCache = LockedBox<[String: [Bend]]>([:])

    /// The bends of a road tighter than the livery's `radius` that turn it by its `turn` or more, in order along it.
    static func bends(_ w: WorldModel, _ road: Road, _ rule: FurnitureBook.Livery.Bends) -> [Bend] {
        let key = "\(w.key)|\(road.id)"
        if let hit = bendCache.withLock({ $0[key] }) { return hit }
        let step = 4.0, half = 6.0, len = road.line.length
        let sharp = Float(2 * half) / rule.radius
        var out: [Bend] = [], run: Bend?, turned: Float = 0
        func close() {
            if let r = run, abs(turned) >= rule.turn * .pi / 180 { out.append(r) }
            run = nil
            turned = 0
        }
        /// Radians it turns between two places, positive to the right.
        func turn(_ a: Double, _ b: Double) -> Float {
            let p = road.line.direction(max(a, 0)), q = road.line.direction(min(b, len))
            return atan2(p.x * q.y - p.y * q.x, simd_dot(p, q))
        }
        for s in stride(from: half, to: max(len - half, half), by: step) {
            let k = turn(s - half, s + half), way: Float = k > 0 ? 1 : -1
            if abs(k) < sharp || (run.map { $0.way != way } ?? false) { close() }
            guard abs(k) >= sharp else { continue }
            if run == nil { run = Bend(from: s, to: s, way: way) }
            run?.to = s
            turned += turn(s - step / 2, s + step / 2)
        }
        close()
        let found = out
        bendCache.withLock {
            if $0.count > 24 { $0 = [:] }
            $0[key] = found
        }
        return found
    }

    /// Where a bend's boards stand: from a little into it, no closer than `every`, spread round it if it's long.
    static func boardPlaces(_ bend: Bend, _ rule: FurnitureBook.Livery.Bends) -> [Double] {
        let from = bend.from + 2, long = max(bend.to - from, 0), every = Double(rule.every)
        let n = min(Int(long / every) + 1, rule.most)
        guard n > 1 else { return [from + long / 2] }
        let gap = min(long / Double(n - 1), every * 1.6)
        return (0..<n).map { from + Double($0) * gap }
    }

    /// Whether any of `f` would stand in one of a real city's buildings or on a landmark's ground.
    private static func inCity(_ w: WorldModel, _ road: Road, _ f: Footprint) -> Bool {
        guard let city = w.city else { return false }
        if ([f.centre] + f.corners).contains(where: { city.buildingsIndex.contains($0) }) { return true }
        return road.site?.placed.contains { pl in
            pl.rects.contains { Footprint(system: .landmark, kind: pl.kind, centre: $0.centre, half: $0.half, yaw: $0.yaw, y0: f.y0, y1: f.y1).overlaps(f) }
        } ?? false
    }

    /// The boards round the outside of the sharp bends on one stretch of a ridden road, each facing the riders coming into it,
    /// where there's room (`place`): behind the race's barriers, clear of junctions, bridges and whatever else stands there.
    static func bendBoards(_ ch: inout Chunk, _ w: WorldModel, _ road: Road, _ a: Double, _ b: Double) {
        guard road.id < 1000, b - a > 8, let rule = Furniture.book.livery?.bends else { return }
        let near = bends(w, road, rule).filter { $0.to >= a && $0.from < b }
        guard !near.isEmpty else { return }
        let zones = RaceZones.of(w), junctions = RoadJunctions.of(w).marks(road.id), galleries = Galleries(w, road, a, b)
        for bend in near {
            let ref = bend.way > 0 ? rule.right : rule.left, side = -bend.way
            guard let bounds = ModelLibrary.model(ref, exactly: .near)?.bounds, ModelLibrary.model(ref, exactly: .far) != nil else { continue }
            let size = SIMD3(bounds.hi.x - bounds.lo.x, bounds.hi.y, Float(0.2))
            for mark in boardPlaces(bend, rule) where mark >= a && mark < b {
                // (What the next stretch has built past the end of this one isn't known here.)
                let s = min(max(mark, a + 2), b - 2), f = road.frame(s), p2 = SIMD2(f.p.x, f.p.z)
                guard junctions.kerbside(side, s - 1.5, s + 1.5), tube(w, road, s) == nil, span(w, road, s) == nil, galleries.side(s) == nil,
                      !w.onDeck(p2, within: 8), road.site?.onBridge(s) != true, wearsLivery(w, road, s) else { continue }
                // Turned to where the riders are as it comes to matter.
                let eye = road.line.position(max(s - 28, 0))
                for out: Float in [0, 1.3, 2.6] {
                    let band = zones.reach(road: road.id, s0: s - 1, s1: s + 1, side: side)
                    let at = off(f, side, max(RouteMap.halfWidth + rule.out, band + size.x / 2 + 0.2) + out)
                    // (No further off than the trees begin; and where the race's crowd stands that deep, nobody would see it.)
                    guard simd_distance(SIMD2(at.x, at.z), p2) < RouteMap.halfWidth + 4, clear(w, road, s, at, size.x / 2) else { continue }
                    let ground = groundY(w, at), look = simd_normalize(eye - SIMD2(at.x, at.z) - f.d * 1e-3)
                    // Never down a bank out of sight, nor up on one over their heads.
                    guard ground > f.p.y - 0.9, ground < f.p.y + 2.2 else { continue }
                    let stand = SIMD3(at.x, ground, at.z), spot = Footprint.oblong(.street, "sign", stand - SIMD3(0, 0.25, 0), size + SIMD3(0, 0.25, 0), yaw: yawFacing(look))
                    guard !inCity(w, road, spot) else { continue }
                    let built = place(&ch, w, zones) { c in
                        furnish(&c, ref, .place(stand, yaw: yawFacing(look)))
                        c.note(spot)
                    }
                    if built { break }
                }
            }
        }
    }
}
