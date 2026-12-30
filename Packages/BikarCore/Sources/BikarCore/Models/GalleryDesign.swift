import Foundation
import simd

/// How one kind of avalanche gallery is built (verges.json's `galleries.designs`; AGENTS.md, "structures.json"): its
/// columns and the beam they carry, its ceiling and ribs, what's painted on its wall and what lights it, its portal and
/// its name over the road. The road picks one for each gallery by where it stands, among those that suit the height.
/// Everything has a plain default, so a design says only what makes it itself.
///
/// Across the road, measures run from the wall against the hill to the columns on the open side; up, from the road.
public struct GalleryDesign: Sendable, Equatable {
    /// A band painted along the wall, between two heights (metres over the road).
    public struct Band: Sendable, Equatable {
        public var from: Float
        public var to: Float
        public var colour: SIMD3<Float>
    }

    /// The columns: `rows` from the kerb wall's top (0) to the beam (1), each `[how far up, metres across the road, metres
    /// along it]`; `lean`, how far their feet stand out beyond their heads; `chamfer`, how much is cut off their corners
    /// (metres); `shade`, how light they are against the concrete; `buttress`, how far out a foot under each runs down the
    /// slope (0: none).
    public struct Column: Sendable, Equatable {
        public var rows: [SIMD3<Float>] = [SIMD3(0, 0.6, 0.6), SIMD3(1, 0.6, 0.6)]
        public var lean: Float = 0
        public var chamfer: Float = 0
        public var shade: Float = 0.9
        public var buttress: Float = 0
        /// How wide its head is along the road: what the beam's openings run between.
        public var head: Float { rows.last?.z ?? 0.6 }
    }

    /// Ribs across the ceiling, `every` so many metres, `deep` under it and `wide` along the road, coming down by `drop` at
    /// their two ends from `reach` metres out; `post`, how far one stands out of the wall down to the walkway (0: none).
    public struct Ribs: Sendable, Equatable {
        public var every: Int
        public var deep: Float
        public var wide: Float
        public var drop: Float = 0
        public var reach: Float = 1
        public var post: Float = 0
        public var shade: Float = 1
    }

    /// The lamps: `long` metres of light every `every`, `wide` across, `out` metres from the road's middle towards the wall,
    /// hung `under` the ceiling, in a housing of its own colour if it has one; `pool`, how wide a pool each lays on the road
    /// at night (its radius), and `light` how strong.
    public struct Lamps: Sendable, Equatable {
        public var every: Int
        public var long: Float
        public var wide: Float
        public var out: Float
        public var under: Float = 0.1
        public var colour: SIMD3<Float>
        public var strength: Float = 0.8
        public var halo: Float = 0
        public var pool: Float = 7.5
        public var light: Float = 0.07
        public var housing: SIMD3<Float>?
    }

    /// A slim line of light: along the wall at `height`, and round the portal's mouth where `portal` says.
    public struct Line: Sendable, Equatable {
        public var colour: SIMD3<Float>
        public var strength: Float
        public var width: Float
        public var height: Float
        public var portal = false
    }

    /// The portal: how far it stands out in front of the gallery (`proud`), how much its mouth opens outwards (`splay`),
    /// how far it rises over the roof (`crown`) and stands out beyond the columns (`jamb`), how much lighter or darker it is
    /// (`shade`), and, for a ring of cut stones round its mouth, how deep they are (`stones`, 0: none).
    public struct Portal: Sendable, Equatable {
        public var proud: Float = 0.5
        public var splay: Float = 0.4
        public var crown: Float = 1.7
        public var jamb: Float = 0.8
        public var shade: Float = 1
        public var stones: Float = 0
        public var colour: SIMD3<Float>?
        /// Whether the wing wall beside it steps up the slope a length at a time (or runs up it), and how thick its top is.
        public var steps = true
        public var cope: Float = 0.5
        /// Whether the gallery's bands are painted along its wing wall too.
        public var bands = false
        /// Built in courses of cut blocks this high (0: cast in one), here and along its wing wall.
        public var blocks: Float = 0
        /// A moulding on brackets this deep under its top; buttresses this wide either side of its mouth; its middle stepped up
        /// over the name by so much; and turf (or snow) from the slope hanging over its shoulders and its wing wall. 0: none.
        public var cornice: Float = 0
        public var buttress: Float = 0
        public var raised: Float = 0
        public var turf = false
    }

    /// The gallery's name over its mouth: a board this wide and high (metres), its colours (`0xRRGGBB`).
    public struct Board: Sendable, Equatable {
        public var width: Float
        public var height: Float
        public var fill: UInt32
        public var text: UInt32
    }

    /// Icicles along the open side's edge: about how far apart, how long, their colour.
    public struct Icicles: Sendable, Equatable {
        public var every: Float
        public var length: ClosedRange<Float>
        public var colour: SIMD3<Float>
    }

    /// A cable tray along the wall.
    public struct Tray: Sendable, Equatable {
        public var height: Float
        public var colour: SIMD3<Float>
    }

    /// Reflectors along the kerbs, every so many metres: their colours on the wall's side and the open one.
    public struct Studs: Sendable, Equatable {
        public var every: Int
        public var wall: SIMD3<Float>
        public var open: SIMD3<Float>
    }

    /// A model set against the wall every so often, its origin on the walkway at the wall's face, its front to the road.
    public struct Niche: Sendable, Equatable {
        public var model: String
        public var every: Int
    }

    public var name: String
    /// Only above the snow line (true), only below it (false), or either.
    public var snowy: Bool?
    /// Its own colour and building materials, where they aren't the book's.
    public var concrete: SIMD3<Float>?
    public var material: String?
    public var top: String?
    /// What its columns, beam and portal are built of, where that isn't the wall's.
    public var frame: String?
    /// How far apart the columns are (metres, even).
    public var bay = 8
    /// The beam over them: how deep, how thick, and how much lower it comes at a column, from how far away along it; or as
    /// an arch from column to column.
    public var beam: Float = 0.55
    public var thick: Float = 0.5
    public var drop: Float = 0
    public var reach: Float = 1
    public var arched = false
    /// The kerb wall's height under the columns.
    public var sill: Float = 0.55
    public var column = Column()
    /// The ceiling from the wall (0) to the beam (1): `[how far across, metres under the roof]`.
    public var ceiling: [SIMD2<Float>] = [SIMD2(0, 0), SIMD2(1, 0)]
    public var ribs: Ribs?
    public var bands: [Band] = []
    public var lamps = Lamps(every: 16, long: 1.2, wide: 0.3, out: 3.8, colour: SIMD3(1, 0.57, 0.19))
    /// Every so many metres one of them lights the road and the riders at night.
    public var lights = 16
    public var line: Line?
    public var portal = Portal()
    public var board: Board?
    public var icicles: Icicles?
    public var niche: Niche?
    /// The parapet along the roof's open edge (metres); 0: none, and the turf runs over the lip.
    public var parapet: Float = 0.5
    /// How strongly the rain has streaked it (0–1), and the moss on its feet: its colour, and up to how high.
    public var streaks: Float = 0
    public var moss: SIMD3<Float>?
    public var mossy: Float = 0
    /// How much lighter it is near its two mouths, dying away over some ten metres, and by how much the side against the
    /// hill is darker than the open one.
    public var mouth: Float = 0
    public var deep: Float = 0
    public var tray: Tray?
    public var studs: Studs?

    public init(name: String) { self.name = name }

    /// How high the beam's underside is over the road, `along` metres on from a column, in a gallery `height` metres high.
    public func beamFoot(_ along: Float, height: Float) -> Float {
        let bay = Float(self.bay), half = max((bay - column.head) / 2, 0.1)
        var a = along.truncatingRemainder(dividingBy: bay)
        if a < 0 { a += bay }
        let near = min(a, bay - a)
        let crown = height - beam
        guard drop > 0 else { return crown }
        if arched {
            let x = min(abs(bay / 2 - near) / half, 1)
            return crown - drop * (1 - max(1 - x * x, 0).squareRoot())
        }
        return crown - drop * min(max(1 - (near - column.head / 2) / max(reach, 0.1), 0), 1)
    }

    /// How far under the roof's inside height the ceiling is, `t` of the way from the wall to the beam.
    public func ceilingDrop(_ t: Float) -> Float {
        guard let first = ceiling.first, let last = ceiling.last else { return 0 }
        if t <= first.x { return first.y }
        for (a, b) in zip(ceiling, ceiling.dropFirst()) where t <= b.x { return a.y + (b.y - a.y) * (t - a.x) / max(b.x - a.x, 1e-4) }
        return last.y
    }
}

// MARK: Reading

extension GalleryDesign {
    private typealias F = JSONFields

    private static func fail(_ path: String, _ message: String) -> MapDecodeError { MapDecodeError(path: path, message: message) }

    private static func number(_ f: inout F, _ key: String, _ ok: ClosedRange<Double>, _ other: Float) throws -> Float {
        let v = try f.number(key, default: Double(other))
        guard ok.contains(v) || Float(v) == other else {
            throw fail(f.at(key), "\(key) is \(JSONValue.canonicalNumber(ok.lowerBound))–\(JSONValue.canonicalNumber(ok.upperBound))")
        }
        return Float(v)
    }

    /// An even number of metres: a gallery is built two at a time.
    private static func even(_ f: inout F, _ key: String, _ ok: ClosedRange<Int>, _ other: Int) throws -> Int {
        guard let v = try f.optInteger(key) else { return other }
        guard ok.contains(v), v % 2 == 0 else { throw fail(f.at(key), "\(key) is an even number of metres, \(ok.lowerBound)–\(ok.upperBound)") }
        return v
    }

    private static func colour(_ f: inout F, _ key: String) throws -> SIMD3<Float>? {
        guard let hex = try f.optString(key) else { return nil }
        guard let c = ModelMaterials.colour(hex) else { throw fail(f.at(key), "a colour is \"#rrggbb\"") }
        return c
    }

    private static func needed(_ f: inout F, _ key: String) throws -> SIMD3<Float> {
        guard let c = try colour(&f, key) else { throw fail(f.at(key), "is missing (it's required)") }
        return c
    }

    private static func hex(_ f: inout F, _ key: String) throws -> UInt32 {
        let s = try f.string(key)
        guard ModelMaterials.colour(s) != nil, let v = UInt32(s.dropFirst(), radix: 16) else { throw fail(f.at(key), "a colour is \"#rrggbb\"") }
        return v
    }

    private static func material(_ f: inout F, _ key: String) throws -> String? {
        guard let name = try f.optString(key) else { return nil }
        guard ModelMaterials.buildMaterials.contains(name) else {
            throw fail(f.at(key), "isn't a building material (\(ModelMaterials.buildMaterials.joined(separator: ", ")))")
        }
        return name
    }

    private static func done(_ f: F, _ fields: String) throws {
        if let extra = f.unknownKeys().first { throw fail(f.at(extra), "isn't one of its fields (\(fields))") }
    }

    private static func part(_ f: inout F, _ key: String) throws -> F? { try f.value(key).map { try JSONFields($0, f.at(key)) } }

    private static func numbers(_ v: JSONValue, _ path: String, _ n: Int) throws -> [Float] {
        let list = try JSONValue.list(v, path, JSONValue.number)
        guard list.count == n else { throw fail(path, "\(n) numbers") }
        return list.map(Float.init)
    }

    /// One of the book's designs. Strict: a field it doesn't know, or a measure that would close the road in, fails.
    static func read(_ v: JSONValue, _ path: String) throws -> GalleryDesign {
        var f = try JSONFields(v, path)
        var d = GalleryDesign(name: try f.string("name"))
        if let s = f.value("snowy") { d.snowy = try JSONValue.bool(s, f.at("snowy")) }
        d.concrete = try colour(&f, "concrete")
        d.material = try material(&f, "material")
        d.top = try material(&f, "top")
        d.frame = try material(&f, "frame")
        d.bay = try even(&f, "bay", 4...16, d.bay)
        guard 160 % d.bay == 0 else { throw fail(f.at("bay"), "bay is 4, 8, 10 or 16: a gallery is a whole number of them") }
        d.beam = try number(&f, "beam", 0.3...1.2, d.beam)
        d.thick = try number(&f, "thick", 0.3...0.9, d.thick)
        d.drop = try number(&f, "drop", 0...2.6, d.drop)
        d.reach = try number(&f, "reach", 0.2...4, d.reach)
        d.arched = try f.bool("arched", default: false)
        d.sill = try number(&f, "sill", 0.4...1, d.sill)
        if var c = try part(&f, "column") {
            let rows = try c.value("rows").map { try JSONValue.list($0, c.at("rows")) { try numbers($0, $1, 3) } } ?? []
            if !rows.isEmpty { d.column.rows = rows.map { SIMD3($0[0], $0[1], $0[2]) } }
            let r = d.column.rows
            guard (2...8).contains(r.count), r[0].x == 0, r[r.count - 1].x == 1, zip(r, r.dropFirst()).allSatisfy({ $0.x < $1.x }),
                  r.allSatisfy({ (0.15...1.2).contains($0.y) && (0.15...2).contains($0.z) }) else {
                throw fail(c.at("rows"), "2–8 rows [how far up, across, along], rising from 0 to 1, each 0.15–1.2 m across and 0.15–2 along")
            }
            d.column.lean = try number(&c, "lean", 0...1.5, 0)
            d.column.chamfer = try number(&c, "chamfer", 0...0.4, 0)
            d.column.shade = try number(&c, "shade", 0.3...1.5, d.column.shade)
            d.column.buttress = try number(&c, "buttress", 0...2, 0)
            try done(c, "rows, lean, chamfer, shade, buttress")
        }
        if let v = f.value("ceiling") {
            d.ceiling = try JSONValue.list(v, f.at("ceiling")) { let p = try numbers($0, $1, 2); return SIMD2(p[0], p[1]) }
            let c = d.ceiling
            guard (2...12).contains(c.count), c[0].x == 0, c[c.count - 1].x == 1, zip(c, c.dropFirst()).allSatisfy({ $0.x < $1.x }), c.allSatisfy({ (0...1.6).contains($0.y) }) else {
                throw fail(f.at("ceiling"), "2–12 points [how far across, metres under the roof], from 0 to 1 across, each 0–1.6 m down")
            }
        }
        if var r = try part(&f, "ribs") {
            d.ribs = Ribs(every: try even(&r, "every", 2...16, 4), deep: try number(&r, "deep", 0.05...0.8, 0.4), wide: try number(&r, "wide", 0.1...1.2, 0.4),
                          drop: try number(&r, "drop", 0...1.6, 0), reach: try number(&r, "reach", 0.2...4, 1), post: try number(&r, "post", 0...0.5, 0),
                          shade: try number(&r, "shade", 0.3...1.8, 1))
            try done(r, "every, deep, wide, drop, reach, post, shade")
        }
        d.bands = try f.optList("bands") { v, path in
            var b = try JSONFields(v, path)
            let out = Band(from: try number(&b, "from", 0.4...5, 0), to: try number(&b, "to", 0.4...5, 0), colour: try needed(&b, "colour"))
            guard out.to > out.from else { throw fail(path, "a band runs up from `from` to `to`") }
            try done(b, "from, to, colour")
            return out
        }
        guard d.bands.count <= 8, zip(d.bands, d.bands.dropFirst()).allSatisfy({ $0.to <= $1.from }) else { throw fail(f.at("bands"), "at most 8 bands, from the lowest up, none over another") }
        if var l = try part(&f, "lamps") {
            var a = d.lamps
            a.every = try even(&l, "every", 4...40, a.every)
            a.long = try number(&l, "long", 0.2...20, a.long)
            a.wide = try number(&l, "wide", 0.04...1, a.wide)
            a.out = try number(&l, "out", -5...5.5, a.out)
            a.under = try number(&l, "under", 0...0.9, a.under)
            a.colour = try needed(&l, "colour")
            a.strength = try number(&l, "strength", 0...4, a.strength)
            a.halo = try number(&l, "halo", 0...3, a.halo)
            a.pool = try number(&l, "pool", 0...14, a.pool)
            a.light = try number(&l, "light", 0...0.6, a.light)
            a.housing = try colour(&l, "housing")
            guard a.long <= Float(a.every) else { throw fail(l.at("long"), "a lamp is no longer than they are apart") }
            try done(l, "every, long, wide, out, under, colour, strength, halo, pool, light, housing")
            d.lamps = a
        }
        d.lights = try even(&f, "lights", 8...40, d.lights)
        if var l = try part(&f, "line") {
            d.line = Line(colour: try needed(&l, "colour"), strength: try number(&l, "strength", 0...4, 1), width: try number(&l, "width", 0.02...0.3, 0.06),
                          height: try number(&l, "height", 0.4...5, 3), portal: try l.bool("portal", default: false))
            try done(l, "colour, strength, width, height, portal")
        }
        if var p = try part(&f, "portal") {
            var a = d.portal
            a.proud = try number(&p, "proud", 0.05...0.75, a.proud)
            a.splay = try number(&p, "splay", 0...0.8, a.splay)
            a.crown = try number(&p, "crown", 1.1...2.6, a.crown)
            a.jamb = try number(&p, "jamb", 0.3...1.8, a.jamb)
            a.shade = try number(&p, "shade", 0.3...1.5, a.shade)
            a.stones = try number(&p, "stones", 0...1.2, a.stones)
            a.colour = try colour(&p, "colour")
            a.steps = try p.bool("steps", default: a.steps)
            a.cope = try number(&p, "cope", 0.2...0.8, a.cope)
            a.bands = try p.bool("bands", default: a.bands)
            a.blocks = try number(&p, "blocks", 0.3...1.2, a.blocks)
            a.cornice = try number(&p, "cornice", 0...0.8, a.cornice)
            a.buttress = try number(&p, "buttress", 0...1.4, a.buttress)
            a.raised = try number(&p, "raised", 0...1.2, a.raised)
            a.turf = try p.bool("turf", default: a.turf)
            try done(p, "proud, splay, crown, jamb, shade, stones, colour, steps, cope, bands, blocks, cornice, buttress, raised, turf")
            d.portal = a
        }
        if var b = try part(&f, "board") {
            d.board = Board(width: try number(&b, "width", 2...9, 5), height: try number(&b, "height", 0.4...2, 1), fill: try hex(&b, "fill"), text: try hex(&b, "text"))
            try done(b, "width, height, fill, text")
        }
        if var i = try part(&f, "icicles") {
            let p = try i.point("length")
            guard p.x >= 0.05, p.x <= p.y, p.y <= 1.5 else { throw fail(i.at("length"), "length is [least, most], within 0.05–1.5") }
            d.icicles = Icicles(every: try number(&i, "every", 0.15...2, 0.4), length: Float(p.x)...Float(p.y), colour: try needed(&i, "colour"))
            try done(i, "every, length, colour")
        }
        if var n = try part(&f, "niche") {
            let model = try n.string("model")
            guard MapProps.validRef(model) else { throw fail(n.at("model"), "a model is \"base:<name>\"") }
            d.niche = Niche(model: model, every: try even(&n, "every", 16...400, 96))
            try done(n, "model, every")
        }
        d.parapet = try number(&f, "parapet", 0...1.1, d.parapet)
        d.streaks = try number(&f, "streaks", 0...1, 0)
        if var m = try part(&f, "moss") {
            d.moss = try needed(&m, "colour")
            d.mossy = try number(&m, "height", 0.1...4, 1)
            try done(m, "colour, height")
        }
        d.mouth = try number(&f, "mouth", 0...1, 0)
        d.deep = try number(&f, "deep", 0...0.6, 0)
        if var t = try part(&f, "tray") {
            d.tray = Tray(height: try number(&t, "height", 2.4...5.4, 4.6), colour: try needed(&t, "colour"))
            try done(t, "height, colour")
        }
        if var s = try part(&f, "studs") {
            d.studs = Studs(every: try even(&s, "every", 2...40, 8), wall: try needed(&s, "wall"), open: try needed(&s, "open"))
            try done(s, "every, wall, open")
        }
        guard d.clears(height: inside) else { throw fail(path, "leaves less than \(JSONValue.canonicalNumber(Double(headroom))) m over the road, or than \(JSONValue.canonicalNumber(Double(headroom + over))) over its middle") }
        try done(f, "name, snowy, concrete, material, top, frame, bay, beam, thick, drop, reach, arched, sill, column, ceiling, ribs, bands, lamps, lights, line, portal, board, icicles, niche, parapet, streaks, moss, mouth, deep, tray, studs")
        return d
    }

    /// A gallery's clear height, kept whatever a design asks: a rider under the lowest of the beam, the ceiling and the ribs.
    public static let headroom: Float = 3.9
    static let over: Float = 0.8
    /// How high a gallery is inside, over the road (metres).
    public static let inside: Float = 5.8

    /// Whether it leaves a rider, and the camera over them, room under it: over the road (5 m either side of its middle), in a
    /// gallery `height` metres high whose ceiling runs from 6 m out one side to 6.5 the other.
    public func clears(height: Float) -> Bool {
        stride(from: Float(-5), through: 5, by: 0.25).allSatisfy { o in
            let t = (6 - o) / 12.5
            var low = height - ceilingDrop(t)
            if let r = ribs { low -= r.deep + r.drop * max(0, 1 - min(6 - o, 6.5 + o) / r.reach) }
            return low >= Self.headroom + (abs(o) < 3.5 ? Self.over : 0)
        }
    }
}
