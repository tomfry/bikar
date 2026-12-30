import Foundation
import simd
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// The code that builds the island's roadside scenes, kept in the tests only as the source `SceneBake` bakes the
/// scenes from (`Maps/velora/scenes/*.json`, the base's `scene-<name>.obj`): to change a scene, change its builder here
/// and bake again (SceneBake's header says how). The app draws the files (`RoadsideScenes`), and nothing here is part
/// of it.
enum SceneBuilders {
    enum Kind: UInt8, Sendable, CaseIterable {
        // The coast.
        case fishersBeach, beachDay, promenade, groynes, coastSign, lobsterPots, netRack
        // Farmland and the vineyards.
        case farmstead, sheepFold, cowPasture, orchard, vineHut, hayCart, shrine, troughGate, milkStand, scarecrow, well, produceStall
        // The forest.
        case sawmill, footbridge, timberLanding, feedingRack, jetty, mushroomBank, forestrySign, stumps
        // The mountains.
        case alpHut, hayBarn, ibexRocks, avalancheFences, skiLift, snowCat, marmots, waySign, woodStore, snowman
        // The desert.
        case fuelStop, windPump, dryWash, rockStacks, rustyTruck, cactusStand, tumbleweeds, mileMarker
        // The Neon Quarter.
        case holoBoard, antennaMast, pipeRack, chargeDock, signCluster, ventStack
        // Mars.
        case landingPad, cargoYard, dishCluster, greenhouse, pipeRun, weatherStation, roverTracks, sampleCache
        // Places that deserve one, whatever the country.
        case fingerpost, summit, bridgehead
    }

    /// One scene: what it is, where its middle is, and the frame it's built in (x away from the road, z along it).
    struct Site: Sendable {
        var kind: Kind
        var p: SIMD2<Float>
        var yaw: Float
        var radius: Float
        /// From the road's centre line to the scene's middle.
        var roadDist: Float
        var seed: UInt64
        var road: Int
        var s: Double
        /// Which side of the road it's on (1 right, −1 left).
        var side: Float
        var biome: Biome
        var snowy: Bool
        var flavour: TerrainWorld.Flavour
        /// A fingerpost's arms: the way each road leaves the junction (yaw in the scene's frame).
        var arms: [Float] = []
    }
}

extension SceneBuilders {
    typealias V3 = SIMD3<Float>
    typealias Chunk = RouteDressing.Chunk

    static func c(_ hex: UInt32, _ k: Float = 1) -> V3 { Atmosphere.lin(hex, k) }

    /// A scene's frame: x away from the road, z along it, y up from the ground at its middle.
    struct Kit {
        let site: Site
        let o: V3
        let yaw: Float
        let cs: Float
        let sn: Float
        var rng: SeededRNG
        /// The ground's height at a world x, z.
        let ground: (Float, Float) -> Float
        /// The sea's level and the lake's, for the scenes at the water's edge.
        let water: Float?
        let lake: Float?
        /// How a house at a point is built.
        let look: (V3) -> HouseLook

        init(_ w: WorldModel, _ site: Site) {
            self.init(site, ground: { w.ground($0, $1).h }, water: w.waterLevel, lake: w.lakeLevels.first,
                      look: { HouseStyles.look(w, at: $0) })
        }

        init(_ site: Site, ground: @escaping (Float, Float) -> Float, water: Float?, lake: Float?, look: @escaping (V3) -> HouseLook) {
            self.site = site
            self.ground = ground
            self.water = water
            self.lake = lake
            self.look = look
            o = V3(site.p.x, ground(site.p.x, site.p.y), site.p.y)
            yaw = site.yaw
            cs = cos(site.yaw)
            sn = sin(site.yaw)
            rng = SeededRNG(seed: site.seed)
        }

        func at(_ x: Float, _ y: Float, _ z: Float) -> V3 { o + V3(x * cs + z * sn, y, -x * sn + z * cs) }
        /// The point on the ground at (x, z), lifted by `lift`.
        func on(_ x: Float, _ z: Float, _ lift: Float = 0) -> V3 {
            let q = at(x, 0, z)
            return V3(q.x, ground(q.x, q.z) + lift, q.z)
        }
        var xAxis: V3 { V3(cs, 0, -sn) }
        var zAxis: V3 { V3(sn, 0, cs) }
        mutating func f(_ a: Float, _ b: Float) -> Float { Float.random(in: a...b, using: &rng) }
        mutating func n(_ a: Int, _ b: Int) -> Int { Int.random(in: a...b, using: &rng) }
        mutating func chance(_ p: Float) -> Bool { Float.random(in: 0..<1, using: &rng) < p }
        mutating func pick<T>(_ a: [T]) -> T { a[Int.random(in: 0..<a.count, using: &rng)] }
        /// How far (x, ·) is from the road's edge.
        func edge(_ x: Float) -> Float { site.roadDist + x - RouteMap.halfWidth }
        /// Near enough the road for fine detail; near enough for an authored model's full version.
        func fine(_ x: Float) -> Bool { edge(x) < 25 }
        func close(_ x: Float) -> Bool { edge(x) < 7 }
        /// The end of the scene riders come to first (+1: its +z end).
        var from: Float { site.side > 0 ? 1 : -1 }
    }

    /// A frame for one thing in a scene, turned its own way.
    struct Local {
        let p: V3
        let yaw: Float
        let cs: Float
        let sn: Float
        init(_ p: V3, _ yaw: Float) { self.p = p; self.yaw = yaw; cs = cos(yaw); sn = sin(yaw) }
        func at(_ x: Float, _ y: Float, _ z: Float) -> V3 { p + V3(x * cs + z * sn, y, -x * sn + z * cs) }
    }

    static func build(_ ch: inout Chunk, _ w: WorldModel, _ site: Site) {
        var k = Kit(w, site)
        build(&ch, &k)
    }

    static func build(_ ch: inout Chunk, _ k: inout Kit) {
        switch k.site.kind {
        case .fishersBeach: fishersBeach(&ch, &k)
        case .beachDay: beachDay(&ch, &k)
        case .promenade: promenade(&ch, &k)
        case .groynes: groynes(&ch, &k)
        case .coastSign: coastSign(&ch, &k)
        case .lobsterPots: lobsterPots(&ch, &k)
        case .netRack: netRackScene(&ch, &k)
        case .farmstead: farmstead(&ch, &k)
        case .sheepFold: sheepFold(&ch, &k)
        case .cowPasture: cowPasture(&ch, &k)
        case .orchard: orchard(&ch, &k)
        case .vineHut: vineHut(&ch, &k)
        case .hayCart: hayCart(&ch, &k)
        case .shrine: shrine(&ch, &k)
        case .troughGate: troughGate(&ch, &k)
        case .milkStand: milkStand(&ch, &k)
        case .scarecrow: scarecrow(&ch, &k)
        case .well: well(&ch, &k)
        case .produceStall: produceStall(&ch, &k)
        case .sawmill: sawmill(&ch, &k)
        case .footbridge: footbridge(&ch, &k)
        case .timberLanding: timberLanding(&ch, &k)
        case .feedingRack: feedingRack(&ch, &k)
        case .jetty: jetty(&ch, &k)
        case .mushroomBank: mushroomBank(&ch, &k)
        case .forestrySign: forestrySign(&ch, &k)
        case .stumps: stumps(&ch, &k)
        case .alpHut: alpHut(&ch, &k)
        case .hayBarn: hayBarn(&ch, &k)
        case .ibexRocks: ibexRocks(&ch, &k)
        case .avalancheFences: avalancheFences(&ch, &k)
        case .skiLift: skiLift(&ch, &k)
        case .snowCat: snowCat(&ch, &k)
        case .marmots: marmots(&ch, &k)
        case .waySign: waySign(&ch, &k)
        case .woodStore: woodStore(&ch, &k)
        case .snowman: snowman(&ch, &k)
        case .fuelStop: fuelStop(&ch, &k)
        case .windPump: windPump(&ch, &k)
        case .dryWash: dryWash(&ch, &k)
        case .rockStacks: rockStacks(&ch, &k)
        case .rustyTruck: rustyTruck(&ch, &k)
        case .cactusStand: cactusStand(&ch, &k)
        case .tumbleweeds: tumbleweeds(&ch, &k)
        case .mileMarker: mileMarker(&ch, &k)
        case .holoBoard: holoBoard(&ch, &k)
        case .antennaMast: antennaMast(&ch, &k)
        case .pipeRack: pipeRack(&ch, &k)
        case .chargeDock: chargeDock(&ch, &k)
        case .signCluster: signCluster(&ch, &k)
        case .ventStack: ventStack(&ch, &k)
        case .landingPad: landingPad(&ch, &k)
        case .cargoYard: cargoYard(&ch, &k)
        case .dishCluster: dishCluster(&ch, &k)
        case .greenhouse: greenhouse(&ch, &k)
        case .pipeRun: pipeRun(&ch, &k)
        case .weatherStation: weatherStation(&ch, &k)
        case .roverTracks: roverTracks(&ch, &k)
        case .sampleCache: sampleCache(&ch, &k)
        case .fingerpost: fingerpost(&ch, &k)
        case .summit: summit(&ch, &k)
        case .bridgehead: bridgehead(&ch, &k)
        }
    }

    // MARK: Pieces

    /// A wall along the ground from a to b (x, z in the scene's frame), in lengths that follow the ground.
    static func wallRun(_ m: inout MeshData, _ k: Kit, _ a: SIMD2<Float>, _ b: SIMD2<Float>, height: Float = 1.0, thick: Float = 0.55,
                        _ col: V3, cap: V3? = nil) {
        let len = simd_distance(a, b)
        guard len > 0.2 else { return }
        let n = max(1, Int((len / 3.2).rounded(.up)))
        let turn = k.yaw + atan2(b.x - a.x, b.y - a.y)
        for i in 0..<n {
            let mid = a + (b - a) * ((Float(i) + 0.5) / Float(n))
            let shade = 0.92 + 0.16 * Noise.cell(Int32(mid.x * 3 + k.o.x), Int32(mid.y * 3 + k.o.z), 5)
            m.box(k.on(mid.x, mid.y, -0.3), V3(thick, height + 0.3, len / Float(n) + 0.06), yaw: turn, col * shade, top: cap)
        }
    }

    /// A post-and-rail fence from a to b.
    static func railFence(_ m: inout MeshData, _ k: Kit, _ a: SIMD2<Float>, _ b: SIMD2<Float>, _ col: V3, rails: [Float] = [0.5, 1.0]) {
        let len = simd_distance(a, b)
        guard len > 0.5 else { return }
        let n = max(1, Int((len / 3).rounded()))
        var last: V3?
        for i in 0...n {
            let q = a + (b - a) * (Float(i) / Float(n))
            let g = k.on(q.x, q.y)
            m.box(g - V3(0, 0.2, 0), V3(0.13, 1.4, 0.13), yaw: k.yaw, col)
            if let l = last { for h in rails { m.beam(l + V3(0, h, 0), g + V3(0, h, 0), width: 0.08, col * 1.08) } }
            last = g
        }
    }

    /// A five-bar gate hung between two posts, from a to b; `open` swings it back about a.
    static func gate(_ m: inout MeshData, _ k: Kit, _ a: SIMD2<Float>, _ b: SIMD2<Float>, open: Float = 0, _ col: V3, posts: V3) {
        let ga = k.on(a.x, a.y), gb = k.on(b.x, b.y)
        m.box(ga - V3(0, 0.2, 0), V3(0.3, 1.55, 0.3), yaw: k.yaw, posts)
        m.box(gb - V3(0, 0.2, 0), V3(0.3, 1.55, 0.3), yaw: k.yaw, posts)
        // The leaf, swung about its hinge.
        let d = b - a
        let turned = SIMD2(d.x * cos(open) - d.y * sin(open), d.x * sin(open) + d.y * cos(open)) * 0.94
        let e = a + turned
        let ge = V3(k.at(e.x, 0, e.y).x, ga.y + (gb.y - ga.y) * 0.94, k.at(e.x, 0, e.y).z)
        for h: Float in [0.25, 0.55, 0.85, 1.15] { m.beam(ga + V3(0, h, 0), ge + V3(0, h, 0), width: 0.07, col) }
        m.beam(ga + V3(0, 0.25, 0), ge + V3(0, 1.15, 0), width: 0.06, col)
        m.beam(ge + V3(0, 0.15, 0), ge + V3(0, 1.25, 0), width: 0.09, col)
    }

    // MARK: The animals: the base's models

    /// A model a scene places whole (an animal, a person, a vehicle, a tree), as a test bakes the scenes into files
    /// (`recording`): its reference, where it stands, its turn, size and colours.
    struct Placed: Sendable {
        var ref: String
        var at: V3
        var yaw: Float
        var scale: Float
        var tints: [String: V3]
    }
    final class Recorder: @unchecked Sendable { var placed: [Placed] = [] }
    /// While set (a bake), the models a scene places are noted here rather than copied into its meshes.
    @TaskLocal static var recording: Recorder?

    /// One of the files' models (`ModelAsset.place`), or noted while baking.
    static func asset(_ ref: String, far: Bool = false, _ props: inout MeshData, _ glow: inout MeshData, _ p: V3, yaw: Float, scale: Float = 1,
                      colours: [String: V3] = [:]) {
        if let r = recording {
            var tints: [String: V3] = [:]
            for (k, v) in colours { tints[ModelAsset.slots[k] ?? k] = v }
            r.placed.append(Placed(ref: ref.contains(":") ? ref : "base:" + ref, at: p, yaw: yaw, scale: scale, tints: tints))
            return
        }
        ModelAsset.place(ref, far: far, &props, &glow, p, yaw: yaw, scale: scale, colours: colours)
    }

    /// One of the ground's props (`PropKit`), or noted while baking.
    static func kitProp(_ m: inout MeshData, _ kind: PropKit.Kind, far: Bool, _ p: V3, yaw: Float, scale: Float) {
        if let r = recording {
            r.placed.append(Placed(ref: "base:" + (PropKit.models[kind]?.file ?? ""), at: p, yaw: yaw, scale: scale, tints: [:]))
            return
        }
        m.append(PropKit.library.mesh(kind, far: far), .place(p, yaw: yaw, scale: scale))
    }

    /// A base model copied into a mesh at `p`, facing `yaw` (front towards -z before turning), its lit faces in
    /// `m`; `fine` false for its far version where it has one; tints in `tints`' colours.
    static func model(_ m: inout MeshData, _ name: String, fine: Bool = true, _ p: V3, yaw: Float, scale: Float = 1, tints: [String: V3] = [:]) {
        if let r = recording {
            r.placed.append(Placed(ref: "base:" + name, at: p, yaw: yaw, scale: scale, tints: tints))
            return
        }
        guard let model = (fine ? nil : ModelLibrary.model("base:" + name, .far)) ?? ModelLibrary.model("base:" + name) else { return }
        var glow = MeshData(), sway = MeshData()
        model.append(&m, &glow, sway: &sway, .place(p, yaw: yaw, scale: scale), tints: tints)
    }

    static let cowCoats = ["friesian", "chestnut-and-white", "jersey", "black"]

    static func sheep(_ m: inout MeshData, _ p: V3, yaw: Float, scale s: Float = 1, grazing: Bool = false, dark: Bool = false, fine: Bool = true) {
        model(&m, "sheep" + (dark ? "-black" : "") + (grazing ? "-grazing" : ""), fine: fine, p, yaw: yaw, scale: s)
    }
    static func cow(_ m: inout MeshData, _ p: V3, yaw: Float, coat: Int, grazing: Bool = false, fine: Bool = true) {
        model(&m, "cow-" + cowCoats[coat % cowCoats.count] + (grazing ? "-grazing" : ""), fine: fine, p, yaw: yaw)
    }
    static func ibex(_ m: inout MeshData, _ p: V3, yaw: Float, scale s: Float = 1) { model(&m, "ibex", p, yaw: yaw, scale: s) }
    static func marmot(_ m: inout MeshData, _ p: V3, yaw: Float, upright: Bool, scale s: Float = 1) {
        model(&m, upright ? "marmot-upright" : "marmot", p, yaw: yaw, scale: s)
    }
    static func hen(_ m: inout MeshData, _ p: V3, yaw: Float, _ col: V3) { model(&m, "hen", p, yaw: yaw, tints: ["paint": col]) }
    /// A heron standing in the shallows.
    static func heron(_ m: inout MeshData, _ p: V3, yaw: Float) { model(&m, "heron", p, yaw: yaw) }

    /// One of the authored people, in their own colours; the light version unless they're right by the road.
    static func person(_ ch: inout Chunk, _ k: inout Kit, _ name: String, x: Float, z: Float, yaw: Float) {
        let shirts: [UInt32] = [0xC8402E, 0x2E6FB8, 0xE8E0C8, 0x3A8A5A, 0xE0A030, 0x6A4E8A, 0x2A2A30, 0xD86A8A]
        let trousers: [UInt32] = [0x2E3440, 0x6A5A48, 0x3A4A6A, 0x8A8A80]
        let colours = ["shirt": c(k.pick(shirts)), "trousers": c(k.pick(trousers))]
        asset(name, far: !k.close(x), &ch.props, &ch.glow, k.on(x, z), yaw: k.yaw + yaw, colours: colours)
    }

    static func dog(_ ch: inout Chunk, _ k: Kit, x: Float, z: Float, yaw: Float) {
        asset("dog", far: !k.close(x), &ch.props, &ch.glow, k.on(x, z), yaw: k.yaw + yaw)
    }

    /// A small open boat on the ground: keel down on props, or turned over for the winter.
    static func dinghy(_ m: inout MeshData, _ p: V3, yaw: Float, length: Float = 4.2, beam: Float = 1.5, _ hull: V3, upturned: Bool) {
        let l = Local(p, yaw)
        let r = beam / 2
        let y: Float = upturned ? 0.22 : 0.42
        m.frustum(l.at(0, y + 0.1, -length / 2), l.at(0, y, -length * 0.08), r0: 0.07, r1: r, sides: 7, hull)
        m.frustum(l.at(0, y, -length * 0.08), l.at(0, y, length / 2), r0: r, r1: r * 0.62, sides: 7, hull)
        if upturned {
            m.box(l.at(0, y + r - 0.04, 0.1), V3(0.09, 0.1, length * 0.8), yaw: yaw, hull * 0.6)
        } else {
            let wood = c(0x8A6A48)
            m.box(l.at(0, y + r * 0.55, 0.15), V3(beam * 0.96, 0.07, length * 0.72), yaw: yaw, wood)
            for z: Float in [-0.5, 0.9] { m.box(l.at(0, y + r * 0.55, z), V3(beam * 0.94, 0.16, 0.28), yaw: yaw, wood * 1.15) }
            for x: Float in [-r * 0.8, r * 0.8] { m.beam(l.at(x, y, 0.6), l.at(x * 1.5, 0, 0.9), width: 0.08, wood) }
        }
    }

    /// Nets hung to dry on a rail between posts, floats along the foot. From a to b in the scene's frame.
    static func netRack(_ m: inout MeshData, _ k: Kit, _ a: SIMD2<Float>, _ b: SIMD2<Float>) {
        let wood = c(0x7A6248), net = c(0x2F5D62), float = c(0xE8742A)
        let n = max(2, Int(simd_distance(a, b) / 2.2))
        var last: V3?
        for i in 0...n {
            let q = a + (b - a) * (Float(i) / Float(n))
            let g = k.on(q.x, q.y)
            m.box(g - V3(0, 0.2, 0), V3(0.11, 2.4, 0.11), yaw: k.yaw, wood)
            if let l = last {
                m.beam(l + V3(0, 2.1, 0), g + V3(0, 2.1, 0), width: 0.07, wood)
                m.panel(l + V3(0, 0.5, 0), g + V3(0, 0.5, 0), l + V3(0, 2.05, 0), g + V3(0, 2.05, 0), i % 2 == 0 ? net : net * 1.25)
                for t: Float in [0.25, 0.75] { m.box(l + (g - l) * t + V3(0, 0.42, 0), V3(0.14, 0.14, 0.14), yaw: k.yaw, float) }
            }
            last = g
        }
    }

    /// Lobster pots stacked two high, with their buoys and a coil of rope.
    static func pots(_ m: inout MeshData, _ k: inout Kit, x: Float, z: Float, count: Int) {
        let lath = c(0x9A7B4F), end = c(0x3E4A44)
        var placed = 0
        var row = 0
        while placed < count {
            let inRow = max(1, 3 - row)
            for i in 0..<inRow where placed < count {
                let g = k.on(x + Float(row) * 0.05, z + (Float(i) - Float(inRow - 1) / 2) * 0.82)
                m.box(g + V3(0, Float(row) * 0.44, 0), V3(0.55, 0.42, 0.74), yaw: k.yaw + k.f(-0.12, 0.12), lath, top: end)
                placed += 1
            }
            row += 1
        }
        for i in 0..<3 {
            let g = k.on(x + 0.75 + Float(i) * 0.1, z - 0.8 + Float(i) * 0.45)
            m.prism(g, r0: 0.16, r1: 0.1, height: 0.34, sides: 5, c([0xE0303A, 0xF4D03A, 0xF2F2F2][i]))
        }
        m.prism(k.on(x - 0.2, z + 1.5), r0: 0.36, r1: 0.3, height: 0.13, sides: 7, c(0xB89868), top: c(0x8A7048))
    }

    static func crate(_ m: inout MeshData, _ p: V3, _ s: Float, yaw: Float, _ col: V3, top: V3? = nil) {
        m.box(p, V3(s, s * 0.62, s * 1.3), yaw: yaw, col, top: top ?? col * 1.15)
    }

    static func drum(_ m: inout MeshData, _ p: V3, _ col: V3) {
        m.prism(p, r0: 0.3, r1: 0.3, height: 0.88, sides: 7, col, top: col * 0.75)
    }

    static func bench(_ m: inout MeshData, _ p: V3, yaw: Float, _ wood: V3, legs: V3) {
        let l = Local(p, yaw)
        for z: Float in [-0.65, 0.65] { m.box(l.at(0, 0, z), V3(0.4, 0.44, 0.08), yaw: yaw, legs) }
        m.box(l.at(0, 0.44, 0), V3(0.44, 0.06, 1.6), yaw: yaw, wood)
        m.box(l.at(0.2, 0.62, 0), V3(0.05, 0.34, 1.6), yaw: yaw, wood)
    }

    /// A lamp column with a lit globe (no pool of light of its own: it's furniture).
    static func lampColumn(_ ch: inout Chunk, _ p: V3, height: Float, _ col: V3, light: V3) {
        ch.props.prism(p - V3(0, 0.2, 0), r0: 0.11, r1: 0.07, height: height + 0.2, sides: 5, col)
        ch.props.prism(p + V3(0, height, 0), r0: 0.2, r1: 0.14, height: 0.08, sides: 6, col)
        ch.glow.prism(p + V3(0, height + 0.08, 0), r0: 0.2, r1: 0.16, height: 0.34, sides: 6, light, top: light * 1.2)
        ch.props.prism(p + V3(0, height + 0.42, 0), r0: 0.24, r1: 0.02, height: 0.16, sides: 6, col)
    }

    /// A lifebuoy on its post: a red ring facing the road.
    static func lifebuoy(_ m: inout MeshData, _ k: Kit, x: Float, z: Float) {
        let g = k.on(x, z)
        m.box(g - V3(0, 0.2, 0), V3(0.1, 1.7, 0.1), yaw: k.yaw, c(0xF2F2EE))
        m.box(g + V3(0, 0.95, 0), V3(0.12, 0.78, 0.78), yaw: k.yaw, c(0xF2F2EE))
        let hub = g + V3(0, 1.34, 0) - k.xAxis * 0.08
        m.frustum(hub - k.xAxis * 0.05, hub + k.xAxis * 0.05, r0: 0.33, r1: 0.33, sides: 10, c(0xE0303A))
    }

    /// A signpost: a post with an arm down each of `arms` (world yaw of the way it points).
    static func signpost(_ m: inout MeshData, _ p: V3, arms: [Float], post: V3, arm: V3, tip: V3, height: Float = 2.5, length: Float = 1.0, deep: Float = 0.2) {
        m.box(p - V3(0, 0.2, 0), V3(0.12, height + 0.2, 0.12), yaw: arms.first ?? 0, post)
        m.prism(p + V3(0, height, 0), r0: 0.1, r1: 0.02, height: 0.16, sides: 5, post)
        for (i, a) in arms.enumerated() { signArm(&m, p + V3(0, height - 0.3 - Float(i) * (deep + 0.06), 0), yaw: a, arm: arm, tip: tip, length: length, deep: deep) }
    }

    /// One arm of a signpost, its foot at `p`, pointing along `yaw`.
    static func signArm(_ m: inout MeshData, _ p: V3, yaw a: Float, arm: V3, tip: V3, length: Float = 1.0, deep: Float = 0.2) {
        let dir = V3(-sin(a), 0, -cos(a))
        m.box(p + dir * (length / 2 + 0.08), V3(0.05, deep, length), yaw: a, arm)
        m.box(p + dir * (length + 0.1), V3(0.06, deep, 0.14), yaw: a, tip)
    }

    /// One arm of the Quarter's lit fingerpost, its foot at `p`, pointing along `yaw`.
    static func neonArm(_ m: inout MeshData, _ p: V3, yaw a: Float, _ hue: V3) {
        let dir = V3(-sin(a), 0, -cos(a))
        m.box(p + dir * 0.75, V3(0.05, 0.24, 1.3), yaw: a, hue)
        m.box(p + dir * 1.5 + V3(0, 0.02, 0), V3(0.07, 0.2, 0.2), yaw: a + .pi / 4, hue)
    }

    /// A round little tree: an orchard's, or a garden's.
    static func roundTree(_ m: inout MeshData, _ k: inout Kit, _ p: V3, height: Float, crown: Float, _ leaf: V3) {
        m.prism(p - V3(0, 0.2, 0), r0: 0.13, r1: 0.09, height: height - crown * 0.6 + 0.2, sides: 5, c(0x5E4630), cap: false)
        m.blob(p + V3(0, height - crown * 0.25, 0), radius: V3(crown, crown * 0.8, crown), leaf, rng: &k.rng, jitter: 0.16, topColor: leaf * 1.18)
    }

    /// A stack of firewood: split ends showing to the road.
    static func woodpile(_ m: inout MeshData, _ p: V3, yaw: Float, length: Float, height: Float, snow: Bool = false) {
        let l = Local(p, yaw)
        let bark = c(0x7A5A3A), cut = c(0xC9A070)
        m.box(l.at(0, 0, 0), V3(0.55, height, length), yaw: yaw, bark, top: snow ? c(0xF2F6FB) : cut * 0.8)
        m.box(l.at(-0.03, 0.08, 0), V3(0.52, height - 0.2, length - 0.14), yaw: yaw, cut)
        if !snow {
            var z = -length / 2 + 0.3
            while z < length / 2 - 0.2 {
                m.frustum(l.at(-0.3, height + 0.12, z), l.at(0.3, height + 0.12, z), r0: 0.14, r1: 0.14, sides: 5, bark, top: cut)
                z += 0.42
            }
        }
    }

    /// A conical hay rick.
    static func rick(_ m: inout MeshData, _ p: V3, radius r: Float) {
        m.prism(p - V3(0, 0.2, 0), r0: r, r1: r * 0.96, height: r * 0.8 + 0.2, sides: 9, c(0xD8B868))
        m.prism(p + V3(0, r * 0.8, 0), r0: r * 1.06, r1: 0.08, height: r * 0.9, sides: 9, c(0xB89648), top: c(0x9A7A38))
    }

    /// A cart wheel (or a tyre) on its side of the axle `axis`.
    static func wheel(_ m: inout MeshData, _ hub: V3, axis: V3, radius r: Float, width: Float, _ col: V3, hubCol: V3? = nil) {
        m.frustum(hub - axis * (width / 2), hub + axis * (width / 2), r0: r, r1: r, sides: 9, col)
        m.frustum(hub - axis * (width * 0.55), hub + axis * (width * 0.55), r0: r * 0.45, r1: r * 0.45, sides: 6, hubCol ?? col * 1.6)
    }

    /// A simple house: walls, a roof with its ridge along the road, a door and windows to the front. It's built the
    /// way the place builds (HouseStyles): the country's own stone, brick, timber or render and roof, whatever
    /// colours the scene suggests.
    static func house(_ ch: inout Chunk, _ k: Kit, x: Float, z: Float, deep: Float, wide: Float, height: Float, wall: V3, roof: V3,
                      shutter: V3, rise: Float = 2.2, lit: Bool = true) {
        let g = k.on(x, z)
        let base = V3(g.x, min(g.y, k.on(x - deep / 2, z).y, k.on(x + deep / 2, z).y) - 0.3, g.z)
        let look = k.look(base)
        ch.props.box(base, V3(deep, height + 0.3, wide), yaw: k.yaw, look.wall, uv: look.flatUV)
        if let socle = look.socle { ch.props.box(base, V3(deep + 0.1, 1.2, wide + 0.1), yaw: k.yaw, socle.colour, uv: look.socleUV) }
        let r = RouteDressing.houseRoof(&ch, base + V3(0, height + 0.3, 0), depth: deep, frontage: wide, yaw: k.yaw, look: look,
                                        form: look.form == .flat ? .flat : .gable)
        let l = Local(base, k.yaw)
        ch.props.box(l.at(deep * 0.22, height + 0.3 + r * 0.3, wide * 0.28), V3(0.6, r * 0.7 + 1.0, 0.6), yaw: k.yaw, look.chimneyColour, uv: look.chimneyUV)
        let shut = look.shutter ?? shutter
        let front = -deep / 2 - 0.04
        ch.props.box(l.at(front, 0.3, wide * 0.12), V3(0.1, 2.0, 0.95), yaw: k.yaw, shut * 0.7)
        let out = -k.xAxis
        for wz in [-wide * 0.3, wide * 0.36] {
            let at = l.at(front, 1.3, wz)
            if lit { ch.glow.box(at, V3(0.08, 0.95, 0.85), yaw: k.yaw, c(0xFFC870, 0.35)) } else { ch.props.box(at, V3(0.08, 0.95, 0.85), yaw: k.yaw, c(0x223040)) }
            if look.shutter != nil { RouteDressing.shutters(&ch, at: l.at(-deep / 2, 1.25, wz), out: out, width: 0.85, height: 1.05, shut) }
        }
        _ = (wall, roof, rise)
    }

    // MARK: The coast

    /// Where the fishermen work: boats turned over above the tide line, nets drying, pots, fish boxes, oars.
    static func fishersBeach(_ ch: inout Chunk, _ k: inout Kit) {
        let hulls: [UInt32] = [0xD94A3A, 0x2E6FB8, 0xE8E0C8, 0x3A8A5A, 0xE8B33A]
        dinghy(&ch.props, k.on(-4.5, -3.5), yaw: k.yaw + k.f(-0.5, 0.5), c(k.pick(hulls)), upturned: true)
        dinghy(&ch.props, k.on(-1, 3), yaw: k.yaw + 1.2 + k.f(-0.4, 0.4), length: 3.6, beam: 1.35, c(k.pick(hulls)), upturned: true)
        if k.chance(0.6) { dinghy(&ch.props, k.on(4.5, -1), yaw: k.yaw + k.f(1.0, 2.0), length: 4.8, beam: 1.7, c(k.pick(hulls)), upturned: false) }
        // Oars against the nearer boat.
        let oar = c(0xC9A66B)
        for d: Float in [0, 0.3] { ch.props.beam(k.on(-5.4, -2.6 + d), k.on(-4.7, -3.2 + d, 1.0), width: 0.06, oar) }
        netRack(&ch.props, k, SIMD2(-6, 5.5), SIMD2(1, 7.5))
        pots(&ch.props, &k, x: -6.5, z: 1.2, count: k.n(4, 6))
        // Fish boxes, and a winch to haul the boats up.
        for i in 0..<3 { crate(&ch.props, k.on(1.8 + Float(i % 2) * 0.9, -5.5 + Float(i) * 0.5, i == 2 ? 0.4 : 0), 0.7, yaw: k.yaw + k.f(-0.3, 0.3), c(0x3E7FB0), top: c(0xC8D8E0)) }
        let wp = k.on(-7.5, -6.5)
        ch.props.box(wp - V3(0, 0.1, 0), V3(0.7, 0.5, 0.9), yaw: k.yaw, c(0x5A4A3A))
        ch.props.frustum(wp + V3(0, 0.62, 0) - k.zAxis * 0.4, wp + V3(0, 0.62, 0) + k.zAxis * 0.4, r0: 0.2, r1: 0.2, sides: 6, c(0x6E7276))
        ch.props.beam(wp + V3(0, 0.62, 0) + k.zAxis * 0.42, wp + V3(0, 1.0, 0) + k.zAxis * 0.62, width: 0.05, c(0x3A3A3A))
        person(&ch, &k, "man", x: -2.5, z: 5.2, yaw: 2.4)
    }

    /// A bathing beach: the lifeguard's chair, parasols and towels, a windbreak, boards stuck in the sand.
    static func beachDay(_ ch: inout Chunk, _ k: inout Kit) {
        let white = c(0xF4F2EC), red = c(0xE0303A), wood = c(0xC9A66B)
        // The chair: four splayed legs, a seat with a back and a shade, a ladder up the landward side.
        let g = k.on(3, 0)
        let l = Local(g, k.yaw)
        for (x, z) in [(-0.85, -0.7), (0.85, -0.7), (-0.85, 0.7), (0.85, 0.7)] as [(Float, Float)] {
            ch.props.beam(l.at(x, 0, z), l.at(x * 0.55, 2.3, z * 0.7), width: 0.1, white)
        }
        ch.props.box(l.at(0, 2.3, 0), V3(1.15, 0.1, 1.2), yaw: k.yaw, white)
        ch.props.box(l.at(-0.5, 2.4, 0), V3(0.08, 0.8, 1.1), yaw: k.yaw, white)
        for z: Float in [-0.55, 0.55] { ch.props.beam(l.at(-0.5, 2.4, z), l.at(-0.5, 3.7, z), width: 0.06, white) }
        ch.props.box(l.at(0, 3.7, 0), V3(1.5, 0.07, 1.5), yaw: k.yaw, red, top: c(0xF4D03A))
        for i in 0..<4 { ch.props.beam(l.at(-0.95 - Float(3 - i) * 0.12, 0.45 + Float(i) * 0.5, -0.3), l.at(-0.95 - Float(3 - i) * 0.12, 0.45 + Float(i) * 0.5, 0.3), width: 0.05, white) }
        ch.props.box(l.at(0.62, 2.45, 0.45), V3(0.16, 0.2, 0.6), yaw: k.yaw, c(0xF07A2A))
        // Its flag: red over yellow.
        let pole = l.at(0.7, 0, -0.9)
        ch.props.beam(pole, pole + V3(0, 4.6, 0), width: 0.05, white)
        ch.props.panel(pole + V3(0, 4.5, 0), pole + V3(0, 4.5, 0) + k.zAxis * -0.9, pole + V3(0, 4.15, 0), pole + V3(0, 4.15, 0) + k.zAxis * -0.9, red)
        ch.props.panel(pole + V3(0, 4.15, 0), pole + V3(0, 4.15, 0) + k.zAxis * -0.9, pole + V3(0, 3.8, 0), pole + V3(0, 3.8, 0) + k.zAxis * -0.9, c(0xF4D03A))
        // Parasols, each over its towels.
        let shades: [(UInt32, UInt32)] = [(0xE0303A, 0xF4F2EC), (0x2E8FD0, 0xF4F2EC), (0xF4D03A, 0xF07A2A), (0x3AA878, 0xF4F2EC), (0xF07AA0, 0xF4F2EC)]
        let spots: [(Float, Float)] = [(-4.5, -4.5), (-2, 4.5), (-6, 1), (1, -6.5), (-0.5, 0.5)]
        for (i, s) in spots.enumerated() where i < 3 || k.chance(0.6) {
            let p = k.on(s.0 + k.f(-0.6, 0.6), s.1 + k.f(-0.6, 0.6))
            let (a, b) = k.pick(shades)
            ch.props.beam(p, p + V3(0.12, 2.15, 0), width: 0.05, white)
            ch.props.prism(p + V3(0.12, 1.75, 0), r0: 1.3, r1: 0.06, height: 0.48, sides: 8, c(a), top: c(b))
            let turn = k.yaw + k.f(-0.5, 0.5)
            ch.props.box(p + V3(0.7 * cos(turn), 0.02, 0.5), V3(0.85, 0.04, 1.8), yaw: turn, c(k.pick([0x2E8FD0, 0xF4F2EC, 0xF07AA0, 0xF4D03A, 0x3AA878] as [UInt32])))
            if k.chance(0.4) {
                let q = p + V3(-0.8, 0, -0.4)
                ch.props.box(q, V3(0.5, 0.26, 0.5), yaw: turn, c(0xF4F2EC), top: c(0x2E8FD0))
            }
        }
        // A striped windbreak, and boards stuck in the sand.
        for i in 0..<4 {
            let a = k.on(-7.5, -1.5 + Float(i) * 1.2), b = k.on(-7.5, -0.3 + Float(i) * 1.2)
            ch.props.beam(a, a + V3(0, 1.3, 0), width: 0.05, wood)
            if i < 3 { ch.props.panel(a + V3(0, 0.1, 0), b + V3(0, 0.1, 0), a + V3(0, 1.2, 0), b + V3(0, 1.2, 0), i % 2 == 0 ? red : white) }
        }
        for i in 0..<2 {
            let p = k.on(5.5 + Float(i) * 0.7, 4 + Float(i) * 0.5, -0.2)
            ch.props.box(p, V3(0.5, 2.3, 0.08), yaw: k.yaw + 0.3, c(i == 0 ? 0xF4D03A : 0x3AA878), top: white)
        }
        lifebuoy(&ch.props, k, x: -7.5, z: 5)
        person(&ch, &k, "woman", x: -1.2, z: 4.6, yaw: 1.2)
        person(&ch, &k, "child", x: 0.6, z: 2.4, yaw: -2.0)
        // A sandcastle and its bucket.
        let s = k.on(1.4, 2.6)
        ch.props.prism(s, r0: 0.45, r1: 0.3, height: 0.3, sides: 6, c(0xD9C48E))
        ch.props.prism(s + V3(0, 0.3, 0), r0: 0.18, r1: 0.12, height: 0.25, sides: 5, c(0xD9C48E))
        ch.props.prism(s + V3(0.6, 0, 0.2), r0: 0.1, r1: 0.13, height: 0.2, sides: 6, red)
    }

    /// A length of sea wall along the road with lamps, benches looking out, a telescope, steps down to the sand.
    static func promenade(_ ch: inout Chunk, _ k: inout Kit) {
        let stone = c(0xD8D0BE), cap = c(0xEDE6D6), iron = c(0x1F3A34)
        let x: Float = 0
        for (a, b) in [(-20, -3.2), (-0.8, 20)] as [(Float, Float)] {
            wallRun(&ch.props, k, SIMD2(x, a), SIMD2(x, b), height: 0.85, thick: 0.5, stone, cap: cap)
        }
        // Piers at the gap, and steps down beyond it.
        for z: Float in [-3.2, -0.8] { ch.props.box(k.on(x, z, -0.3), V3(0.7, 1.5, 0.7), yaw: k.yaw, stone, top: cap) }
        for i in 0..<3 {
            let p = k.on(x + 0.6 + Float(i) * 0.5, -2)
            ch.props.box(V3(p.x, min(p.y, k.on(x, -2).y - Float(i) * 0.14) - 0.25, p.z), V3(0.5, 0.3, 2.2), yaw: k.yaw, cap * 0.92)
        }
        for z: Float in [-15, -1, 13] {
            lampColumn(&ch, k.on(x - 0.75, z + 1.2), height: 3.5, iron, light: c(0xFFE2B0, 1.1))
        }
        for z: Float in [-9, 7] { bench(&ch.props, k.on(x - 1.0, z), yaw: k.yaw + .pi, c(0x2E6FB8), legs: iron) }
        // A coin telescope on its post.
        let t = k.on(x - 0.9, 3)
        ch.props.prism(t - V3(0, 0.2, 0), r0: 0.12, r1: 0.08, height: 1.4, sides: 6, c(0x6E7276))
        ch.props.frustum(t + V3(0, 1.3, 0) - k.xAxis * 0.25, t + V3(0, 1.38, 0) + k.xAxis * 0.4, r0: 0.11, r1: 0.14, sides: 7, c(0xC8CCD0))
        lifebuoy(&ch.props, k, x: x - 0.7, z: -17.5)
        // The coast path's fingerpost at the end riders reach first.
        let p = k.on(x - 0.9, 18.5 * k.from)
        signpost(&ch.props, p, arms: [k.yaw, k.yaw + .pi], post: c(0xF2F2EE), arm: c(0xF2F2EE), tip: c(0x2E6FB8), height: 2.4)
        if k.chance(0.7) { person(&ch, &k, k.chance(0.5) ? "woman" : "man", x: x - 1.3, z: 4.4, yaw: .pi / 2) }
    }

    /// Timber groynes running down the beach into the sea, a marker on the end of each.
    static func groynes(_ ch: inout Chunk, _ k: inout Kit) {
        let wl = k.water ?? k.o.y
        let timber = c(0x4E3E30), weed = c(0x55684A)
        for (gi, z) in [Float(-11), 0, 11].enumerated() {
            var top = wl + 1.25
            var x: Float = -9
            var i = 0
            while x < 11 {
                let g = k.on(x + 2, z)
                let foot = min(g.y, wl) - 0.7
                if top - foot > 0.25, g.y < top + 0.3 {
                    ch.props.box(V3(g.x, foot, g.z), V3(4.06, top - foot, 0.26), yaw: k.yaw, timber, top: x > 0 ? weed : timber * 1.2)
                    let post = k.on(x, z + 0.24)
                    ch.props.box(V3(post.x, foot, post.z), V3(0.3, top - foot + 0.35, 0.3), yaw: k.yaw, timber * 0.85)
                }
                x += 4
                i += 1
                top -= 0.17
            }
            let end = k.on(11, z)
            ch.props.box(V3(end.x, min(end.y, wl) - 0.7, end.z), V3(0.3, wl + 2.3 - min(end.y, wl) + 0.7, 0.3), yaw: k.yaw, timber * 0.85)
            ch.props.prism(V3(end.x, wl + 2.3, end.z), r0: 0.26, r1: 0.2, height: 0.45, sides: 6, c(gi == 1 ? 0x2E9A4A : 0xE0303A))
        }
        dinghy(&ch.props, k.on(-9.5, 5.5), yaw: k.yaw + k.f(1.1, 2.0), length: 3.6, beam: 1.35, c(k.pick([0xD94A3A, 0x2E6FB8, 0xE8E0C8] as [UInt32])), upturned: true)
    }

    /// The coast path: a fingerpost, a stile in a length of fence, a painted waymark stone.
    static func coastSign(_ ch: inout Chunk, _ k: inout Kit) {
        let wood = c(0x7A6248)
        signpost(&ch.props, k.on(0, 0), arms: [k.yaw + 0.2, k.yaw + .pi - 0.3], post: c(0xF2F2EE), arm: c(0xF2F2EE), tip: c(0x2E6FB8), height: 2.4)
        railFence(&ch.props, k, SIMD2(1.2, -1.8), SIMD2(1.2, 1.8), wood)
        let s = k.on(1.2, 0)
        ch.props.box(s + V3(0, 0.38, 0), V3(1.3, 0.07, 0.34), yaw: k.yaw, wood * 1.15)
        ch.props.box(s - V3(0, 0.1, 0), V3(0.1, 1.9, 0.1), yaw: k.yaw, wood)
        let stone = k.on(-0.6, 1.5)
        ch.props.box(stone - V3(0, 0.1, 0), V3(0.4, 0.6, 0.3), yaw: k.yaw + 0.3, c(0xB8B0A0), top: c(0xF4D03A))
    }

    /// A fisherman's store by the road: pots, buoys on a pole, an anchor, a coil of rope, fish boxes.
    static func lobsterPots(_ ch: inout Chunk, _ k: inout Kit) {
        pots(&ch.props, &k, x: 0, z: 0, count: k.n(5, 7))
        // Buoys strung on a pole.
        let p = k.on(1.3, -1.4)
        ch.props.beam(p, p + V3(0, 2.3, 0), width: 0.07, c(0x7A6248))
        for (i, col) in ([0xE0303A, 0xF2F2F2, 0xF4D03A, 0x2E6FB8] as [UInt32]).enumerated() {
            ch.props.prism(p + V3(0.12 * (i % 2 == 0 ? 1 : -1), 0.9 + Float(i) * 0.33, 0), r0: 0.17, r1: 0.13, height: 0.3, sides: 5, c(col))
        }
        // An anchor on its side.
        let a = k.on(-1.3, 1.3, 0.08)
        let iron = c(0x33373C)
        ch.props.beam(a, a + k.zAxis * 1.3 + V3(0, 0.25, 0), width: 0.09, iron)
        ch.props.beam(a + k.xAxis * -0.45 + V3(0, 0.3, 0), a + k.xAxis * 0.45, width: 0.08, iron)
        ch.props.beam(a + k.zAxis * 1.2 + V3(0, 0.25, 0) - k.xAxis * 0.3, a + k.zAxis * 1.2 + V3(0, 0.25, 0) + k.xAxis * 0.3, width: 0.06, iron)
        for i in 0..<2 { crate(&ch.props, k.on(1.2, 0.8 + Float(i) * 0.95), 0.66, yaw: k.yaw + k.f(-0.2, 0.2), c(0x3E7FB0), top: c(0xC8D8E0)) }
    }

    /// Nets on their rack with a dinghy turned over beside them.
    static func netRackScene(_ ch: inout Chunk, _ k: inout Kit) {
        netRack(&ch.props, k, SIMD2(0.8, -3), SIMD2(0.8, 3))
        dinghy(&ch.props, k.on(-1.3, k.f(-0.8, 0.8)), yaw: k.yaw + k.f(-0.25, 0.25), length: 3.6, beam: 1.3,
               c(k.pick([0xD94A3A, 0x2E6FB8, 0xE8E0C8, 0x3A8A5A] as [UInt32])), upturned: true)
        ch.props.prism(k.on(-0.4, 2.6), r0: 0.36, r1: 0.3, height: 0.13, sides: 7, c(0xB89868), top: c(0x8A7048))
    }

    // MARK: Farmland and the vineyards

    /// The walls and roofs of the country here: ochre and terracotta by the warm coasts, white and slate round the
    /// lake, timber in the mountains.
    static func palette(_ k: inout Kit) -> (wall: V3, roof: V3, shutter: V3, stone: V3) {
        switch k.site.flavour {
        case .mediterranean:
            return (c(k.pick([0xEAD2A0, 0xE8C9A8, 0xF0E0C0, 0xE0B890] as [UInt32])), c(k.pick([0xB5553A, 0xA8452E, 0xC06A44] as [UInt32])),
                    c(k.pick([0x4E7A5A, 0x3E6A8A, 0x8A3A2E] as [UInt32])), c(0xB8AA90))
        case .alpine:
            return (c(k.pick([0x8A5A34, 0x7A4E2C, 0xE8E2D6] as [UInt32])), c(k.pick([0x4A3A30, 0x5A5048] as [UInt32])), c(0x8A2E2A), c(0x9A9690))
        default:
            return (c(k.pick([0xF2EDE2, 0xE6E0D0, 0xD9E2E6] as [UInt32])), c(k.pick([0x5A5E6A, 0x6A4A40, 0x4E5660] as [UInt32])),
                    c(k.pick([0x2E5A4A, 0x3A4E7A, 0x7A2E2E] as [UInt32])), c(0xA89E8A))
        }
    }

    /// A farm: the house and its barn round a walled yard with an open gate, a rick, a tractor, a trough, hens,
    /// churns at the gate, washing on the line.
    static func farmstead(_ ch: inout Chunk, _ k: inout Kit) {
        let pal = palette(&k)
        house(&ch, k, x: 7, z: -7, deep: 6.5, wide: 9.5, height: 4.4, wall: pal.wall, roof: pal.roof, shutter: pal.shutter)
        // The barn, its doors to the yard.
        let bg = k.on(6, 7.5)
        let barnBase = V3(bg.x, min(bg.y, k.on(2, 7.5).y, k.on(10, 7.5).y) - 0.3, bg.z)
        let timber = k.site.flavour == .mediterranean ? pal.stone : c(0x8A4A32)
        ch.props.box(barnBase, V3(8.5, 4.6, 10.5), yaw: k.yaw, timber)
        ch.props.gable(barnBase + V3(0, 4.6, 0), width: 10.5, depth: 8.5, rise: 2.8, yaw: k.yaw + .pi / 2, c(0x6A6E72), gableColor: timber, overhang: 0.5)
        let bl = Local(barnBase, k.yaw)
        ch.props.box(bl.at(-4.3, 0.3, 0), V3(0.12, 3.3, 3.6), yaw: k.yaw, c(0x3A2A20))
        for s: Float in [-1, 1] {
            ch.props.beam(bl.at(-4.4, 0.4, s * 0.1), bl.at(-4.4, 3.5, s * 1.7), width: 0.1, c(0xE8E2D6))
        }
        ch.props.box(bl.at(-4.3, 4.4, 0), V3(0.1, 1.0, 1.1), yaw: k.yaw, c(0x3A2A20))
        // The yard wall along the road, its gate standing open.
        let wx: Float = -15
        wallRun(&ch.props, k, SIMD2(wx, -14), SIMD2(wx, -2.2), pal.stone, cap: pal.stone * 0.85)
        wallRun(&ch.props, k, SIMD2(wx, 2.2), SIMD2(wx, 14), pal.stone, cap: pal.stone * 0.85)
        wallRun(&ch.props, k, SIMD2(wx, -14), SIMD2(-3, -14), pal.stone, cap: pal.stone * 0.85)
        wallRun(&ch.props, k, SIMD2(wx, 14), SIMD2(-2, 14), pal.stone, cap: pal.stone * 0.85)
        gate(&ch.props, k, SIMD2(wx, -2.2), SIMD2(wx, 2.2), open: -1.25, c(0x8A8E92), posts: pal.stone * 0.9)
        for i in 0..<2 {
            let p = k.on(wx - 0.9, -3.2 - Float(i) * 0.55)
            ch.props.prism(p, r0: 0.2, r1: 0.2, height: 0.55, sides: 7, c(0xA8ACB0))
            ch.props.prism(p + V3(0, 0.55, 0), r0: 0.14, r1: 0.16, height: 0.14, sides: 7, c(0x8A8E92))
        }
        rick(&ch.props, k.on(-8, 9.5), radius: 1.9)
        // The tractor in the yard, the farmer by it and the dog at the gate.
        let tx: Float = -10.5
        asset("tractor", far: !k.close(tx), &ch.props, &ch.glow, k.on(tx, -7), yaw: k.yaw + k.f(0.2, 0.9),
                         colours: ["paint": c(k.pick([0xC8302A, 0x2E7A3A, 0x2E5A9A, 0xE08A2A] as [UInt32]))])
        person(&ch, &k, "man", x: -9.5, z: -4.2, yaw: 2.2)
        dog(&ch, k, x: -13.6, z: 3.2, yaw: .pi / 2 + 0.3)
        // The trough, hens scratching about.
        let tr = k.on(-12.5, 6)
        ch.props.box(tr - V3(0, 0.1, 0), V3(0.7, 0.6, 1.9), yaw: k.yaw, pal.stone * 0.9, top: c(0x4E7C92))
        for _ in 0..<k.n(3, 5) {
            hen(&ch.props, k.on(k.f(-11, -5), k.f(-1.5, 4)), yaw: k.f(0, 6.28), c(k.pick([0xE8E0D0, 0xB8743A, 0x4A3A30] as [UInt32])))
        }
        // Washing on the line beside the house.
        let a = k.on(0.5, -12.4), b = k.on(5.5, -12.4)
        for p in [a, b] { ch.props.beam(p, p + V3(0, 2.0, 0), width: 0.08, c(0x7A6248)) }
        ch.props.beam(a + V3(0, 1.95, 0), b + V3(0, 1.95, 0), width: 0.02, c(0xE8E8E8))
        for i in 0..<4 {
            let t0 = 0.08 + Float(i) * 0.23, t1 = t0 + 0.17
            let p0 = a + (b - a) * t0 + V3(0, 1.93, 0), p1 = a + (b - a) * t1 + V3(0, 1.93, 0)
            let drop = V3(0, k.f(0.6, 1.1), 0)
            ch.props.panel(p0, p1, p0 - drop, p1 - drop, c(k.pick([0xF4F2EC, 0xC8402E, 0x2E6FB8, 0xF4D03A, 0xF4F2EC] as [UInt32])))
        }
    }

    /// A dry-stone fold with its flock: sheep grazing or looking up, a lamb or two, a trough, hurdles by the gate.
    static func sheepFold(_ ch: inout Chunk, _ k: inout Kit) {
        let stone = k.site.flavour == .mediterranean ? c(0xB8AA90) : c(0x9A948A)
        let x0: Float = -9, x1: Float = 9, z0: Float = -8.5, z1: Float = 8.5
        wallRun(&ch.props, k, SIMD2(x0, z0), SIMD2(x0, -1.6), stone)
        wallRun(&ch.props, k, SIMD2(x0, 1.6), SIMD2(x0, z1), stone)
        wallRun(&ch.props, k, SIMD2(x0, z0), SIMD2(x1, z0), stone)
        wallRun(&ch.props, k, SIMD2(x0, z1), SIMD2(x1, z1), stone)
        wallRun(&ch.props, k, SIMD2(x1, z0), SIMD2(x1, z1), stone)
        gate(&ch.props, k, SIMD2(x0, -1.6), SIMD2(x0, 1.6), c(0x8A6A48), posts: stone * 0.85)
        for i in 0..<k.n(6, 9) {
            let x = k.f(x0 + 1.5, x1 - 1.5), z = k.f(z0 + 1.5, z1 - 1.5)
            let lamb = i > 5 && k.chance(0.6)
            sheep(&ch.props, k.on(x, z), yaw: k.f(0, 6.28), scale: lamb ? 0.6 : k.f(0.92, 1.1), grazing: k.chance(0.55), dark: k.chance(0.12), fine: k.fine(x))
        }
        let tr = k.on(x0 + 1.2, 5.5)
        ch.props.box(tr - V3(0, 0.1, 0), V3(0.6, 0.5, 1.7), yaw: k.yaw, stone * 0.85, top: c(0x4E7C92))
        // Hurdles stacked against the wall outside.
        for i in 0..<3 {
            let h = k.on(x0 - 0.5 - Float(i) * 0.12, -4.6)
            ch.props.box(h + V3(0, 0.1, 0), V3(0.06, 1.0, 1.8), yaw: k.yaw + 0.12, c(0x8A6A48))
        }
        if k.chance(0.5) {
            person(&ch, &k, "man", x: x0 - 1.4, z: 3.4, yaw: -.pi / 2)
            dog(&ch, k, x: x0 - 1.8, z: 4.6, yaw: -.pi / 2 + 0.4)
        }
    }

    /// A paddock fenced to the road with a few cows in it, a round trough and a gate.
    static func cowPasture(_ ch: inout Chunk, _ k: inout Kit) {
        let wood = c(0x7A5634)
        let x0: Float = -10, z0: Float = -9.5, z1: Float = 9.5
        railFence(&ch.props, k, SIMD2(x0, z0), SIMD2(x0, -1.8), wood)
        railFence(&ch.props, k, SIMD2(x0, 1.8), SIMD2(x0, z1), wood)
        railFence(&ch.props, k, SIMD2(x0, z0), SIMD2(6, z0), wood)
        railFence(&ch.props, k, SIMD2(x0, z1), SIMD2(6, z1), wood)
        gate(&ch.props, k, SIMD2(x0, -1.8), SIMD2(x0, 1.8), c(0x8A8E92), posts: wood)
        let breed = k.n(0, 3)
        for i in 0..<k.n(4, 6) {
            let x = k.f(x0 + 2, 8), z = k.f(z0 + 2, z1 - 2)
            cow(&ch.props, k.on(x, z), yaw: k.f(0, 6.28), coat: k.chance(0.7) ? breed : breed + i, grazing: k.chance(0.5), fine: k.fine(x))
        }
        let t = k.on(x0 + 1.6, -5.5)
        ch.props.prism(t - V3(0, 0.1, 0), r0: 0.95, r1: 0.95, height: 0.65, sides: 9, c(0x9AA4A8), top: c(0x4E7C92))
        // A salt lick on its post, and a churn stand outside the gate.
        let lick = k.on(-3, 6)
        ch.props.box(lick - V3(0, 0.1, 0), V3(0.12, 0.9, 0.12), yaw: k.yaw, wood)
        ch.props.box(lick + V3(0, 0.8, 0), V3(0.24, 0.2, 0.24), yaw: k.yaw, c(0xE8D8D0))
    }

    /// An orchard: rows of round trees running back from the road, a ladder in one, crates of the pick, a handcart.
    static func orchard(_ ch: inout Chunk, _ k: inout Kit) {
        let warm = k.site.flavour == .mediterranean
        let fruit = c(warm ? k.pick([0xF0A030, 0xF4D03A] as [UInt32]) : k.pick([0xC8302A, 0xD86A3A] as [UInt32]))
        let leaf = c(warm ? 0x4E8A3A : 0x5A9A40)
        var ladderAt: V3?
        for row in 0..<3 {
            for col in 0..<4 {
                let x = -8 + Float(col) * 5.2 + k.f(-0.3, 0.3), z = -6.5 + Float(row) * 6.5 + k.f(-0.3, 0.3)
                let p = k.on(x, z)
                roundTree(&ch.props, &k, p, height: k.f(3.0, 3.8), crown: k.f(1.5, 1.9), leaf * k.f(0.9, 1.1))
                // Fruit showing in the nearest trees.
                if col == 0 {
                    for _ in 0..<4 {
                        let a = k.f(0, 6.28)
                        ch.props.box(p + V3(cos(a) * 1.5, k.f(1.9, 2.9), sin(a) * 1.5), V3(0.2, 0.2, 0.2), yaw: a, fruit)
                    }
                }
                if row == 1, col == 0 { ladderAt = p }
            }
        }
        if let p = ladderAt {
            let foot = p - k.xAxis * 1.9
            for z: Float in [-0.22, 0.22] { ch.props.beam(foot + k.zAxis * z, p - k.xAxis * 0.9 + V3(0, 2.9, 0) + k.zAxis * z, width: 0.06, c(0xC9A66B)) }
            for i in 1..<6 {
                let q = foot + (p - k.xAxis * 0.9 + V3(0, 2.9, 0) - foot) * (Float(i) / 6.5)
                ch.props.beam(q - k.zAxis * 0.22, q + k.zAxis * 0.22, width: 0.04, c(0xC9A66B))
            }
        }
        for i in 0..<4 {
            crate(&ch.props, k.on(-10.2 + Float(i / 2) * 0.9, 1.4 + Float(i % 2) * 1.1, 0), 0.7, yaw: k.yaw + k.f(-0.2, 0.2), c(0xB89060), top: fruit)
        }
        // A handcart with a crate aboard.
        let g = k.on(-10, -3.2)
        let l = Local(g, k.yaw + 0.4)
        ch.props.box(l.at(0, 0.5, 0), V3(1.0, 0.3, 1.6), yaw: l.yaw, c(0x8A6A48))
        for x: Float in [-0.58, 0.58] { wheel(&ch.props, l.at(x, 0.42, 0.1), axis: V3(l.cs, 0, -l.sn), radius: 0.42, width: 0.08, c(0x5A4630)) }
        for x: Float in [-0.4, 0.4] { ch.props.beam(l.at(x, 0.6, -0.8), l.at(x, 0.25, -1.9), width: 0.06, c(0x8A6A48)) }
        crate(&ch.props, l.at(0, 0.8, 0.1), 0.7, yaw: l.yaw, c(0xB89060), top: fruit)
    }

    /// A vineyard hut: stone under terracotta, crates of grapes, barrels, a few vines on their posts.
    static func vineHut(_ ch: inout Chunk, _ k: inout Kit) {
        let stone = c(0xC9B89A), tile = c(0xB5553A), wood = c(0x6B5540)
        let g = k.on(1.5, -1.5)
        let base = g - V3(0, 0.3, 0)
        ch.props.box(base, V3(3.0, 2.7, 3.6), yaw: k.yaw, stone)
        ch.props.gable(base + V3(0, 2.7, 0), width: 3.6, depth: 3.0, rise: 1.0, yaw: k.yaw + .pi / 2, tile, gableColor: stone, overhang: 0.35)
        let l = Local(base, k.yaw)
        ch.props.box(l.at(-1.52, 0.3, 0.4), V3(0.08, 1.9, 0.9), yaw: k.yaw, c(0x4E6A4A))
        ch.props.box(l.at(-1.52, 1.4, -0.9), V3(0.08, 0.6, 0.6), yaw: k.yaw, c(0x223040))
        for i in 0..<2 {
            let b = k.on(-1.2, 1.5 + Float(i) * 0.9)
            ch.props.prism(b, r0: 0.36, r1: 0.4, height: 0.5, sides: 8, c(0x8A5A34), top: c(0x8A5A34))
            ch.props.prism(b + V3(0, 0.5, 0), r0: 0.4, r1: 0.34, height: 0.45, sides: 8, c(0x8A5A34), top: c(0x6A4428))
        }
        for i in 0..<5 {
            crate(&ch.props, k.on(-2.6 + Float(i % 3) * 0.85, -3.4 - Float(i / 3) * 1.0), 0.66, yaw: k.yaw + k.f(-0.15, 0.15), c(0xB89060), top: c(i % 2 == 0 ? 0x5A2E6A : 0x8AA83A))
        }
        // Three short rows of vines beside it.
        for row in 0..<3 {
            var last: V3?
            for i in 0..<4 {
                let p = k.on(-3.5 + Float(i) * 2.6, 3.4 + Float(row) * 1.6)
                ch.props.beam(p, p + V3(0, 1.6, 0), width: 0.07, wood)
                if let q = last {
                    ch.props.beam(q + V3(0, 1.45, 0), p + V3(0, 1.45, 0), width: 0.02, c(0x9A9A9A))
                    ch.props.box((p + q) / 2 + V3(0, 0.55, 0), V3(2.5, 0.95, 0.45), yaw: k.yaw, c((row + i) % 2 == 0 ? 0x4C8A32 : 0x3E7828))
                }
                last = p
            }
        }
    }

    /// Haymaking: a loaded cart with its shafts down, ricks behind it, a fork left standing.
    static func hayCart(_ ch: inout Chunk, _ k: inout Kit) {
        let wood = c(0x7A5A3A), straw = c(0xD8B868)
        let g = k.on(-2, 0)
        let l = Local(g, k.yaw + k.f(-0.5, 0.5))
        ch.props.box(l.at(0, 0.8, 0), V3(1.7, 0.22, 3.4), yaw: l.yaw, wood)
        ch.props.box(l.at(0, 1.02, 0), V3(1.6, 1.1, 3.2), yaw: l.yaw, straw, top: straw * 1.1)
        for x: Float in [-0.95, 0.95] { wheel(&ch.props, l.at(x, 0.62, 0.4), axis: V3(l.cs, 0, -l.sn), radius: 0.62, width: 0.1, c(0x5A4630)) }
        for x: Float in [-0.5, 0.5] { ch.props.beam(l.at(x, 0.85, -1.7), l.at(x, 0.08, -3.9), width: 0.08, wood) }
        rick(&ch.props, k.on(2.8, -3), radius: 1.7)
        rick(&ch.props, k.on(3.4, 2.6), radius: 1.45)
        let f = k.on(-0.2, 3)
        ch.props.beam(f, f + V3(0.1, 1.6, 0), width: 0.04, wood)
        for d: Float in [-0.09, 0, 0.09] { ch.props.beam(f + V3(0.1 + d, 1.6, 0), f + V3(0.1 + d * 1.6, 1.95, 0), width: 0.025, c(0x6E7276)) }
        if k.chance(0.5) { person(&ch, &k, "man", x: -3.8, z: 2.2, yaw: 1.0) }
    }

    /// A wayside shrine: a little roofed niche on a plinth with a candle in it, flowers at its foot.
    static func shrine(_ ch: inout Chunk, _ k: inout Kit) {
        let g = k.on(0, 0)
        if k.site.flavour == .alpine || k.site.biome == .alpine {
            // In the mountains, a wooden cross under its own little roof.
            let wood = c(0x5E4630)
            ch.props.box(g - V3(0, 0.2, 0), V3(0.16, 2.8, 0.16), yaw: k.yaw, wood)
            ch.props.box(g + V3(0, 1.75, 0), V3(0.14, 0.14, 1.0), yaw: k.yaw, wood)
            ch.props.gable(g + V3(0, 2.5, 0), width: 1.3, depth: 0.5, rise: 0.4, yaw: k.yaw + .pi / 2, c(0x4A3A30), gableColor: wood, overhang: 0.1)
            ch.props.box(g - V3(0, 0.1, 0) - k.xAxis * 0.3, V3(0.3, 0.3, 0.9), yaw: k.yaw, wood * 0.9, top: c(0xC8402E))
            return
        }
        let stone = c(0xD8CFBE), white = c(0xF2EEE2)
        ch.props.box(g - V3(0, 0.2, 0), V3(0.75, 1.3, 0.75), yaw: k.yaw, stone)
        ch.props.box(g + V3(0, 1.1, 0), V3(0.65, 0.8, 0.65), yaw: k.yaw, white)
        ch.props.gable(g + V3(0, 1.9, 0), width: 0.65, depth: 0.65, rise: 0.4, yaw: k.yaw + .pi / 2, c(0xB5553A), gableColor: white, overhang: 0.14)
        let niche = g - k.xAxis * 0.31 + V3(0, 1.2, 0)
        ch.props.box(niche, V3(0.06, 0.55, 0.4), yaw: k.yaw, c(0x2E4A7A))
        ch.glow.box(niche - k.xAxis * 0.04 + V3(0, 0.05, 0), V3(0.05, 0.12, 0.08), yaw: k.yaw, c(0xFFC870, 1.5))
        for (i, col) in ([0xE0303A, 0xF4D03A, 0xF2F2F2, 0xD86A8A] as [UInt32]).enumerated() {
            ch.props.box(g - k.xAxis * 0.55 + k.zAxis * (Float(i) * 0.2 - 0.3), V3(0.16, 0.24, 0.16), yaw: k.yaw, c(0x4C8A32), top: c(col))
        }
        for z: Float in [-0.95, 0.95] {
            let p = k.on(0.25, z)
            ch.props.prism(p - V3(0, 0.1, 0), r0: 0.36, r1: 0.05, height: 2.6, sides: 6, c(0x2E5A36))
        }
    }

    /// A field gate in a length of wall, a stone trough by it.
    static func troughGate(_ ch: inout Chunk, _ k: inout Kit) {
        let stone = k.site.flavour == .mediterranean ? c(0xB8AA90) : c(0x9A948A)
        wallRun(&ch.props, k, SIMD2(0, -3.5), SIMD2(0, -1.6), stone)
        wallRun(&ch.props, k, SIMD2(0, 1.6), SIMD2(0, 3.5), stone)
        gate(&ch.props, k, SIMD2(0, -1.6), SIMD2(0, 1.6), open: k.chance(0.3) ? 0.9 : 0, c(0x8A6A48), posts: stone * 0.85)
        let t = k.on(-1.1, 2.6)
        ch.props.box(t - V3(0, 0.1, 0), V3(0.65, 0.55, 1.6), yaw: k.yaw, stone * 0.85, top: c(0x4E7C92))
        // A spout from the wall over it.
        ch.props.beam(k.on(-0.2, 2.6, 0.9), t + V3(0, 0.8, 0), width: 0.05, c(0x6E7276))
    }

    /// A churn stand: a platform at the lane end with the day's churns on it, and the farm's letter box.
    static func milkStand(_ ch: inout Chunk, _ k: inout Kit) {
        let wood = c(0x7A6248)
        let g = k.on(0, 0)
        let l = Local(g, k.yaw)
        for (x, z) in [(-0.4, -0.7), (0.4, -0.7), (-0.4, 0.7), (0.4, 0.7)] as [(Float, Float)] { ch.props.box(l.at(x, -0.1, z), V3(0.1, 0.9, 0.1), yaw: k.yaw, wood) }
        ch.props.box(l.at(0, 0.78, 0), V3(1.0, 0.08, 1.7), yaw: k.yaw, wood * 1.15)
        for i in 0..<k.n(2, 3) {
            let p = l.at(k.f(-0.15, 0.15), 0.86, -0.5 + Float(i) * 0.5)
            ch.props.prism(p, r0: 0.19, r1: 0.19, height: 0.5, sides: 7, c(0xB0B4B8))
            ch.props.prism(p + V3(0, 0.5, 0), r0: 0.13, r1: 0.15, height: 0.13, sides: 7, c(0x8A8E92))
        }
        let box = k.on(-0.2, 1.5)
        ch.props.box(box - V3(0, 0.1, 0), V3(0.09, 1.2, 0.09), yaw: k.yaw, wood)
        ch.props.box(box + V3(0, 1.05, 0), V3(0.42, 0.26, 0.24), yaw: k.yaw, c(0xC8302A), top: c(0x8A2620))
    }

    /// A scarecrow over a patch of vegetables, crows on its arms all the same.
    static func scarecrow(_ ch: inout Chunk, _ k: inout Kit) {
        let g = k.on(0, 0)
        let l = Local(g, k.yaw + k.f(-0.4, 0.4) + .pi / 2)
        let wood = c(0x6A5238), straw = c(0xD8B868)
        ch.props.beam(g - V3(0, 0.2, 0), g + V3(0, 2.1, 0), width: 0.09, wood)
        ch.props.beam(l.at(-0.95, 1.55, 0), l.at(0.95, 1.6, 0), width: 0.07, wood)
        ch.props.box(l.at(0, 0.95, 0), V3(0.55, 0.75, 0.24), yaw: l.yaw, c(k.pick([0xC8402E, 0x2E6FB8, 0x6A8A3A, 0x8A5A8A] as [UInt32])))
        ch.props.box(l.at(0, 1.72, 0), V3(0.3, 0.3, 0.28), yaw: l.yaw, straw)
        ch.props.prism(l.at(0, 2.0, 0), r0: 0.36, r1: 0.36, height: 0.04, sides: 7, c(0x4A3A2A))
        ch.props.prism(l.at(0, 2.04, 0), r0: 0.17, r1: 0.14, height: 0.2, sides: 6, c(0x4A3A2A))
        for x: Float in [-1.0, 1.0] { ch.props.box(l.at(x, 1.45, 0), V3(0.18, 0.2, 0.12), yaw: l.yaw, straw) }
        for x: Float in [-0.6, 0.75] {
            ch.props.box(l.at(x, 1.62, 0), V3(0.12, 0.14, 0.26), yaw: l.yaw + 0.5, c(0x18181C))
        }
        for row in 0..<4 {
            let p = k.on(-1.4 + Float(row) * 0.9, 0.2)
            ch.props.box(p - V3(0, 0.05, 0), V3(0.4, 0.28, 4.2), yaw: k.yaw, c(row % 2 == 0 ? 0x5A9A40 : 0x7AAA4A), top: c(0x8ABA5A))
        }
    }

    /// A stone well under its little roof, the bucket on the rim.
    static func well(_ ch: inout Chunk, _ k: inout Kit) {
        let pal = palette(&k)
        let g = k.on(0, 0)
        ch.props.prism(g - V3(0, 0.2, 0), r0: 0.85, r1: 0.8, height: 1.05, sides: 9, pal.stone, top: c(0x2A3A44))
        ch.props.prism(g + V3(0, 0.82, 0), r0: 0.95, r1: 0.95, height: 0.1, sides: 9, pal.stone * 0.85, cap: false)
        let wood = c(0x6A5238)
        for z: Float in [-0.95, 0.95] { ch.props.box(g + k.zAxis * z - V3(0, 0.1, 0), V3(0.13, 2.3, 0.13), yaw: k.yaw, wood) }
        ch.props.frustum(g + V3(0, 1.75, 0) - k.zAxis * 0.95, g + V3(0, 1.75, 0) + k.zAxis * 0.95, r0: 0.09, r1: 0.09, sides: 5, wood)
        ch.props.gable(g + V3(0, 2.15, 0), width: 2.5, depth: 1.5, rise: 0.6, yaw: k.yaw + .pi / 2, pal.roof, gableColor: wood, overhang: 0.15)
        ch.props.beam(g + V3(0, 1.7, 0), g + V3(0.5, 1.0, 0.3), width: 0.025, c(0xC8B890))
        ch.props.prism(g + V3(0.5, 0.88, 0.3) + k.xAxis * -0.0, r0: 0.14, r1: 0.17, height: 0.26, sides: 6, c(0x8A8E92))
        let t = k.on(-1.2, 1.1)
        ch.props.box(t - V3(0, 0.1, 0), V3(0.5, 0.45, 1.2), yaw: k.yaw, pal.stone * 0.85, top: c(0x4E7C92))
    }

    /// A farm's stall at the lane end: boxes of what's in season under a parasol, a tin for the money.
    static func produceStall(_ ch: inout Chunk, _ k: inout Kit) {
        let wood = c(0x8A6A48)
        let g = k.on(0, 0)
        let l = Local(g, k.yaw)
        for (x, z) in [(-0.4, -0.9), (0.4, -0.9), (-0.4, 0.9), (0.4, 0.9)] as [(Float, Float)] { ch.props.box(l.at(x, -0.1, z), V3(0.08, 0.85, 0.08), yaw: k.yaw, wood) }
        ch.props.box(l.at(0, 0.72, 0), V3(1.0, 0.07, 2.1), yaw: k.yaw, wood * 1.15)
        let goods: [UInt32] = [0xC8302A, 0xF0A030, 0x6AA83A, 0xF4D03A, 0x7A3A8A, 0xD86A3A]
        for i in 0..<3 { crate(&ch.props, l.at(0, 0.79, -0.68 + Float(i) * 0.68), 0.5, yaw: k.yaw, c(0xB89060), top: c(k.pick(goods))) }
        for i in 0..<2 { crate(&ch.props, k.on(-0.9, -0.5 + Float(i) * 1.0), 0.55, yaw: k.yaw + k.f(-0.3, 0.3), c(0xB89060), top: c(k.pick(goods))) }
        ch.props.box(l.at(-0.3, 0.79, 0.95), V3(0.16, 0.14, 0.16), yaw: k.yaw, c(0x3A6A8A))
        let p = l.at(0.75, 0, 0)
        ch.props.beam(p, p + V3(0, 2.3, 0), width: 0.05, c(0xE8E4DC))
        ch.props.prism(p + V3(0, 1.95, 0), r0: 1.35, r1: 0.05, height: 0.42, sides: 8, c(k.pick([0xC8402E, 0x2E6FB8, 0x3A8A5A, 0xE0B040] as [UInt32])), top: c(0xF2F2EE))
        // The board that says what's for sale.
        let s = k.on(-1.1, 1.7 * k.from)
        for dz: Float in [-0.3, 0.3] { ch.props.beam(s + k.zAxis * dz, s + V3(0, 0.95, 0), width: 0.05, wood) }
        ch.props.box(s + V3(0, 0.25, 0) - k.zAxis * 0.02, V3(0.6, 0.6, 0.04), yaw: k.yaw, c(0x2A3A34), top: wood)
    }

    // MARK: The forest

    /// A sawmill in a clearing: an open shed over the saw bench, logs waiting on the deck, sawn planks stacked to
    /// season, a heap of sawdust, a trailer of logs.
    static func sawmill(_ ch: inout Chunk, _ k: inout Kit) {
        let timber = c(0x7A5A3A), plank = c(0xD9B98A), bark = c(0x6A4A32), cut = c(0xC89A6A)
        let g = k.on(4, 0)
        let base = V3(g.x, min(g.y, k.on(0, 0).y, k.on(8, 0).y) - 0.2, g.z)
        let l = Local(base, k.yaw)
        for x: Float in [-4, 4] { for z: Float in [-6, 0, 6] { ch.props.box(l.at(x, 0, z), V3(0.26, 3.4, 0.26), yaw: k.yaw, timber) } }
        ch.props.gable(l.at(0, 3.4, 0), width: 13, depth: 8.6, rise: 1.7, yaw: k.yaw + .pi / 2, c(0x7A4A3A), gableColor: timber, overhang: 0.6)
        ch.props.box(l.at(4, 0.2, 0), V3(0.16, 3.2, 12.2), yaw: k.yaw, timber * 0.9)
        // The bench, its blade, a log half through.
        ch.props.box(l.at(0, 0.2, 0), V3(1.1, 0.8, 5), yaw: k.yaw, c(0x5A5E62))
        ch.props.box(l.at(0, 1.0, 0.4), V3(0.05, 0.6, 1.2), yaw: k.yaw, c(0xC8CCD0))
        ch.props.frustum(l.at(0.35, 1.25, -2.4), l.at(0.35, 1.25, 1.2), r0: 0.26, r1: 0.26, sides: 6, bark, top: cut)
        // The log deck.
        for z: Float in [-1.5, 1.5] { ch.props.box(k.on(-7, -8 + z, -0.1), V3(5.4, 0.5, 0.25), yaw: k.yaw, timber) }
        for i in 0..<5 {
            let p = k.on(-9 + Float(i) * 0.95, -8, 0.72)
            ch.props.frustum(p - k.zAxis * 2.6, p + k.zAxis * 2.6, r0: k.f(0.3, 0.4), r1: k.f(0.26, 0.34), sides: 6, bark * k.f(0.9, 1.1), top: cut)
        }
        // Planks stacked with air between the courses.
        for (x, z) in [(-5, 3.5), (-8.2, 6.5), (-3.5, 9)] as [(Float, Float)] {
            let p = k.on(x, z)
            for course in 0..<3 {
                ch.props.box(p + V3(0, 0.12 + Float(course) * 0.4, 0), V3(1.3, 0.3, 3.8), yaw: k.yaw + (z > 8 ? .pi / 2 : 0), plank * (1 - Float(course) * 0.04), top: plank * 1.1)
            }
        }
        ch.props.prism(k.on(0.5, 9.5) - V3(0, 0.1, 0), r0: 1.7, r1: 0.1, height: 1.2, sides: 8, c(0xE0C898))
        // A trailer loaded with logs at the front, between its stakes.
        let tg = k.on(-10.5, 0.5)
        let t = Local(tg, k.yaw + 0.12)
        ch.props.box(t.at(0, 0.7, 0), V3(1.8, 0.16, 4.6), yaw: t.yaw, c(0x2E6A3A))
        for x: Float in [-0.95, 0.95] { wheel(&ch.props, t.at(x, 0.5, 1.0), axis: V3(t.cs, 0, -t.sn), radius: 0.5, width: 0.3, c(0x222226)) }
        ch.props.beam(t.at(0, 0.7, -2.3), t.at(0, 0.5, -3.8), width: 0.1, c(0x2E6A3A))
        for i in 0..<5 {
            let q = t.at(-0.5 + Float(i % 3) * 0.5 + (i > 2 ? 0.25 : 0), 0.86 + (i > 2 ? 0.5 : 0) + 0.26, 0)
            ch.props.frustum(q - V3(t.sn, 0, t.cs) * 2.2, q + V3(t.sn, 0, t.cs) * 2.2, r0: 0.26, r1: 0.24, sides: 6, bark, top: cut)
        }
        for x: Float in [-0.85, 0.85] { for z: Float in [-1.8, 1.8] { ch.props.box(t.at(x, 0.8, z), V3(0.08, 1.3, 0.08), yaw: t.yaw, c(0x2E6A3A)) } }
        person(&ch, &k, "man", x: 2.6, z: 1.4, yaw: -.pi / 2)
        // The mill's board at the roadside.
        let s = k.on(-12.5, -5)
        for z: Float in [-0.8, 0.8] { ch.props.box(s + k.zAxis * z - V3(0, 0.2, 0), V3(0.12, 2.1, 0.12), yaw: k.yaw, timber) }
        ch.props.box(s + V3(0, 1.1, 0), V3(0.08, 0.75, 1.9), yaw: k.yaw, c(0x2E5A36), top: c(0xE8DCC0))
        ch.props.box(s + V3(0, 1.38, 0) - k.xAxis * 0.03, V3(0.08, 0.18, 1.5), yaw: k.yaw, c(0xE8DCC0))
    }

    /// A stream coming down through the trees to a culvert under the road, a plank footbridge over it, stones
    /// along its banks, a heron fishing.
    static func footbridge(_ ch: inout Chunk, _ k: inout Kit) {
        let water = c(0x5E8FA8), bank = c(0x5A4A36), wood = c(0x8A6A48), stone = c(0x8E8C86)
        func mid(_ x: Float) -> Float { 0.9 * sin(x * 0.45) }
        var last: (V3, V3)?
        var x: Float = -8.6
        while x <= 9 {
            let z = mid(x)
            let a = k.on(x, z - 0.8, 0.07), b = k.on(x, z + 0.8, 0.07)
            let y = min(a.y, b.y)
            let l = V3(a.x, y, a.z), r = V3(b.x, y, b.z)
            if let (pl, pr) = last {
                ch.props.panel(pl, pr, l, r, water * (0.92 + 0.16 * Noise.cell(Int32(x * 2), 0, 9)))
                ch.props.panel(pl - k.zAxis * 0.5 + V3(0, 0.12, 0), pl, l - k.zAxis * 0.5 + V3(0, 0.12, 0), l, bank)
                ch.props.panel(pr, pr + k.zAxis * 0.5 + V3(0, 0.12, 0), r, r + k.zAxis * 0.5 + V3(0, 0.12, 0), bank)
            }
            last = (l, r)
            x += 2.2
        }
        for _ in 0..<9 {
            let sx = k.f(-8, 8.5), side: Float = k.chance(0.5) ? -1 : 1
            let p = k.on(sx, mid(sx) + side * k.f(0.9, 1.5), -0.1)
            let r = k.f(0.22, 0.5)
            ch.props.blob(p + V3(0, r * 0.3, 0), radius: V3(r, r * 0.7, r * 1.2), stone * k.f(0.85, 1.1), rng: &k.rng, jitter: 0.2, topColor: k.chance(0.4) ? c(0x5A7A3E) : nil)
        }
        // The culvert's headwall by the road.
        let h = k.on(-9, mid(-9))
        ch.props.box(h - V3(0, 0.5, 0), V3(0.5, 1.5, 3.2), yaw: k.yaw, c(0xA8A49A), top: c(0x8E8A80))
        ch.props.box(h - V3(0, 0.3, 0) + k.xAxis * 0.22, V3(0.12, 0.8, 1.1), yaw: k.yaw, c(0x1A1E22))
        // The footbridge, a few metres into the trees.
        let bx: Float = 2
        let c0 = k.on(bx, mid(bx))
        let deck = c0 + V3(0, 0.55, 0)
        for dx: Float in [-0.45, 0.45] {
            ch.props.frustum(deck + k.xAxis * dx - k.zAxis * 2.7 - V3(0, 0.16, 0), deck + k.xAxis * dx + k.zAxis * 2.7 - V3(0, 0.16, 0), r0: 0.13, r1: 0.13, sides: 5, wood * 0.8)
        }
        ch.props.box(deck - V3(0, 0.04, 0), V3(1.25, 0.1, 5.2), yaw: k.yaw, wood)
        for dx: Float in [-0.6, 0.6] {
            for dz: Float in [-2.4, 0, 2.4] { ch.props.box(deck + k.xAxis * dx + k.zAxis * dz, V3(0.09, 1.05, 0.09), yaw: k.yaw, wood * 0.9) }
            ch.props.beam(deck + k.xAxis * dx - k.zAxis * 2.5 + V3(0, 1.0, 0), deck + k.xAxis * dx + k.zAxis * 2.5 + V3(0, 1.0, 0), width: 0.08, wood)
        }
        for s: Float in [-1, 1] {
            for i in 0..<3 {
                let p = k.on(bx + k.f(-0.2, 0.2), mid(bx) + s * (3.4 + Float(i) * 1.0))
                ch.props.prism(p - V3(0, 0.05, 0), r0: 0.42, r1: 0.38, height: 0.1, sides: 6, stone)
            }
        }
        heron(&ch.props, k.on(-3.4, mid(-3.4) + 0.3, 0.05), yaw: k.yaw + k.f(0, 6.28))
        for _ in 0..<4 { mushroom(&ch.props, k.on(k.f(-7, -3), k.f(2, 4.5)), scale: k.f(1, 1.8), c(0xC8302A)) }
    }

    static func mushroom(_ m: inout MeshData, _ p: V3, scale s: Float, _ cap: V3) {
        m.prism(p - V3(0, 0.03, 0), r0: 0.05 * s, r1: 0.04 * s, height: 0.17 * s, sides: 5, c(0xEDE6D6), cap: false)
        m.prism(p + V3(0, 0.14 * s, 0), r0: 0.16 * s, r1: 0.03 * s, height: 0.1 * s, sides: 6, cap, top: cap * 1.2)
    }

    /// A fern: a ring of fronds arching out from the crown.
    static func fern(_ m: inout MeshData, _ p: V3, scale s: Float, turn: Float) {
        let green = c(0x4E8A3A)
        for i in 0..<6 {
            let a = turn + Float(i) / 6 * 2 * .pi
            let out = V3(cos(a), 0, sin(a)), side = V3(-sin(a), 0, cos(a)) * (0.16 * s)
            let i0 = m.vertex(p + V3(0, 0.05, 0), green * 0.8)
            let i1 = m.vertex(p + out * (0.45 * s) + V3(0, 0.5 * s, 0) + side, green)
            let i2 = m.vertex(p + out * (0.45 * s) + V3(0, 0.5 * s, 0) - side, green)
            let i3 = m.vertex(p + out * (0.95 * s) + V3(0, 0.28 * s, 0), green * 1.15)
            m.tri(i0, i1, i2)
            m.tri(i1, i3, i2)
        }
    }

    /// A timber landing: felled logs stacked between stakes, ends marked, stumps where they were cut, the forestry's board.
    static func timberLanding(_ ch: inout Chunk, _ k: inout Kit) {
        let bark = c(0x6A4A32), cut = c(0xC89A6A), wood = c(0x7A5A3A)
        for (x, len) in [(-2.2, 5.6), (1.6, 4.6)] as [(Float, Float)] {
            let rows = [4, 3, 2]
            for (row, count) in rows.enumerated() {
                for i in 0..<count {
                    let p = k.on(x + (Float(i) - Float(count - 1) / 2) * 0.62, 0, 0.3 + Float(row) * 0.52)
                    let r = k.f(0.27, 0.33)
                    ch.props.frustum(p - k.zAxis * (len / 2 + k.f(-0.2, 0.2)), p + k.zAxis * (len / 2), r0: r, r1: r * 0.9, sides: 6, bark * k.f(0.88, 1.1), top: cut)
                }
            }
            for sx: Float in [-1.35, 1.35] { for z: Float in [-len / 2 + 0.8, len / 2 - 0.8] { ch.props.box(k.on(x + sx, z, -0.2), V3(0.1, 1.9, 0.1), yaw: k.yaw, wood) } }
        }
        for _ in 0..<3 {
            let p = k.on(k.f(3.6, 5.6), k.f(-4, 4))
            let r = k.f(0.3, 0.5)
            ch.props.prism(p - V3(0, 0.1, 0), r0: r * 1.15, r1: r, height: k.f(0.35, 0.6), sides: 7, bark, top: cut)
        }
        board(&ch.props, k, x: -4.8, z: 4.4 * k.from)
        fern(&ch.props, k.on(-4.6, -3.5), scale: 1.2, turn: 0.4)
        fern(&ch.props, k.on(4.4, 5.2), scale: 1.0, turn: 1.3)
    }

    /// The forestry's board: green with a pale band, on two posts under a strip of roof.
    static func board(_ m: inout MeshData, _ k: Kit, x: Float, z: Float) {
        let wood = c(0x6A5238)
        let s = k.on(x, z)
        for dz: Float in [-0.75, 0.75] { m.box(s + k.zAxis * dz - V3(0, 0.2, 0), V3(0.11, 2.2, 0.11), yaw: k.yaw, wood) }
        m.box(s + V3(0, 1.05, 0), V3(0.07, 0.8, 1.7), yaw: k.yaw, c(0x2E5A36))
        m.box(s + V3(0, 1.5, 0) - k.xAxis * 0.03, V3(0.07, 0.16, 1.3), yaw: k.yaw, c(0xE8DCC0))
        m.box(s + V3(0, 1.2, 0) - k.xAxis * 0.03 + k.zAxis * 0.5, V3(0.07, 0.2, 0.2), yaw: k.yaw, c(0xF4D03A))
        m.box(s + V3(0, 1.95, 0), V3(0.5, 0.06, 2.0), yaw: k.yaw, wood * 0.8)
    }

    /// A winter feeding rack under its own roof, hay in it, deer come to feed.
    static func feedingRack(_ ch: inout Chunk, _ k: inout Kit) {
        let wood = c(0x6A5238)
        let g = k.on(1, 0)
        let l = Local(g, k.yaw)
        for (x, z) in [(-0.7, -1.3), (0.7, -1.3), (-0.7, 1.3), (0.7, 1.3)] as [(Float, Float)] { ch.props.box(l.at(x, -0.2, z), V3(0.13, 2.3, 0.13), yaw: k.yaw, wood) }
        ch.props.gable(l.at(0, 2.1, 0), width: 3.2, depth: 1.9, rise: 0.7, yaw: k.yaw + .pi / 2, c(0x4A5A3A), gableColor: wood, overhang: 0.3)
        ch.props.box(l.at(0, 0.75, 0), V3(1.0, 0.75, 2.5), yaw: k.yaw, c(0xD8B868), top: c(0xC8A858))
        for z: Float in stride(from: -1.2, through: 1.2, by: 0.4) {
            for s: Float in [-1, 1] { ch.props.beam(l.at(s * 0.2, 0.7, z), l.at(s * 0.68, 1.55, z), width: 0.04, wood) }
        }
        let lick = k.on(-2.2, 2.6)
        ch.props.box(lick - V3(0, 0.1, 0), V3(0.12, 1.0, 0.12), yaw: k.yaw, wood)
        ch.props.box(lick + V3(0, 0.9, 0), V3(0.22, 0.2, 0.22), yaw: k.yaw, c(0xE8D8D0))
        for (x, z, turn) in [(-2.2, -1.4, 1.3), (1.2, 3.2, 3.3), (3.6, -2.2, -1.9)] as [(Float, Float, Float)] where k.chance(0.8) {
            kitProp(&ch.props, .deer, far: !k.fine(x), k.on(x, z), yaw: k.yaw + turn + k.f(-0.3, 0.3), scale: k.f(0.9, 1.1))
        }
    }

    /// A fishing jetty out over the lake: a plank deck on piles, a rowing boat tied up, an angler at the end.
    static func jetty(_ ch: inout Chunk, _ k: inout Kit) {
        guard let level = k.lake else { return }
        let wood = c(0x8A6A48), pile = c(0x5A4630)
        let deckY = level + 0.55
        let l = Local(V3(k.o.x, deckY, k.o.z), k.yaw)
        ch.props.box(l.at(3, -0.12, 0), V3(12, 0.12, 1.5), yaw: k.yaw, wood, top: wood * 1.12)
        ch.props.box(l.at(8.4, -0.12, 0), V3(2.8, 0.12, 4.2), yaw: k.yaw, wood, top: wood * 1.12)
        var x: Float = -2.4
        while x <= 9.2 {
            for z: Float in [-0.75, 0.75] {
                let g = k.on(x, z)
                let foot = max(min(g.y, level) - 0.6, level - 3.5)
                ch.props.box(V3(g.x, foot, g.z), V3(0.18, deckY + 0.35 - foot, 0.18), yaw: k.yaw, pile)
            }
            x += 2.9
        }
        for z: Float in [-2.0, 2.0] { ch.props.box(l.at(9.6, -0.9, z), V3(0.2, 1.6, 0.2), yaw: k.yaw, pile) }
        // The boat, afloat alongside.
        let boat = l.at(5.6, -0.55 - 0.42, 1.9)
        dinghy(&ch.props, boat, yaw: k.yaw + .pi / 2 + 0.08, length: 3.6, beam: 1.3, c(k.pick([0x3A8A5A, 0xD94A3A, 0x2E6FB8, 0xE8E0C8] as [UInt32])), upturned: false)
        ch.props.beam(l.at(6.6, 0.1, 0.75), boat + V3(0, 0.7, 0), width: 0.03, c(0xC8B890))
        // The angler and his rod, a bench where the planks meet the bank.
        let far = !k.close(8.6)
        asset("man", far: far, &ch.props, &ch.glow, l.at(8.8, 0, -1.2), yaw: k.yaw - .pi / 2, colours: ["shirt": c(0x4E6A4A)])
        ch.props.beam(l.at(9.2, 1.0, -1.2), l.at(11.8, 2.3, -1.6), width: 0.03, c(0x2A2A2A))
        ch.props.box(l.at(8.0, 0, -1.7), V3(0.4, 0.3, 0.3), yaw: k.yaw, c(0x3A6A8A))
        bench(&ch.props, k.on(-4.2, 1.6), yaw: k.yaw + .pi, wood, legs: pile)
        lifebuoy(&ch.props, k, x: -3.6, z: -1.4)
    }

    /// A mossy bank at the verge: a boulder, a rotting log, ferns, and toadstools close enough to see.
    static func mushroomBank(_ ch: inout Chunk, _ k: inout Kit) {
        let p = k.on(0.6, k.f(-0.5, 0.5))
        let r = k.f(0.6, 0.95)
        ch.props.blob(p + V3(0, r * 0.35, 0), radius: V3(r, r * 0.75, r * 1.2), c(0x7E7A72), rng: &k.rng, jitter: 0.2, topColor: c(0x4E7A3A))
        let a = k.on(-0.9, -1.6, 0.16), b = k.on(-0.3, 0.9, 0.2)
        ch.props.frustum(a, b, r0: 0.2, r1: 0.16, sides: 6, c(0x5A4630), top: c(0x4E6A3A))
        let caps: [UInt32] = k.chance(0.6) ? [0xC8302A, 0xD84A2A] : [0xB8823A, 0xE8D8B0]
        for _ in 0..<k.n(6, 9) {
            mushroom(&ch.props, k.on(k.f(-1.8, 0.2), k.f(-2, 2)), scale: k.f(1.2, 2.6), c(k.pick(caps)))
        }
        for i in 0..<3 { fern(&ch.props, k.on(k.f(-0.6, 1.8), -2 + Float(i) * 1.9), scale: k.f(0.9, 1.4), turn: k.f(0, 6.28)) }
    }

    /// The forestry's board at a trail head: two waymarked posts and a log to sit on.
    static func forestrySign(_ ch: inout Chunk, _ k: inout Kit) {
        board(&ch.props, k, x: 0.4, z: 0)
        for (i, z) in [Float(-1.7), 1.7].enumerated() {
            let p = k.on(-0.5, z)
            ch.props.box(p - V3(0, 0.1, 0), V3(0.13, 1.1, 0.13), yaw: k.yaw, c(0x6A5238), top: c(i == 0 ? 0xE0303A : 0xF4D03A))
        }
        let s = k.on(-0.8, 0, 0.32)
        ch.props.frustum(s - k.zAxis * 1.0, s + k.zAxis * 1.0, r0: 0.24, r1: 0.22, sides: 6, c(0x6A4A32), top: c(0xC89A6A))
        fern(&ch.props, k.on(1.2, 1.4), scale: 1.1, turn: 0.7)
    }

    /// Fresh stumps where the foresters have been: split logs, an axe left in the block, a small stack.
    static func stumps(_ ch: inout Chunk, _ k: inout Kit) {
        let bark = c(0x6A4A32), cut = c(0xC89A6A)
        var block: V3?
        for i in 0..<k.n(3, 4) {
            let p = k.on(k.f(-1.8, 2), -2.2 + Float(i) * 1.5 + k.f(-0.3, 0.3))
            let r = k.f(0.32, 0.55), h = k.f(0.3, 0.7)
            ch.props.prism(p - V3(0, 0.1, 0), r0: r * 1.2, r1: r, height: h + 0.1, sides: 7, bark, top: cut)
            if i == 1 { block = p + V3(0, h, 0) }
        }
        if let b = block {
            ch.props.beam(b + V3(0, 0.05, 0), b + V3(0.35, 0.75, 0.2), width: 0.045, c(0x8A6A48))
            ch.props.box(b, V3(0.2, 0.14, 0.08), yaw: k.yaw + 0.5, c(0x9A9CA4))
        }
        for _ in 0..<5 {
            let p = k.on(k.f(-1.5, 1.5), k.f(-2, 2), 0.02)
            ch.props.box(p, V3(0.16, 0.14, 0.42), yaw: k.f(0, 3.14), cut * k.f(0.85, 1.05))
        }
        woodpile(&ch.props, k.on(2.2, 1.5), yaw: k.yaw, length: 2.0, height: 0.8)
        fern(&ch.props, k.on(-1.9, 2.6), scale: 1.2, turn: 2.0)
    }
}

extension SceneBuilders {
    // MARK: The mountains

    /// A mountain hut: stone below and timber above under a wide roof, firewood under the eave, a bench, a flag,
    /// a log trough; cows about it in summer, skis against the wall in the snow.
    static func alpHut(_ ch: inout Chunk, _ k: inout Kit) {
        let snowy = k.site.snowy
        let stone = c(0xA8A49A), timber = c(0x7A4E2C), roof = snowy ? c(0xF4F8FC) : c(0x4A3A30)
        let g = k.on(2.5, 0)
        let base = V3(g.x, min(g.y, k.on(-0.5, 0).y, k.on(5.5, 0).y) - 0.3, g.z)
        let l = Local(base, k.yaw)
        ch.props.box(base, V3(5.6, 1.6, 7.2), yaw: k.yaw, stone)
        ch.props.box(base + V3(0, 1.6, 0), V3(5.6, 2.2, 7.2), yaw: k.yaw, timber)
        ch.props.gable(base + V3(0, 3.8, 0), width: 5.6, depth: 7.2, rise: 1.7, yaw: k.yaw, roof, gableColor: timber, overhang: 0.95)
        ch.props.box(l.at(1.4, 4.2, 1.6), V3(0.6, 1.5, 0.6), yaw: k.yaw, stone * 0.9, top: snowy ? c(0xF4F8FC) : stone * 0.7)
        if !snowy, k.fine(0) {
            for (x, z) in [(-1.6, -2.2), (0.9, 2.4), (-0.4, 0.2), (1.9, -1)] as [(Float, Float)] {
                ch.props.box(l.at(x, 3.8 + 1.7 * (1 - abs(z) / 4.55) + 0.02, z), V3(0.4, 0.2, 0.35), yaw: k.yaw + x, stone * 0.8)
            }
        }
        // The front: a door, shuttered windows lit, a bench along the wall.
        ch.props.box(l.at(-2.84, 0.3, 0.9), V3(0.1, 1.95, 0.95), yaw: k.yaw, c(0x3A2A1E))
        for z: Float in [-1.6, 2.6] {
            ch.glow.box(l.at(-2.84, 2.1, z), V3(0.08, 0.85, 0.8), yaw: k.yaw, c(0xFFC060, 0.5))
            for s: Float in [-0.56, 0.56] { ch.props.box(l.at(-2.86, 2.05, z + s), V3(0.07, 0.95, 0.28), yaw: k.yaw, c(0xB8302A), top: c(0xF2F2EE)) }
        }
        ch.props.box(l.at(-3.2, 0.3, -1.6), V3(0.4, 0.45, 2.0), yaw: k.yaw, timber * 1.2)
        woodpile(&ch.props, l.at(-0.4, 0.3, 4.1), yaw: k.yaw + .pi / 2, length: 4.2, height: 1.4, snow: snowy)
        // The flag, and the trough fed from a hollowed log.
        let pole = k.on(-5.5, -4.5)
        ch.props.prism(pole - V3(0, 0.2, 0), r0: 0.08, r1: 0.05, height: 5.6, sides: 5, c(0xE8E8E8))
        ch.props.panel(pole + V3(0, 5.3, 0), pole + V3(0, 5.3, 0) + k.zAxis * 1.5, pole + V3(0, 4.85, 0), pole + V3(0, 4.85, 0) + k.zAxis * 1.5, c(0xD8302A))
        ch.props.panel(pole + V3(0, 4.85, 0), pole + V3(0, 4.85, 0) + k.zAxis * 1.5, pole + V3(0, 4.4, 0), pole + V3(0, 4.4, 0) + k.zAxis * 1.5, c(0xF2F2EE))
        let tr = k.on(-5, 3.8)
        ch.props.box(tr - V3(0, 0.05, 0), V3(0.6, 0.5, 2.4), yaw: k.yaw, c(0x6A4E36), top: snowy ? c(0xDCE8F2) : c(0x4E7C92))
        ch.props.box(tr + k.zAxis * 1.3 - V3(0, 0.1, 0), V3(0.14, 1.2, 0.14), yaw: k.yaw, c(0x6A4E36))
        ch.props.beam(tr + k.zAxis * 1.3 + V3(0, 1.0, 0), tr + k.zAxis * 0.8 + V3(0, 0.75, 0), width: 0.06, c(0x6A4E36))
        signpost(&ch.props, k.on(-7.5, 0.5), arms: [k.yaw + 0.3, k.yaw + .pi + 0.2], post: c(0x8A8E92), arm: c(0xF4D03A), tip: c(0xF2F2EE), height: 2.4, length: 0.85, deep: 0.17)
        if snowy {
            let cols: [UInt32] = [0xE0303A, 0x2E8FD0, 0xF4D03A]
            for (i, col) in cols.enumerated() {
                for d: Float in [0, 0.14] { ch.props.box(l.at(-3.0, 0.3, -3.0 + Float(i) * 0.5 + d), V3(0.05, 1.75, 0.09), yaw: k.yaw, c(col)) }
            }
        } else {
            for (x, z) in [(-4.5, -8), (0.5, -7), (-7, 7)] as [(Float, Float)] where k.chance(0.75) {
                let p = k.on(x, z)
                let turn = k.f(0, 6.28)
                cow(&ch.props, p, yaw: turn, coat: 2, grazing: k.chance(0.5), fine: k.fine(x))
            }
        }
    }

    /// A hay barn on staddle stones, hay showing at its door, with racks of hay drying beside it.
    static func hayBarn(_ ch: inout Chunk, _ k: inout Kit) {
        let snowy = k.site.snowy
        let timber = c(0x6A4428), stone = c(0x9A9690), straw = c(0xD8B868)
        let g = k.on(1.2, 0)
        let l = Local(g, k.yaw)
        for (x, z) in [(-1.6, -1.6), (1.6, -1.6), (-1.6, 1.6), (1.6, 1.6)] as [(Float, Float)] {
            let p = k.on(1.2 + x, z)
            ch.props.prism(V3(p.x, min(p.y, g.y) - 0.2, p.z), r0: 0.3, r1: 0.22, height: g.y + 0.6 - min(p.y, g.y) + 0.2, sides: 6, stone)
            ch.props.prism(V3(p.x, g.y + 0.6, p.z), r0: 0.48, r1: 0.48, height: 0.1, sides: 6, stone * 0.9)
        }
        ch.props.box(l.at(0, 0.7, 0), V3(4, 2.4, 4), yaw: k.yaw, timber, top: timber * 0.8)
        ch.props.gable(l.at(0, 3.1, 0), width: 4, depth: 4, rise: 1.3, yaw: k.yaw, snowy ? c(0xF4F8FC) : c(0x5A5048), gableColor: timber, overhang: 0.8)
        ch.props.box(l.at(-2.02, 1.5, 0), V3(0.1, 1.3, 1.4), yaw: k.yaw, straw)
        for z: Float in [-0.3, 0.3] { ch.props.beam(l.at(-3.2, -0.1, z), l.at(-2.1, 1.5, z), width: 0.06, timber * 1.3) }
        if !snowy {
            for (x, z) in [(-2.4, 3.2), (-3.4, -2.8), (0.4, -3.9)] as [(Float, Float)] {
                let p = k.on(x, z)
                for a: Float in [0, 2.1, 4.2] { ch.props.beam(p + V3(cos(a), 0, sin(a)) * 0.6, p + V3(0, 1.9, 0), width: 0.06, timber) }
                ch.props.blob(p + V3(0, 0.95, 0), radius: V3(0.75, 0.8, 0.75), straw, rng: &k.rng, jitter: 0.2)
            }
        } else {
            woodpile(&ch.props, k.on(-2.2, 3), yaw: k.yaw, length: 2.2, height: 1.0, snow: true)
        }
    }

    /// Boulders above the road with ibex on them: one on the top looking down the valley.
    static func ibexRocks(_ ch: inout Chunk, _ k: inout Kit) {
        let snowy = k.site.snowy
        let rock = c(0x8A8680), dark = c(0x6A6660)
        let cap: V3? = snowy ? c(0xF2F6FB) : (k.chance(0.5) ? c(0x6E8F4A) : nil)
        var tops: [V3] = []
        for (x, z, r) in [(0, 0, 2.3), (-2.4, 1.8, 1.5), (1.6, -2.6, 1.7), (-1.6, -2.2, 1.1), (2.6, 2.2, 1.3)] as [(Float, Float, Float)] {
            let p = k.on(x, z)
            let rr = r * k.f(0.85, 1.1)
            ch.props.blob(p + V3(0, rr * 0.35, 0), radius: V3(rr, rr * 0.8, rr * k.f(0.85, 1.15)), k.chance(0.5) ? rock : dark, rng: &k.rng, jitter: 0.14, topColor: cap)
            tops.append(p + V3(0, rr * 0.35 + rr * 0.8 * 0.78, 0))
        }
        ibex(&ch.props, tops[0], yaw: k.yaw - .pi / 2 + k.f(-0.6, 0.6), scale: 1.1)
        if k.chance(0.8) { ibex(&ch.props, tops[2], yaw: k.yaw + k.f(1, 2.4), scale: 0.95) }
        if k.chance(0.5) { ibex(&ch.props, k.on(-3.6, -0.6), yaw: k.yaw + k.f(-2, -1), scale: 0.7) }
        if !snowy { marmot(&ch.props, tops[3], yaw: k.yaw - .pi / 2, upright: true, scale: 1.3) }
    }

    /// Rows of snow fences on the slope above the road, to hold the snow where it lies.
    static func avalancheFences(_ ch: inout Chunk, _ k: inout Kit) {
        let steel = c(0x5A5048), slat = c(0x7A6A58)
        for (row, x) in [Float(-8), 0, 8].enumerated() {
            let count = row == 1 ? 4 : 3
            for i in 0..<count {
                let z = (Float(i) - Float(count - 1) / 2) * 6.2 + (row == 1 ? 0 : 1.2)
                let a = k.on(x, z - 2.6), b = k.on(x, z + 2.6)
                // Leaning back into the hill, propped from behind.
                let lean = k.xAxis * -0.7 + V3(0, 2.7, 0)
                ch.props.beam(a, a + lean, width: 0.12, steel)
                ch.props.beam(b, b + lean, width: 0.12, steel)
                ch.props.beam(a + lean, k.on(x + 2.2, z - 2.6), width: 0.09, steel)
                ch.props.beam(b + lean, k.on(x + 2.2, z + 2.6), width: 0.09, steel)
                for t: Float in [0.3, 0.62, 0.95] { ch.props.beam(a + lean * t, b + lean * t, width: 0.16, slat) }
            }
        }
    }

    /// A chairlift: the bottom station by the road, pylons climbing away up the hill, chairs on the rope.
    static func skiLift(_ ch: inout Chunk, _ k: inout Kit) {
        let snowy = k.site.snowy
        let steel = c(0x8A9096), yellow = c(0xF2C230), timber = c(0x7A4E2C), dark = c(0x2A2C30)
        // The station: a hut, and the bullwheel on its gantry.
        let hg = k.on(-2.5, -4.2)
        ch.props.box(hg - V3(0, 0.3, 0), V3(3, 2.8, 3), yaw: k.yaw, timber)
        ch.props.gable(hg + V3(0, 2.5, 0), width: 3, depth: 3, rise: 0.9, yaw: k.yaw, snowy ? c(0xF4F8FC) : c(0x4A3A30), gableColor: timber, overhang: 0.4)
        ch.props.box(hg - k.xAxis * 1.52 + V3(0, 0.2, 0), V3(0.08, 1.9, 0.9), yaw: k.yaw, c(0xB8302A))
        ch.glow.box(hg - k.xAxis * 1.52 + V3(0, 1.2, 0) + k.zAxis * 1.0, V3(0.07, 0.7, 0.6), yaw: k.yaw, c(0xFFC060, 0.5))
        let top: Float = 4.6
        let wheelAt = k.on(0, 0) + V3(0, top, 0)
        for z: Float in [-2.3, 2.3] { ch.props.box(k.on(0, z) - V3(0, 0.3, 0), V3(0.3, top + 0.3, 0.3), yaw: k.yaw, steel) }
        ch.props.box(wheelAt - V3(0, 0.1, 0), V3(0.36, 0.36, 5), yaw: k.yaw, steel)
        ch.props.prism(wheelAt - V3(0, 0.45, 0), r0: 1.9, r1: 1.9, height: 0.22, sides: 12, yellow, top: dark)
        // Pylons up the line, the rope over their arms, chairs hanging from it.
        var ropeA = wheelAt + k.zAxis * 1.9 - V3(0, 0.34, 0), ropeB = wheelAt - k.zAxis * 1.9 - V3(0, 0.34, 0)
        var n = 0
        for x: Float in [22, 46, 70, 94] {
            let g = k.on(x, 0)
            let headY = g.y + 8.5
            ch.props.prism(g - V3(0, 0.4, 0), r0: 0.36, r1: 0.22, height: 8.9, sides: 5, steel)
            let head = V3(g.x, headY, g.z)
            ch.props.box(head - V3(0, 0.12, 0), V3(0.24, 0.24, 4.4), yaw: k.yaw, steel)
            let a = head + k.zAxis * 1.9 - V3(0, 0.3, 0), b = head - k.zAxis * 1.9 - V3(0, 0.3, 0)
            for p in [a, b] { ch.props.box(p - V3(0, 0.1, 0), V3(1.0, 0.2, 0.16), yaw: k.yaw, dark) }
            ch.props.beam(ropeA, a, width: 0.05, dark)
            ch.props.beam(ropeB, b, width: 0.05, dark)
            for (side, from, to) in [(Float(1), ropeA, a), (-1, ropeB, b)] {
                let t: Float = side > 0 ? 0.35 + Float(n % 2) * 0.3 : 0.7 - Float(n % 2) * 0.3
                let hang = from + (to - from) * t
                let seat = hang - V3(0, 2.4, 0)
                ch.props.beam(hang, seat + V3(0, 0.6, 0), width: 0.05, steel)
                ch.props.box(seat + V3(0, 0.6, 0), V3(0.06, 0.06, 1.7), yaw: k.yaw, steel)
                ch.props.box(seat, V3(0.5, 0.08, 1.7), yaw: k.yaw, c(0xB8302A))
                ch.props.box(seat + k.xAxis * (side * 0.24) + V3(0, 0.08, 0), V3(0.06, 0.5, 1.7), yaw: k.yaw, c(0xB8302A))
            }
            if x == 94 { ch.props.prism(head + V3(0, 0.15, 0), r0: 1.9, r1: 1.9, height: 0.2, sides: 12, yellow, top: dark) }
            ropeA = a; ropeB = b
            n += 1
        }
        // The queue's rails, the piste's marker poles, skis in the rack.
        railFence(&ch.props, k, SIMD2(-4.5, 1.5), SIMD2(-1.2, 1.5), c(0xD8302A), rails: [0.9])
        railFence(&ch.props, k, SIMD2(-4.5, 3.2), SIMD2(-1.2, 3.2), c(0xD8302A), rails: [0.9])
        for i in 0..<3 {
            let p = k.on(6 + Float(i) * 7, 4.5 + Float(i))
            ch.props.box(p - V3(0, 0.2, 0), V3(0.08, 1.9, 0.08), yaw: k.yaw, c(0xF07A2A), top: dark)
        }
        if snowy {
            let rack = k.on(-5.2, -1.2)
            ch.props.box(rack + V3(0, 0.9, 0), V3(0.08, 0.08, 2.2), yaw: k.yaw, steel)
            for z: Float in [-1.0, 1.0] { ch.props.box(rack + k.zAxis * z - V3(0, 0.1, 0), V3(0.08, 1.1, 0.08), yaw: k.yaw, steel) }
            for (i, col) in ([0xE0303A, 0x2E8FD0, 0xF4D03A, 0x3AA878] as [UInt32]).enumerated() {
                ch.props.box(rack + k.zAxis * (Float(i) * 0.45 - 0.7) - k.xAxis * 0.1, V3(0.05, 1.7, 0.09), yaw: k.yaw, c(col))
            }
        }
    }

    /// A piste groomer parked off the road: tracks, a red cab, the blade in front and the tiller behind.
    static func snowCat(_ ch: inout Chunk, _ k: inout Kit) {
        let red = c(0xC8302A), dark = c(0x24262A), steel = c(0x9A9EA4)
        let g = k.on(0, 0)
        let l = Local(g, k.yaw + k.f(-0.2, 0.2))
        for x: Float in [-1.25, 1.25] { ch.props.box(l.at(x, 0, 0), V3(0.75, 0.85, 4.4), yaw: l.yaw, dark, top: c(0xE8EEF4)) }
        ch.props.box(l.at(0, 0.6, 0.2), V3(1.9, 0.7, 3.6), yaw: l.yaw, red)
        ch.props.box(l.at(0, 1.3, -0.7), V3(2.0, 1.25, 1.7), yaw: l.yaw, red, top: c(0xF2F2EE))
        ch.props.box(l.at(0, 1.75, -0.72), V3(2.04, 0.55, 1.74), yaw: l.yaw, c(0x1E2A36))
        ch.props.box(l.at(0, 0.05, -2.75), V3(3.9, 0.95, 0.22), yaw: l.yaw, steel, top: steel * 0.8)
        for x: Float in [-0.8, 0.8] { ch.props.beam(l.at(x, 0.7, -1.9), l.at(x, 0.5, -2.7), width: 0.12, dark) }
        ch.props.box(l.at(0, 0.1, 2.7), V3(3.6, 0.5, 0.9), yaw: l.yaw, c(0xE8B33A), top: dark)
        ch.glow.box(l.at(0.6, 2.55, -0.7), V3(0.16, 0.14, 0.16), yaw: l.yaw, c(0xFF8A20, 1.6))
        // Marker poles bundled beside it and a fuel drum.
        for i in 0..<5 { ch.props.box(k.on(2.9, -1.4 + Float(i) * 0.13, 0.05 + Float(i % 2) * 0.1), V3(2.4, 0.08, 0.08), yaw: k.yaw, c(i % 2 == 0 ? 0xF07A2A : 0x2E8FD0)) }
        drum(&ch.props, k.on(2.8, 1.2), c(0x2E6A9A))
    }

    /// A marmot colony at the verge: the burrow, a sentinel bolt upright on its rock, flowers in the turf.
    static func marmots(_ ch: inout Chunk, _ k: inout Kit) {
        let rock = c(0x8A8680)
        let mound = k.on(0.4, 0)
        ch.props.blob(mound + V3(0, 0.05, 0), radius: V3(0.9, 0.3, 1.1), c(0x7A6248), rng: &k.rng, jitter: 0.15)
        ch.props.box(mound - k.xAxis * 0.75 + V3(0, 0.02, 0), V3(0.2, 0.26, 0.4), yaw: k.yaw, c(0x1E1814))
        let rp = k.on(-0.8, 1.2)
        let r = k.f(0.4, 0.55)
        ch.props.blob(rp + V3(0, r * 0.4, 0), radius: V3(r, r * 0.75, r), rock, rng: &k.rng, jitter: 0.15)
        marmot(&ch.props, rp + V3(0, r * 0.4 + r * 0.62, 0), yaw: k.yaw - .pi / 2 + k.f(-0.5, 0.5), upright: true, scale: 1.25)
        marmot(&ch.props, k.on(-0.7, -0.9), yaw: k.f(0, 6.28), upright: false, scale: 1.25)
        if k.chance(0.6) { marmot(&ch.props, k.on(0.1, -1.6), yaw: k.f(0, 6.28), upright: k.chance(0.5), scale: 0.8) }
        if !k.site.snowy {
            for _ in 0..<7 {
                let p = k.on(k.f(-1.8, 1.4), k.f(-2, 2))
                ch.props.box(p, V3(0.1, 0.2, 0.1), yaw: 0, c(0x4C8A32), top: c(k.pick([0x2E4AC8, 0xF4D03A, 0xE86A9A, 0xF2F2F2] as [UInt32])))
            }
        }
    }

    /// A walkers' signpost in the mountains' yellow, and a boulder painted with the path's blaze.
    static func waySign(_ ch: inout Chunk, _ k: inout Kit) {
        let arms = [k.yaw + k.f(-0.3, 0.3), k.yaw + .pi + k.f(-0.3, 0.3), k.yaw - .pi / 2]
        signpost(&ch.props, k.on(0, 0), arms: Array(arms.prefix(k.n(2, 3))), post: c(0x8A8E92), arm: c(0xF4D03A), tip: c(0xF2F2EE), height: 2.6, length: 0.85, deep: 0.17)
        let p = k.on(0.5, 1.2)
        let r = k.f(0.45, 0.6)
        ch.props.blob(p + V3(0, r * 0.4, 0), radius: V3(r, r * 0.8, r), c(0x8A8680), rng: &k.rng, jitter: 0.12, topColor: k.site.snowy ? c(0xF2F6FB) : nil)
        for (i, col) in ([0xF2F2EE, 0xD8302A, 0xF2F2EE] as [UInt32]).enumerated() {
            ch.props.box(p - k.xAxis * (r * 0.92) + V3(0, r * 0.25 + Float(i) * 0.11, 0), V3(0.06, 0.11, 0.36), yaw: k.yaw, c(col))
        }
        if k.site.snowy {
            let s = k.on(-0.4, -1.3)
            ch.props.box(s - V3(0, 0.2, 0), V3(0.07, 2.6, 0.07), yaw: k.yaw, c(0xF07A2A), top: c(0x24262A))
        }
    }

    /// A winter's firewood stacked under a strip of roof, the chopping block beside it.
    static func woodStore(_ ch: inout Chunk, _ k: inout Kit) {
        let snowy = k.site.snowy
        let wood = c(0x6A4E36)
        let g = k.on(0.6, 0)
        woodpile(&ch.props, g, yaw: k.yaw, length: 3.4, height: 1.5, snow: false)
        for z: Float in [-1.8, 1.8] { ch.props.box(g + k.zAxis * z - V3(0, 0.2, 0), V3(0.12, 2.1, 0.12), yaw: k.yaw, wood) }
        ch.props.box(g + V3(0, 1.9, 0), V3(1.1, 0.08, 4.1), yaw: k.yaw, snowy ? c(0xF4F8FC) : c(0x4A3A30))
        let b = k.on(-1.2, 1.6)
        ch.props.prism(b - V3(0, 0.1, 0), r0: 0.34, r1: 0.3, height: 0.55, sides: 7, c(0x6A4A32), top: c(0xC89A6A))
        ch.props.beam(b + V3(0, 0.45, 0), b + V3(0.3, 1.15, 0.2), width: 0.045, c(0x8A6A48))
        if snowy {
            // A sledge propped against the stack.
            let s = k.on(-0.3, -2.3)
            for x: Float in [-0.22, 0.22] { ch.props.beam(s + k.xAxis * x, s + k.xAxis * x + V3(0, 1.2, 0) + k.zAxis * 0.5, width: 0.05, c(0xC9A66B)) }
            ch.props.box(s + V3(0, 0.55, 0) + k.zAxis * 0.22, V3(0.5, 0.55, 0.05), yaw: k.yaw, c(0xC9A66B))
        }
    }

    static func snowman(_ ch: inout Chunk, _ k: inout Kit) {
        let snow = c(0xF4F8FC)
        let g = k.on(0, 0)
        let face = -k.xAxis
        ch.props.blob(g + V3(0, 0.45, 0), radius: V3(0.6, 0.55, 0.6), snow, rng: &k.rng, jitter: 0.06)
        ch.props.blob(g + V3(0, 1.15, 0), radius: V3(0.42, 0.4, 0.42), snow, rng: &k.rng, jitter: 0.06)
        ch.props.blob(g + V3(0, 1.72, 0), radius: V3(0.28, 0.27, 0.28), snow, rng: &k.rng, jitter: 0.05)
        ch.props.beam(g + V3(0, 1.72, 0) + face * 0.24, g + V3(0, 1.7, 0) + face * 0.55, width: 0.07, c(0xF07A2A))
        ch.props.prism(g + V3(0, 1.94, 0), r0: 0.3, r1: 0.3, height: 0.04, sides: 7, c(0x1E1E22))
        ch.props.prism(g + V3(0, 1.98, 0), r0: 0.18, r1: 0.17, height: 0.24, sides: 7, c(0x1E1E22))
        ch.props.prism(g + V3(0, 1.42, 0), r0: 0.34, r1: 0.32, height: 0.1, sides: 7, c(0xC8302A))
        for s: Float in [-1, 1] { ch.props.beam(g + V3(0, 1.2, 0) + k.zAxis * (s * 0.35), g + V3(0, 1.6, 0) + k.zAxis * (s * 1.0), width: 0.035, c(0x4A3A2A)) }
        for i in 0..<2 {
            let p = k.on(0.9 + Float(i) * 0.4, -1.1 + Float(i) * 2.0)
            ch.props.blob(p + V3(0, 0.1, 0), radius: V3(0.5, 0.25, 0.6), snow, rng: &k.rng, jitter: 0.1)
        }
    }

    // MARK: The desert

    /// A pickup: `rust` leaves it on its blocks with the bonnet up.
    /// A light-cycle at its charge point (the country's model in its colour), or noted while baking.
    static func lightCycle(_ ch: inout Chunk, at p: V3, yaw: Float, hue: UInt32) {
        if let r = recording {
            r.placed.append(Placed(ref: RouteDressing.lightCycles[hue] ?? "base:light-cycle-cyan", at: p, yaw: yaw, scale: 1, tints: [:]))
            return
        }
        RouteDressing.lightCycle(&ch, at: p, yaw: yaw, hue: hue)
    }

    static func pickup(_ ch: inout Chunk, _ p: V3, yaw: Float, _ paint: V3, rust: Bool) {
        if let r = recording {
            r.placed.append(Placed(ref: rust ? "base:pickup-rusty" : "base:pickup", at: p, yaw: yaw, scale: 1, tints: ["paint": paint]))
            return
        }
        let l = Local(p, yaw)
        let dark = c(0x1E1E22), glass = c(0x2A3A44)
        let right = V3(l.cs, 0, -l.sn)
        ch.props.box(l.at(0, 0.45, 0), V3(1.9, 0.55, 4.9), yaw: yaw, paint)
        ch.props.box(l.at(0, 1.0, -1.65), V3(1.8, 0.4, 1.5), yaw: yaw, paint, top: paint * 0.9)
        ch.props.box(l.at(0, 1.0, -0.15), V3(1.82, 0.95, 1.55), yaw: yaw, paint, top: paint * 0.85)
        ch.props.box(l.at(0, 1.42, -0.15), V3(1.86, 0.45, 1.3), yaw: yaw, glass)
        for x: Float in [-0.9, 0.9] { ch.props.box(l.at(x, 1.0, 1.55), V3(0.08, 0.5, 1.75), yaw: yaw, paint * 0.9) }
        ch.props.box(l.at(0, 1.0, 2.42), V3(1.86, 0.5, 0.08), yaw: yaw, paint * 0.9)
        ch.props.box(l.at(0, 0.6, -2.47), V3(1.5, 0.5, 0.06), yaw: yaw, dark)
        for (x, z) in [(-0.92, -1.6), (0.92, -1.6), (-0.92, 1.5), (0.92, 1.5)] as [(Float, Float)] {
            if rust && z < 0 {
                ch.props.box(l.at(x * 0.8, 0, z), V3(0.4, 0.45, 0.4), yaw: yaw, c(0x8A8680))
            } else {
                wheel(&ch.props, l.at(x, 0.42, z), axis: right, radius: 0.42, width: 0.3, dark, hubCol: c(0x8A8E92))
            }
        }
        if rust { ch.props.box(l.at(0, 1.35, -1.0), V3(1.75, 0.95, 0.06), yaw: yaw, paint * 0.8) }
    }

    /// A fuel stop: a canopy over two pumps, a flat-roofed store with an awning, a tall sign, drums, tyres, a
    /// truck round the side.
    static func fuelStop(_ ch: inout Chunk, _ k: inout Kit) {
        let cream = c(0xEFE2C4), red = c(0xC8402E), teal = c(0x3E8A8A), steel = c(0x8A8E92), dark = c(0x24262A)
        // The canopy and its pumps.
        let cg = k.on(-7, 0)
        let cl = Local(cg, k.yaw)
        for (x, z) in [(-2.6, -3.4), (2.6, -3.4), (-2.6, 3.4), (2.6, 3.4)] as [(Float, Float)] {
            let p = k.on(-7 + x, z)
            ch.props.box(V3(p.x, min(p.y, cg.y) - 0.2, p.z), V3(0.26, cg.y + 4.3 - min(p.y, cg.y) + 0.2, 0.26), yaw: k.yaw, cream)
        }
        ch.props.box(cl.at(0, 4.3, 0), V3(7.2, 0.5, 9.2), yaw: k.yaw, cream, top: c(0xD8CCB0))
        ch.props.box(cl.at(0, 4.42, 0), V3(7.3, 0.2, 9.3), yaw: k.yaw, red)
        ch.props.box(cl.at(0, -0.05, 0), V3(1.1, 0.2, 5.4), yaw: k.yaw, c(0xB8B4AC))
        for z: Float in [-1.6, 1.6] {
            ch.props.box(cl.at(0, 0.15, z), V3(0.6, 1.55, 0.45), yaw: k.yaw, z < 0 ? red : teal, top: cream)
            ch.props.box(cl.at(-0.31, 1.0, z), V3(0.04, 0.42, 0.34), yaw: k.yaw, dark)
            ch.glow.box(cl.at(-0.33, 1.26, z), V3(0.03, 0.1, 0.24), yaw: k.yaw, c(0xFFE0A0, 0.9))
            ch.props.beam(cl.at(0.1, 1.3, z + 0.26), cl.at(-0.2, 0.5, z + 0.5), width: 0.04, dark)
        }
        // The store.
        let sg = k.on(4, 0)
        let base = V3(sg.x, min(sg.y, k.on(1, 0).y, k.on(7, 0).y) - 0.3, sg.z)
        let sl = Local(base, k.yaw)
        ch.props.box(base, V3(6, 3.6, 11), yaw: k.yaw, cream)
        ch.props.box(base + V3(0, 3.6, 0), V3(6.3, 0.35, 11.3), yaw: k.yaw, c(0xB5553A), top: c(0x8A8680))
        ch.props.box(sl.at(-3.7, 2.75, 0), V3(1.4, 0.1, 8.4), yaw: k.yaw, teal, top: teal * 1.2)
        ch.props.box(sl.at(-3.04, 0.3, 0), V3(0.08, 2.1, 1.0), yaw: k.yaw, c(0x5A3A2A))
        for z: Float in [-3, 3] { ch.props.box(sl.at(-3.04, 1.1, z), V3(0.08, 1.3, 2.6), yaw: k.yaw, c(0x2A3A44)) }
        for z: Float in [-2.2, 2.2] { ch.props.beam(sl.at(-1.5, 3.9, z), sl.at(-1.5, 5.0, z), width: 0.12, steel) }
        ch.props.box(sl.at(-1.5, 4.7, 0), V3(0.2, 1.3, 5.6), yaw: k.yaw, red, top: cream)
        ch.props.box(sl.at(-1.62, 5.15, 0), V3(0.06, 0.34, 4.6), yaw: k.yaw, cream)
        ch.props.box(sl.at(-3.5, 0.3, -1.6), V3(0.8, 1.0, 1.5), yaw: k.yaw, c(0xF2F2EE), top: c(0x2E6FB8))
        ch.props.box(sl.at(-3.4, 0.3, 4.7), V3(0.7, 1.8, 0.8), yaw: k.yaw, red, top: dark)
        bench(&ch.props, sl.at(-3.5, 0.3, 1.9), yaw: k.yaw + .pi, c(0x8A6A48), legs: dark)
        // The sign on its pole by the road, at the end riders reach first.
        let pole = k.on(-11.5, 9.5 * k.from)
        ch.props.prism(pole - V3(0, 0.3, 0), r0: 0.2, r1: 0.14, height: 9.3, sides: 6, steel)
        ch.props.box(pole + V3(0, 7.2, 0), V3(2.8, 1.6, 0.3), yaw: k.yaw, red, top: cream)
        ch.props.box(pole + V3(0, 7.75, 0), V3(2.3, 0.4, 0.36), yaw: k.yaw, cream)
        ch.glow.box(pole + V3(0, 6.9, 0), V3(2.6, 0.12, 0.34), yaw: k.yaw, c(0xFFD070, 0.9))
        ch.props.box(pole + V3(0, 5.6, 0), V3(1.8, 0.9, 0.2), yaw: k.yaw, cream, top: teal)
        // Round the side: drums, a stack of tyres, a gas tank on its cradle, the truck.
        for (i, col) in ([0x2E6A9A, 0xC8402E, 0x8A8E92, 0xE0A030] as [UInt32]).enumerated() {
            drum(&ch.props, k.on(1.6 + Float(i % 2) * 0.7, 7.2 + Float(i / 2) * 0.7), c(col))
        }
        let tyres = k.on(-1.5, -8)
        for i in 0..<4 { ch.props.prism(tyres + V3(k.f(-0.05, 0.05), Float(i) * 0.24, 0), r0: 0.42, r1: 0.42, height: 0.22, sides: 8, dark, top: c(0x3A3C42)) }
        let tank = k.on(7.5, -8, 0.95)
        ch.props.frustum(tank - k.zAxis * 1.6, tank + k.zAxis * 1.6, r0: 0.7, r1: 0.7, sides: 8, c(0xE8E8E4))
        for z: Float in [-1.6, 1.6] { ch.props.blob(tank + k.zAxis * z, radius: V3(0.68, 0.68, 0.3), c(0xE8E8E4), rng: &k.rng, jitter: 0.02) }
        for z: Float in [-1, 1] { ch.props.box(k.on(7.5, -8 + z, -0.1), V3(1.1, 0.5, 0.2), yaw: k.yaw, steel) }
        pickup(&ch, k.on(-2.5, 10), yaw: k.yaw + k.f(-0.3, 0.3) + .pi / 2, c(k.pick([0x5E8A92, 0xD8C8A0, 0xB8402E, 0x4A6A4A] as [UInt32])), rust: false)
        person(&ch, &k, "man", x: -5.6, z: 0.6, yaw: 1.4)
        dog(&ch, k, x: 0.2, z: 1.2, yaw: -.pi / 2)
    }

    /// A wind pump on its lattice tower over a galvanised tank and a trough, cattle come in to drink.
    static func windPump(_ ch: inout Chunk, _ k: inout Kit) {
        let steel = c(0x8A8E92), galv = c(0x9AA4A8)
        let g = k.on(0, 0)
        let l = Local(g, k.yaw + k.f(0, 1.5))
        let h: Float = 9.5
        func leg(_ i: Int, _ t: Float) -> V3 {
            let sx: Float = i == 0 || i == 3 ? -1 : 1, sz: Float = i < 2 ? -1 : 1
            let r = 1.35 * (1 - t) + 0.22 * t
            return l.at(sx * r, h * t, sz * r)
        }
        for i in 0..<4 { ch.props.beam(leg(i, -0.03), leg(i, 1), width: 0.1, steel) }
        for level in 1...3 {
            let t = Float(level) / 4
            for i in 0..<4 {
                ch.props.beam(leg(i, t), leg((i + 1) % 4, t), width: 0.05, steel)
                ch.props.beam(leg(i, t - 0.25), leg((i + 1) % 4, t), width: 0.04, steel)
            }
        }
        // The wheel, its vanes, and the tail that holds it to the wind.
        let axis = simd_normalize(V3(cos(l.yaw + 0.6), 0, -sin(l.yaw + 0.6)))
        let hub = l.at(0, h + 0.35, 0) + axis * 0.5
        let u = simd_normalize(simd_cross(axis, V3(0, 1, 0)))
        let up = V3(0, 1, 0)
        for i in 0..<12 {
            let a0 = Float(i) / 12 * 2 * .pi, a1 = a0 + 0.36
            let d0 = u * cos(a0) + up * sin(a0), d1 = u * cos(a1) + up * sin(a1)
            ch.props.panel(hub + d0 * 0.35, hub + d1 * 0.35 + axis * 0.06, hub + d0 * 1.55, hub + d1 * 1.55 + axis * 0.14, i % 2 == 0 ? galv : galv * 0.85)
        }
        ch.props.box(hub - axis * 0.5 - V3(0, 0.2, 0), V3(0.3, 0.4, 0.3), yaw: l.yaw, steel)
        ch.props.beam(hub - axis * 0.5, hub - axis * 2.6, width: 0.06, steel)
        ch.props.panel(hub - axis * 1.7 + up * 0.5, hub - axis * 2.9 + up * 0.7, hub - axis * 1.7 - up * 0.5, hub - axis * 2.9 - up * 0.7, c(0xB8402E))
        ch.props.beam(l.at(0, 0, 0), l.at(0, h, 0), width: 0.04, steel * 0.7)
        // The tank and the trough.
        let tank = k.on(3.4, 1.2)
        ch.props.prism(tank - V3(0, 0.2, 0), r0: 2.0, r1: 2.0, height: 1.6, sides: 10, galv, top: c(0x4E7C92))
        ch.props.beam(l.at(0.3, 0.5, 0), tank + V3(0, 1.3, 0) - k.xAxis * 2.0, width: 0.07, steel)
        let tr = k.on(-3.4, -1.6)
        ch.props.box(tr - V3(0, 0.1, 0), V3(0.7, 0.55, 3.2), yaw: k.yaw, galv * 0.9, top: c(0x4E7C92))
        for (x, z, turn) in [(-4.6, -1.0, -Float.pi / 2), (-2.3, -2.6, Float.pi / 2 + 0.3), (-4.4, 2.2, 0.8)] as [(Float, Float, Float)] where k.chance(0.75) {
            cow(&ch.props, k.on(x, z), yaw: k.yaw + turn, coat: k.chance(0.5) ? 1 : 2, grazing: x < -2.5 && z < 0, fine: k.fine(x))
        }
    }

    /// A dry wash crossing under the road: a bed of pale cracked mud between its banks, boulders, driftwood, dead
    /// trees, depth posts where it meets the road.
    static func dryWash(_ ch: inout Chunk, _ k: inout Kit) {
        let bed = c(0xD9C3A0), bank = c(0xA8825A), crack = c(0xA89070)
        func mid(_ x: Float) -> Float { 1.8 * sin(x * 0.28 + 0.6) }
        var last: (V3, V3)?
        var x: Float = -11.6
        while x <= 12 {
            let z = mid(x)
            let a = k.on(x, z - 2.6, 0.06), b = k.on(x, z + 2.6, 0.06)
            let y = min(a.y, b.y)
            let l = V3(a.x, y, a.z), r = V3(b.x, y, b.z)
            if let (pl, pr) = last {
                ch.props.panel(pl, pr, l, r, bed * (0.92 + 0.14 * Noise.cell(Int32(x), 3, 11)))
                ch.props.panel(pl - k.zAxis * 0.9 + V3(0, 0.3, 0), pl, l - k.zAxis * 0.9 + V3(0, 0.3, 0), l, bank)
                ch.props.panel(pr, pr + k.zAxis * 0.9 + V3(0, 0.3, 0), r, r + k.zAxis * 0.9 + V3(0, 0.3, 0), bank)
                let m0 = (pl + pr) / 2 + V3(0, 0.02, 0), m1 = (l + r) / 2 + V3(0, 0.02, 0)
                ch.props.beam(m0 + k.zAxis * k.f(-1.8, 1.8), m1 + k.zAxis * k.f(-1.8, 1.8), width: 0.07, crack)
            }
            last = (l, r)
            x += 2.95
        }
        for _ in 0..<8 {
            let sx = k.f(-10, 11), side: Float = k.chance(0.5) ? -1 : 1
            let p = k.on(sx, mid(sx) + side * k.f(2.2, 3.6), -0.15)
            kitProp(&ch.props, k.chance(0.3) ? .boulder : .rock, far: !k.fine(sx), p, yaw: k.f(0, 6.28), scale: k.f(0.35, 0.8))
        }
        for (sx, side) in [(3.5, 1), (-4, -1)] as [(Float, Float)] {
            let p = k.on(sx, mid(sx) + side * 4.6, -0.2)
            kitProp(&ch.props, .deadTree, far: !k.fine(sx), p, yaw: k.f(0, 6.28), scale: k.f(0.8, 1.15))
        }
        for i in 0..<2 {
            let sx = k.f(-7, 8)
            let p = k.on(sx, mid(sx) + k.f(-1.5, 1.5), 0.2)
            let dir = V3(cos(k.f(0, 3.14)), 0, sin(k.f(0, 3.14)))
            ch.props.frustum(p - dir * k.f(1, 1.8), p + dir * k.f(1, 1.8), r0: 0.18, r1: 0.11, sides: 5, c(i == 0 ? 0xB8A890 : 0xA89878))
        }
        // Depth posts either side of the bed at the road's edge, a gauge standing in it.
        for s: Float in [-1, 1] {
            let p = k.on(-11.7, mid(-11.7) + s * 3.8)
            for j in 0..<4 { ch.props.box(p + V3(0, Float(j) * 0.4 - 0.2, 0), V3(0.14, 0.4, 0.14), yaw: k.yaw, c(j % 2 == 0 ? 0xF2F2EE : 0xE0303A)) }
        }
        let gauge = k.on(-8, mid(-8))
        ch.props.box(gauge - V3(0, 0.2, 0), V3(0.16, 2.2, 0.05), yaw: k.yaw + .pi / 2, c(0xF2F2EE))
        for j in 0..<4 { ch.props.box(gauge + V3(0, 0.3 + Float(j) * 0.45, 0), V3(0.18, 0.06, 0.06), yaw: k.yaw + .pi / 2, c(0x1E1E22)) }
        for _ in 0..<4 {
            let sx = k.f(-9, 10), side: Float = k.chance(0.5) ? -1 : 1
            let p = k.on(sx, mid(sx) + side * k.f(3.8, 5.5))
            let r = k.f(0.4, 0.7)
            ch.props.blob(p + V3(0, r * 0.5, 0), radius: V3(r, r * 0.7, r), c(0x8A9A72), rng: &k.rng, jitter: 0.25)
        }
    }

    /// Balanced rocks: pillars of banded sandstone under harder caps, scree round their feet.
    static func rockStacks(_ ch: inout Chunk, _ k: inout Kit) {
        let strata: [V3] = [c(0xC9693C), c(0xE39A5A), c(0xB4523A), c(0xD27A48)]
        let capRock = c(0x8E5A44)
        let count = k.n(2, 3)
        for i in 0..<count {
            let x = Float(i) * 4.6 - Float(count - 1) * 2.3 + k.f(-0.8, 0.8), z = k.f(-4, 4)
            var p = k.on(x, z) - V3(0, 0.3, 0)
            var r = k.f(1.5, 2.1)
            let blocks = k.n(3, 5)
            for b in 0..<blocks {
                let last = b == blocks - 1
                let rr = last ? r * k.f(1.5, 1.9) : r
                let ry = last ? rr * 0.45 : rr * 0.9
                ch.props.blob(p + V3(0, ry * 0.8, 0), radius: V3(rr, ry, rr * k.f(0.85, 1.1)), last ? capRock : strata[(b + i) % strata.count], rng: &k.rng, jitter: 0.12)
                p += V3(k.f(-0.15, 0.15), ry * 1.5, k.f(-0.15, 0.15))
                r *= k.f(0.72, 0.86)
            }
        }
        for _ in 0..<6 {
            let p = k.on(k.f(-6.5, 6.5), k.f(-6, 6))
            let r = k.f(0.3, 0.75)
            ch.props.blob(p + V3(0, r * 0.3, 0), radius: V3(r, r * 0.7, r * 1.1), k.pick(strata) * 0.92, rng: &k.rng, jitter: 0.22)
        }
    }

    /// A truck left where it stopped, bonnet up, under what's left of a billboard.
    static func rustyTruck(_ ch: inout Chunk, _ k: inout Kit) {
        let rust = c(k.pick([0x8A4A2A, 0x7A5A3A, 0x5E7A82] as [UInt32]))
        pickup(&ch, k.on(-1, 0.5), yaw: k.yaw + k.f(-0.5, 0.5), rust, rust: true)
        let tyre = k.on(-3.2, -2.2)
        ch.props.prism(tyre, r0: 0.42, r1: 0.42, height: 0.26, sides: 8, c(0x1E1E22), top: c(0x3A3C42))
        let tw = k.on(-2.6, 2.8)
        ch.props.blob(tw + V3(0, 0.4, 0), radius: V3(0.5, 0.45, 0.5), c(0xA8905A), rng: &k.rng, jitter: 0.35)
        // The billboard's frame: most of its boards gone.
        let wood = c(0x6A5A48)
        let x: Float = 3.4
        for z: Float in [-3.2, 0, 3.2] {
            let p = k.on(x, z)
            ch.props.box(p - V3(0, 0.3, 0), V3(0.2, 6.8, 0.2), yaw: k.yaw, wood)
            ch.props.beam(p + V3(0, 3.6, 0), k.on(x + 2.4, z), width: 0.1, wood)
        }
        let base = k.on(x, 0)
        for y: Float in [3.3, 6.3] { ch.props.box(base + V3(0, y, 0) - k.xAxis * 0.12, V3(0.1, 0.16, 7.4), yaw: k.yaw, wood) }
        let faded: [UInt32] = [0xC8B8A0, 0xA88A78, 0x9AA8A8, 0xD8C8A8]
        for i in 0..<7 where k.chance(0.55) {
            ch.props.box(base + V3(0, 3.5, 0) - k.xAxis * 0.2 + k.zAxis * (Float(i) - 3) * 1.0, V3(0.05, k.f(1.6, 2.8), 0.95), yaw: k.yaw, c(k.pick(faded)))
        }
        kitProp(&ch.props, .cactus, far: !k.fine(2), k.on(1.6, -4), yaw: k.f(0, 6.28), scale: k.f(0.8, 1.2))
    }

    /// A stand of cactus among rocks, a bleached skull at its edge.
    static func cactusStand(_ ch: inout Chunk, _ k: inout Kit) {
        let lib = PropKit.library
        let tall = lib.size(.cactus).height
        for i in 0..<k.n(5, 8) {
            let a = k.f(0, 6.28), d = k.f(0.3, 3.8)
            let x = cos(a) * d, z = sin(a) * d
            let s = i == 0 ? k.f(1.3, 1.7) : k.f(0.5, 1.2)
            let p = k.on(x, z, -0.15)
            kitProp(&ch.props, .cactus, far: !k.fine(x), p, yaw: k.f(0, 6.28), scale: s)
            if i < 2 { ch.props.box(p + V3(0, tall * s + 0.02, 0), V3(0.22, 0.14, 0.22), yaw: a, c(0xE84A8A)) }
        }
        for _ in 0..<3 {
            let p = k.on(k.f(-3.5, 3.5), k.f(-3.5, 3.5))
            let r = k.f(0.3, 0.7)
            ch.props.blob(p + V3(0, r * 0.3, 0), radius: V3(r, r * 0.65, r * 1.15), c(0xB4825A), rng: &k.rng, jitter: 0.22)
        }
        let s = k.on(-3.6, k.f(-1, 1), 0.02)
        let l = Local(s, k.yaw + k.f(-1, 1))
        ch.props.box(l.at(0, 0, 0), V3(0.28, 0.2, 0.42), yaw: l.yaw, c(0xEDE6D6))
        for x: Float in [-1, 1] { ch.props.beam(l.at(x * 0.12, 0.16, 0.12), l.at(x * 0.45, 0.34, 0.2), width: 0.05, c(0xD8CFBE)) }
    }

    /// Tumbleweed caught against the last posts of an old fence.
    static func tumbleweeds(_ ch: inout Chunk, _ k: inout Kit) {
        let wood = c(0x8A7A62)
        var last: V3?
        for i in 0..<3 {
            let p = k.on(0.4, -2 + Float(i) * 2)
            let top = p + V3(k.f(-0.25, 0.25), 1.2, k.f(-0.2, 0.2))
            ch.props.beam(p - V3(0, 0.2, 0), top, width: 0.1, wood)
            if let l = last { ch.props.beam(l - V3(0, 0.3, 0), top - V3(0, 0.3, 0), width: 0.02, c(0x5A5048)) }
            last = top
        }
        for _ in 0..<k.n(3, 5) {
            let r = k.f(0.3, 0.55)
            let p = k.on(k.f(-1.6, 0.2), k.f(-2.2, 2.2))
            let col = c(0xA8905A) * k.f(0.85, 1.1)
            if let rec = recording {
                // Baked, each is a copy of the base's tumbleweed (which rolls: the map's life), in its own shade.
                var scrap = MeshData()
                scrap.blob(p + V3(0, r * 0.85, 0), radius: V3(r, r * 0.9, r), col, rng: &k.rng, jitter: 0.34)
                rec.placed.append(Placed(ref: "base:tumbleweed", at: p, yaw: 0, scale: r / 0.5, tints: ["paint": col]))
            } else {
                ch.props.blob(p + V3(0, r * 0.85, 0), radius: V3(r, r * 0.9, r), col, rng: &k.rng, jitter: 0.34)
            }
        }
    }

    /// The highway's furniture: a white marker post, a route board, and a yellow diamond warning of cattle.
    static func mileMarker(_ ch: inout Chunk, _ k: inout Kit) {
        let steel = c(0x8A8E92)
        let p = k.on(-0.4, -1.2)
        ch.props.box(p - V3(0, 0.2, 0), V3(0.2, 1.2, 0.2), yaw: k.yaw, c(0xF2F2EE), top: c(0x1E1E22))
        ch.props.box(p + V3(0, 0.6, 0) - k.xAxis * 0.11, V3(0.03, 0.16, 0.1), yaw: k.yaw, c(0xE0303A))
        let b = k.on(0.2, 0.4)
        ch.props.box(b - V3(0, 0.2, 0), V3(0.09, 2.5, 0.09), yaw: k.yaw, steel)
        ch.props.box(b + V3(0, 1.5, 0) + k.zAxis * (k.from * 0.06), V3(0.7, 0.8, 0.05), yaw: k.yaw, c(0x2E6A4A), top: c(0xF2F2EE))
        // The diamond, facing the riders as they come.
        let d = k.on(0.3, 1.9)
        ch.props.box(d - V3(0, 0.2, 0), V3(0.09, 2.3, 0.09), yaw: k.yaw, steel)
        let centre = d + V3(0, 2.3, 0) + k.zAxis * (k.from * 0.07)
        let yellow = c(0xF2C230)
        let i0 = ch.props.vertex(centre + V3(0, 0.55, 0), yellow), i1 = ch.props.vertex(centre + k.xAxis * 0.55, yellow)
        let i2 = ch.props.vertex(centre - V3(0, 0.55, 0), yellow), i3 = ch.props.vertex(centre - k.xAxis * 0.55, yellow)
        ch.props.tri(i0, i1, i2)
        ch.props.tri(i0, i2, i3)
        ch.props.box(centre - V3(0, 0.12, 0) + k.zAxis * (k.from * 0.02), V3(0.36, 0.2, 0.03), yaw: k.yaw, c(0x1E1E22))
    }

    // MARK: The Neon Quarter (always night: what's lit goes in the glow mesh)

    static let neons: [UInt32] = [0x22E4FF, 0xFF2E88, 0xFFE45E, 0x3DFF9A, 0x8B5CFF, 0xFF8A3D]

    /// A sign's lettering: rows of short bars and dots in the Quarter's own script, drawn dark over a lit face.
    static func glyphs(_ m: inout MeshData, _ k: inout Kit, at p: V3, across: V3, out: V3, width: Float, height: Float, rows: Int, _ col: V3, yaw: Float) {
        for row in 0..<rows {
            let y = height * (Float(row) + 0.5) / Float(rows) - height / 2
            var x = -width / 2 + 0.08
            while x < width / 2 - 0.2 {
                let len = k.f(0.12, 0.45)
                if x + len > width / 2 - 0.05 { break }
                let centre = p + across * (x + len / 2) + V3(0, y, 0) + out * 0.02
                m.box(centre - V3(0, height / Float(rows) * 0.28, 0), V3(0.03, height / Float(rows) * 0.56, len), yaw: yaw, col)
                x += len + k.f(0.08, 0.2)
            }
        }
    }

    /// A holo-board: two dark pylons throwing a frame of light between them, lines of script and a ring turning in it.
    static func holoBoard(_ ch: inout Chunk, _ k: inout Kit) {
        let dark = c(0x10101A), trim = c(0x2A2A3A)
        let hue = k.pick(neons), hue2 = k.pick(neons.filter { $0 != hue })
        // Turned to face the riders as they come.
        let turn = k.yaw - k.from * 0.55
        let l = Local(k.on(0, 0), turn)
        let wide: Float = 7.4, lo: Float = 3.4, hi: Float = 8.2
        for z: Float in [-wide / 2, wide / 2] {
            let p = l.at(0, 0, z)
            let g = V3(p.x, k.ground(p.x, p.z) - 0.3, p.z)
            ch.props.box(g, V3(0.5, hi + 1.1, 0.5), yaw: turn, dark, top: trim)
            ch.glow.box(V3(g.x, g.y + 0.6, g.z) - V3(cos(turn), 0, -sin(turn)) * 0.27, V3(0.04, hi, 0.1), yaw: turn, c(hue, 1.4))
        }
        ch.props.box(l.at(0, -0.3, 0), V3(1.2, 0.7, wide + 1.2), yaw: turn, dark, top: trim)
        // The frame, and the picture in it.
        for y in [lo, hi] { ch.glow.beam(l.at(0, y, -wide / 2 + 0.3), l.at(0, y, wide / 2 - 0.3), width: 0.07, c(hue, 1.6)) }
        ch.glow.panel(l.at(0, lo + 0.15, -wide / 2 + 0.4), l.at(0, lo + 0.15, wide / 2 - 0.4), l.at(0, hi - 0.15, -wide / 2 + 0.4), l.at(0, hi - 0.15, wide / 2 - 0.4), c(hue, 0.1))
        let rows = 5
        for row in 0..<rows {
            let y = lo + 0.6 + Float(row) * 0.5
            var z = -wide / 2 + 0.7
            let limit: Float = row < 2 ? -0.3 : wide / 2 - 0.7
            while z < limit {
                let len = min(k.f(0.3, 1.5), limit - z)
                if len < 0.2 { break }
                ch.glow.panel(l.at(-0.03, y, z), l.at(-0.03, y, z + len), l.at(-0.03, y + 0.22, z), l.at(-0.03, y + 0.22, z + len), c(row % 2 == 0 ? hue2 : hue, 1.5))
                z += len + k.f(0.15, 0.4)
            }
        }
        let ring = l.at(-0.04, lo + 3.3, wide / 2 - 2.2)
        let across = V3(sin(turn), 0, cos(turn))
        for i in 0..<10 {
            let a0 = Float(i) / 10 * 2 * .pi, a1 = Float(i + 1) / 10 * 2 * .pi
            ch.glow.beam(ring + across * (cos(a0) * 1.15) + V3(0, sin(a0) * 1.15, 0), ring + across * (cos(a1) * 1.15) + V3(0, sin(a1) * 1.15, 0), width: 0.09, c(hue2, 1.8))
        }
        ch.glow.box(ring - V3(0, 0.3, 0), V3(0.04, 0.6, 0.6), yaw: turn + .pi / 4, c(hue, 1.8))
    }

    /// An antenna mast: a lattice with rings of light, drums and a red beacon, its cabinet blinking at the foot.
    static func antennaMast(_ ch: inout Chunk, _ k: inout Kit) {
        let dark = c(0x1A1A26), steel = c(0x3A3A4A)
        let hue = k.pick(neons)
        let g = k.on(0, 0)
        let h: Float = k.f(18, 24)
        func leg(_ i: Int, _ t: Float) -> V3 {
            let a = Float(i) / 3 * 2 * .pi + 0.4
            let r = 1.5 * (1 - t) + 0.25 * t
            return g + V3(cos(a) * r, h * t, sin(a) * r)
        }
        for i in 0..<3 { ch.props.beam(leg(i, -0.02), leg(i, 1), width: 0.12, steel) }
        for level in 1...5 {
            let t = Float(level) / 6
            for i in 0..<3 {
                ch.props.beam(leg(i, t), leg((i + 1) % 3, t), width: 0.06, steel)
                ch.props.beam(leg(i, t - 1 / 6), leg((i + 1) % 3, t), width: 0.05, steel)
                if level % 2 == 0 { ch.glow.beam(leg(i, t) + V3(0, 0.1, 0), leg((i + 1) % 3, t) + V3(0, 0.1, 0), width: 0.07, c(hue, 1.6)) }
            }
        }
        let top = g + V3(0, h, 0)
        ch.props.beam(top, top + V3(0, 4.5, 0), width: 0.09, steel)
        ch.glow.box(top + V3(0, 4.5, 0), V3(0.22, 0.22, 0.22), yaw: 0, c(0xFF2030, 2.2))
        for (i, t) in [Float(0.62), 0.78].enumerated() {
            let p = leg(i, t)
            let out = simd_normalize(V3(p.x - g.x, 0, p.z - g.z))
            ch.props.frustum(p + out * 0.15, p + out * 0.55, r0: 0.62, r1: 0.62, sides: 8, c(0xD8D8E0))
            ch.props.blob(p + out * 0.55, radius: V3(0.6, 0.6, 0.6) - simd_abs(out) * 0.42, c(0xE8E8F0), rng: &k.rng, jitter: 0.02)
        }
        let cab = k.on(-2.2, 1.6)
        ch.props.box(cab - V3(0, 0.2, 0), V3(0.9, 1.9, 1.4), yaw: k.yaw, dark, top: steel)
        for i in 0..<3 { ch.glow.box(cab - k.xAxis * 0.46 + V3(0, 1.1, 0) + k.zAxis * (Float(i) * 0.3 - 0.3), V3(0.03, 0.08, 0.12), yaw: k.yaw, c(i == 1 ? 0x3DFF9A : hue, 1.8)) }
        for i in 0..<3 {
            let a = Float(i) / 3 * 2 * .pi + 1.4
            ch.props.beam(g + V3(0, h * 0.7, 0), k.on(cos(a) * 4, sin(a) * 4), width: 0.03, steel)
        }
    }

    /// Pipework along the kerb: three pipes on a rack of portal frames, bands of light on them, a tank they feed.
    static func pipeRack(_ ch: inout Chunk, _ k: inout Kit) {
        let dark = c(0x15151F), steel = c(0x34343F)
        let pipes: [(x: Float, y: Float, r: Float, col: V3)] = [(-0.5, 3.0, 0.24, c(0x2A4A52)), (0.15, 3.0, 0.17, c(0x4A3A52)), (0.7, 3.25, 0.3, c(0x3A3A44))]
        var z: Float = -18
        var lastTop: Float?
        while z <= 18 {
            let g = k.on(0, z)
            for x: Float in [-0.95, 1.15] { ch.props.box(k.on(x, z) - V3(0, 0.3, 0), V3(0.2, 3.1, 0.2), yaw: k.yaw, steel) }
            ch.props.box(g + V3(0, 2.65, 0) + k.xAxis * 0.1, V3(2.4, 0.2, 0.24), yaw: k.yaw, steel)
            ch.glow.box(g + V3(0, 1.2, 0) - k.xAxis * 0.96, V3(0.03, 0.5, 0.12), yaw: k.yaw, c(0xFFE45E, 1.3))
            if let last = lastTop {
                let z0 = z - 9
                for (i, p) in pipes.enumerated() {
                    let a = k.at(p.x, 0, z0) + V3(0, last - k.o.y + p.y, 0), b = k.at(p.x, 0, z) + V3(0, g.y - k.o.y + p.y, 0)
                    ch.props.frustum(a, b, r0: p.r, r1: p.r, sides: 6, p.col)
                    let mid = (a + b) / 2 + k.zAxis * (Float(i) * 1.4 - 1.4)
                    ch.glow.frustum(mid - k.zAxis * 0.12, mid + k.zAxis * 0.12, r0: p.r + 0.03, r1: p.r + 0.03, sides: 6, c(neons[(i + Int(z + 18) / 9) % 3], 1.7))
                }
            }
            lastTop = g.y
            z += 9
        }
        // The tank at the far end, its level showing; a valve wheel on the nearest pipe.
        let far = -k.from * 19.2
        let tank = k.on(0.2, far)
        ch.props.prism(tank - V3(0, 0.3, 0), r0: 1.15, r1: 1.15, height: 3.3, sides: 9, dark, top: steel)
        ch.glow.box(tank - k.xAxis * 1.16 + V3(0, 0.5, 0), V3(0.04, 1.8, 0.16), yaw: k.yaw, c(0x3DFF9A, 1.6))
        let valve = k.on(-0.5, k.from * 4) + V3(0, 3.0, 0)
        ch.props.beam(valve, valve - V3(0, 0.9, 0) - k.xAxis * 0.2, width: 0.07, steel)
        let hub = valve - V3(0, 0.9, 0) - k.xAxis * 0.26
        ch.glow.frustum(hub, hub - k.xAxis * 0.06, r0: 0.3, r1: 0.3, sides: 8, c(0xFF2E88, 1.5))
    }

    /// A charge dock: a strip-lit canopy over three pylons, a light-cycle or two plugged in.
    static func chargeDock(_ ch: inout Chunk, _ k: inout Kit) {
        let dark = c(0x10101A), trim = c(0x2A2A3A)
        let hue = k.pick([0x22E4FF, 0x3DFF9A, 0xFFE45E] as [UInt32])
        let g = k.on(0.6, 0)
        for z: Float in [-3, 3] { ch.props.box(k.on(1.8, z) - V3(0, 0.3, 0), V3(0.22, 3.5, 0.22), yaw: k.yaw, trim) }
        ch.props.box(g + V3(0, 3.1, 0), V3(3.4, 0.18, 7.2), yaw: k.yaw, dark, top: trim)
        ch.glow.box(g + V3(0, 3.04, 0), V3(3.0, 0.05, 6.8), yaw: k.yaw, c(hue, 0.5))
        ch.glow.box(g + V3(0, 3.1, 0) - k.xAxis * 1.72, V3(0.05, 0.2, 7.2), yaw: k.yaw, c(hue, 1.7))
        for (i, z) in [Float(-2.2), 0, 2.2].enumerated() {
            let p = k.on(1.3, z)
            ch.props.box(p - V3(0, 0.1, 0), V3(0.34, 1.4, 0.34), yaw: k.yaw, dark, top: trim)
            ch.glow.box(p + V3(0, 1.3, 0), V3(0.38, 0.07, 0.38), yaw: k.yaw, c(hue, 1.8))
            ch.glow.box(p - k.xAxis * 0.18 + V3(0, 0.7, 0), V3(0.03, 0.3, 0.18), yaw: k.yaw, c(i == 1 ? 0xFF2E88 : hue, 1.5))
            if i != 1 || k.chance(0.4) {
                let cycle = k.on(-0.5, z)
                ch.props.beam(p + V3(0, 0.9, 0) - k.xAxis * 0.18, cycle + V3(0, 0.7, 0), width: 0.04, c(0x05050A))
                if i == 0 || k.chance(0.5) { lightCycle(&ch, at: cycle, yaw: k.yaw + .pi / 2 + k.f(-0.15, 0.15), hue: i == 0 ? 0xFF8A3D : 0x22E4FF) }
            }
        }
    }

    /// A pole of signs: lit faces stacked and cantilevered, each with its line of script.
    static func signCluster(_ ch: inout Chunk, _ k: inout Kit) {
        let dark = c(0x10101A)
        let g = k.on(0, 0)
        let h = k.f(5.5, 7.5)
        ch.props.box(g - V3(0, 0.3, 0), V3(0.24, h + 0.3, 0.24), yaw: k.yaw, c(0x2A2A3A))
        // Faces square to the road's line, so they read as you come.
        var y: Float = 2.6
        var i = 0
        while y < h - 0.6 {
            let tall = k.chance(0.4)
            let w: Float = tall ? k.f(0.7, 0.9) : k.f(1.5, 2.3), ht: Float = tall ? k.f(1.6, 2.2) : k.f(0.6, 0.9)
            let side: Float = i % 2 == 0 ? -1 : 1
            let centre = g + V3(0, y, 0) + k.xAxis * (side * (w / 2 + 0.16))
            let hue = c(k.pick(neons), 1.5)
            ch.props.box(centre, V3(w, ht, 0.16), yaw: k.yaw, dark)
            for f: Float in [-1, 1] {
                let face = centre + k.zAxis * (f * 0.09)
                ch.glow.box(face + V3(0, 0.05, 0), V3(w - 0.1, ht - 0.1, 0.02), yaw: k.yaw, hue)
                glyphs(&ch.props, &k, at: face + V3(0, ht / 2, 0), across: k.xAxis, out: k.zAxis * f, width: w - 0.2, height: ht - 0.2, rows: tall ? 4 : (ht > 0.75 ? 2 : 1), dark, yaw: k.yaw + .pi / 2)
            }
            y += ht + k.f(0.15, 0.4)
            i += 1
        }
        ch.glow.box(g + V3(0, h, 0), V3(0.3, 0.1, 0.3), yaw: k.yaw, c(0xFFFFFF, 1.4))
    }

    /// A vent stack: a fat pipe out of the ground under a cowl, banded with light, smaller pipes round its foot.
    static func ventStack(_ ch: inout Chunk, _ k: inout Kit) {
        let dark = c(0x15151F), steel = c(0x34343F)
        let hue = c(k.pick(neons), 1.6)
        let g = k.on(0.3, 0)
        let h = k.f(3.2, 4.6)
        ch.props.prism(g - V3(0, 0.3, 0), r0: 0.62, r1: 0.55, height: h + 0.3, sides: 8, dark, top: steel)
        ch.props.prism(g + V3(0, h + 0.25, 0), r0: 0.85, r1: 0.3, height: 0.45, sides: 8, steel)
        for t: Float in [0.3, 0.62, 0.9] { ch.glow.prism(g + V3(0, h * t, 0), r0: 0.64, r1: 0.63, height: 0.09, sides: 8, hue, cap: false) }
        for (x, z, r) in [(-0.7, 0.9, 0.16), (-0.5, -1.0, 0.2)] as [(Float, Float, Float)] {
            let p = k.on(x, z)
            ch.props.prism(p - V3(0, 0.2, 0), r0: r, r1: r, height: 1.3, sides: 6, steel)
            ch.props.frustum(p + V3(0, 1.05, 0), V3(g.x, p.y + 1.05, g.z), r0: r, r1: r, sides: 6, steel)
        }
        ch.glow.box(k.on(-0.9, 0) + V3(0, 0.02, 0), V3(0.5, 0.03, 1.6), yaw: k.yaw, c(0xFFE45E, 0.8))
    }

    // MARK: Mars

    /// A landing pad: an octagon of sintered dust ringed with lights, a hopper standing on it or just its marks.
    static func landingPad(_ ch: inout Chunk, _ k: inout Kit) {
        let white = c(0xE6E4DE), foil = c(0xD9B24A), dark = c(0x2A2B30)
        let g = k.on(0, 0)
        ch.props.prism(g - V3(0, 0.5, 0), r0: 9.6, r1: 9.4, height: 0.75, sides: 8, c(0x4A4640), top: c(0x5E5A54), twist: .pi / 8)
        for a: Float in [.pi / 4, -.pi / 4] { ch.props.box(g + V3(0, 0.26, 0), V3(0.7, 0.02, 9), yaw: k.yaw + a, c(0xC8C0B8)) }
        for i in 0..<8 {
            let a = Float(i) / 8 * 2 * .pi
            let p = g + V3(cos(a) * 9.9, 0.15, sin(a) * 9.9)
            ch.props.box(V3(p.x, k.ground(p.x, p.z) - 0.1, p.z), V3(0.3, g.y + 0.5 - k.ground(p.x, p.z), 0.3), yaw: a, c(0xC8C0B8))
            ch.glow.box(V3(p.x, g.y + 0.4, p.z), V3(0.28, 0.16, 0.28), yaw: a, c(i % 2 == 0 ? 0x4AB8FF : 0xFF8A3D, 1.8))
        }
        if k.chance(0.7) {
            // A hopper: a squat body in foil and white on four legs, its engine bell under it.
            let b = g + V3(0, 0.25, 0)
            for i in 0..<4 {
                let a = Float(i) / 4 * 2 * .pi + .pi / 4
                let foot = b + V3(cos(a) * 2.9, 0, sin(a) * 2.9)
                ch.props.beam(b + V3(cos(a) * 1.3, 2.0, sin(a) * 1.3), foot + V3(0, 0.1, 0), width: 0.14, white)
                ch.props.beam(b + V3(cos(a) * 1.4, 1.3, sin(a) * 1.4), foot + V3(0, 0.1, 0), width: 0.08, white)
                ch.props.prism(foot, r0: 0.4, r1: 0.4, height: 0.1, sides: 6, dark)
            }
            ch.props.prism(b + V3(0, 1.2, 0), r0: 1.7, r1: 1.7, height: 1.0, sides: 8, foil)
            ch.props.prism(b + V3(0, 2.2, 0), r0: 1.7, r1: 1.2, height: 1.6, sides: 8, white, top: c(0xC8C4BC))
            ch.props.prism(b + V3(0, 0.45, 0), r0: 0.75, r1: 0.4, height: 0.8, sides: 8, dark, cap: false)
            ch.glow.box(b + V3(0, 2.7, 0) - k.xAxis * 1.5, V3(0.06, 0.5, 0.7), yaw: k.yaw, c(0x9AD8FF, 0.9))
            ch.props.beam(b + V3(0.5, 3.8, 0.4), b + V3(0.5, 5.4, 0.4), width: 0.04, white)
        } else {
            for i in 0..<4 {
                let a = Float(i) / 4 * 2 * .pi + .pi / 4
                ch.props.prism(g + V3(cos(a) * 2.9, 0.25, sin(a) * 2.9), r0: 0.55, r1: 0.55, height: 0.02, sides: 7, c(0x2A2826))
            }
        }
        // The beacon by the road, and a cart of propellant at the pad's edge.
        let mast = k.on(-11, 7 * k.from)
        ch.props.prism(mast - V3(0, 0.2, 0), r0: 0.12, r1: 0.07, height: 5.2, sides: 5, c(0xC8C0B8))
        ch.glow.box(mast + V3(0, 5.0, 0), V3(0.24, 0.24, 0.24), yaw: 0, c(0xFF2030, 2))
        let cart = k.on(-7.5, -7.5)
        let l = Local(cart, k.yaw + 0.7)
        ch.props.box(l.at(0, 0.45, 0), V3(1.3, 0.12, 2.6), yaw: l.yaw, c(0x8A8C90))
        ch.props.frustum(l.at(0, 1.05, -1.1), l.at(0, 1.05, 1.1), r0: 0.52, r1: 0.52, sides: 8, white)
        for z: Float in [-1.1, 1.1] { ch.props.blob(l.at(0, 1.05, z), radius: V3(0.5, 0.5, 0.22), white, rng: &k.rng, jitter: 0.02) }
        for (x, z) in [(-0.7, -0.9), (0.7, -0.9), (-0.7, 0.9), (0.7, 0.9)] as [(Float, Float)] {
            wheel(&ch.props, l.at(x, 0.32, z), axis: V3(l.cs, 0, -l.sn), radius: 0.32, width: 0.22, dark)
        }
    }

    /// A cargo yard: containers stacked two high, three tanks piped together, a loader, a floodlight on its mast.
    static func cargoYard(_ ch: inout Chunk, _ k: inout Kit) {
        let white = c(0xE6E4DE), orange = c(0xE8A040), grey = c(0x9A9690), dark = c(0x2A2B30)
        let cols = [white, orange, grey, c(0x5A8AB0)]
        for (i, s) in ([(2.5, -4.5, 0), (2.5, -1.7, 0), (2.5, -4.5, 1), (5.4, 1.5, 0), (2.6, 2.2, 0)] as [(Float, Float, Int)]).enumerated() where i < 3 || k.chance(0.8) {
            let p = k.on(s.0, s.1)
            let base = V3(p.x, k.on(2.5, s.1).y + Float(s.2) * 2.5 - 0.15, p.z)
            let col = cols[(i + Int(k.site.seed % 4)) % cols.count]
            ch.props.box(base, V3(5.6, 2.5, 2.4), yaw: k.yaw + (s.2 == 1 ? 0.06 : 0), col, top: col * 0.82)
            ch.props.box(base + V3(0, 0.9, 0) - k.zAxis * 0.0, V3(5.64, 0.3, 2.44), yaw: k.yaw + (s.2 == 1 ? 0.06 : 0), col * 0.7)
        }
        // The tanks.
        for i in 0..<3 {
            let p = k.on(-2.2, 4.2 + Float(i) * 1.9)
            ch.props.prism(p - V3(0, 0.2, 0), r0: 0.8, r1: 0.8, height: 3.0, sides: 9, white)
            ch.props.prism(p + V3(0, 2.8, 0), r0: 0.8, r1: 0.3, height: 0.5, sides: 9, white, top: grey)
            ch.glow.box(p - k.xAxis * 0.81 + V3(0, 0.6, 0), V3(0.04, 1.4, 0.1), yaw: k.yaw, c(i == 1 ? 0xFF8A3D : 0x4AB8FF, 1.4))
            if i > 0 { ch.props.beam(p + V3(0, 2.0, 0), k.on(-2.2, 4.2 + Float(i - 1) * 1.9) + V3(0, 2.0, 0), width: 0.14, grey) }
        }
        // The loader, a crate on its forks.
        let lg = k.on(-3.8, -3)
        let l = Local(lg, k.yaw + k.f(0.4, 1.3))
        let axle = V3(l.cs, 0, -l.sn)
        for (x, z) in [(-0.85, -0.9), (0.85, -0.9), (-0.85, 0.9), (0.85, 0.9)] as [(Float, Float)] { wheel(&ch.props, l.at(x, 0.45, z), axis: axle, radius: 0.45, width: 0.4, dark, hubCol: grey) }
        ch.props.box(l.at(0, 0.4, 0), V3(1.4, 0.6, 2.6), yaw: l.yaw, orange)
        ch.props.box(l.at(0, 1.0, 0.5), V3(1.3, 1.1, 1.2), yaw: l.yaw, white, top: grey)
        ch.glow.box(l.at(0, 1.45, -0.12), V3(1.1, 0.45, 0.04), yaw: l.yaw, c(0x9AD8FF, 0.7))
        for x: Float in [-0.4, 0.4] {
            ch.props.beam(l.at(x, 0.5, -1.3), l.at(x, 2.2, -1.4), width: 0.1, dark)
            ch.props.beam(l.at(x, 0.35, -1.4), l.at(x, 0.35, -2.5), width: 0.09, dark)
        }
        ch.props.box(l.at(0, 0.42, -2.0), V3(1.1, 0.9, 1.0), yaw: l.yaw, grey, top: orange)
        // The floodlight, and hazard posts along the road side.
        let mast = k.on(-6.5, 2)
        ch.props.prism(mast - V3(0, 0.2, 0), r0: 0.14, r1: 0.09, height: 7.2, sides: 5, c(0xC8C0B8))
        for z: Float in [-0.5, 0.5] { ch.glow.box(mast + V3(0, 6.8, 0) + k.zAxis * z + k.xAxis * 0.2, V3(0.3, 0.26, 0.5), yaw: k.yaw, c(0xFFF2D8, 1.5)) }
        for i in 0..<4 {
            let p = k.on(-7.8, -6 + Float(i) * 4)
            for j in 0..<3 { ch.props.box(p + V3(0, Float(j) * 0.3 - 0.1, 0), V3(0.18, 0.3, 0.18), yaw: k.yaw, j % 2 == 0 ? orange : dark) }
        }
        for _ in 0..<3 {
            let p = k.on(k.f(-6, -1), k.f(-7.5, 0))
            ch.props.box(p - V3(0, 0.05, 0), V3(0.9, 0.7, 0.9), yaw: k.f(0, 1.5), k.chance(0.5) ? orange : white, top: grey)
        }
    }

    /// One dish on its tripod, pointed up at the sky along `dir`.
    static func smallDish(_ m: inout MeshData, _ p: V3, radius r: Float, dir: V3, _ white: V3, _ steel: V3) {
        let hub = p + V3(0, r * 0.9 + 0.5, 0)
        for i in 0..<3 {
            let a = Float(i) / 3 * 2 * .pi
            m.beam(p + V3(cos(a), 0, sin(a)) * (r * 0.6), hub, width: 0.07, steel)
        }
        m.frustum(hub, hub + dir * (r * 0.42), r0: 0.12, r1: r, sides: 10, white, top: white * 0.9)
        m.beam(hub, hub + dir * (r * 0.9), width: 0.04, steel)
        m.box(hub + dir * (r * 0.9) - V3(0, 0.07, 0), V3(0.14, 0.14, 0.14), yaw: 0, steel)
    }

    /// An array of small dishes all looking the same way, their cabinet and a panel to power it.
    static func dishCluster(_ ch: inout Chunk, _ k: inout Kit) {
        let white = c(0xE6E4DE), steel = c(0x8A8C90)
        let az = k.f(0, 6.28)
        let dir = simd_normalize(V3(cos(az) * 0.6, 0.8, sin(az) * 0.6))
        for (x, z, r) in [(0, -3.2, 1.3), (1.2, 0.8, 1.9), (-1.5, 3.6, 1.1)] as [(Float, Float, Float)] {
            smallDish(&ch.props, k.on(x, z), radius: r, dir: dir, white, steel)
        }
        let cab = k.on(-3.4, -0.5)
        ch.props.box(cab - V3(0, 0.15, 0), V3(0.8, 1.3, 1.2), yaw: k.yaw, white, top: steel)
        for i in 0..<2 { ch.glow.box(cab - k.xAxis * 0.41 + V3(0, 0.8, 0) + k.zAxis * (Float(i) * 0.3 - 0.15), V3(0.03, 0.08, 0.1), yaw: k.yaw, c(i == 0 ? 0x3DFF9A : 0x4AB8FF, 1.8)) }
        for (x, z) in [(0, -3.2), (1.2, 0.8), (-1.5, 3.6)] as [(Float, Float)] {
            ch.props.beam(cab + V3(0, 0.06, 0), k.on(x, z, 0.05), width: 0.07, c(0x2A2B30))
        }
        let pp = k.on(3.8, -2)
        ch.props.box(pp - V3(0, 0.2, 0), V3(0.12, 1.3, 0.12), yaw: k.yaw, steel)
        let a = pp + V3(0, 0.8, 0) - k.zAxis * 1.2 - k.xAxis * 0.7, b = pp + V3(0, 0.8, 0) + k.zAxis * 1.2 - k.xAxis * 0.7
        ch.props.panel(a, b, a + k.xAxis * 1.4 + V3(0, 0.8, 0), b + k.xAxis * 1.4 + V3(0, 0.8, 0), c(0x1A2A5A))
    }

    /// Two growing tunnels: pale half-cylinders ribbed with green light, an airlock at the road end of each.
    static func greenhouse(_ ch: inout Chunk, _ k: inout Kit) {
        let skin = c(0xCFE0D4), white = c(0xE6E4DE), grey = c(0x9A9690)
        for z: Float in [-3.4, 3.4] {
            let g = k.on(0, z)
            let a = V3(k.at(-7, 0, z).x, g.y - 0.1, k.at(-7, 0, z).z), b = V3(k.at(7, 0, z).x, g.y - 0.1, k.at(7, 0, z).z)
            ch.props.frustum(a, b, r0: 2.7, r1: 2.7, sides: 12, skin, top: skin * 0.94)
            for t: Float in [0.1, 0.3, 0.5, 0.7, 0.9] {
                let p = a + (b - a) * t
                ch.glow.frustum(p - k.xAxis * 0.07, p + k.xAxis * 0.07, r0: 2.73, r1: 2.73, sides: 12, c(0x7CFF9A, 0.8))
            }
            // The ends: a half-disc each, and the airlock at the road end.
            for (end, sign) in [(a, Float(-1)), (b, 1)] {
                let centre = ch.props.vertex(end, white)
                var prev: UInt32?
                for i in 0...6 {
                    let ang = Float(i) / 6 * .pi
                    let v = ch.props.vertex(end + k.zAxis * (cos(ang) * 2.7) + V3(0, sin(ang) * 2.7, 0), white)
                    if let p = prev { ch.props.tri(centre, p, v) }
                    prev = v
                }
                if sign < 0 {
                    ch.props.box(end - k.xAxis * 1.0 - V3(0, 0.1, 0), V3(2.0, 2.3, 1.8), yaw: k.yaw, white, top: grey)
                    ch.glow.box(end - k.xAxis * 2.02 + V3(0, 0.3, 0), V3(0.05, 1.5, 0.8), yaw: k.yaw, c(0x9AFFC0, 0.7))
                }
            }
        }
        // Water and feed between them.
        let t = k.on(-4, 0)
        ch.props.prism(t - V3(0, 0.2, 0), r0: 0.7, r1: 0.7, height: 2.2, sides: 8, white, top: grey)
        ch.props.beam(t + V3(0, 1.6, 0), k.on(-4, -1.2, 1.6), width: 0.1, grey)
        ch.props.beam(t + V3(0, 1.6, 0), k.on(-4, 1.2, 1.6), width: 0.1, grey)
        for i in 0..<3 { ch.props.box(k.on(-8.6, -1 + Float(i) * 1.0, -0.05), V3(0.8, 0.6, 0.8), yaw: k.yaw + k.f(-0.2, 0.2), c(0xE8A040), top: white) }
    }

    /// A pipeline along the road on its sleepers: two pipes, a pump house, a valve, a loop to take up the cold.
    static func pipeRun(_ ch: inout Chunk, _ k: inout Kit) {
        let white = c(0xD8D4CC), grey = c(0x8A8680), foil = c(0xD9B24A)
        var z: Float = -20
        var last: V3?
        var n = 0
        while z <= 20 {
            let g = k.on(0.3, z)
            ch.props.box(g - V3(0, 0.2, 0), V3(1.5, 0.6, 0.4), yaw: k.yaw, grey)
            if n % 2 == 0 { ch.glow.box(g + V3(0, 0.4, 0) - k.xAxis * 0.76, V3(0.04, 0.12, 0.2), yaw: k.yaw, c(0xFF8A3D, 1.6)) }
            if let l = last {
                let loop = n == 6
                for (x, r, col) in [(-0.35, 0.24, white), (0.35, 0.17, foil)] as [(Float, Float, V3)] {
                    let a = l + k.xAxis * x + V3(0, 0.4 + r, 0), b = g + k.xAxis * x + V3(0, 0.4 + r, 0)
                    if loop && x < 0 {
                        let up = V3(0, 1.5, 0)
                        let a1 = a + (b - a) * 0.25, b1 = a + (b - a) * 0.75
                        ch.props.frustum(a, a1, r0: r, r1: r, sides: 6, col)
                        ch.props.frustum(a1, a1 + up, r0: r, r1: r, sides: 6, col)
                        ch.props.frustum(a1 + up, b1 + up, r0: r, r1: r, sides: 6, col)
                        ch.props.frustum(b1 + up, b1, r0: r, r1: r, sides: 6, col)
                        ch.props.frustum(b1, b, r0: r, r1: r, sides: 6, col)
                    } else {
                        ch.props.frustum(a, b, r0: r, r1: r, sides: 6, col)
                    }
                }
            }
            last = g
            z += 5
            n += 1
        }
        // The pump house at one end, a valve wheel part-way along.
        let far = -k.from * 21.5
        let h = k.on(0.4, far)
        ch.props.box(h - V3(0, 0.2, 0), V3(2.2, 2.6, 2.4), yaw: k.yaw, white, top: grey)
        ch.glow.box(h - k.xAxis * 1.12 + V3(0, 0.2, 0), V3(0.05, 1.6, 0.7), yaw: k.yaw, c(0x4AB8FF, 1.2))
        ch.props.prism(h + V3(0.5, 2.4, 0.4), r0: 0.09, r1: 0.05, height: 3.2, sides: 5, grey)
        ch.glow.box(h + V3(0.5, 5.6, 0.4), V3(0.16, 0.16, 0.16), yaw: 0, c(0xFF2030, 1.8))
        let v = k.on(-0.05, k.from * 7) + V3(0, 0.64, 0)
        ch.props.beam(v, v + V3(0, 0.7, 0), width: 0.07, grey)
        let hub = v + V3(0, 0.75, 0)
        ch.props.prism(hub, r0: 0.3, r1: 0.3, height: 0.05, sides: 8, c(0xC8402E))
    }

    /// A weather station: a mast with its cups and vane, a louvred box, a panel tilted to the sun.
    static func weatherStation(_ ch: inout Chunk, _ k: inout Kit) {
        let white = c(0xE6E4DE), steel = c(0x8A8C90)
        let g = k.on(0, 0)
        for i in 0..<3 {
            let a = Float(i) / 3 * 2 * .pi
            ch.props.beam(g + V3(cos(a), 0, sin(a)) * 0.7, g + V3(0, 1.1, 0), width: 0.05, steel)
        }
        ch.props.beam(g + V3(0, 0.9, 0), g + V3(0, 3.8, 0), width: 0.06, white)
        ch.props.beam(g + V3(0, 3.5, 0) - k.zAxis * 0.7, g + V3(0, 3.5, 0) + k.zAxis * 0.7, width: 0.04, steel)
        for i in 0..<3 {
            let a = Float(i) / 3 * 2 * .pi + 0.3
            let cup = g + V3(0, 3.62, 0) - k.zAxis * 0.7 + V3(cos(a), 0, sin(a)) * 0.22
            ch.props.box(cup, V3(0.1, 0.1, 0.1), yaw: a, white)
        }
        let vane = g + V3(0, 3.6, 0) + k.zAxis * 0.7
        ch.props.panel(vane + V3(0, 0.2, 0), vane + V3(0, 0.2, 0) + k.xAxis * 0.5, vane, vane + k.xAxis * 0.35, c(0xE8A040))
        ch.props.box(g + V3(0, 1.7, 0) - k.xAxis * 0.15, V3(0.4, 0.5, 0.4), yaw: k.yaw, white, top: steel)
        ch.glow.box(g + V3(0, 1.95, 0) - k.xAxis * 0.37, V3(0.03, 0.06, 0.06), yaw: k.yaw, c(0x3DFF9A, 2))
        let a = g + V3(0, 2.3, 0) + k.xAxis * 0.1 - k.zAxis * 0.45, b = g + V3(0, 2.3, 0) + k.xAxis * 0.1 + k.zAxis * 0.45
        ch.props.panel(a, b, a + k.xAxis * 0.6 + V3(0, 0.45, 0), b + k.xAxis * 0.6 + V3(0, 0.45, 0), c(0x1A2A5A))
        let s = k.on(1.2, 1.2)
        ch.props.prism(s - V3(0, 0.05, 0), r0: 0.2, r1: 0.14, height: 0.3, sides: 6, white)
        ch.props.beam(g + V3(0, 0.05, 0), s + V3(0, 0.05, 0), width: 0.04, c(0x2A2B30))
    }

    /// Wheel tracks leaving the road for the dust, the small rover that made them at their end.
    static func roverTracks(_ ch: inout Chunk, _ k: inout Kit) {
        let rut = c(0x5A2E1F)
        let curve: Float = k.site.seed & 1 == 0 ? 1 : -1
        func path(_ x: Float) -> SIMD2<Float> { SIMD2(x, curve * x * x / 70) }
        var last: [V3] = []
        var x: Float = -2.5
        while x <= 32 {
            let p = path(x), q = path(x + 0.5)
            let tangent = simd_normalize(q - p)
            let normal = SIMD2(-tangent.y, tangent.x)
            var now: [V3] = []
            for s: Float in [-0.3, 0.3] {
                let o = p + normal * s
                now.append(k.on(o.x, o.y, 0.02))
            }
            if last.count == 2 { for i in 0..<2 { ch.props.beam(last[i], now[i], width: 0.16, rut) } }
            last = now
            x += 2.3
        }
        let end = path(33.4)
        let turn = atan2(curve * 2 * 33.4 / 70, 1)
        if let r = recording {
            r.placed.append(Placed(ref: "base:mars-rover-small", at: k.on(end.x, end.y), yaw: k.yaw - .pi / 2 - turn, scale: 1, tints: [:]))
        } else {
            RouteDressing.smallRover(&ch, at: k.on(end.x, end.y), yaw: k.yaw - .pi / 2 - turn) { q in k.ground(q.x, q.z) }
        }
        // A marker where it left the road.
        let m = k.on(-1.5, 1.4)
        ch.props.box(m - V3(0, 0.2, 0), V3(0.07, 1.5, 0.07), yaw: k.yaw, c(0xC8C0B8))
        ch.props.panel(m + V3(0, 1.3, 0), m + V3(0, 1.15, 0) + k.zAxis * 0.5, m + V3(0, 1.0, 0), m + V3(0, 1.15, 0) + k.zAxis * 0.5, c(0xE8A040))
    }

    /// A sample cache: tubes laid out in a row beside a flagged stake, a cairn of the local rock, a reflector.
    static func sampleCache(_ ch: inout Chunk, _ k: inout Kit) {
        let white = c(0xE6E4DE)
        for i in 0..<k.n(3, 5) {
            let p = k.on(-0.4 + Float(i) * 0.28, 0.2, 0.05)
            ch.props.frustum(p - k.zAxis * 0.22, p + k.zAxis * 0.22, r0: 0.045, r1: 0.045, sides: 5, white, top: c(0x8A8C90))
        }
        let m = k.on(0.9, -0.8)
        ch.props.box(m - V3(0, 0.2, 0), V3(0.06, 1.7, 0.06), yaw: k.yaw, white)
        ch.props.panel(m + V3(0, 1.5, 0), m + V3(0, 1.32, 0) + k.zAxis * 0.55, m + V3(0, 1.14, 0), m + V3(0, 1.32, 0) + k.zAxis * 0.55, c(0xE8A040))
        var p = k.on(-0.9, -1.2)
        var r: Float = 0.42
        for _ in 0..<3 {
            ch.props.blob(p + V3(0, r * 0.5, 0), radius: V3(r, r * 0.6, r), c(0x8A4A32), rng: &k.rng, jitter: 0.2)
            p.y += r * 0.85
            r *= 0.7
        }
        let ref = k.on(0.5, 1.2)
        ch.props.box(ref - V3(0, 0.1, 0), V3(0.08, 0.5, 0.08), yaw: k.yaw, c(0x8A8C90))
        ch.glow.box(ref + V3(0, 0.4, 0), V3(0.14, 0.14, 0.14), yaw: k.yaw + .pi / 4, c(0x4AB8FF, 1.6))
    }

    // MARK: Places that deserve one

    /// A fingerpost at a junction, an arm down each road, in the manner of the country it stands in.
    static func fingerpost(_ ch: inout Chunk, _ k: inout Kit) {
        let g = k.on(0, 0)
        // Baked into a file, the arms are copies of their own model, one down each road (RoadsideScenes).
        let arms = recording != nil ? [] : (k.site.arms.isEmpty ? [k.yaw, k.yaw + .pi] : k.site.arms)
        switch k.site.biome {
        case .grid:
            ch.props.box(g - V3(0, 0.2, 0), V3(0.16, 3.4, 0.16), yaw: k.yaw, c(0x1A1A26))
            for (i, a) in arms.enumerated() { neonArm(&ch.glow, g + V3(0, 2.7 - Float(i) * 0.34, 0), yaw: a, c(neons[i % neons.count], 1.7)) }
            ch.glow.box(g + V3(0, 3.2, 0), V3(0.24, 0.1, 0.24), yaw: k.yaw, c(0xFFFFFF, 1.5))
        case .mars:
            signpost(&ch.props, g, arms: arms, post: c(0xC8C0B8), arm: c(0xE6E4DE), tip: c(0xE8A040), height: 2.6, length: 1.1, deep: 0.24)
            ch.glow.box(g + V3(0, 2.8, 0), V3(0.2, 0.16, 0.2), yaw: 0, c(0xFF8A3D, 1.8))
        case .alpine, .snow:
            signpost(&ch.props, g, arms: arms, post: c(0x8A8E92), arm: c(0xF4D03A), tip: c(0xF2F2EE), height: 2.7, length: 0.95, deep: 0.18)
        case .forest:
            signpost(&ch.props, g, arms: arms, post: c(0x6A5238), arm: c(0x8A6A48), tip: c(0xF4D03A), height: 2.5, length: 1.0, deep: 0.2)
        case .desert:
            signpost(&ch.props, g, arms: arms, post: c(0x8A8E92), arm: c(0x2E6A4A), tip: c(0xF2F2EE), height: 2.8, length: 1.3, deep: 0.3)
        case .coast:
            signpost(&ch.props, g, arms: arms, post: c(0xF2F2EE), arm: c(0xF2F2EE), tip: c(0x2E6FB8), height: 2.6)
        default:
            signpost(&ch.props, g, arms: arms, post: c(0xF2F2EE), arm: c(0xF2F2EE), tip: c(0x1E1E22), height: 2.6)
            ch.props.box(g - V3(0, 0.2, 0), V3(0.2, 0.9, 0.2), yaw: arms.first ?? 0, c(0x1E1E22))
        }
        guard k.site.biome != .grid, k.site.biome != .mars else { return }
        // A milestone at its foot, and something to sit on while you decide.
        let ms = k.on(0.3, -0.9)
        ch.props.box(ms - V3(0, 0.1, 0), V3(0.34, 0.6, 0.22), yaw: k.yaw, c(0xD8D0C0), top: c(0xB8B0A0))
        if k.site.biome == .forest || k.site.biome == .alpine {
            let s = k.on(0.5, 1.0, 0.26)
            ch.props.frustum(s - k.zAxis * 0.5, s + k.zAxis * 0.9, r0: 0.24, r1: 0.22, sides: 6, c(0x6A4A32), top: c(0xC89A6A))
        } else if k.site.biome != .snow, k.site.biome != .desert {
            bench(&ch.props, k.on(0.55, 1.1), yaw: k.yaw + .pi, c(0x8A6A48), legs: c(0x3A3A3A))
        }
    }

    /// The top of a climb: a cross on its rocks in the mountains; elsewhere a stone, a bench, an orientation table.
    static func summit(_ ch: inout Chunk, _ k: inout Kit) {
        let g = k.on(0, 0)
        let snowy = k.site.snowy
        if k.site.biome == .alpine || k.site.biome == .snow {
            let rock = c(0x8A8680)
            let cap: V3? = snowy ? c(0xF2F6FB) : nil
            for (x, z, r) in [(0, 0, 1.3), (-1.1, 0.8, 0.8), (0.9, -0.9, 0.9)] as [(Float, Float, Float)] {
                let p = k.on(x, z)
                ch.props.blob(p + V3(0, r * 0.3, 0), radius: V3(r, r * 0.75, r), rock * k.f(0.85, 1.1), rng: &k.rng, jitter: 0.16, topColor: cap)
            }
            let iron = c(0x4A4038)
            let foot = g + V3(0, 0.6, 0)
            ch.props.box(foot, V3(0.22, 4.6, 0.22), yaw: k.yaw, iron)
            ch.props.box(foot + V3(0, 3.3, 0), V3(0.2, 0.2, 2.3), yaw: k.yaw, iron, top: snowy ? c(0xF2F6FB) : iron)
            for s: Float in [-1, 1] { ch.props.beam(foot + V3(0, 3.0, 0), k.on(1.8, s * 2.2), width: 0.03, c(0x8A8E92)) }
            ch.props.box(foot + V3(0, 1.0, 0) - k.xAxis * 0.2, V3(0.2, 0.3, 0.36), yaw: k.yaw, c(0x8A8E92))
            // The pass's stone, by the road.
            let st = k.on(-2.6, 1.8 * k.from)
            ch.props.prism(st - V3(0, 0.2, 0), r0: 0.42, r1: 0.3, height: 1.5, sides: 4, c(0xB8B4AC), twist: k.yaw + .pi / 4)
            ch.props.prism(st + V3(0, 1.3, 0), r0: 0.3, r1: 0, height: 0.3, sides: 4, c(0xB8B4AC), twist: k.yaw + .pi / 4)
            ch.props.box(st + V3(0, 0.55, 0) - k.xAxis * 0.27, V3(0.04, 0.4, 0.3), yaw: k.yaw, c(0x3A3A3A))
            return
        }
        if k.site.biome == .desert {
            var p = g - V3(0, 0.1, 0)
            var r: Float = 0.9
            for i in 0..<4 {
                ch.props.blob(p + V3(0, r * 0.5, 0), radius: V3(r, r * 0.6, r), c(i % 2 == 0 ? 0xC9693C : 0xB4825A), rng: &k.rng, jitter: 0.18)
                p.y += r * 0.9
                r *= 0.72
            }
            for i in 0..<3 {
                let a = Float(i) / 3 * 2 * .pi
                ch.props.beam(k.on(2 + cos(a) * 0.7, 1.5 + sin(a) * 0.7), k.on(2, 1.5, 1.7), width: 0.05, c(0x8A8E92))
            }
            ch.props.box(k.on(2, 1.5, 1.6), V3(0.2, 0.24, 0.3), yaw: k.yaw, c(0xF2C230))
            return
        }
        let stone = c(0xD8D0C0)
        ch.props.prism(g - V3(0, 0.2, 0), r0: 0.5, r1: 0.34, height: 2.2, sides: 4, stone, twist: k.yaw + .pi / 4)
        ch.props.prism(g + V3(0, 2.0, 0), r0: 0.34, r1: 0, height: 0.4, sides: 4, stone, twist: k.yaw + .pi / 4)
        ch.props.box(g + V3(0, 0.9, 0) - k.xAxis * 0.3, V3(0.04, 0.5, 0.36), yaw: k.yaw, c(0x3A3A3A))
        let t = k.on(-1.6, -2.2)
        ch.props.prism(t - V3(0, 0.2, 0), r0: 0.62, r1: 0.55, height: 1.1, sides: 8, stone * 0.92, top: c(0x8A7A4A))
        bench(&ch.props, k.on(-1.2, 2.2), yaw: k.yaw + .pi, c(0x8A6A48), legs: c(0x3A3A3A))
    }

    /// Where a bridge comes to land: a bench by the water, a lifebuoy, mooring posts, an angler's things.
    static func bridgehead(_ ch: inout Chunk, _ k: inout Kit) {
        let iron = c(0x24262A)
        bench(&ch.props, k.on(0.6, 0), yaw: k.yaw, c(0x8A6A48), legs: iron)
        lifebuoy(&ch.props, k, x: -0.4, z: -2.2)
        for z: Float in [1.8, 2.9] {
            let p = k.on(-0.6, z)
            ch.props.prism(p - V3(0, 0.1, 0), r0: 0.2, r1: 0.16, height: 0.7, sides: 7, iron)
            ch.props.prism(p + V3(0, 0.6, 0), r0: 0.24, r1: 0.24, height: 0.1, sides: 7, iron)
        }
        let kit = k.on(1.5, 1.6)
        ch.props.box(kit, V3(0.5, 0.3, 0.3), yaw: k.yaw + 0.4, c(0x3A6A4A), top: c(0x2A4A3A))
        ch.props.beam(kit + V3(0.3, 0, 0.3), kit + V3(0.9, 2.2, 1.6), width: 0.03, iron)
        ch.props.box(k.on(1.4, 2.4), V3(0.36, 0.42, 0.36), yaw: k.yaw, c(0x6E7276), top: c(0x2E6FB8))
        if k.chance(0.6) { person(&ch, &k, "man", x: 1.6, z: -1.8, yaw: .pi / 2) }
    }
}
