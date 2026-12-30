import Foundation
import SceneKit
import simd
import BikarCore
import BikarModelKit

/// A roadside chunk's houses, village furniture and scenes, in levels of detail: gathered in 90 m squares, each drawn in full
/// near the camera, in its models' far versions (`<name>.far.obj`) from a couple of hundred metres off, and on Ultra with
/// the houses fronting the road in their most detailed (`.hi.obj`) close by. Every level is built from the same choices
/// (the same house, colours and place), only the files differ. What sways, glows round a lamp or lights the road is the
/// same at any distance, and stays with the chunk; a scene's plants, which stand still, are each level's own.
struct VillageDetail: Sendable {
    /// The squares' size, and how far from a square's middle its far versions and (within) its most detailed are drawn.
    static let cell: Float = 90
    static let farFrom: Float = 240, hiWithin: Float = 95
    /// The most cars without a middle version drawn in full in one square; the rest are in their far versions.
    static let fullCars = 3
    /// A thing without a far version, and no bigger than this any way, isn't drawn beyond `farFrom` (a few pixels there).
    static let small: Float = 2

    /// One square's faces at one level, by how they're drawn.
    struct Level: Sendable {
        var props = MeshData()
        var glow = MeshData()
        var windows = MeshData()
        var boards = MeshData()
        /// Plants standing still, drawn as what sways is (leaf cards are cut out there), their weights 0.
        var plants = MeshData()
        var textured: [String: MeshData] = [:]

        mutating func append(_ o: Level) {
            props.append(o.props); glow.append(o.glow); windows.append(o.windows); boards.append(o.boards); plants.append(o.plants)
            for (key, m) in o.textured { textured[key, default: MeshData()].append(m) }
        }

        mutating func take(_ sink: ModelLibrary.Sink) {
            props.append(sink.props)
            glow.append(sink.glow)
            var glass = sink.windows
            glass.glazeFlatWindows()
            windows.append(glass)
            boards.append(sink.boards)
            for var m in [sink.water, sink.falls, sink.screens] {
                m.uvs = Array(repeating: .zero, count: m.positions.count)
                props.append(m)
            }
            for (key, var m) in sink.textured {
                // A projected texture's faces keep theirs (ModelTextures); a `vt` texture's are drawn in their colours.
                if ModelTextures.isProjected(key) { textured[key, default: MeshData()].append(m); continue }
                m.uvs = Array(repeating: .zero, count: m.positions.count)
                if ModelLibrary.Sink.glows(key) { glow.append(m) } else { props.append(m) }
            }
        }

        /// Its meshes in the order `slots` draws them, the projected textures' after.
        fileprivate var meshes: [(slot: Slot, mesh: MeshData)] {
            [(Slot.props, props), (.glow, glow), (.windows, windows), (.boards, boards), (.plants, plants)] + textured.sorted { $0.key < $1.key }.map { (.textured($0.key), $0.value) }
        }

        var triangles: Int { meshes.reduce(0) { $0 + $1.mesh.indices.count / 3 } }
    }

    enum Slot: Hashable, Sendable { case props, glow, windows, boards, plants, textured(String) }

    struct Square: Sendable {
        var near = Level()
        var far = Level()
        /// Only on Ultra, and only where a house has a more detailed version.
        var hi: Level?
        /// The height its things stand at.
        var y: Float?
        /// The cars drawn in full near, for want of a middle version.
        var fullCars = 0
    }

    /// One square's geometry round its middle, each slot at each level (nil: nothing of it there).
    struct Baked: Sendable {
        var centre: SIMD3<Float>
        var slots: [(slot: Slot, hi: GeometryBox?, near: GeometryBox?, far: GeometryBox?)]
        var hasHi: Bool
        var quiet = false
        /// Its triangles at each level.
        var triangles: (hi: Int, near: Int, far: Int)
    }

    /// By the square's place, and those that throw no shadow (`put`'s `quiet`) apart.
    private(set) var squares: [SIMD3<Int32>: Square] = [:]
    private(set) var baked: [Baked] = []
    /// What's the same at any distance, for the chunk to take in (`bake`).
    private var animated = MeshData(), halos = MeshData(), pools = MeshData()
    private(set) var lamps: [SIMD3<Float>] = []
    /// The village houses' roofs so far, as seen from above (their eaves reach out over their neighbours' walls), and the
    /// last house on each side of the street.
    var roofs: [Footprint] = []
    var last: [Float: String] = [:]
    /// The colour of the last house's walls on each side, so the next one's differ.
    var lastWall: [Float: SIMD3<Float>] = [:]

    var isEmpty: Bool { squares.isEmpty }

    /// A model (one of the base's or a map's, `library:name`) copied in at `t`, at every level. `level`: the ground its
    /// `stand` parts were modelled over, where the model isn't stood on the ground under its origin (a house's floor).
    /// `footings`: heights worked out for its buildings' parts (`HouseSeating.footings`). `fronts`: something by the road,
    /// drawn in its most detailed version close by on Ultra; `farOnly`: something well back from it, in its far version at
    /// any distance. `car`: a parked car, near in its middle version (`.mid.obj`), in full only close by on Ultra; without a
    /// middle version, in full for a few in each square. `light`: near in its middle version, where it has one (the lighter
    /// graphics levels). `still`: its trees and plants (a
    /// scene's) don't sway: drawn in the same material as what does, for its leaf cards, with their weights 0.
    /// `quiet`: it throws no shadow (on a hillside that would draw it out in streaks: `Hills.streaks`).
    mutating func put(_ ref: String, _ t: simd_float4x4, tints: [String: SIMD3<Float>] = [:], builds: [String: SIMD2<Float>] = [:],
                      phase: Float? = nil, ground: ((Float, Float) -> Float)? = nil, level: Float? = nil, footings: [String: Float] = [:], fronts: Bool = false,
                      farOnly: Bool = false, car: Bool = false, light: Bool = false, still: Bool = false, quiet: Bool = false) {
        guard let whole = ModelLibrary.model(ref, exactly: .near) else { return }
        let p = t.columns.3
        let key = SIMD3(Int32((p.x / Self.cell).rounded(.down)), Int32((p.z / Self.cell).rounded(.down)), quiet ? 1 : 0)
        var square = squares.removeValue(forKey: key) ?? Square()
        if square.y == nil { square.y = p.y }
        var near = whole, close = fronts ? ModelLibrary.model(ref, exactly: .hi) : nil
        if farOnly { near = ModelLibrary.model(ref, exactly: .far) ?? whole }
        if light, !farOnly, let mid = ModelLibrary.model(ref, exactly: .mid) { near = mid }
        if car {
            if let mid = ModelLibrary.model(ref, exactly: .mid) {
                near = mid
                close = whole
            } else if square.fullCars < Self.fullCars {
                square.fullCars += 1
            } else {
                near = ModelLibrary.model(ref, exactly: .far) ?? whole
            }
        }
        func sink(_ m: ModelLibrary.Model) -> ModelLibrary.Sink {
            var s = ModelLibrary.Sink()
            m.add(to: &s, t, tints: tints, phase: phase, ground: ground, builds: builds, level: level, footings: footings)
            if still { s.animated.holdStill() }
            return s
        }
        func take(_ s: ModelLibrary.Sink, into l: inout Level) {
            l.take(s)
            if still { l.plants.append(s.animated) }
        }
        let full = sink(near)
        // The most detailed squares start as what's near so far.
        let hi = ModelLibrary.prefersHi ? close : nil
        if hi != nil, square.hi == nil { square.hi = square.near }
        if square.hi != nil { take(hi.map(sink) ?? full, into: &square.hi!) }
        take(full, into: &square.near)
        if let far = ModelLibrary.model(ref, exactly: .far) {
            take(sink(far), into: &square.far)
        } else {
            let b = near.bounds, k = simd_length(SIMD3(t.columns.0.x, t.columns.0.y, t.columns.0.z))
            if simd_reduce_max(b.hi - b.lo) * k > Self.small || ref == "base:plinth" { take(full, into: &square.far) }
        }
        if !still { animated.append(full.animated) }
        halos.append(full.halos)
        pools.append(full.pools)
        lamps += full.lamps
        squares[key] = square
    }

    /// Takes in what another chunk's (one built on trial) has.
    mutating func absorb(_ o: VillageDetail) {
        for (key, theirs) in o.squares {
            guard var mine = squares.removeValue(forKey: key) else { squares[key] = theirs; continue }
            if mine.hi != nil || theirs.hi != nil {
                var hi = mine.hi ?? mine.near
                hi.append(theirs.hi ?? theirs.near)
                mine.hi = hi
            }
            mine.near.append(theirs.near)
            mine.far.append(theirs.far)
            mine.fullCars += theirs.fullCars
            squares[key] = mine
        }
        animated.append(o.animated); halos.append(o.halos); pools.append(o.pools)
        lamps += o.lamps
        roofs += o.roofs
    }

    /// Hands the chunk what's the same at any distance: what sways, halos, pools of light and lamps.
    mutating func handOver(_ sways: inout MeshData, _ rings: inout MeshData, _ light: inout MeshData, _ lit: inout [SIMD3<Float>]) {
        sways.append(animated); rings.append(halos); light.append(pools)
        lit += lamps
        animated = MeshData(); halos = MeshData(); pools = MeshData(); lamps = []
    }

    /// Its squares as geometry (off the main thread).
    mutating func bake() {
        baked = squares.sorted { ($0.key.x, $0.key.y, $0.key.z) < ($1.key.x, $1.key.y, $1.key.z) }.map { key, square in
            let centre = SIMD3((Float(key.x) + 0.5) * Self.cell, square.y ?? 0, (Float(key.y) + 0.5) * Self.cell)
            func boxes(_ l: Level) -> [Slot: GeometryBox] {
                var out: [Slot: GeometryBox] = [:]
                for (slot, m) in l.meshes where !m.isEmpty {
                    var m = m
                    for i in m.positions.indices { m.positions[i] -= centre }
                    out[slot] = m.makeGeometry(passing: true)
                }
                return out
            }
            let near = boxes(square.near), far = boxes(square.far), hi = square.hi.map(boxes)
            var slots: [Slot] = square.near.meshes.map(\.slot)
            for (slot, _) in (square.hi?.meshes ?? []) + square.far.meshes where !slots.contains(slot) { slots.append(slot) }
            return Baked(centre: centre, slots: slots.compactMap { s in
                near[s] == nil && far[s] == nil && hi?[s] == nil ? nil : (s, hi?[s], near[s], far[s])
            }, hasHi: hi != nil, quiet: key.z == 1, triangles: (square.hi?.triangles ?? square.near.triangles, square.near.triangles, square.far.triangles))
        }
        squares = [:]
    }

    /// The squares as nodes, each with its levels of detail by its distance; or in full whatever the distance (`levels`
    /// false: the map table, whose metres aren't the ride's).
    @MainActor func nodes(world: WorldModel, mats: WorldMaterials, levels leveled: Bool = true, shadow: Bool = true) -> [SCNNode] {
        let design = world.design
        let library = MapPlacements.library(design), pixelArt = design.theme?.pixelArt ?? false
        return baked.map { square in
            let n = SCNNode()
            n.simdPosition = square.centre
            for s in square.slots {
                let material: SCNMaterial = switch s.slot {
                case .props: mats.props
                case .glow: mats.glow
                case .windows: mats.windows
                case .boards: mats.boards
                case .plants: mats.animated
                case .textured(let key): ModelTextureShader.material(key, library: library, pixelArt: pixelArt, mats: mats)
                }
                func geometry(_ box: GeometryBox?) -> SCNGeometry {
                    let g = box?.geometry ?? MapPlacements.nothing()
                    g.materials = [material]
                    return g
                }
                guard leveled else {
                    if let box = s.near { n.addChildNode(box.node(material)) }
                    continue
                }
                let first = geometry(square.hasHi ? s.hi : s.near)
                var levels = [SCNLevelOfDetail(geometry: geometry(s.far), worldSpaceDistance: CGFloat(Self.farFrom))]
                if square.hasHi { levels.insert(SCNLevelOfDetail(geometry: geometry(s.near), worldSpaceDistance: CGFloat(Self.hiWithin)), at: 0) }
                first.levelsOfDetail = levels
                let node = SCNNode(geometry: first)
                node.castsShadow = shadow && !square.quiet && s.slot != .glow
                n.addChildNode(node)
            }
            return n
        }
    }
}
