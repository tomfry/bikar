import Foundation
import simd
import BikarCore
import BikarModelKit

/// How a house stands on sloping ground, one rule for every house the ride sets down: a village's plots, the lanes'
/// cottages and chalets, a map's own placements, the houses in scenes and the buildings round a square.
///
/// Its floor goes 0.15 m over the highest ground along its front wall (not the door's alone: up a climbing street that
/// would bury the window at the uphill end). Its back and sides may be let into the slope, up to 0.8 m and never to a
/// window's sill; where the ground there is higher still the floor is raised just enough, as long as the door stays
/// within 1.8 m of the ground (what a house's own steps come down). Its footings must pass the lowest ground along its
/// walls. Where all that can't be met the house can't stand there, and its builder tries another spot or house.
///
/// All of it is measured on the ground as the terrain draws it (`DrawnGround`), whose heights are twice the true ones.
/// What a house model brings for it (which way it faces, its door, its steps, its lowest sill, its footings) is the map's
/// villages.json's or the base's `seats` (`VillageBook.Seat`); what that leaves out is read from the model. One without
/// footings or steps gets a plinth and steps to its door (the base's `plinth` and `door-steps`) where the ground falls away.
enum HouseSeating {
    typealias Ground = Landmarks.CityBuild.DrawnGround

    /// A step over the ground at the front, how far the back and sides may be let in (and how far under a sill the ground
    /// stays), how high the door may stand, and how far the footings pass the lowest ground.
    static let step: Float = 0.15, bury: Float = 0.8, underSill: Float = 0.15, doorDrop: Float = 1.8, below: Float = 0.1
    /// The deepest wall under a floor a plinth makes good, for a house without footings to reach the ground.
    static let deepest: Float = 4.4
    /// The least a house, with its porch, steps and front garden, stands clear of the tarmac.
    static let offRoad: Float = 1.2
    /// A map's own house whose door would stand higher than this over its ground turns its back to the drop, if that
    /// brings its door down by `turns` at least.
    static let highDoor: Float = 1.2, turns: Float = 0.5
    /// A door this far over the ground needs steps.
    static let hangs: Float = 0.25

    /// What a house model brings to its seat, in its own frame (x, z).
    struct Facts: Sendable {
        /// Its walls' extent on the ground.
        var lo: SIMD2<Float>
        var hi: SIMD2<Float>
        /// The way its front faces: a unit along x or z.
        var front = SIMD2<Float>(0, -1)
        var door: SIMD2<Float>
        /// The ground its own steps take, if it has any.
        var steps: (lo: SIMD2<Float>, hi: SIMD2<Float>)?
        /// How far its steps come down under its door; nil for a door without any.
        var reach: Float?
        /// From its origin's height: its door's sill, its lowest window's, and the foot of its walls (down).
        var floor: Float = 0
        var sill: Float
        var footing: Float

        /// Its front along x (a cottage or a chalet, end-on to the road).
        var endOn: Bool { front.x != 0 }
        /// The turn from facing −z to facing its front, as `place` turns.
        var turn: Float { front.x > 0 ? -.pi / 2 : front.x < 0 ? .pi / 2 : front.y > 0 ? .pi : 0 }
        /// All the ground it takes: its walls, and whatever else of it stands within reach of the ground (its porch, its
        /// shopfront, its steps).
        var lot: (lo: SIMD2<Float>, hi: SIMD2<Float>) = (.zero, .zero)
        /// Its walls, porch and shopfront, without its steps (which take only part of its front).
        var body: (lo: SIMD2<Float>, hi: SIMD2<Float>) = (.zero, .zero)
        /// All it covers over a head's height, seen from above: its eaves, balconies and bays.
        var eaves: (lo: SIMD2<Float>, hi: SIMD2<Float>) = (.zero, .zero)
        /// How far it comes out beyond its front wall: its porch and shopfront, and with its steps and its garden's things.
        var porch: Float = 0
        var forward: Float = 0
        /// How far any of its lot is from its origin, along x or z.
        var span: Float { max(simd_reduce_max(abs(lot.lo)), simd_reduce_max(abs(lot.hi))) }
        /// Its walls' length along its front and their depth behind it.
        var frontage: Float { endOn ? hi.y - lo.y : hi.x - lo.x }
        var depth: Float { endOn ? hi.x - lo.x : hi.y - lo.y }

        static func reach(_ lo: SIMD2<Float>, _ hi: SIMD2<Float>, _ way: SIMD2<Float>) -> Float { max(simd_dot(lo, way), simd_dot(hi, way)) }

        /// A rectangle's corners in turn, the first two along the side to the front.
        func corners(_ lo: SIMD2<Float>, _ hi: SIMD2<Float>) -> [SIMD2<Float>] {
            let a = lo, b = SIMD2(hi.x, lo.y), c = hi, d = SIMD2(lo.x, hi.y)
            if front.x > 0 { return [b, c, d, a] }
            if front.x < 0 { return [d, a, b, c] }
            return front.y > 0 ? [c, d, a, b] : [a, b, c, d]
        }
    }

    /// Where a house stands.
    struct Seat: Sendable {
        /// The height its origin goes at, and its door's sill.
        var y: Float
        var floor: Float
        /// The lowest and highest ground along its walls.
        var low: Float
        var high: Float
        /// The door's sill over the ground at the door.
        var drop: Float
        /// Whether its walls stop short of the lowest ground, and whether its door hangs without steps.
        var needsPlinth: Bool
        var needsSteps: Bool
    }

    // MARK: What a model brings

    private static let cache = LockedBox<[String: (seat: VillageBook.Seat?, facts: Facts?)]>([:])

    private static func bare(_ ref: String) -> String { ref.hasPrefix("base:") ? String(ref.dropFirst(5)) : ref }

    /// What a book says of a model (or, with `part`, of a building that is one part of it): the map's own, else the base's.
    static func said(_ ref: String, part: String? = nil, book: VillageBook?) -> VillageBook.Seat? {
        let key = VillageBook.house(bare(ref)) + (part.map { "/" + $0 } ?? "")
        return book?.seats[key] ?? book?.seats["base:" + key] ?? HouseStyles.base.seats[key]
    }

    /// The model `ref`'s facts: its seat's, the rest read from the model. Always the full model's, whatever the graphics
    /// level draws, so a house stands the same on every phone.
    static func facts(_ ref: String, book: VillageBook? = nil) -> Facts? {
        let full = ref.contains(":") ? ref : "base:" + ref
        let seat = said(full, book: book)
        return kept(full, seat) {
            guard let m = ModelLibrary.model(full, exactly: .near) else { return nil }
            let endOn = RouteDressing.endOnHouses.contains(VillageBook.house(bare(full)))
            return read(m.parts.filter { !$0.standsAlone }.map { ($0, $0.pivot) }, seat: seat, front: endOn ? .right : .front, houseWalls: isHouse(m),
                        garden: m.parts.filter(\.standsAlone).map { ($0, $0.pivot) })
        }
    }

    /// What's kept of a model, as long as the same is said of it: two maps can say different things of the same house.
    private static func kept(_ key: String, _ seat: VillageBook.Seat?, _ make: () -> Facts?) -> Facts? {
        if let hit = cache.withLock({ $0[key] }), hit.seat == seat { return hit.facts }
        ModelLibrary.onRelease("house-seats") { cache.withLock { $0 = [:] } }
        let made = make()
        cache.withLock { $0[key] = (seat, made) }
        return made
    }

    /// Facts read from a model's parts (each with where it stands), with what its `seat` says in their place. Its walls are
    /// its `paint-wall…` faces (`houseWalls`), or what stands between its floor and a person's head; what reaches out in
    /// front of them under the floor is its steps.
    static func read(_ parts: [(part: ModelLibrary.Part, at: SIMD3<Float>)], seat: VillageBook.Seat?, front: VillageBook.Seat.Front, houseWalls: Bool,
                     garden: [(part: ModelLibrary.Part, at: SIMD3<Float>)] = []) -> Facts? {
        var lo = SIMD2<Float>(repeating: .greatestFiniteMagnitude), hi = -lo
        var above = (lo: lo, hi: hi)
        var bottom: Float = 0, sill = Float.greatestFiniteMagnitude
        var under: [SIMD2<Float>] = []
        for (part, at) in parts {
            for piece in part.pieces where solid(piece) {
                let wall = !houseWalls || piece.material.hasPrefix("paint-wall")
                if wall { for q in between(piece, at, 0.2, 2) { lo = simd_min(lo, q); hi = simd_max(hi, q) } }
                for p in piece.mesh.positions {
                    let q = p + at
                    if wall { bottom = min(bottom, q.y); above = (simd_min(above.lo, SIMD2(q.x, q.z)), simd_max(above.hi, SIMD2(q.x, q.z))) }
                    if q.y < -0.1 { under.append(SIMD2(q.x, q.z)) }
                    if piece.look == .windows, q.y > 0.35 { sill = min(sill, q.y) }
                }
            }
        }
        // (Painted walls on a ground floor of bare stone: the floor above's.)
        if houseWalls, lo.x >= hi.x || lo.y >= hi.y { (lo, hi) = above }
        guard lo.x < hi.x, lo.y < hi.y else { return nil }
        let way: SIMD2<Float> = switch seat?.front ?? front {
        case .front: SIMD2(0, -1)
        case .back: SIMD2(0, 1)
        case .right: SIMD2(1, 0)
        case .left: SIMD2(-1, 0)
        }
        let mid = (lo + hi) / 2, half = (hi - lo) / 2
        var out = Facts(lo: lo, hi: hi, front: way, door: mid + way * half, steps: nil, reach: seat?.reach.map { Float($0) }, floor: Float(seat?.floor ?? 0),
                        sill: seat?.sill.map { Float($0) } ?? (sill < 100 ? min(max(sill, 0.5), 2) : 1), footing: seat?.footing.map { Float($0) } ?? -bottom)
        if let d = seat?.door { out.door = SIMD2(Float(d.x), Float(d.y)) }
        if let s = seat?.steps {
            out.steps = (SIMD2(Float(s.lo.x), Float(s.lo.y)), SIMD2(Float(s.hi.x), Float(s.hi.y)))
        } else {
            let wall = Facts.reach(lo, hi, way)
            let beyond = under.filter { simd_dot($0, way) > wall + 0.4 }
            if let first = beyond.first {
                var a = first, b = first
                for q in beyond { a = simd_min(a, q); b = simd_max(b, q) }
                // From the wall out.
                let foot = mid + way * half
                if way.x > 0 { a.x = foot.x } else if way.x < 0 { b.x = foot.x } else if way.y > 0 { a.y = foot.y } else { b.y = foot.y }
                out.steps = (a, b)
            }
        }
        if out.steps != nil, out.reach == nil { out.reach = doorDrop }
        // What of it is within reach of the ground, up to over a head's height: its porch and shopfront, then its steps.
        out.lot = (lo, hi)
        let wall = Facts.reach(lo, hi, way)
        for q in standing(parts) { out.lot = (simd_min(out.lot.lo, q), simd_max(out.lot.hi, q)) }
        out.body = out.lot
        out.eaves = out.lot
        for (part, at) in parts {
            for piece in part.pieces where solid(piece) {
                for q in between(piece, at, 2.5, 100) { out.eaves = (simd_min(out.eaves.lo, q), simd_max(out.eaves.hi, q)) }
            }
        }
        out.porch = max(Facts.reach(out.lot.lo, out.lot.hi, way) - wall, 0)
        if let s = out.steps { out.lot = (simd_min(out.lot.lo, s.lo), simd_max(out.lot.hi, s.hi)) }
        out.forward = max(Facts.reach(out.lot.lo, out.lot.hi, way) - wall, 0)
        for q in standing(garden) { out.forward = max(out.forward, simd_dot(q, way) - wall) }
        return out
    }

    /// Where a model's faces stand between its floor and 2.5 m over it (x, z).
    private static func standing(_ parts: [(part: ModelLibrary.Part, at: SIMD3<Float>)]) -> [SIMD2<Float>] {
        parts.flatMap { part, at in part.pieces.filter(solid).flatMap { between($0, at, 0, 2.5) } }
    }

    /// Whether a piece is something that stands: not light, nor what lies on the ground.
    private static func solid(_ piece: ModelLibrary.Piece) -> Bool { ![.light, .halo, .lamplight, .drape].contains(piece.look) }

    /// Where a piece's faces are between two heights (x, z): their corners there, and where their edges cross either (a
    /// wall from the footings to the eaves may have no corner between).
    private static func between(_ piece: ModelLibrary.Piece, _ at: SIMD3<Float>, _ low: Float, _ high: Float) -> [SIMD2<Float>] {
        let ps = piece.mesh.positions, ix = piece.mesh.indices
        var out: [SIMD2<Float>] = []
        for t in stride(from: 0, to: ix.count - 2, by: 3) {
            for k in 0..<3 {
                let a = ps[Int(ix[t + k])] + at, b = ps[Int(ix[t + (k + 1) % 3])] + at
                if a.y >= low, a.y <= high { out.append(SIMD2(a.x, a.z)) }
                for y in [low, high] where (a.y < y) != (b.y < y) {
                    let c = a + (b - a) * ((y - a.y) / (b.y - a.y))
                    out.append(SIMD2(c.x, c.z))
                }
            }
        }
        return out
    }

    /// Whether a model is a house by its materials: walls in a place's colours (`paint-wall…`).
    static func isHouse(_ m: ModelLibrary.Model) -> Bool {
        m.parts.contains { $0.pieces.contains { $0.material.hasPrefix("paint-wall") } }
    }

    /// Whether the model `ref` is seated as a house wherever a map places it: by its book's seat, or its materials. A yard
    /// isn't, though its buildings wear a house's paints: each of them has a seat of its own (`footings`).
    static func isHouse(_ ref: String, book: VillageBook?) -> Bool {
        if said(ref, book: book) != nil { return true }
        guard let m = ModelLibrary.model(ref, exactly: .near), isHouse(m) else { return false }
        return !m.parts.contains { part in part.standsAlone && part.name.map { said(ref, part: $0, book: book) != nil } ?? false }
    }

    // MARK: The rule

    /// Where the house stands at `p`, turned `yaw`, sized by `scale`: its floor and what it needs under it, or nil where it
    /// can't stand. `level`: a floor it mustn't go below (a square's paving in front of it). `anyhow`: a map's own
    /// placement, which stands where its maker put it: as near the rule as the ground lets it, never nil.
    static func seat(_ f: Facts, at p: SIMD2<Float>, yaw: Float, scale k: Float = 1, on ground: Ground, level: Float? = nil, anyhow: Bool = false) -> Seat? {
        let cs = cos(yaw), sn = sin(yaw)
        func at(_ q: SIMD2<Float>) -> SIMD2<Float> { p + SIMD2(q.x * cs + q.y * sn, q.y * cs - q.x * sn) * k }
        let c = f.corners(f.lo, f.hi).map(at)
        let front = ground.along(c[0], c[1])
        var rest = ground.along(c[1], c[2])
        for (a, b) in [(c[2], c[3]), (c[3], c[0])] {
            let g = ground.along(a, b)
            rest = (min(rest.low, g.low), max(rest.high, g.high))
        }
        let door = max(ground.at(at(f.door)), level ?? -.greatestFiniteMagnitude)
        // (As modelled on level ground where its door stands a step up already.)
        var y = max(front.high, ground.at(at(f.door))) + max(step - f.floor * k, 0)
        // Nor its steps' foot under the ground, where it rises in front of the house.
        if let s = f.steps {
            let foot = f.corners(s.lo, s.hi).map(at)
            y = max(y, ground.along(foot[0], foot[1]).high - f.floor * k)
        }
        // The ground at its back and sides, over its origin at most: into its floor's height and 0.8 m more, under its sills.
        let letIn = max(min(f.floor * k + bury, f.sill * k - underSill), 0)
        y = max(y, rest.high - letIn)
        if let level { y = max(y, level - f.floor * k) }
        let low = min(front.low, rest.low)
        let reach = (f.reach ?? doorDrop) * k
        if y + f.floor * k - door > reach {
            guard anyhow else { return nil }
            // Rather its back a little deeper in the hill than its door in the air.
            y = max(door + reach - f.floor * k, front.high - letIn)
        }
        let floor = y + f.floor * k
        let short = y - f.footing * k > low - below
        // A house with footings of its own stands on them or not at all; one without gets a plinth.
        if short, !anyhow, y - low > deepest || f.footing * k > 1 { return nil }
        return Seat(y: y, floor: floor, low: low, high: max(front.high, rest.high), drop: floor - door, needsPlinth: short,
                    needsSteps: f.reach == nil && floor - door > hangs)
    }

    /// The height a map's own placement of `ref` stands at (props.json's, a scene's piece): a house by the rule, as near as its
    /// spot allows; anything else on the ground under its origin. And the seat, for a house.
    static func height(_ ref: String, at p: SIMD2<Float>, yaw: Float, scale k: Float, _ w: WorldModel) -> (y: Float, seat: Seat?, facts: Facts?) {
        let book = HouseStyles.book(w.design)
        guard isHouse(ref, book: book), let f = facts(ref, book: book), let s = seat(f, at: p, yaw: yaw, scale: k, on: Ground(w), anyhow: true) else {
            return (w.ground(p.x, p.y).h, nil, nil)
        }
        return (s.y, s, f)
    }

    /// Where a map's own placement of `ref` goes and its turn: as its maker gave them, but a house on a bank so steep that
    /// its door would stand at the top of a flight (`highDoor`) stands on the same ground the other way round, its front
    /// uphill, where that's better.
    static func entrance(_ ref: String, at p: SIMD2<Float>, yaw: Float, scale k: Float, _ w: WorldModel) -> (at: SIMD2<Float>, yaw: Float) {
        let book = HouseStyles.book(w.design)
        guard isHouse(ref, book: book), let f = facts(ref, book: book) else { return (p, yaw) }
        let ground = Ground(w)
        guard let s = seat(f, at: p, yaw: yaw, scale: k, on: ground, anyhow: true), s.drop > highDoor else { return (p, yaw) }
        // Half round about its walls' middle.
        let mid = (f.lo + f.hi) * k, cs = cos(yaw), sn = sin(yaw)
        let q = p + SIMD2(mid.x * cs + mid.y * sn, mid.y * cs - mid.x * sn)
        guard let other = seat(f, at: q, yaw: yaw + .pi, scale: k, on: ground, anyhow: true), other.drop < s.drop - turns else { return (p, yaw) }
        return (q, yaw + .pi)
    }

    /// What goes under a seated house: its plinth down past the lowest ground, and steps to a door that hangs, each a model
    /// of the base's and where it goes. `house`: where its origin goes.
    static func under(_ f: Facts, _ s: Seat, _ house: simd_float4x4, scale k: Float = 1) -> [(ref: String, t: simd_float4x4)] {
        var out: [(ref: String, t: simd_float4x4)] = []
        if s.needsPlinth { out.append(("base:plinth", house * plinth(f.lo * k, f.hi * k, depth: s.y - s.low + 0.3))) }
        if s.needsSteps { out.append(("base:door-steps", house * .place(SIMD3(f.door.x * k, f.floor * k, f.door.y * k), yaw: f.turn))) }
        return out
    }

    /// The base's plinth (a metre each way under its floor) sized to stand a hand proud of a rectangle, `depth` deep.
    static func plinth(_ lo: SIMD2<Float>, _ hi: SIMD2<Float>, depth: Float, proud: Float = 0.06) -> simd_float4x4 {
        let mid = (lo + hi) / 2, size = hi - lo + SIMD2(repeating: 2 * proud)
        return .place(SIMD3(mid.x, -0.01, mid.y), yaw: 0, scale: SIMD3(size.x, max(depth, 0.1), size.y))
    }

    // MARK: Buildings that are parts of a scene's one model

    /// Where a model's buildings with a seat of their own stand (a farmyard's house and barn, each a part), by the
    /// parts' names, and what goes under them. A `stand` or `footing` part without a seat stands on its own ground, as
    /// `ModelLibrary` sets it (AGENTS.md, "Named parts"). `k`: the copy's scale, `yaw` its turn, as `t` has them.
    static func footings(_ ref: String, _ m: ModelLibrary.Model, _ t: simd_float4x4, yaw: Float, scale k: Float, _ w: WorldModel)
        -> (levels: [String: Float], under: [(ref: String, t: simd_float4x4)]) {
        var levels: [String: Float] = [:], beneath: [(ref: String, t: simd_float4x4)] = []
        for (part, f) in buildings(ref, m, w) {
            let at = t * .place(part.pivot)
            guard let name = part.name, let s = seat(f, at: SIMD2(at.columns.3.x, at.columns.3.z), yaw: yaw, scale: k, on: Ground(w), anyhow: true) else { continue }
            levels[name] = s.y
            beneath += under(f, s, .place(SIMD3(at.columns.3.x, s.y, at.columns.3.z), yaw: yaw), scale: k)
        }
        // What moves with one of them (a hay barn's back stones with the store on them).
        let book = HouseStyles.book(w.design)
        for part in m.parts where part.standsAlone {
            guard let name = part.name, let with = said(ref, part: name, book: book)?.with, let other = m.part(with), let y = levels[with] else { continue }
            levels[name] = y + (part.pivot.y - other.pivot.y) * k
        }
        return (levels, beneath)
    }

    /// Whether every building in a model stands by the rule where `t` puts it (a scene's planner tries another spot if not).
    static func suits(_ ref: String, _ m: ModelLibrary.Model, _ t: simd_float4x4, yaw: Float, scale k: Float, on ground: Ground) -> Bool {
        buildings(ref, m, ground.w).allSatisfy { part, f in
            let at = t * .place(part.pivot)
            return seat(f, at: SIMD2(at.columns.3.x, at.columns.3.z), yaw: yaw, scale: k, on: ground) != nil
        }
    }

    /// The parts of a model that are buildings with a seat, each read in its own frame from the full model (its lighter
    /// versions' parts go by the same names).
    private static func buildings(_ ref: String, _ m: ModelLibrary.Model, _ w: WorldModel) -> [(ModelLibrary.Part, Facts)] {
        guard m.parts.contains(where: \.standsAlone) else { return [] }
        let book = HouseStyles.book(w.design)
        return m.parts.compactMap { part in
            guard part.standsAlone, let name = part.name, let seat = said(ref, part: name, book: book), seat.with == nil else { return nil }
            return kept(ref + "/" + name, seat) {
                guard let whole = ModelLibrary.model(ref, exactly: .near)?.part(name) else { return nil }
                return read([(whole, .zero)], seat: seat, front: .front, houseWalls: false)
            }.map { (part, $0) }
        }
    }
}

extension RouteDressing.Chunk {
    /// A house seated in the chunk, in its look's colours and stone, with the plinth and steps it needs under it; its garden's
    /// things (`stand` parts) on their own ground.
    mutating func putHouse(_ ref: String, _ f: HouseSeating.Facts, _ s: HouseSeating.Seat, at p: SIMD2<Float>, yaw: Float,
                           look: HouseLook, _ w: WorldModel, fronts: Bool = false) {
        guard let m = ModelLibrary.model(ref, exactly: .near) else { return }
        let paints = look.paints(m.materialNames)
        let t: simd_float4x4 = .place(SIMD3(p.x, s.y, p.y), yaw: yaw)
        village.put(ref, t, tints: paints.tints, builds: paints.builds, ground: { w.ground($0, $1).h }, level: s.y, fronts: fronts)
        putUnder(HouseSeating.under(f, s, t), look: look)
    }

    /// The plinth and steps under a house, in its look's stone.
    mutating func putUnder(_ list: [(ref: String, t: simd_float4x4)], look: HouseLook) {
        for (ref, t) in list {
            guard let m = ModelLibrary.model(ref, exactly: .near) else { continue }
            let paints = look.paints(m.materialNames)
            village.put(ref, t, tints: paints.tints, builds: paints.builds)
        }
    }
}
