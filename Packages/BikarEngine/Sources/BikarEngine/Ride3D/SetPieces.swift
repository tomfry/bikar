import Foundation
import SceneKit
import UIKit
import simd
import BikarCore
import BikarModelKit

/// A map's set pieces (AGENTS.md, "landmarks.json"): the landmarks its book stands at fixed places of the map (its
/// `sites`), each drawn from its kind's model, standing where the site says (`y` metres up, or `lift` above the ground),
/// turned as the site says; its `stand` parts on their own ground and its `drape` faces on the ground under them; the
/// parts its kind turns (sails, rotors, a lighthouse's beam) handed on as spinners about their hubs; and the lines
/// things travel along (a cable car's ropes) in the world. In the ride each is drawn in full near the camera and in its
/// model's far version beyond (`farFrom`); on the map's table, in its far version. Nothing here knows one map from another.
enum SetPieces {
    typealias Kit = Landmarks.Kit

    /// One set piece: its meshes in its own frame, and where it stands.
    struct Piece: Sendable {
        var name: String
        var origin: SIMD3<Float>
        var yaw: Float = 0
        /// How tall it stands above its origin (for the far view, the tests and the screenshot camera).
        var height: Float
        var kit = Kit()
        /// A waterfall's sheet of water (its own material: streaks running down it).
        var falls = MeshData()
        /// Its far version (its model's `.far.obj`, in its colours), nil if it has none.
        var far: (kit: Kit, falls: MeshData)?

        var transform: simd_float4x4 { .place(origin, yaw: yaw) }
        var centre: SIMD3<Float> { origin + SIMD3(0, height * 0.5, 0) }
        var triangles: Int { Self.triangles(kit, falls) }
        /// Drawn from far off.
        var farTriangles: Int { far.map { Self.triangles($0.kit, $0.falls) } ?? triangles }
        private static func triangles(_ kit: Kit, _ falls: MeshData) -> Int {
            ([kit.props, kit.glow, kit.halos, kit.animated, kit.windows, kit.water, kit.pools, falls].reduce(0) { $0 + $1.indices.count }
                + kit.textured.values.reduce(0) { $0 + $1.indices.count }) / 3
        }
    }

    /// Something that turns about a fixed hub: sails, a rotor, a lighthouse's beam.
    struct Spinner: Sendable {
        var name: String
        var hub: SIMD3<Float>
        var yaw: Float
        /// About the vertical (a lighthouse's beam) rather than the axis it faces along.
        var vertical = false
        /// Seconds a turn.
        var period: Double
        /// Where in its turn it is at time zero (0..<1).
        var phase: Double
        var mesh: MeshData
        /// Its glowing faces (a rotor's lamps).
        var glow = MeshData()
        /// Its far version, nil if its model has none.
        var far: (mesh: MeshData, glow: MeshData)?
        /// A beam of light (additive, night only) rather than something solid.
        var light = false
    }

    struct Plan: Sendable {
        var pieces: [Piece] = []
        var spinners: [Spinner] = []
        /// The sites' paths in the world, by name (a cable car's `up` and `down` ropes).
        var paths: [String: [SIMD3<Float>]] = [:]

        func piece(_ name: String) -> Piece? { pieces.first { $0.name == name } }
        func path(_ name: String) -> [SIMD3<Float>] { paths[name] ?? [] }
        /// A cable car's ropes, bottom to top and top to bottom.
        var cableUp: [SIMD3<Float>] { path("up") }
        var cableDown: [SIMD3<Float>] { path("down") }
        var triangles: Int { pieces.reduce(0) { $0 + $1.triangles } + spinners.reduce(0) { $0 + ($1.mesh.indices.count + $1.glow.indices.count) / 3 } }
    }

    private static let cache = LockedBox<[String: Plan]>([:])

    /// Forgets the plan worked out last (the next is worked out again).
    static func forget() { cache.withLock { $0 = [:] } }

    /// Every set piece of a course's world, from its map's landmark book. Any thread; the latest world's plan is kept, for
    /// the graphics level it was worked out at: Ultra's full models are the most detailed (`ModelLibrary.prefersHi`), and the
    /// map's table asks for a plan before a ride sets its level.
    static func plan(_ w: WorldModel) -> Plan {
        let key = "\(w.key)|\(ModelLibrary.prefersHi)"
        if let hit = cache.withLock({ $0[key] }) { return hit }
        let design = w.design
        var plan = Plan()
        guard let (library, book) = LandmarkModels.book(design.dataFile), !book.sites.isEmpty else { return plan }
        let route = String(design.id.split(separator: "@").first ?? Substring(design.id))
        for site in book.sites where site.routes.isEmpty || site.routes.contains(route) {
            // Its kind's model, or the one fitted to this route's ground (`fitted`).
            guard let lm = book.landmarks[site.kind], let name = lm.fitted[route]?.first ?? lm.model,
                  let model = ModelLibrary.model(LandmarkModels.ref(name, library: library)) else { continue }
            let at = w.route.world(design.unit(metres: site.at))
            guard w.keeps(at) else { continue }
            let y = site.y.map(Float.init) ?? w.ground(at.x, at.y).h + Float(site.lift)
            var piece = Piece(name: site.kind, origin: SIMD3(at.x, y, at.y), yaw: -Float(site.yaw * .pi / 180), height: Float(site.height))
            let t = piece.transform
            // Its body, the turning parts left out; its `stand` parts and `drape` faces on the ground (in its own frame).
            func drawn(_ model: ModelLibrary.Model) -> (kit: Kit, falls: MeshData) {
                var body = model
                body.parts.removeAll { $0.name != nil && lm.turn[$0.name!] != nil }
                var sink = ModelLibrary.Sink()
                body.add(to: &sink, matrix_identity_float4x4, ground: { x, z in
                    let q = t * SIMD4(x, 0, z, 1)
                    return w.ground(q.x, q.z).h - y
                })
                var kit = LandmarkModels.kit(sink)
                // A video board's screen in its colours: only a city's shows pictures (`VideoBoards`).
                kit.props.append(LandmarkModels.plain(sink.screens))
                return (kit, sink.falls)
            }
            (piece.kit, piece.falls) = drawn(model)
            let farModel = ModelLibrary.model(LandmarkModels.ref(name, library: library), exactly: .far)
            if let farModel {
                piece.far = drawn(farModel)
                piece.far!.kit.foldTextured()
            }
            let farParts = farModel.map { LandmarkModels.turning(site.kind, data: design.dataFile, model: $0) } ?? []
            // What turns on it, about its hubs, as its kind says.
            for part in LandmarkModels.turning(site.kind, data: design.dataFile, model: model) {
                let hub = t * SIMD4(part.pivot, 1)
                let light = !part.light.isEmpty
                plan.spinners.append(Spinner(name: "\(site.kind)-\(part.name)-\(part.index)", hub: SIMD3(hub.x, hub.y, hub.z),
                                             yaw: piece.yaw - Float(part.turn.facing * .pi / 180), vertical: part.turn.vertical,
                                             period: part.turn.period(part.index) * part.turn.direction, phase: part.turn.phase(part.index),
                                             mesh: light ? part.light : part.props, glow: part.glow,
                                             far: farParts.first { $0.name == part.name && $0.index == part.index }.map { (light ? $0.light : $0.props, $0.glow) },
                                             light: light))
            }
            for (name, line) in site.paths.sorted(by: { $0.key < $1.key }) {
                plan.paths[name, default: []] += line.map { p in
                    let q = t * SIMD4(Float(p.x), Float(p.y), Float(p.z), 1)
                    return SIMD3(q.x, q.y, q.z)
                }
            }
            plan.pieces.append(piece)
        }
        cache.withLock { $0 = [key: plan] }
        if LaunchFlags.perf {
            for p in plan.pieces { print("[set-pieces] \(p.name): (\(Int(p.origin.x)), \(Int(p.origin.y)), \(Int(p.origin.z))), \(p.triangles) triangles, \(p.farTriangles) far") }
            print("[set-pieces] \(plan.pieces.count) pieces, \(plan.spinners.count) turning parts, \(plan.triangles) triangles")
        }
        return plan
    }

    /// The launch pad's place on the ground (for the roadside scenes to keep their distance), from any thread: on a
    /// map with two coastlines or more, a point on the second's side towards the first, near the second's middle.
    static func padSite(_ w: WorldModel) -> SIMD2<Float>? {
        let coasts = w.coastlines
        guard coasts.count > 1 else { return nil }
        let pad = coasts[1], main = coasts[0]
        let centre = (pad.lo + pad.hi) / 2
        let towards = (main.lo + main.hi) / 2
        return centre + simd_normalize(towards - centre) * simd_length(pad.hi - pad.lo) * 0.22
    }

    // MARK: Into the scene

    /// The set pieces as scene nodes; with `turning`, what turns on them too (the ride's: each a `TurningNode` about its
    /// hub, which the ride's life turns off the shared clock).
    @MainActor static func node(_ w: WorldModel, mats: WorldMaterials, turning: Bool = false) async -> SCNNode {
        let root = SCNNode()
        root.name = "#set-pieces"
        let plan = await Task.detached(priority: .userInitiated) { Self.plan(w) }.value
        // How near a piece's edge the camera is when it's drawn in full, as a city's landmarks are (`GraphicsProfile.cityNear`).
        let near: Float = mats.modelNormals ? 380 : 240
        for p in plan.pieces {
            let n = SCNNode()
            n.name = p.name
            n.simdTransform = p.transform
            for child in nodes(p, near: turning ? near : nil, world: w, mats: mats) { n.addChildNode(child) }
            root.addChildNode(n)
        }
        guard turning else { return root }
        for s in plan.spinners {
            let n = TurningNode(base: simd_quatf(angle: s.yaw, axis: SIMD3(0, 1, 0)), axis: s.vertical ? SIMD3(0, 1, 0) : SIMD3(0, 0, 1),
                                period: s.period, phase: s.phase)
            n.name = s.name
            n.simdPosition = s.hub
            // Turning about its hub, it's as far from the camera as its hub is.
            let reach = s.mesh.positions.reduce(0) { max($0, simd_length($1)) }
            let main = s.light ? mats.pools : mats.props
            for (mesh, far, material) in [(s.mesh, s.far?.mesh, main), (s.glow, s.far?.glow, mats.glow)] {
                guard let child = node(mesh, far: far, beyond: near + reach, material, shadow: !s.light && material === mats.props) else { continue }
                if s.light { child.renderingOrder = 5 }
                n.addChildNode(child)
            }
            root.addChildNode(n)
        }
        return root
    }

    /// A piece's meshes as nodes in its frame. With `near`, in full within that many metres of the piece's edge and in its
    /// far version beyond; without, in its far version alone (the map's table), or in full if it has none. Its halos and
    /// pools of light are the same at any distance.
    @MainActor static func nodes(_ p: Piece, near: Float?, world: WorldModel, mats: WorldMaterials) -> [SCNNode] {
        let far = p.far, table = near == nil ? far : nil
        let full = table ?? (p.kit, p.falls)
        // The same middle and size for every mesh, so they change to the far version together.
        var lo = SIMD3<Float>(repeating: .greatestFiniteMagnitude), hi = -lo
        for m in [p.kit.props, p.kit.animated, p.kit.windows, p.kit.water, p.kit.glow, p.falls] + p.kit.textured.values {
            for q in m.positions { lo = simd_min(lo, q); hi = simd_max(hi, q) }
        }
        guard lo.x <= hi.x else { return [] }
        let middle = (lo + hi) / 2, half = (hi - lo) / 2, beyond = (near ?? 0) + simd_length(half)
        func made(_ mesh: MeshData, _ farMesh: MeshData?, _ material: SCNMaterial, order: Int = 0, shadow: Bool) -> SCNNode? {
            let n = node(mesh, far: farMesh, beyond: beyond, middle: middle, half: half, material, shadow: shadow)
            n?.renderingOrder = order
            return n
        }
        let other = table == nil ? far : nil
        // What's solid throws the sun's shadow (a lighthouse's tower, a castle's walls); what glows doesn't.
        var out = [made(full.kit.props, other?.kit.props, mats.props, shadow: true),
                   made(full.kit.animated, other?.kit.animated, mats.animated, shadow: true),
                   made(full.kit.windows, other?.kit.windows, mats.windows, shadow: true),
                   made(full.kit.water, other?.kit.water, mats.water, shadow: false),
                   made(full.kit.glow, other?.kit.glow, mats.glow, shadow: false),
                   made(full.falls, other?.falls, MapPlacements.fallsMaterial(mats), shadow: false),
                   made(p.kit.halos, nil, mats.halos, order: 5, shadow: false),
                   made(p.kit.pools, nil, mats.pools, order: 5, shadow: false)].compactMap { $0 }
        // Faces in projected textures, each look with its own material (ModelTextureShader); the far version's are lit faces.
        for (key, mesh) in full.kit.textured.sorted(by: { $0.key < $1.key }) {
            let design = world.design
            let material = ModelTextureShader.material(key, library: MapPlacements.library(design), pixelArt: design.theme?.pixelArt ?? false, mats: mats)
            if let n = made(mesh, other == nil ? nil : MeshData(), material, shadow: true) { out.append(n) }
        }
        return out
    }

    /// A mesh as a node standing at its `middle`, drawn as `far` once the camera is `beyond` metres from there (nil: at any
    /// distance as it is; empty: then not at all). Nil with nothing to draw either way.
    @MainActor private static func node(_ mesh: MeshData, far: MeshData?, beyond: Float, middle: SIMD3<Float> = .zero, half: SIMD3<Float>? = nil,
                                        _ material: SCNMaterial, shadow: Bool) -> SCNNode? {
        guard !mesh.isEmpty || !(far?.isEmpty ?? true) else { return nil }
        // SceneKit wants something in every level of detail: one triangle with no area, where there's nothing.
        func geometry(_ m: MeshData) -> SCNGeometry? {
            var m = m
            if m.isEmpty { m.tri(m.vertex(.zero, .one), m.vertex(.zero, .one), m.vertex(.zero, .one)) } else {
                for i in m.positions.indices { m.positions[i] -= middle }
            }
            guard let g = m.geometry(material) else { return nil }
            if let half { g.boundingBox = (SCNVector3(-half), SCNVector3(half)) }
            return g
        }
        guard let g = geometry(mesh) else { return nil }
        if let far { g.levelsOfDetail = [SCNLevelOfDetail(geometry: geometry(far), worldSpaceDistance: CGFloat(beyond))] }
        let n = SCNNode(geometry: g)
        n.castsShadow = shadow
        n.simdPosition = middle
        return n
    }
}
