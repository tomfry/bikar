import Foundation
import simd
import BikarCore
import BikarModelKit

/// How a made-up town's block meets its street and what its walls wear, for `RouteDressing.building`: rows of windows that
/// stop at the ground along each few metres of wall, a ground floor on its front, a tower's facade and shape. The walls
/// are the city's (`CityBuild.walls`), and the looks the map's building kit's (`city-kit.json`): its style `town` for the
/// blocks and the styles whose names start `tower` for what's `town.tower` metres tall or more, with the `town.*`
/// numbers. On a map without a kit, or a town of lit edges, the walls have the world's sash windows down to the ground.
/// What it picks, it picks by where the block stands, never from the roadside's dice.
struct TownBlock {
    typealias Build = Landmarks.CityBuild

    /// The map's kit, where the town wears one.
    var kit: CityLook?
    /// (None for one built on its own, on level ground.)
    var ground: Build.DrawnGround?
    /// The lowest and highest ground round its walls, as it's drawn.
    var low: Float
    var high: Float
    var hash: UInt32
    /// The height of the pavement its front stands by, along the front.
    var pavement: ((SIMD2<Float>) -> Float)?
    /// It fronts a street people walk along (a shop front for some, `town.shops`), and one where every block has shops.
    var street = false
    var heart = false
    /// Its zone's shops (the kit's `zones`), and the number of the one at a spot; without a zone it has the style's, by chance.
    var zone: CityKit.Zone?
    var slot: (@Sendable (SIMD2<Float>, Int) -> Int?)?
    /// Whether a wall at its side looks onto another street, close by: its shops go on round the corner.
    var corner: ((SIMD2<Float>, SIMD2<Float>) -> Bool)?

    /// The kit of the world's map, if it has a style for a town's blocks.
    static func kit(_ w: WorldModel) -> CityLook? {
        guard let kit = MapKits.city(w.design.dataFile), kit.kit.styles.contains(where: { $0.name == "town" }) else { return nil }
        return kit
    }

    /// A block's walls as they came out: its top's half depth and half width (a tower's may be set in), whether a mast
    /// stands on it, and where a sign goes on its shop front.
    struct Made {
        var half: SIMD2<Float>
        var mast = true
        /// The kit's front its walls wear, if its style has any: its roof's edge is the front's.
        var front: CityKit.Front?
        var colour = SIMD3<Float>.one
        var sign: Sign?
        /// Which neon sign, where the shop under it says.
        var neon: Int?
    }

    /// A sign on a fascia: its middle along the front (in the block's frame), its foot's height in the world, and its size.
    struct Sign: Equatable {
        var z: Float
        var y: Float
        var width: Float
        var height: Float
    }

    /// A share between 0 and 1, by where the block stands: `k` tells one use of it from another.
    func share(_ k: Int32) -> Float { Float(Noise.hash(Int32(bitPattern: hash), k, 2411) & 0xFFFF) / 65536 }

    /// Its corners, the block to the left of each wall, set in by `inset`.
    static func ring(_ base: SIMD3<Float>, _ half: SIMD2<Float>, yaw: Float, inset: Float = 0) -> [SIMD2<Float>] {
        let cs = cos(yaw), sn = sin(yaw), h = half - inset
        func corner(_ x: Float, _ z: Float) -> SIMD2<Float> { SIMD2(base.x + x * cs + z * sn, base.z - x * sn + z * cs) }
        return [corner(-h.x, -h.y), corner(h.x, -h.y), corner(h.x, h.y), corner(-h.x, h.y)]
    }

    /// Builds its walls into the chunk, `dice` the bay and storey its windows start from (0–15 each).
    func walls(_ ch: inout RouteDressing.Chunk, base: SIMD3<Float>, width: Float, depth: Float, height: Float, yaw: Float, tint: SIMD3<Float>,
               facing side: Float, pitched: Bool = false, dice: (Int, Int)) -> Made {
        let half = SIMD2(depth, width) / 2, top = base.y + height
        var made = Made(half: half)
        let ring = Self.ring(base, half, yaw: yaw)
        // Its front faces its street: the way −x of its frame on the street's right, +x on its left.
        let front = SIMD2(-side * cos(yaw), side * sin(yaw))
        func isFront(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Bool {
            let d = b - a, l = simd_length(d)
            return l > 0.01 && simd_dot(SIMD2(d.y, -d.x), front) > 0.9 * l
        }
        // Its style: a tower's own colours and facade, or the block's colour in sash windows.
        let tower = kit.map { top - high >= $0.n("town.tower", 60) } ?? false
        let styles = kit?.kit.styles.filter { tower ? $0.name.hasPrefix("tower") : $0.name == "town" } ?? []
        let style = styles.isEmpty ? nil : styles[Int(share(1) * Float(styles.count))]
        let colour = tower ? style.map { $0.colors[Int(share(2) * Float($0.colors.count))] } ?? tint : tint
        // The front it wears: which windows on which storey, and what stands out from them (the kit's `fronts`).
        let fronts = tower ? [] : style?.fronts.compactMap { kit?.kit.fronts[$0] } ?? []
        let own = fronts.isEmpty ? nil : fronts[Int(share(8) * Float(fronts.count))]
        (made.front, made.colour) = (own, colour)
        let facade = kit?.facade(own?.facade ?? style?.facade)
        let shops = !tower && street && (zone.map { Double(share(3)) < $0.share } ?? (heart || share(3) < (kit?.n("town.shops") ?? 0)))
        let sheet = shops ? zone?.ground ?? style?.ground.first : style?.ground.last
        var front0 = kit?.facade(sheet)
        if shops, let zone, let kit {
            let only = kit.kit.bays(zone), slot = slot
            front0?.only = only
            front0?.pick = { unit in slot?(unit.at, only.count).flatMap { only.pick($0 + unit.on) } }
        }
        let floor = front0.map { Build.GroundFloor(look: $0, height: $0.storey) { isFront($0, $1) || (shops && corner?($0, $1) == true) } }
        // The ground each few metres of wall stands on; its front no lower than the pavement.
        let level = high - low < 0.5
        func sill(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float {
            let drawn = level ? high : ground?.along(a, b).high ?? high
            guard let pavement, isFront(a, b) else { return drawn }
            return max(drawn, pavement(a), pavement(b))
        }
        let paved = pavement.map { p in ring.map(p).max() ?? high } ?? high
        let foot = max(high, min(paved, high + 1), base.y) + (floor?.height ?? 0)
        let h = UInt32(dice.0 & 15) | UInt32(dice.1 & 15) << 4 | hash << 8

        // The walls are the city's builder's, in the chunk's own meshes (moved into its kit and back, not copied).
        var out = Landmarks.Kit()
        swap(&out.props, &ch.props); swap(&out.windows, &ch.windows); swap(&out.textured, &ch.textured)
        defer { swap(&out.props, &ch.props); swap(&out.windows, &ch.windows); swap(&out.textured, &ch.textured) }
        func storeys(_ ring: [SIMD2<Float>], from y0: Float, to y1: Float, storey: Float, sill: @escaping (SIMD2<Float>, SIMD2<Float>) -> Float,
                     floor: Build.GroundFloor?) -> [Build.Laid] {
            Build.walls(&out, ring, y0: y0, y1: y1, windows: true, tint: colour, hash: h, bay: facade?.bay ?? 2.2, storey: storey, sill: sill, facade: facade, floor: floor,
                        divide: own.map { own in { a, b in
                var s = Build.Section(a, b, hash: hash)
                (s.front, s.facade) = (own, facade)
                // (A block behind the street, and on Smooth a wall round the corner, takes the sheet as it comes, in one piece.)
                let along = isFront(a, b), light = RoadsideScenes.level == .smooth
                if !along || light { s.front?.every = 0 }
                if !street || (light && !along) { s.facade?.kinds = [] }
                return [s]
            } })
        }

        let nominal = own?.storey.map { Float($0) } ?? facade?.storey ?? 3
        if tower, let kit {
            made.mast = share(4) < kit.n("town.mast", 1)
            // One of three shapes, all within its plot: a plain slab, a slimmer tower on a podium, or a top set in.
            let shape = Int(share(5) * 3), across = min(width, depth)
            if shape > 0 {
                let inset = min(kit.n(shape == 1 ? "town.podium" : "town.step"), across * 0.14)
                // The upper storeys run whole from the roof down to the setback; the parapet round it is under them.
                let upper = shape == 1 ? ((top - foot) / nominal - 3 - (share(6) * 3).rounded(.down)).rounded(.down) : ((top - foot) * 0.18 / nominal).rounded()
                if inset > 0.5, upper >= 2, top - upper * nominal > foot + 2 * nominal {
                    let setback = top - upper * nominal, eaves = setback - 0.6
                    _ = storeys(ring, from: base.y, to: eaves, storey: Build.fit(nominal, from: eaves, down: foot), sill: sill, floor: floor)
                    Build.band(&out, ring, y0: eaves, y1: setback, out: 0.2, kit.c("town.parapet"))
                    out.props.cap(ring, y: setback, kit.c("town.roof"))
                    _ = storeys(Self.ring(base, half, yaw: yaw, inset: inset), from: setback, to: top, storey: nominal, sill: { _, _ in setback }, floor: nil)
                    made.half = half - inset
                    return made
                }
            }
        }
        let storey = Build.fit(nominal, from: top, down: foot)
        let laid = storeys(ring, from: base.y, to: top, storey: storey, sill: sill, floor: floor)
        ch.fronts += out.fronts
        // (No balcony over the middle of its shops, where a sign hangs.)
        let k = ring.indices.first { isFront(ring[$0], ring[($0 + 1) % 4]) } ?? 0, a = ring[k], b = ring[(k + 1) % 4]
        // (Over the bay nearest its middle that isn't a corner's: a shop has one name on both its sides.)
        let units = floor.map { max(Int(Landmarks.facadeBays(simd_distance(a, b), spacing: $0.look.bay)), 1) } ?? 1
        let free = (0..<units).filter { q in !((q == 0 && floor?.on(ring[(k + 3) % 4], a) == true) || (q == units - 1 && floor?.on(b, ring[(k + 2) % 4]) == true)) }
        // (In a zone, over one of its shops that lights a sign, if any does.)
        func neon(_ q: Int) -> Int? {
            let p = a + (b - a) * ((Float(q) + 0.5) / Float(units))
            return out.fronts.first { simd_distance($0.middle, p) < 0.5 }?.shop.neon
        }
        let signed = zone == nil ? free : free.filter { neon($0) != nil }
        let middle = signed.min { abs($0 - units / 2) < abs($1 - units / 2) }, t = (Float(middle ?? 0) + 0.5) / Float(units)
        let sign: (SIMD2<Float>, Float)? = shops && middle != nil ? (a + (b - a) * t, 3.2) : nil
        if let kit, let own, street, RoadsideScenes.level != .smooth {
            for l in laid where isFront(l.section.a, l.section.b) { Self.dress(&ch, kit, own, l, top: top, colour: colour, pitched: pitched, sign: sign) }
        }

        // A sign, on the fascia of its middle bay; over it, where the front's own picture has the shop's name there.
        made.neon = zone == nil ? nil : middle.flatMap(neon)
        if shops, let kit, let floor {
            let rows = Build.rows(a, b, y0: base.y, y1: top, bays: Float(units), storey: storey, floor: floor.height, units: Float(units), sill: sill)
            // Its lit windows' light on the road, each bay in its own colour.
            if let name = sheet, let f = kit.kit.facades[name] {
                for (unit, one) in out.fronts.enumerated() {
                    guard let (light, bright) = CityFacades.light(f, bay: one.bay) else { continue }
                    // (The coloured ones; of the plain warm ones, every third.)
                    let c = Atmosphere.lin(light, Float(bright) * 1.7), coloured = c.min() < c.max() * 0.45
                    guard coloured || unit % 3 == 0 else { continue }
                    let p = one.middle
                    ch.smears.append(NightSmear(at: SIMD3(p.x, high + 1.8, p.y), colour: c, half: floor.look.bay * 0.2, pull: coloured ? 0.85 : 1))
                }
            }
            if middle != nil, let r = rows.first(where: { $0.t0 < t && t < $0.t1 }) {
                let eaves = r.y < top - 0.05 ? r.y : top
                if eaves - r.ground > floor.height * 0.6 {
                    let head = min(eaves, r.ground + floor.height * 1.3), tall = head - r.ground
                    let hi = head - tall * kit.n("town.fascia.top"), lo = head - tall * kit.n("town.fascia.foot")
                    let w = min(kit.n("town.sign.width"), simd_distance(a, b) / Float(units) * 0.85, (hi - lo) * 4), p = a + (b - a) * t
                    if w > 0.5 {
                        made.sign = Sign(z: simd_dot(p - SIMD2(base.x, base.z), SIMD2(sin(yaw), cos(yaw))), y: floor.look.pictured ? head + 0.12 : (lo + hi) / 2 - w / 8, width: w, height: w / 4)
                    }
                }
            }
        }
        return made
    }

    /// What stands out from a front along the road: the course over its shops, a balcony at each window of its stacks, and
    /// its cornice with the crown on it.
    private static func dress(_ ch: inout RouteDressing.Chunk, _ kit: CityLook, _ front: CityKit.Front, _ l: Build.Laid, top: Float, colour: SIMD3<Float>, pitched: Bool, sign: (at: SIMD2<Float>, half: Float)?) {
        let s = l.section, width = simd_distance(s.a, s.b), d = (s.b - s.a) / width, yaw = yawFacing(SIMD2(d.y, -d.x))
        func put(_ slot: String, _ x: Float, _ y: Float, wide: Float) {
            guard let ref = front.parts[slot].flatMap({ kit.parts[$0] }), let library = kit.library else { return }
            let p = s.a + d * x
            ch.village.put(LandmarkModels.ref(ref, library: library), .place(SIMD3(p.x, y, p.y), yaw: yaw, scale: SIMD3(wide, 1, 1)),
                           tints: ["paint": colour, "accent": front.accent ?? colour])
        }
        if l.floored { put("course", width / 2, l.foot, wide: width) }
        if !pitched {
            put("cornice", width / 2, top, wide: width)
            put("crown", width / 2, top, wide: min(front.crownWidth.map { Float($0) } ?? width, width))
        }
        guard l.floored, l.storeys > 1 else { return }
        let bay = width / Float(l.bays)
        for n in 0..<l.bays where s.between(n, of: l.bays) {
            let x = (Float(n) + 0.5) * bay, signed = sign.map { abs(simd_dot($0.at - s.a, d) - x) < $0.half + bay / 2 } ?? false
            for k in (signed ? 1 : 0)..<(l.storeys - 1) { put("balcony", x, l.foot + Float(k) * l.storey, wide: bay) }
        }
    }

    /// What stands on its flat roof, a step behind the edge along its street (its front's `top`): whether anything does.
    func roof(_ ch: inout RouteDressing.Chunk, _ made: Made, base: SIMD3<Float>, height: Float, yaw: Float, facing side: Float) -> Bool {
        guard street, RoadsideScenes.level != .smooth, let kit, let front = made.front, let library = kit.library,
              let ref = front.parts["top"].flatMap({ kit.parts[$0] }).map({ LandmarkModels.ref($0, library: library) }), let m = ModelLibrary.model(ref) else { return false }
        let size = m.bounds.hi - m.bounds.lo
        guard size.x + 1.5 < made.half.y * 2, size.z + 2 < made.half.x * 2 else { return false }
        let out = SIMD2(-side * cos(yaw), side * sin(yaw)), p = SIMD2(base.x, base.z) + out * (made.half.x - 0.9 + m.bounds.lo.z)
        ch.village.put(ref, .place(SIMD3(p.x, base.y + height + 0.55, p.y), yaw: yawFacing(out)), tints: ["paint": made.colour, "accent": front.accent ?? made.colour])
        return true
    }

    /// The dark board a sign's letters stand on, `deep` metres proud of the front.
    func board(_ ch: inout RouteDressing.Chunk, _ sign: Sign, base: SIMD3<Float>, front x: Float, side: Float, yaw: Float, deep: Float) {
        guard let kit else { return }
        let half = SIMD2(deep / 2, sign.width / 2 + 0.05), y0 = sign.y - 0.04, y1 = sign.y + sign.height + 0.04, colour = kit.c("town.sign")
        let cs = cos(yaw), sn = sin(yaw), mx = x - side * deep / 2
        let ring = Self.ring(base + SIMD3(mx * cs + sign.z * sn, 0, -mx * sn + sign.z * cs), half, yaw: yaw)
        var out = Landmarks.Kit()
        Build.walls(&out, ring, y0: y0, y1: y1, windows: false, tint: colour, hash: 0)
        out.props.cap(ring, y: y1, colour)
        out.props.cap(ring, y: y0, colour, down: true)
        ch.props.append(out.props)
    }
}
