import Foundation
import SceneKit
import UIKit
import os
import simd
import BikarCore
import BikarModelKit

/// A part that turns for ever off the shared clock, about its own axis (AGENTS.md, "life.json"): whatever builds a
/// map's things (its landmarks) makes their turning parts as these, and the ride's life (`MapLife`) turns every one
/// under the scene each frame, so every rider sees a windmill's sails at the same angle.
final class TurningNode: SCNNode {
    /// Its turn before it starts turning (which way it faces).
    var base = simd_quatf(angle: 0, axis: SIMD3(0, 1, 0))
    /// The axis it turns about, in its own frame (upright, or along its face).
    var axis = SIMD3<Float>(0, 0, 1)
    /// Seconds a turn (below 0 the other way), and where in its turn it starts (0–1).
    var period: Double = 10
    var phase: Double = 0

    override init() { super.init() }
    required init?(coder: NSCoder) { super.init(coder: coder) }

    convenience init(base: simd_quatf, axis: SIMD3<Float>, period: Double, phase: Double) {
        self.init()
        self.base = base
        self.axis = axis
        self.period = period
        self.phase = phase
    }
}

/// What moves in a map's world, from its `life.json` (AGENTS.md, "life.json: what moves"), for any map: things drifting,
/// going round a course or along a line, flocks wheeling over a spot, placed copies that move where they stand, the
/// parts the landmarks turn, and timelines (a model's parts moved by keys over a cycle, with their effects).
///
/// Everything moves off the shared clock (UTC), so riders in the same place see the same thing: where each thing is
/// is a pure function of the time. Built on the main thread; `update` runs on SceneKit's render thread every frame and
/// only sets a few dozen nodes' transforms.
///
/// For screenshots: `-bikar-life-time <seconds>` holds the clock at a moment; `-bikar-rocket <moment>` holds every
/// timeline at that moment of its cycle (seconds, or a moment its data names); `-bikar-sight <name>` with `-bikar-cam sight` looks from the rider at a mover
/// life.json names (or a turning part, by its node's name), `-bikar-cam sightclose` from beside it.
final class MapLife: @unchecked Sendable {
    let root = SCNNode()

    static let frozen: Double? = LaunchFlags.value("-bikar-life-time").flatMap(Double.init)
    static func clock() -> Double { frozen ?? Date().timeIntervalSince1970 }

    // MARK: Where things are (pure functions of the time)

    /// How far round something is at a moment, 0..<1.
    static func turn(_ t: Double, period: Double, phase: Double) -> Double {
        let u = (t / period + phase).truncatingRemainder(dividingBy: 1)
        return u < 0 ? u + 1 : u
    }

    /// A closed course round an ellipse.
    struct Circuit: Sendable {
        var centre: SIMD2<Float>
        var radii: SIMD2<Float>
        var period: Double
        var phase: Double
        var clockwise = true

        func pose(_ t: Double) -> (p: SIMD2<Float>, dir: SIMD2<Float>) {
            let a = Float(2 * .pi * (t / period + phase).truncatingRemainder(dividingBy: 1)) * (clockwise ? 1 : -1)
            let p = centre + SIMD2(cos(a) * radii.x, sin(a) * radii.y)
            let d = SIMD2(-sin(a) * radii.x, cos(a) * radii.y) * (clockwise ? 1 : -1)
            return (p, simd_normalize(d))
        }
    }

    /// A course along a line of points, at a steady speed.
    struct Track: Sendable {
        var pts: [SIMD3<Float>]
        var cum: [Float]
        var length: Float { cum.last ?? 0 }

        init(_ pts: [SIMD3<Float>]) {
            self.pts = pts
            var c: [Float] = [0]
            for i in 1..<max(pts.count, 1) { c.append(c[i - 1] + simd_distance(pts[i], pts[i - 1])) }
            cum = c
        }

        /// The point `s` metres along, and the direction of travel there.
        func along(_ s: Float) -> (p: SIMD3<Float>, dir: SIMD3<Float>) {
            guard pts.count >= 2 else { return (pts.first ?? .zero, SIMD3(0, 0, -1)) }
            let s = min(max(s, 0), length)
            var lo = 0, hi = cum.count - 1
            while hi - lo > 1 {
                let mid = (lo + hi) / 2
                if cum[mid] <= s { lo = mid } else { hi = mid }
            }
            let d = pts[lo + 1] - pts[lo]
            let l = max(cum[lo + 1] - cum[lo], 1e-4)
            return (pts[lo] + d * ((s - cum[lo]) / l), d / l)
        }
    }

    /// A curve through `stops` (Catmull–Rom, 12 steps a span), round and round.
    static func smooth(_ stops: [SIMD2<Float>], closed: Bool) -> [SIMD2<Float>] {
        let n = stops.count
        guard n >= 3 else { return stops }
        var out: [SIMD2<Float>] = []
        let spans = closed ? n : n - 1
        func at(_ i: Int) -> SIMD2<Float> { closed ? stops[(i % n + n) % n] : stops[min(max(i, 0), n - 1)] }
        for i in 0..<spans {
            let p0 = at(i - 1), p1 = at(i), p2 = at(i + 1), p3 = at(i + 2)
            for j in 0..<12 {
                let t = Float(j) / 12, t2 = t * t, t3 = t2 * t
                let a: SIMD2<Float> = p1 * 2
                let b: SIMD2<Float> = (p2 - p0) * t
                var cc: SIMD2<Float> = p0 * 2
                cc -= p1 * 5
                cc += p2 * 4
                cc -= p3
                var d: SIMD2<Float> = p1 * 3
                d -= p0
                d -= p2 * 3
                d += p3
                var q: SIMD2<Float> = a + b
                q += cc * t2
                q += d * t3
                q *= 0.5
                out.append(q)
            }
        }
        if !closed { out.append(stops[n - 1]) }
        return out
    }

    // MARK: The cast

    private enum Run {
        case drift(centre: SIMD3<Float>, reach: SIMD2<Float>, rise: Float, periods: SIMD3<Double>, phases: SIMD3<Double>)
        case circuit(Circuit, y: Float)
        /// Along a track once every `period` seconds, `offset` (0–1) of the way ahead of the clock's lap.
        case path(Track, period: Double, offset: Double)
    }

    private struct Mover {
        let node: SCNNode
        let run: Run
        let spin: Double?
        let facing: simd_quatf?
        let bob: LifeBook.Bob?
        let lean: LifeBook.Lean?
    }

    private struct Ring { let node: SCNNode; let period: Double; let phase: Double; let y: Float; let bob: Float }

    private var movers: [Mover] = []
    private var rings: [Ring] = []
    private var turning: [TurningNode] = []
    private var shows: [Show] = []
    /// What the screenshot camera can look at: a name, the node and where on it, and its size.
    private var sights: [String: (node: SCNNode, at: SIMD3<Float>, size: Float)] = [:]
    private let sightName = LaunchFlags.value("-bikar-sight")
    private let sightDistance = LaunchFlags.value("-bikar-sight-dist").flatMap(Float.init)
    private let sea: Float
    /// The rider's place, for timelines that start as you come near (render thread only).
    private var you: SIMD3<Float>?

    /// The first timeline's model on the ground (for the screenshot cameras), if there is one.
    var timelineRoot: SCNNode? { shows.first?.root }

    // MARK: A map's life.json

    private static let books = OSAllocatedUnfairLock<[String: LifeBook?]>(initialState: [:])

    /// A design's life.json (its folder's, or its built-in data's), read once; nil for a map without one.
    static func book(_ design: RouteDesign) -> LifeBook? {
        let key = design.id + "|" + (design.dataFile ?? "")
        if let hit = books.withLock({ $0[key] }) { return hit }
        var book: LifeBook?
        if let url = file(design, "life.json"), let data = try? Data(contentsOf: url) {
            do { book = try LifeBook.read(data) } catch { print("[life] \(design.id): life.json doesn't read: \(error)") }
        }
        let read = book
        books.withLock { $0[key] = read }
        return read
    }

    /// A file of a design's map: an added map's folder, or the app's folder for its data (`Maps/<dataFile>/`).
    static func file(_ design: RouteDesign, _ path: String) -> URL? {
        if let dir = MapPlacements.installedFolder(design.id) {
            let url = dir.appendingPathComponent(path)
            return FileManager.default.fileExists(atPath: url.path) ? url : nil
        }
        guard let data = design.dataFile, ModelNames.isValid(data), let dot = path.lastIndex(of: ".") else { return nil }
        return Bundle.main.url(forResource: String(path[..<dot]), withExtension: String(path[path.index(after: dot)...]), subdirectory: "Maps/" + data)
    }

    /// The model references (`base:tumbleweed`, `<library>:<name>`) whose placed copies move where they stand on this map
    /// (life.json's `moving`): whatever places them hands them over as nodes (`copy`), not baked into its meshes.
    static func movingModels(_ design: RouteDesign) -> Set<String> {
        guard let book = book(design), !book.moving.isEmpty, let library = MapPlacements.library(design) else { return [] }
        return Set(book.moving.map { $0.model.contains(":") ? $0.model : library + ":" + $0.model })
    }

    /// The route a design rides (its id before any `@`), as life.json's `routes` name it.
    static func routeID(_ design: RouteDesign) -> String { String(design.id.split(separator: "@").first ?? Substring(design.id)) }

    /// A map's life for a course's world: what its life.json moves (nothing, on a map without one), and from `adopt`,
    /// what its landmarks turn.
    @MainActor static func make(_ w: WorldModel, mats: WorldMaterials) async -> MapLife {
        let design = w.design
        guard let book = book(design), let library = MapPlacements.library(design) else { return MapLife(w, built: Built(), mats: mats) }
        // The meshes, off the main thread (models read from their files, flocks' rings laid out).
        let built = await Task.detached(priority: .userInitiated) { Built(w, book: book, library: library) }.value
        return MapLife(w, built: built, mats: mats)
    }

    // MARK: Building

    /// Where a mover moves, in the map's metres: the middle of its course, or a path's first point.
    private static func about(_ m: LifeBook.Motion) -> SIMD2<Double> {
        switch m {
        case .drift(let c, _, _, _, _): c
        case .circuit(let c, _, _, _, _): c
        case .path(let points, _, _, _, _, _, _): points.first.map { SIMD2($0.x, $0.y) } ?? .zero
        }
    }

    /// One mover's copies, worked out off the main thread.
    struct Built: Sendable {
        /// The height a flock's rings (`rings`, laid out round the origin) go round at to keep its lowest bird, at the
        /// bottom of its bob, clear of every roof of the city's under them; as low as you like where there's none.
        private static func overRoofs(_ w: WorldModel, at p: SIMD2<Float>, flock: FlockBook.Flock, rings: [MeshData]) -> Float {
            guard let city = w.city else { return -.greatestFiniteMagnitude }
            let room: Float = 3
            var reach: Float = 0, low = Float.greatestFiniteMagnitude
            for (m, rg) in zip(rings, flock.rings) {
                for v in m.positions { reach = max(reach, simd_length(SIMD2(v.x, v.z))); low = min(low, v.y + rg.lift - abs(flock.bob)) }
            }
            var top = -Float.greatestFiniteMagnitude
            for b in city.buildings {
                // (Quickly past those nowhere near, before its walls are measured.)
                guard let first = b.ring.first, simd_distance(first, p) < reach + 400 else { continue }
                let poly = GroundPolygon(b.ring)
                guard poly.contains(p) || poly.edgeDistance(p) < reach + room else { continue }
                top = max(top, (b.ring.map { w.ground($0.x, $0.y).h }.max() ?? 0) + max(b.height, b.carries))
            }
            return top + room - low
        }

        struct Copy: Sendable {
            var name: String
            /// Its meshes (`meshes`): lit, glowing, swaying and fluttering, textured; shared by a mover's copies of a colour.
            var mesh: Int
            var run: RunBox
            var spin: Double?
            var facing: Float?
            var bob: LifeBook.Bob?
            var lean: LifeBook.Lean?
            var sight: (name: String, at: SIMD3<Float>, size: Float)?
        }
        struct RingCopy: Sendable { var name: String; var mesh: MeshData; var at: SIMD3<Float>; var period: Double; var phase: Double; var bob: Float; var sight: String? }
        struct ShowCopy: Sendable { var timeline: LifeBook.Timeline; var model: ModelLibrary.Model; var at: SIMD3<Float> }
        /// A `Run` that can cross threads.
        struct RunBox: @unchecked Sendable { fileprivate let run: Any }

        var copies: [Copy] = []
        var meshes: [ModelLibrary.Sink] = []
        var rings: [RingCopy] = []
        var shows: [ShowCopy] = []
        var triangles = 0

        init() {}

        init(_ w: WorldModel, book: LifeBook, library: String) {
            let design = w.design
            let route = MapLife.routeID(design)
            let sea = w.waterLevel ?? 0
            func W(_ m: SIMD2<Double>) -> SIMD2<Float> { w.route.world(design.unit(metres: m)) }
            func ref(_ m: String) -> String { m.contains(":") ? m : library + ":" + m }
            /// The water's level under a point: the lake it's in, or the sea.
            func water(_ p: SIMD2<Float>) -> Float {
                if let k = w.lakes.first(containing: p), k < w.lakeLevels.count { return w.lakeLevels[k] }
                return sea
            }
            func surface(_ p: SIMD2<Float>) -> Float { max(w.ground(p.x, p.y).h, water(p)) }
            func y(_ h: LifeBook.Height, over samples: [SIMD2<Float>]) -> Float {
                switch h {
                case .at(let y): return Float(y)
                case .surface(let by): return surface(samples.first ?? .zero) + Float(by)
                case .water(let by): return water(samples.first ?? .zero) + Float(by)
                case .clear(let by, let least):
                    var top = -Float.greatestFiniteMagnitude
                    for p in samples { top = max(top, w.ground(p.x, p.y).h) }
                    return max(top + Float(by), Float(least))
                }
            }
            // What moves may come to half as many triangles as what stands (`MapPlacements.budget`): past that, a mover is
            // drawn in its lighter versions, and past that left out.
            var room = MapPlacements.budget.triangles / 2
            func fitted(_ r: String, copies n: Int) -> ModelLibrary.Model? {
                guard let model = ModelLibrary.model(r) else { return nil }
                let versions = [model, ModelLibrary.model(r, exactly: .near), ModelLibrary.model(r, exactly: .far)].compactMap { $0 }
                guard let fits = versions.first(where: { $0.triangles * n <= room }) else {
                    print("[life] \(r): left out, too many triangles moving for this graphics level")
                    return nil
                }
                room -= fits.triangles * n
                return fits
            }
            for m in book.movers where m.routes.isEmpty || m.routes.contains(route) {
                guard w.keeps(W(MapLife.about(m.motion))) else { continue }
                var count = 1
                if case .path = m.motion { count = max(m.count, 1) }
                guard let model = fitted(ref(m.model), copies: count) else { continue }
                let runs: [Run]
                /// A follower of a set piece's lines faces along the first of them, start to end, unless it's told.
                var lineFacing: Float?
                switch m.motion {
                case .drift(let c, let reach, let rise, let periods, let phases):
                    let p = W(c)
                    runs = [.drift(centre: SIMD3(p.x, y(m.height, over: [p]), p.y), reach: SIMD2(Float(reach.x), Float(reach.y)), rise: Float(rise),
                                   periods: periods, phases: phases)]
                case .circuit(let c, let radii, let period, let phase, let cw):
                    let circuit = Circuit(centre: W(c), radii: SIMD2(Float(radii.x), Float(radii.y)), period: period, phase: phase, clockwise: cw)
                    let samples: [SIMD2<Float>]
                    if case .clear = m.height { samples = (0..<72).map { circuit.pose(Double($0) / 72 * period).p } } else { samples = [circuit.centre] }
                    runs = [.circuit(circuit, y: y(m.height, over: samples))]
                case .path(let points, let heights, let closed, let smooth, let speed, let period, let follow):
                    var flat = points.map { W(SIMD2($0.x, $0.y)) }
                    var pts: [SIMD3<Float>]
                    // The lines a set piece carries (a cable car's ropes), where the world has them: the ride follows
                    // them exactly, at its speed.
                    var followed: [SIMD3<Float>] = []
                    if !follow.isEmpty {
                        let pieces = SetPieces.plan(w)
                        for name in follow { followed += pieces.path(name) }
                    }
                    if followed.count >= 2, let speed {
                        let first = SetPieces.plan(w).path(follow[0])
                        if let a = first.first, let b = first.last, simd_distance(SIMD2(a.x, a.z), SIMD2(b.x, b.z)) > 1 {
                            lineFacing = yawFacing(simd_normalize(SIMD2(b.x - a.x, b.z - a.z)))
                        }
                        if closed { followed.append(followed[0]) }
                        let track = Track(followed)
                        let lap = Double(track.length) / speed
                        runs = (0..<m.count).map { .path(track, period: lap, offset: Double($0) / Double(m.count)) }
                        break
                    }
                    guard points.count >= 2 else { continue }
                    if heights {
                        pts = zip(flat, points).map { SIMD3($0.x, Float($1.z), $0.y) }
                        if closed { pts.append(pts[0]) }
                    } else {
                        let level = y(m.height, over: flat)
                        if smooth { flat = MapLife.smooth(flat, closed: closed) }
                        pts = flat.map { SIMD3($0.x, level, $0.y) }
                        if closed { pts.append(pts[0]) }
                    }
                    let track = Track(pts)
                    // A lap's time: as given, or the track's length at the speed. Where along it is the share of the lap
                    // the clock has run, so the track's last millimetre never moves a copy round a lap run millions of times.
                    let lap = period ?? Double(track.length) / (speed ?? 1)
                    runs = (0..<m.count).map { .path(track, period: lap, offset: Double($0) / Double(m.count)) }
                }
                // A mesh for each of its colours, whatever the number of copies.
                let first = meshes.count
                for k in 0..<max(1, min(m.tints.count, runs.count)) {
                    var sink = ModelLibrary.Sink()
                    model.add(to: &sink, .place(.zero, scale: Float(m.scale)), tints: m.tints.isEmpty ? [:] : m.tints[k])
                    meshes.append(sink)
                }
                for (i, run) in runs.enumerated() {
                    let mesh = first + (m.tints.isEmpty ? 0 : i % m.tints.count)
                    var copy = Copy(name: (m.name ?? "mover") + (runs.count > 1 ? "-\(i)" : ""), mesh: mesh, run: RunBox(run: run),
                                    spin: m.spin, facing: m.facing.map { -Float($0 * .pi / 180) } ?? (m.spin == nil ? lineFacing : nil), bob: m.bob, lean: m.lean)
                    if let name = m.name, i == 0 {
                        let b = model.bounds, s = Float(m.scale)
                        copy.sight = (name, SIMD3(0, (b.lo.y + b.hi.y) / 2 * s, 0), max(b.hi.x - b.lo.x, b.hi.y - b.lo.y, b.hi.z - b.lo.z) * s)
                    }
                    triangles += meshes[mesh].triangles
                    copies.append(copy)
                }
            }
            for (i, f) in book.flocks.enumerated() where f.routes.isEmpty || f.routes.contains(route) {
                guard let flock = Flocks.base.flocks[f.flock] else { continue }
                let p = W(f.at)
                guard w.keeps(p) else { continue }
                let laid = flock.rings.indices.map { Flocks.ring(flock, $0, radius: Float(f.radius), seed: f.seed &+ UInt64($0)) }
                let base = max(y(f.height, over: [p]), Self.overRoofs(w, at: p, flock: flock, rings: laid))
                for (k, rg) in flock.rings.enumerated() {
                    // A negative period circles the other way. A map's `slower` that leaves next to none is left out.
                    let slowed = rg.period + f.slower, turn = abs(slowed) < 1 ? rg.period : slowed
                    let m = laid[k]
                    triangles += m.indices.count / 3
                    rings.append(RingCopy(name: (f.name ?? "flock-\(i)") + "-\(k)", mesh: m, at: SIMD3(p.x, base + rg.lift, p.y),
                                          period: turn, phase: f.phase, bob: flock.bob, sight: k == 0 ? f.name : nil))
                }
            }
            for t in book.timelines {
                guard let at = t.place(on: route), w.keeps(W(at)), let model = fitted(ref(t.model), copies: 1) else { continue }
                let p = W(at)
                shows.append(ShowCopy(timeline: t, model: model, at: SIMD3(p.x, w.ground(p.x, p.y).h, p.y)))
                triangles += model.triangles
            }
        }
    }

    /// The most particles a map's timelines may have in the air at once, all together.
    static let liveParticles = 20_000.0
    /// The world it moves in (`WorldModel.key`), whose placed trees it shows near or far (`MapPlacements.show`).
    private let world: String

    @MainActor private init(_ w: WorldModel, built: Built, mats: WorldMaterials) {
        world = w.key
        sea = w.waterLevel ?? 0
        root.name = "#life"
        func add(_ meshes: [(MeshData, SCNMaterial)], name: String) -> SCNNode {
            let n = SCNNode()
            n.name = name
            for (mesh, material) in meshes {
                guard let g = mesh.makeGeometry() else { continue }
                n.addChildNode(g.node(material, shadow: false))
            }
            root.addChildNode(n)
            return n
        }
        let design = w.design
        let library = MapPlacements.library(design), pixelArt = design.theme?.pixelArt ?? false
        let meshes = built.meshes.map { MapPlacements.geometry($0, library: library) }
        for c in built.copies {
            guard let run = c.run.run as? Run else { continue }
            // Everything it's made of: a bat's flapping wings and a fiend's textured hide too.
            let n = SCNNode()
            n.name = c.name
            for child in MapPlacements.nodes(meshes[c.mesh], library: library, pixelArt: pixelArt, mats: mats) { n.addChildNode(child) }
            root.addChildNode(n)
            movers.append(Mover(node: n, run: run, spin: c.spin, facing: c.facing.map { simd_quatf(angle: $0, axis: SIMD3(0, 1, 0)) }, bob: c.bob, lean: c.lean))
            if let s = c.sight, sights[s.name] == nil { sights[s.name] = (n, s.at, s.size) }
        }
        for r in built.rings {
            let n = add([(r.mesh, mats.animated)], name: r.name)
            n.simdPosition = r.at
            rings.append(Ring(node: n, period: r.period, phase: r.phase, y: r.at.y, bob: r.bob))
            if let name = r.sight, sights[name] == nil { sights[name] = (n, .zero, 22) }
        }
        // The timelines' dust all at once: thinned to what a device can draw, on a map that asks for more.
        let dust = built.shows.reduce(0.0) { $0 + $1.timeline.effects.reduce(0.0) { $0 + $1.rate * $1.life } }
        let share = dust > Self.liveParticles ? Self.liveParticles / dust : 1
        for s in built.shows {
            let show = Show(s.timeline, model: s.model, at: s.at, mats: mats, dust: share)
            root.addChildNode(show.root)
            shows.append(show)
            // The screenshot camera looks at a timeline by its name, at the middle of its model's height.
            let b = s.model.bounds
            if let name = s.timeline.name, sights[name] == nil { sights[name] = (show.root, SIMD3(0, (b.lo.y + b.hi.y) / 2, 0), b.hi.y - b.lo.y) }
        }
        if LaunchFlags.perf {
            print("[life] \(movers.count) movers, \(rings.count) rings of a flock, \(shows.count) timelines, \(built.triangles) triangles moving")
        }
        update(now: 0)
    }

    /// Takes on the turning parts under `node` (a map's landmarks: `TurningNode`), turned with the rest from now on.
    @MainActor func adopt(_ node: SCNNode) {
        let found = node.childNodes { n, _ in n is TurningNode }.compactMap { $0 as? TurningNode }
        turning += found
        for t in found { if let name = t.name, sights[name] == nil { sights[name] = (t, .zero, 12) } }
        update(now: 0)
    }

    // MARK: Every frame (render thread)

    /// Where everything is now; `you`, the rider's place (for a timeline that starts as you come near).
    func update(now: Double, you: SIMD3<Float>? = nil) {
        if let you {
            self.you = you
            MapPlacements.show(world, from: you)
            Copies.show(from: you)
        }
        update(at: Self.clock(), now: now)
    }

    /// Where everything is at `t` (seconds since 1970, UTC); `now` the render clock (a flame's flicker).
    func update(at t: Double, now: Double = 0) {
        for s in turning {
            let a = Float(Self.turn(t, period: abs(s.period), phase: s.phase)) * 2 * .pi * (s.period < 0 ? -1 : 1)
            s.simdOrientation = s.base * simd_quatf(angle: a, axis: s.axis)
        }
        for m in movers {
            var p: SIMD3<Float>
            var dir: SIMD2<Float>?
            switch m.run {
            case .drift(let c, let reach, let rise, let periods, let phases):
                let x = sin(2 * .pi * (t / periods.x + phases.x)), z = sin(2 * .pi * (t / periods.z + phases.z)), y = sin(2 * .pi * (t / periods.y + phases.y))
                p = c + SIMD3(Float(x) * reach.x, Float(y) * rise, Float(z) * reach.y)
            case .circuit(let circuit, let y):
                let pose = circuit.pose(t)
                p = SIMD3(pose.p.x, y, pose.p.y)
                dir = pose.dir
            case .path(let track, let period, let offset):
                let s = Float(Self.turn(t, period: period, phase: offset) * Double(track.length))
                let pose = track.along(s)
                p = pose.p
                dir = simd_length(SIMD2(pose.dir.x, pose.dir.z)) > 1e-6 ? simd_normalize(SIMD2(pose.dir.x, pose.dir.z)) : nil
            }
            var wave: Float = 0
            if let b = m.bob {
                wave = Float(sin(2 * .pi * (t / b.period + b.phase)))
                p.y += wave * Float(b.height)
            }
            m.node.simdPosition = p
            var q: simd_quatf
            if let f = m.facing {
                q = f
            } else if let spin = m.spin {
                q = simd_quatf(angle: Float(Self.turn(t, period: spin, phase: 0)) * 2 * .pi, axis: SIMD3(0, 1, 0))
            } else if let dir {
                q = simd_quatf(angle: yawFacing(dir), axis: SIMD3(0, 1, 0))
            } else {
                q = simd_quatf(angle: 0, axis: SIMD3(0, 1, 0))
            }
            if let l = m.lean {
                q = q * simd_quatf(angle: Float(l.angle * .pi / 180) * (1 + wave * Float(l.sway)), axis: SIMD3(0, 0, 1))
            }
            m.node.simdOrientation = q
        }
        for r in rings {
            let a = Float(Self.turn(t, period: abs(r.period), phase: r.phase)) * 2 * .pi * (r.period < 0 ? -1 : 1)
            r.node.simdOrientation = simd_quatf(angle: a, axis: SIMD3(0, 1, 0))
            r.node.simdPosition.y = r.y + Float(sin(t / 9 + r.phase * 20)) * r.bob
        }
        for s in shows { s.update(clock: t, now: now, you: you) }
        Copies.update(t)
    }

    // MARK: The screenshot camera

    /// Whether `-bikar-sight` names something here.
    var hasSight: Bool { sightName.flatMap { sights[$0] } != nil }

    /// Where to stand and where to look: from behind the rider towards the sight, or from beside the sight itself.
    func view(from rider: SIMD3<Float>, close: Bool, world: WorldModel) -> (cam: SIMD3<Float>, look: SIMD3<Float>)? {
        guard let name = sightName, let s = sights[name] else { return nil }
        let target = s.node.simdWorldPosition + s.at
        var to = target - rider
        to.y = 0
        let dir = simd_length(to) > 1 ? simd_normalize(to) : SIMD3<Float>(0, 0, -1)
        let side = simd_normalize(simd_cross(SIMD3(0, 1, 0), dir))
        if !close { return (rider - dir * 9 + side * 2.2 + SIMD3(0, 2.4, 0), target) }
        let back = sightDistance ?? (s.size * 1.9 + 14)
        // (A distance asked for by hand also lifts the camera: a view from the air.)
        var cam = target - dir * back + side * back * 0.35 + SIMD3(0, s.size * 0.12 + (sightDistance ?? 0) * 0.3, 0)
        cam.y = max(cam.y, max(world.ground(cam.x, cam.z).h, sea) + 3)
        return (cam, target)
    }
}

// MARK: - Timelines

extension MapLife {
    /// One timeline's model on the ground: its parts as nodes (a part riding on another is its child), moved by their keys
    /// each frame, and its effects.
    final class Show: @unchecked Sendable {
        let root = SCNNode()
        private let timeline: LifeBook.Timeline
        private var parts: [(spec: LifeBook.Timeline.Part, node: SCNNode, rest: SIMD3<Float>, shown: Bool)] = []
        private var effects: [(spec: LifeBook.Timeline.Effect, system: SCNParticleSystem, on: Bool)] = []
        /// `-bikar-rocket <moment>`: held at that moment of its cycle (seconds, or one of its named `moments`), for screenshots.
        private let held: Double?
        /// For a timeline that starts as you come near: when it started (clock seconds).
        private var started: Double?

        /// How much of its effects' dust it throws up (`liveParticles`).
        private let dust: Double

        @MainActor init(_ t: LifeBook.Timeline, model: ModelLibrary.Model, at: SIMD3<Float>, mats: WorldMaterials, dust: Double = 1) {
            timeline = t
            self.dust = dust
            held = LaunchFlags.rocket.flatMap { Double($0) ?? t.moments[$0] }
            root.simdPosition = at
            root.simdOrientation = simd_quatf(angle: -Float(t.yaw * .pi / 180), axis: SIMD3(0, 1, 0))
            root.name = t.name ?? "timeline"
            var nodes: [String: (SCNNode, SIMD3<Float>)] = [:]
            func meshes(_ part: ModelLibrary.Part) -> (props: MeshData, glow: MeshData) {
                var sink = ModelLibrary.Sink()
                ModelLibrary.Model(name: part.name ?? "", parts: [ModelLibrary.Part(name: part.name, pivot: .zero, pieces: part.pieces)])
                    .add(to: &sink, matrix_identity_float4x4)
                return (sink.props, sink.glow)
            }
            // What doesn't move: every part the timeline doesn't name, where it's modelled.
            let named = Set(t.parts.map(\.part))
            for part in model.parts where !named.contains(part.name ?? "") {
                let m = meshes(part)
                let n = SCNNode()
                n.simdPosition = part.pivot
                if let g = m.props.makeGeometry() { n.addChildNode(g.node(mats.props, shadow: true)) }
                if let g = m.glow.makeGeometry() { n.addChildNode(g.node(mats.glow)) }
                root.addChildNode(n)
            }
            for spec in t.parts {
                guard let part = model.part(spec.part) else { continue }
                let m = meshes(part)
                let n = SCNNode()
                n.name = spec.part
                if spec.additive {
                    var all = m.props
                    all.append(m.glow)
                    if let g = all.makeGeometry() { n.addChildNode(g.node(Self.additive(all))) }
                } else {
                    if let g = m.props.makeGeometry() { n.addChildNode(g.node(mats.props, shadow: true)) }
                    if let g = m.glow.makeGeometry() { n.addChildNode(g.node(mats.glow)) }
                }
                var rest = part.pivot
                if let carrier = spec.with.flatMap({ nodes[$0] }) {
                    rest = part.pivot - carrier.1
                    carrier.0.addChildNode(n)
                } else {
                    root.addChildNode(n)
                }
                n.simdPosition = rest
                nodes[spec.part] = (n, part.pivot)
                parts.append((spec, n, rest, true))
            }
            for e in t.effects {
                let ps = SCNParticleSystem()
                ps.particleImage = RetroTextures.snowFlake
                ps.birthRate = 0
                ps.particleLifeSpan = CGFloat(e.life)
                ps.emitterShape = SCNCylinder(radius: CGFloat(e.radius), height: 1)
                ps.birthLocation = .volume
                ps.emittingDirection = SCNVector3(0, 0.35, 0)
                ps.spreadingAngle = 80
                ps.particleVelocity = CGFloat(e.speed)
                ps.particleVelocityVariation = CGFloat(e.speed / 2)
                ps.particleSize = CGFloat(e.size)
                ps.particleSizeVariation = CGFloat(e.size / 2)
                let c = OBJWriter.srgb(e.colour)
                ps.particleColor = UIColor(red: CGFloat(c.x), green: CGFloat(c.y), blue: CGFloat(c.z), alpha: CGFloat(e.opacity))
                ps.blendMode = .alpha
                ps.isLightingEnabled = false
                ps.dampingFactor = 0.6
                let holder = SCNNode()
                holder.addParticleSystem(ps)
                root.addChildNode(holder)
                effects.append((e, ps, false))
            }
        }

        /// Light added to what's behind it (a flame): its faces' own colour, unlit, a little paler where it's brightest.
        @MainActor private static func additive(_ mesh: MeshData) -> SCNMaterial {
            var c = SIMD3<Float>(1, 0.62, 0.22)
            if !mesh.colors.isEmpty {
                var sum = SIMD4<Float>.zero
                for v in mesh.colors { sum += v }
                let lin = SIMD3(sum.x, sum.y, sum.z) / Float(mesh.colors.count)
                c = OBJWriter.srgb(lin)
            }
            let m = SCNMaterial()
            m.lightingModel = .constant
            m.diffuse.contents = UIColor.white
            let e = c + (SIMD3<Float>(repeating: 1) - c) * 0.3
            m.emission.contents = UIColor(red: CGFloat(e.x), green: CGFloat(e.y), blue: CGFloat(e.z), alpha: 1)
            m.blendMode = .add
            m.writesToDepthBuffer = false
            m.isDoubleSided = true
            return m
        }

        /// The moment of the cycle now (seconds into it), or nil before a timeline that starts as you come near has.
        private func moment(_ clock: Double, you: SIMD3<Float>?) -> Double? {
            if let held { return held }
            switch timeline.start {
            case .clock:
                let t = clock.truncatingRemainder(dividingBy: timeline.period)
                return t < 0 ? t + timeline.period : t
            case .near(let d):
                if started == nil, let you, simd_distance(SIMD2(you.x, you.z), SIMD2(root.simdPosition.x, root.simdPosition.z)) < Float(d) { started = clock }
                guard let s = started else { return 0 }
                return (clock - s).truncatingRemainder(dividingBy: timeline.period)
            }
        }

        /// A part's lift at a moment, with what it rides on.
        private func lift(_ name: String, _ t: Double) -> Double {
            guard let p = timeline.parts.first(where: { $0.part == name }) else { return 0 }
            return LifeBook.Timeline.lift(p.keys, at: t) + (p.with.map { lift($0, t) } ?? 0)
        }

        func update(clock: Double, now: Double, you: SIMD3<Float>?) {
            guard let t = moment(clock, you: you) else { return }
            for i in parts.indices {
                let (spec, node, rest, _) = parts[i]
                let own = LifeBook.Timeline.lift(spec.keys, at: t)
                let total = lift(spec.part, t)
                let seen = LifeBook.Timeline.within(spec.shown, t) && !(spec.hideAbove.map { total > $0 } ?? false)
                if seen != parts[i].shown { node.isHidden = !seen; parts[i].shown = seen }
                node.simdPosition = rest + SIMD3(0, Float(own), 0)
                if seen, let f = spec.flicker {
                    let k = Float(f.x) + Float(f.y) * Float(sin(now * 37) * sin(now * 23))
                    let carried = spec.with.map { lift($0, t) } ?? 0
                    let long = spec.stretch.map { carried > $0.above ? Float($0.by) : 1 } ?? 1
                    node.simdScale = SIMD3(k, k * long, k)
                }
            }
            for i in effects.indices {
                let e = effects[i].spec
                var on = true
                if let w = e.with, let p = timeline.parts.first(where: { $0.part == w }) {
                    on = LifeBook.Timeline.within(p.shown, t) && (e.below.map { lift(w, t) < $0 } ?? true)
                } else if let below = e.below {
                    on = (timeline.parts.map { lift($0.part, t) }.max() ?? 0) < below
                }
                if on != effects[i].on {
                    effects[i].on = on
                    effects[i].system.birthRate = on ? CGFloat(e.rate * dust) : 0
                }
            }
        }
    }
}

// MARK: - Placed copies that move where they stand

extension MapLife {
    /// The copies of life.json's `moving` models the roadside (or anything else) has placed, as nodes it made with
    /// `copy`: each moved where it stands, in its own time, while it's in the scene.
    enum Copies {
        struct Entry: @unchecked Sendable {
            weak var node: SCNNode?
            let base: simd_float4x4
            let way: LifeBook.Way
            let phase: Double
            /// A grazing copy's head (its `head` part, turning at its pivot), and the ground it walks on.
            weak var head: SCNNode? = nil
            var ground: Ground? = nil
        }

        /// The ground under a grazing copy as it wanders: how far it rises from where the copy stands (the height at a
        /// world x, z), read again only once it has gone a little way. Render thread.
        final class Ground: @unchecked Sendable {
            let height: (Float, Float) -> Float
            let home: Float
            private var at = SIMD2<Float>(repeating: .greatestFiniteMagnitude)
            private var h: Float = 0

            init(_ height: @escaping (Float, Float) -> Float, home: SIMD2<Float>) {
                self.height = height
                self.home = height(home.x, home.y)
                h = self.home
            }

            func rise(_ p: SIMD2<Float>) -> Float {
                if simd_distance_squared(p, at) > 0.04 {
                    at = p
                    h = height(p.x, p.y)
                }
                return h - home
            }
        }

        private static let live = OSAllocatedUnfairLock<[Entry]>(initialState: [])

        /// A vehicle parked at the kerb: where it stands, and its nodes in full and in its far version.
        struct Parked: @unchecked Sendable {
            weak var full: SCNNode?
            weak var far: SCNNode?
            let at: SIMD3<Float>
        }

        private static let parked = OSAllocatedUnfairLock<[Parked]>(initialState: [])
        /// A parked vehicle is drawn in full within this distance of the rider, and back to its far version a little
        /// further out: there a wheel is a few pixels across.
        static let parkedNear: Float = 60, parkedRelease: Float = 70

        /// Shows each parked vehicle in full or far, by how near `you` are (render thread).
        static func show(from you: SIMD3<Float>) {
            let list = parked.withLock { l -> [Parked] in
                l.removeAll { $0.full == nil }
                return l
            }
            for v in list {
                guard let full = v.full, let far = v.far else { continue }
                let near = simd_distance(v.at, you) < (full.isHidden ? parkedNear : parkedRelease)
                guard near == full.isHidden else { continue }
                full.isHidden = !near
                far.isHidden = near
            }
        }

        private static let vehicles = OSAllocatedUnfairLock<[String: (lit: GeometryBox?, glow: GeometryBox?, textured: [(key: String, box: GeometryBox)])]>(initialState: [:])

        /// A vehicle parked where `n` stands, its meshes shared by every one like it. Far to begin with; the ride shows
        /// it in full as you come near (`show`). One without a far version is in full at any distance.
        @MainActor private static func park(_ ref: String, on n: SCNNode, design: RouteDesign, mats: WorldMaterials) {
            let library = MapPlacements.library(design), pixelArt = design.theme?.pixelArt ?? false
            func made(_ level: ModelLibrary.Level) -> SCNNode? {
                let key = ref + level.rawValue
                let geos = vehicles.withLock { $0[key] } ?? {
                    guard let v = VehicleModel.file(ref, level) else { return (nil, nil, []) }
                    let made = (lit: v.props.makeGeometry(), glow: v.glow.makeGeometry(),
                                textured: v.textured.sorted { $0.key < $1.key }.compactMap { k, m in m.makeGeometry().map { (key: k, box: $0) } })
                    vehicles.withLock { $0[key] = made }
                    ModelLibrary.onRelease("life-copies") { release() }
                    return made
                }()
                let holder = SCNNode()
                func hang(_ g: GeometryBox?, _ m: SCNMaterial, shadow: Bool) {
                    guard let g else { return }
                    let child = SCNNode(geometry: shared(g, m))
                    child.castsShadow = shadow
                    holder.addChildNode(child)
                }
                hang(geos.lit, mats.props, shadow: level != .far)
                hang(geos.glow, mats.glow, shadow: false)
                for t in geos.textured { hang(t.box, ModelTextureShader.material(t.key, library: library, pixelArt: pixelArt, mats: mats), shadow: level != .far) }
                return holder.childNodes.isEmpty ? nil : holder
            }
            guard let full = made(.near) else { return }
            n.addChildNode(full)
            guard ModelLibrary.model(ref, exactly: .far) != nil, let far = made(.far) else { return }
            full.isHidden = true
            n.addChildNode(far)
            let p = n.simdTransform.columns.3
            let entry = Parked(full: full, far: far, at: SIMD3(p.x, p.y, p.z))
            parked.withLock { $0.append(entry) }
        }
        private static let geometry = OSAllocatedUnfairLock<[String: (slots: [(MapPlacements.Slot, GeometryBox)], animated: GeometryBox?)]>(initialState: [:])

        /// Moves every live copy (render thread).
        static func update(_ t: Double) {
            let list = live.withLock { l -> [Entry] in
                l.removeAll { $0.node == nil }
                return l
            }
            for e in list {
                guard let n = e.node else { continue }
                if case .graze(let g) = e.way {
                    // Where it has wandered to, on the ground there, facing the way it went; its head down to graze.
                    let pose = g.pose(at: t, seed: seed(e.phase))
                    var m = e.base * .place(SIMD3(Float(pose.x), 0, Float(pose.z)), yaw: Float(pose.yaw))
                    if let ground = e.ground { m.columns.3.y += ground.rise(SIMD2(m.columns.3.x, m.columns.3.z)) }
                    n.simdTransform = m
                    e.head?.simdOrientation = simd_quatf(angle: -Float(pose.dip), axis: SIMD3(1, 0, 0))
                    continue
                }
                n.simdTransform = e.base * offset(e.way, t, phase: e.phase)
            }
        }

        /// How far a copy is from where it stands at `t`, in its own frame.
        static func offset(_ way: LifeBook.Way, _ t: Double, phase: Double) -> simd_float4x4 {
            switch way {
            case .pop(let depth, let period, let hidden):
                let u = MapLife.turn(t, period: period, phase: phase)
                // Down for `hidden` of the cycle, then up, sliding a quarter of a second each way.
                let slide = min(0.25 / period, 0.5 * min(hidden, 1 - hidden))
                var down = 0.0
                if u < hidden {
                    down = 1
                } else if u < hidden + slide {
                    down = 1 - (u - hidden) / slide
                } else if u > 1 - slide {
                    down = (u - (1 - slide)) / slide
                }
                return .place(SIMD3(0, -Float(down * depth), 0))
            case .roll(let distance, let period, let radius):
                let u = MapLife.turn(t, period: period, phase: phase)
                let x = Float(distance * (0.5 - 0.5 * cos(2 * .pi * u)))
                // Turned as a ball rolls (a radian for each radius it goes), about its middle, `radius` up, not its foot.
                let turn = simd_float4x4(simd_quatf(angle: -x / Float(radius), axis: SIMD3(0, 0, 1)))
                let lift = simd_float4x4.place(SIMD3(0, Float(radius), 0)), drop = simd_float4x4.place(SIMD3(0, -Float(radius), 0))
                return .place(SIMD3(x, 0, 0)) * lift * turn * drop
            case .graze(let g):
                // Where it has wandered to and the way it faces (its head's dip is `grazePose`'s).
                let p = g.pose(at: t, seed: seed(phase))
                return .place(SIMD3(Float(p.x), 0, Float(p.z)), yaw: Float(p.yaw))
            }
        }

        /// A placed copy of a `moving` model as a node of its own (the caller adds it where the copy belongs), moved from
        /// now on while it's in the scene. `transform` places it in the frame of the node it's added to (its size too);
        /// `tints` colours its tint materials for this copy alone; `ground`, the ground's height at a world x, z, is what a
        /// grazing copy walks on (the node it's added to standing at the world's origin). Main thread.
        @MainActor static func copy(_ model: String, _ transform: simd_float4x4, design: RouteDesign, mats: WorldMaterials,
                                    tints: [String: SIMD3<Float>] = [:], ground: ((Float, Float) -> Float)? = nil) -> SCNNode {
            let n = SCNNode()
            n.simdTransform = transform
            guard let book = MapLife.book(design), let library = MapPlacements.library(design),
                  let spec = book.moving.first(where: { ($0.model.contains(":") ? $0.model : library + ":" + $0.model) == model }) else {
                // Not one that moves: a vehicle parked at the kerb (`RouteDressing.cityStreet`).
                park(model, on: n, design: design, mats: mats)
                return n
            }
            // A copy in colours of its own has meshes of its own; the rest share theirs. Everything it's made of: what
            // sways or flutters, and its textured faces too.
            func made(_ m: ModelLibrary.Model?, _ key: String) -> (slots: [(MapPlacements.Slot, GeometryBox)], animated: GeometryBox?) {
                guard tints.isEmpty else {
                    var s = ModelLibrary.Sink()
                    m?.add(to: &s, matrix_identity_float4x4, tints: tints)
                    return MapPlacements.geometry(s, library: library)
                }
                if let hit = geometry.withLock({ $0[key] }) { return hit }
                var s = ModelLibrary.Sink()
                m?.add(to: &s, matrix_identity_float4x4)
                let made = MapPlacements.geometry(s, library: library)
                geometry.withLock { $0[key] = made }
                ModelLibrary.onRelease("life-copies") { release() }
                return made
            }
            let pixelArt = design.theme?.pixelArt ?? false
            func hang(_ m: (slots: [(MapPlacements.Slot, GeometryBox)], animated: GeometryBox?), on node: SCNNode) {
                for (slot, g) in m.slots {
                    let n = SCNNode(geometry: shared(g, MapPlacements.material(slot, library: library, pixelArt: pixelArt, mats: mats)))
                    n.castsShadow = slot.solid
                    node.addChildNode(n)
                }
                if let g = m.animated { node.addChildNode(SCNNode(geometry: shared(g, mats.animated))) }
            }
            // A grazing copy's `head` part is a node of its own at its pivot, to dip; the rest of it is one.
            var head: SCNNode?
            // (A herd of them: on Ultra, their most detailed version only where it's a light one.)
            let full = ModelLibrary.many(model)
            if case .graze = spec.way, let full, let part = full.part("head") {
                var body = full, alone = full, own = part
                body.parts.removeAll { $0.name == "head" }
                own.pivot = .zero
                alone.parts = [own]
                hang(made(body, model + "#body"), on: n)
                let h = SCNNode()
                h.name = "head"
                h.simdPosition = part.pivot
                n.addChildNode(h)
                hang(made(alone, model + "#head"), on: h)
                head = h
            } else {
                hang(made(full, model), on: n)
            }
            // Each copy in its own time, from where it stands.
            let p = transform.columns.3
            let phase = Double(fract(sin(p.x * 12.9898 + p.z * 78.233) * 43758.547))
            var entry = Entry(node: n, base: transform, way: spec.way, phase: phase)
            if case .graze = spec.way {
                entry.head = head
                entry.ground = ground.map { Ground($0, home: SIMD2(p.x, p.z)) }
            }
            let made = entry
            live.withLock { $0.append(made) }
            return n
        }

        @MainActor private static func shared(_ g: GeometryBox, _ m: SCNMaterial) -> SCNGeometry {
            let copy = g.geometry.copy() as! SCNGeometry
            copy.materials = [m]
            return copy
        }

        /// Lets go of the copies and their geometry (a world going: `ModelLibrary.release`).
        static func release() {
            live.withLock { $0 = [] }
            geometry.withLock { $0 = [:] }
            parked.withLock { $0 = [] }
            vehicles.withLock { $0 = [:] }
        }

        private static func fract(_ x: Float) -> Float { x - x.rounded(.down) }

        /// A copy's own seed for its wanders, from its phase (where it stands).
        static func seed(_ phase: Double) -> UInt64 { UInt64(max(0, min(phase, 1)) * 4_294_967_295) }
    }
}
