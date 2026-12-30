import Foundation
import Metal
import SceneKit
import simd
import BikarCore
import BikarModelKit
import BikarWorld

/// One of the crowd where they stand, before they're built: who, how they're dressed and what they do, at each of their
/// levels of detail. The crowd is built from these a stretch at a time (`CrowdMesh`).
struct CrowdCopy: Sendable {
    /// The model in full, its middle version and its far one (`man.obj`, `man.mid.obj`, `man.far.obj`; the next finer
    /// one stands in for a version it hasn't got).
    var full: CrowdRig.Person
    var mid: CrowdRig.Person
    var far: CrowdRig.Person
    /// The model's name, for its most detailed version (`CrowdLevels`), where it's Bikar's.
    var ref: String?
    /// Sitting in a folding chair they've brought.
    var seated = false
    var p: SIMD3<Float>
    /// How the ground lies under them, a metre east and a metre south, where that's what they stand on (`footing`).
    var slope: SIMD2<Float>?
    var yaw: Float
    var scale: Float
    var tints: [String: SIMD3<Float>]
    var phase: Int
    var action: CrowdRig.Action
    var face: Int
    /// Close to, in full (the front row), or in their middle version (the rows behind).
    var detailed: Bool
    /// Behind the front two rows of a crowd at a barrier, seen only over the others' heads: a level lighter than them.
    var back = false
    /// The flag they hold up, if they do (`CrowdRig.Action.flag`).
    var flag: Flag?
    /// Standing the other way round, left for right (`CrowdRig.Person.mirrored`); never someone holding something.
    var mirrored = false

    struct Flag: Sendable {
        var along: SIMD3<Float>
        var colour: SIMD3<Float>
        var phase: Float
    }

    /// Adds them to `m` as `person` draws them.
    func put(_ person: CrowdRig.Person, into m: inout MeshData, nearest: Bool = false) {
        // A far version's arms don't bend: folded or on its hips they'd stick straight out.
        let act = person.forearms || !action.bends ? action : .watch
        let t = CrowdRig.put(person, into: &m, at: p, yaw: yaw, scale: scale, tints: tints, phase: phase, action: act, face: face, nearest: nearest,
                             mirrored: mirrored && flag == nil && action.holds == nil)
        guard let flag else { return }
        let hand = t * SIMD4(person.flagHand, 1)
        var cloth = MeshData()
        RouteDressing.crowdFlag(&cloth, top: SIMD3(hand.x, hand.y + 0.75, hand.z), along: flag.along, colour: flag.colour, phase: flag.phase, still: true)
        m.append(cloth)
    }
}

/// The crowd's meshes along a chunk of road. A crowd is hundreds of people, most of them too far off to be more than a
/// few pixels, so they're drawn by how near they are: in cells of 16 m, the front row in full and the rest in their
/// middle versions beside you, the front two rows in their middle version further on (the rest in their far one), and beyond
/// that everyone in their far versions, about 60 triangles a person, a block of 96 m to a draw once it's all that far. `CrowdLevels` shows the right one as the camera moves.
enum CrowdMesh {
    static let cell: Float = 16
    /// Cells to a block, each way.
    static let cells = 6

    struct Bounds: Sendable {
        var lo = SIMD3<Float>(repeating: .infinity)
        var hi = SIMD3<Float>(repeating: -.infinity)
        mutating func add(_ p: SIMD3<Float>) { lo = simd_min(lo, p); hi = simd_max(hi, p) }
        func distance(to p: SIMD3<Float>) -> Float { simd_length(simd_max(simd_max(lo - p, p - hi), .zero)) }
    }

    struct Cell: Sendable {
        var bounds = Bounds()
        /// The front row in full, the rest in their middle versions; and everyone in their middle version but those at the
        /// back. One set of corners between them.
        var near: GeometryBox?
        var mid: GeometryBox?
        /// Everyone in their middle version, the back rows too: what's beside you where nobody's drawn in full
        /// (`GraphicsProfile.CrowdReach.full`). None where that's `mid`.
        var whole: GeometryBox?
        /// Everyone in their far version, out of the block's corners: for a cell further off than the rest of its block.
        var far: GeometryBox?
        var nearTriangles = 0, midTriangles = 0, wholeTriangles = 0, farTriangles = 0
        /// Who's there, for the few nearest you to be drawn in their most detailed versions (on Ultra only).
        var people: [CrowdCopy] = []
        /// Where its far version starts in the block's.
        fileprivate var farFrom = 0
    }

    struct Block: Sendable {
        var bounds = Bounds()
        var far: GeometryBox?
        var farTriangles = 0
        var cells: [Cell] = []
    }

    /// The cell a point is in.
    static func key(_ p: SIMD3<Float>) -> SIMD2<Int32> { SIMD2(Int32((p.x / cell).rounded(.down)), Int32((p.z / cell).rounded(.down))) }

    /// The block a point is in.
    static func block(_ p: SIMD3<Float>) -> SIMD2<Int32> {
        let size = cell * Float(cells)
        return SIMD2(Int32((p.x / size).rounded(.down)), Int32((p.z / size).rounded(.down)))
    }

    /// A block's worth of what's drawn only close to (`RouteDressing.Chunk.close`).
    struct Close: Sendable {
        var bounds = Bounds()
        var box: GeometryBox
        /// What it is: barriers' bars, the shade under things (`ContactShade`), or something solid, lit as the props are.
        enum Kind { case bars, shade, solid }
        var kind: Kind
        var shade: Bool { kind == .shade }
        init?(_ m: MeshData, shade: Bool = false) { self.init(m, as: shade ? .shade : .bars) }
        init?(_ m: MeshData, as kind: Kind) {
            guard let g = kind == .shade ? m.makeShade() : m.makeGeometry() else { return nil }
            box = g
            self.kind = kind
            for p in m.positions { bounds.add(p) }
        }
    }

    static func build(_ people: [CrowdCopy]) -> [Block] {
        guard !people.isEmpty else { return [] }
        var byCell: [SIMD2<Int32>: [CrowdCopy]] = [:]
        for c in people { byCell[key(c.p), default: []].append(c) }
        var blocks: [SIMD2<Int32>: Block] = [:]
        var fars: [SIMD2<Int32>: MeshData] = [:]
        // Someone at the back is in their far version close to because whoever's in front hides them. (On Smooth, whoever
        // stands there.)
        let light = RoadsideScenes.level == .smooth
        func hidden(_ c: CrowdCopy) -> Bool {
            guard c.back, !light else { return c.back }
            let ahead = -SIMD3(sin(c.yaw), 0, cos(c.yaw)), aside = SIMD3(ahead.z, 0, -ahead.x)
            return (-1...1).contains { i in (-1...1).contains { j in
                let k = key(c.p)
                return (byCell[SIMD2(k.x + Int32(i), k.y + Int32(j))] ?? []).contains {
                    guard !$0.back else { return false }
                    let d = $0.p - c.p
                    return (0.3...2.6).contains(simd_dot(d, ahead)) && abs(simd_dot(d, aside)) < 0.75
                }
            } }
        }
        for k in byCell.keys.sorted(by: { ($0.x, $0.y) < ($1.x, $1.y) }) {
            guard var list = byCell[k] else { continue }
            for i in list.indices { list[i].back = hidden(list[i]) }
            let b = SIMD2(Int32((Float(k.x) / Float(cells)).rounded(.down)), Int32((Float(k.y) / Float(cells)).rounded(.down)))
            var one = Cell()
            // Everyone's middle version, then the detailed ones' full version: `mid` draws the first lot, `near` the second
            // and the middle versions of those without.
            var m = MeshData()
            var plain: [UInt32] = [], middle: [UInt32] = []
            for c in list {
                one.bounds.add(c.p)
                let from = m.indices.count
                c.put(c.mid, into: &m)
                if !c.detailed { plain += m.indices[from...] }
                if !c.back { middle += m.indices[from...] }
            }
            let whole = m.indices
            m.indices = []
            for c in list where c.back { c.put(c.far, into: &m) }
            middle += m.indices
            m.indices = []
            for c in list where c.detailed { c.put(c.full, into: &m) }
            let near = plain + m.indices
            let sources = packed(m)
            one.mid = geometry(sources, middle, one.bounds)
            one.near = list.contains(where: { $0.detailed || $0.back }) ? geometry(sources, near, one.bounds) : nil
            one.whole = list.contains(where: \.back) ? geometry(sources, whole, one.bounds) : nil
            one.midTriangles = middle.count / 3
            one.wholeTriangles = whole.count / 3
            one.nearTriangles = near.count / 3
            if ModelLibrary.prefersHi { one.people = list.filter { $0.ref != nil } }
            one.farFrom = fars[b]?.indices.count ?? 0
            for c in list {
                c.put(c.far, into: &fars[b, default: MeshData()])
                blocks[b, default: Block()].bounds.add(c.p)
            }
            one.farTriangles = ((fars[b]?.indices.count ?? 0) - one.farFrom) / 3
            blocks[b]?.cells.append(one)
        }
        return blocks.keys.sorted(by: { ($0.x, $0.y) < ($1.x, $1.y) }).compactMap { b in
            guard var block = blocks[b], let far = fars[b] else { return nil }
            let sources = packed(far)
            block.far = geometry(sources, far.indices, block.bounds)
            if block.cells.count > 1 {
                for i in block.cells.indices {
                    let c = block.cells[i]
                    block.cells[i].far = geometry(sources, Array(far.indices[c.farFrom..<(c.farFrom + 3 * c.farTriangles)]), c.bounds)
                }
            }
            block.farTriangles = far.indices.count / 3
            return block
        }
    }

    /// A mesh's corners in one Metal buffer the GPU draws from as it is, 40 bytes each: places and normals in 12, colours as
    /// half floats, texture coordinates in 8 (SceneKit's own copy, of 56-byte ones, takes over twice that).
    private static func packed(_ m: MeshData) -> [SCNGeometrySource] {
        let n = m.positions.count, stride = 40
        guard n > 0, let buffer = TableGeometry.device?.makeBuffer(length: n * stride, options: .storageModeShared) else { return [] }
        let raw = buffer.contents()
        for i in 0..<n {
            let at = i * stride
            let p = m.positions[i], c = m.colors[i], u = m.uvs[i], v = i < m.normals.count ? m.normals[i] : SIMD3(0, 1, 0)
            for k in 0..<3 {
                raw.storeBytes(of: p[k], toByteOffset: at + 4 * k, as: Float.self)
                raw.storeBytes(of: v[k], toByteOffset: at + 28 + 4 * k, as: Float.self)
            }
            for k in 0..<4 { raw.storeBytes(of: TableGeometry.half(c[k]), toByteOffset: at + 12 + 2 * k, as: UInt16.self) }
            for k in 0..<2 { raw.storeBytes(of: u[k], toByteOffset: at + 20 + 4 * k, as: Float.self) }
        }
        func source(_ s: SCNGeometrySource.Semantic, _ f: MTLVertexFormat, _ offset: Int) -> SCNGeometrySource {
            SCNGeometrySource(buffer: buffer, vertexFormat: f, semantic: s, vertexCount: n, dataOffset: offset, dataStride: stride)
        }
        return [source(.vertex, .float3, 0), source(.color, .half4, 12), source(.texcoord, .float2, 20), source(.normal, .float3, 28)]
    }

    /// `bounds`: where its people stand; it's drawn wherever their heads, arms and flags could be in view.
    private static func geometry(_ sources: [SCNGeometrySource], _ indices: [UInt32], _ bounds: Bounds) -> GeometryBox? {
        guard !indices.isEmpty, !sources.isEmpty,
              let buffer = indices.withUnsafeBytes({ TableGeometry.device?.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared) })
        else { return nil }
        let g = SCNGeometry(sources: sources, elements: [
            SCNGeometryElement(buffer: buffer, primitiveType: .triangles, primitiveCount: indices.count / 3, bytesPerIndex: 4)])
        let lo = bounds.lo - SIMD3(1.5, 0.5, 1.5), hi = bounds.hi + SIMD3(1.5, 3.5, 1.5)
        g.boundingBox = (SCNVector3(lo.x, lo.y, lo.z), SCNVector3(hi.x, hi.y, hi.z))
        return GeometryBox(geometry: g)
    }

    /// The crowd as the setup screen's map has it: everyone in their middle version, whatever the zoom.
    @MainActor static func table(_ c: RouteDressing.Chunk, _ mats: WorldMaterials) -> SCNNode? {
        guard !c.crowdBlocks.isEmpty else { return nil }
        let n = SCNNode()
        for b in c.crowdBlocks { for cell in b.cells { if let g = cell.mid { n.addChildNode(g.node(mats.animated)) } } }
        return n
    }
}

extension GraphicsProfile {
    /// How far the crowd is drawn, and in what detail (`CrowdLevels`), in metres from the camera.
    struct CrowdReach: Sendable {
        /// The front row in full within this, and everyone in their middle version at least; or, without `full`, just that.
        var near: Float
        var full = true
        /// Everyone in their middle version within this, and in their far one beyond.
        var mid: Float
        /// Nobody beyond this: a person is a pixel or two.
        var end: Float
        /// How many of the nearest are drawn in their most detailed version.
        var hi = 0
    }

    var crowdReach: CrowdReach {
        switch quality {
        case .ultra: CrowdReach(near: 20, mid: 80, end: 1300, hi: 3)
        case .spectacular: CrowdReach(near: 20, mid: 60, end: 1000)
        case .balanced: CrowdReach(near: 12, mid: 40, end: 650)
        case .smooth: CrowdReach(near: 8, full: false, mid: 25, end: 450)
        }
    }
}

/// Shows each stretch of the crowd in the detail its distance calls for (`CrowdMesh`), and on Ultra swaps the few people
/// nearest you for their most detailed versions (`.hi.obj`, over 5,000 triangles each).
@MainActor
final class CrowdLevels {
    enum Shown { case none, far, mid, near }

    private final class Entry {
        weak var root: SCNNode?
        let blocks: [Block]
        init(root: SCNNode, blocks: [Block]) { self.root = root; self.blocks = blocks }
    }
    private final class Block {
        let bounds: CrowdMesh.Bounds
        let far: SCNNode?
        let cells: [Cell]
        var shown = Shown.none
        @MainActor init(_ b: CrowdMesh.Block, _ m: SCNMaterial, full: Bool) {
            bounds = b.bounds
            far = b.far?.node(m)
            cells = b.cells.map { Cell($0, m, full: full) }
        }
    }
    private final class Cell {
        let bounds: CrowdMesh.Bounds
        let near: SCNNode?, mid: SCNNode?, far: SCNNode?
        let people: [CrowdCopy]
        var shown = Shown.none
        @MainActor init(_ c: CrowdMesh.Cell, _ m: SCNMaterial, full: Bool) {
            bounds = c.bounds
            // (Only what's near throws the sun's shadows: they stop at 90 m.)
            mid = c.mid?.node(m, shadow: true)
            near = (full ? c.near : c.whole)?.node(m, shadow: true) ?? mid
            far = c.far?.node(m)
            people = c.people
        }
        func show(_ s: Shown) {
            guard s != shown else { return }
            shown = s
            mid?.isHidden = !(s == .mid || (s == .near && near === mid))
            if near !== mid { near?.isHidden = s != .near }
            far?.isHidden = s != .far
        }
    }

    private let reach: GraphicsProfile.CrowdReach
    private let material: SCNMaterial
    private let bars: SCNMaterial
    private let props: SCNMaterial
    private var entries: [Entry] = []
    private struct Fine { weak var node: SCNNode?; let bars: Bool; let bounds: CrowdMesh.Bounds; let reach: Float }
    private var fine: [Fine] = []
    private var last: SIMD3<Float>?

    init(_ reach: GraphicsProfile.CrowdReach, _ mats: WorldMaterials) {
        self.reach = reach
        material = mats.animated
        props = mats.props
        bars = Self.barMaterial(mats)
    }

    /// When the bars are drawn (`renderingOrder`): just before the riders' spokes, which come next, since every one of the
    /// ride's own cameras stays over the road, its riders between it and the barriers. Only a view dragged round (free look)
    /// or a camera placed by hand (Bikar Maps) can stand on the crowd's side, looking at them through the bars: from there
    /// they're drawn after the spokes.
    static let barOrder = 1
    private var barsLast = false

    /// Whether a camera's on the crowd's side of the barriers.
    static func behindRail(_ w: WorldModel, _ camera: SIMD3<Float>) -> Bool {
        (w.index.nearest(SIMD2(camera.x, camera.z), within: 30)?.dist ?? 0) > RouteMap.halfWidth + 1.1
    }

    /// The barriers' bars: 2 cm wide and 17 cm apart, so past a few metres each is thinner than a pixel, and drawn as solid they
    /// crawl and shimmer. A flat panel lit as everything is, showing how much of each pixel its bars cover: sharp beside you,
    /// a thin even veil further off, and two triangles a section instead of twenty-six.
    static func barMaterial(_ mats: WorldMaterials) -> SCNMaterial {
        guard let white = RetroTextures.white.cgImage else { return mats.props }
        let m = mats.mapped(white, pixelArt: true, glow: false)
        // (`transparent`: without it SceneKit blends by the material's transparency, not by what the shader gives.)
        m.shaderModifiers = [.fragment: "#pragma transparent\n" + WorldShaders.textured + "\n" + barShader]
        m.name = "bars"
        m.blendMode = .alpha
        m.writesToDepthBuffer = false
        return m
    }

    /// `barHalf`: half a bar's width against the space from one to the next. How much of the pixel's width along the panel is
    /// bar, from the bars' area up to each of its edges.
    static let barHalf: Float = 0.011 / 0.171
    private static let barShader = """
    float barU = _surface.diffuseTexcoord.x + \(barHalf);
    float barW = max(fwidth(_surface.diffuseTexcoord.x), 0.0001);
    float2 barE = float2(barU - 0.5 * barW, barU + 0.5 * barW);
    float2 barA = floor(barE) * \(2 * barHalf) + min(fract(barE), float2(\(2 * barHalf)));
    _output.color *= saturate((barA.y - barA.x) / barW);
    """

    /// A chunk's crowd, its barriers' bars and the shade under both: nil if it has none. All hidden until the next `update`.
    func node(_ c: RouteDressing.Chunk) -> SCNNode? {
        guard !c.crowdBlocks.isEmpty || !c.closeCells.isEmpty else { return nil }
        let root = SCNNode()
        for cell in c.closeCells {
            let solid = cell.kind == .solid
            let n = cell.box.node(solid ? props : cell.shade ? Forests.contactMaterial : bars, shadow: solid)
            n.isHidden = true
            // (After the shade on the ground, before the riders' spokes: a block of bars is too long to be sorted by its middle.)
            if cell.kind == .bars { n.renderingOrder = Self.barOrder + (barsLast ? 2 : 0) }
            root.addChildNode(n)
            fine.append(Fine(node: n, bars: cell.kind == .bars, bounds: cell.bounds, reach: reach.mid * (solid ? 2.6 : cell.shade ? 0.7 : 1.5)))
        }
        let blocks = c.crowdBlocks.map { Block($0, material, full: reach.full) }
        for b in blocks {
            for n in [b.far] + b.cells.flatMap({ $0.near === $0.mid ? [$0.mid, $0.far] : [$0.near, $0.mid, $0.far] }) {
                guard let n else { continue }
                n.isHidden = true
                root.addChildNode(n)
            }
        }
        entries.append(Entry(root: root, blocks: blocks))
        last = nil
        return root
    }

    /// The level for something `d` metres off, which is `shown` now: it steps down a little further out than it steps up,
    /// so nobody flickers between two at the line.
    static func level(_ d: Float, _ reach: GraphicsProfile.CrowdReach, now shown: Shown) -> Shown {
        func within(_ r: Float, _ has: Bool) -> Bool { d < (has ? r * 1.1 + 1 : r) }
        if within(reach.near, shown == .near) { return .near }
        if within(reach.mid, shown == .near || shown == .mid) { return .mid }
        return within(reach.end, shown != .none) ? .far : .none
    }

    /// `behindRail`: whether the camera's on the crowd's side of the barriers (asked only where there are some, as it moves).
    func update(camera: SIMD3<Float>, forward: SIMD3<Float>, now: Double, behindRail: @autoclosure () -> Bool = false) {
        if last.map({ simd_distance_squared($0, camera) > 0.25 }) ?? true {
            last = camera
            entries.removeAll { $0.root == nil }
            fine.removeAll { $0.node == nil }
            if fine.contains(where: \.bars), behindRail() != barsLast {
                barsLast.toggle()
                for f in fine where f.bars { f.node?.renderingOrder = Self.barOrder + (barsLast ? 2 : 0) }
            }
            for f in fine {
                guard let n = f.node else { continue }
                let shown = f.bounds.distance(to: camera) < (n.isHidden ? f.reach : f.reach * 1.1 + 1)
                if n.isHidden == shown { n.isHidden = !shown }
            }
            for e in entries {
                for b in e.blocks {
                    let s = Self.level(b.bounds.distance(to: camera), reach, now: b.shown)
                    if s != b.shown {
                        b.shown = s
                        b.far?.isHidden = s != .far
                        if s == .far || s == .none { for c in b.cells { c.show(.none) } }
                    }
                    guard s == .near || s == .mid else { continue }
                    // (A block's only cell is as near as it is.)
                    for c in b.cells {
                        let one = Self.level(c.bounds.distance(to: camera), reach, now: c.shown)
                        c.show(one == .none || (one == .far && c.far == nil) ? (c.far == nil ? .mid : .far) : one)
                    }
                }
            }
        }
        if reach.hi > 0 { nearest(camera, forward, now) }
    }

    // MARK: The nearest, on Ultra

    private var standing: [(p: SIMD3<Float>, node: SCNNode)] = []
    private var making = false
    private var lastPick = 0.0, lastPickAt = SIMD3<Float>(repeating: .infinity)

    /// The people a couple of metres to a dozen in front of the camera in their most detailed versions, their ordinary ones
    /// folded away by the shader (`CrowdRig.shaderBody`, `wHiders`). Looked at five times a second, built off the main
    /// thread, and left alone at speed, when nobody could see it.
    private func nearest(_ camera: SIMD3<Float>, _ forward: SIMD3<Float>, _ now: Double) {
        guard !making, now - lastPick > 0.2 else { return }
        let fast = simd_distance(camera, lastPickAt) > 9 * Float(min(now - lastPick, 1))
        lastPick = now
        lastPickAt = camera
        var found: [(d: Float, copy: CrowdCopy, root: SCNNode)] = []
        if !fast {
            for e in entries {
                guard let root = e.root else { continue }
                for b in e.blocks where b.shown == .near {
                    for c in b.cells where c.shown == .near {
                        for person in c.people {
                            let v = person.p + SIMD3(0, 1, 0) - camera, d = simd_length(v)
                            if d < 12, simd_dot(v, forward) > 0.35 * d { found.append((d, person, root)) }
                        }
                    }
                }
            }
        }
        found.sort { $0.d < $1.d }
        let wanted = Array(found.prefix(reach.hi))
        guard wanted.map(\.copy.p) != standing.map(\.p) else { return }
        // (Those already there stay as they are.)
        let have = standing
        let new = wanted.filter { w in !have.contains { $0.p == w.copy.p } }.map(\.copy)
        making = true
        let places = wanted.map(\.copy.p), roots = Roots(nodes: wanted.map(\.root))
        Task.detached(priority: .utility) { [weak self] in
            let built = new.map { c -> GeometryBox? in
                guard let ref = c.ref, let person = CrowdRig.hi(ref) else { return nil }
                var m = MeshData()
                c.put(person, into: &m, nearest: true)
                return m.makeGeometry()
            }
            await self?.stand(places, roots: roots, zip(new.map(\.p), built).map { ($0, $1) })
        }
    }

    private struct Roots: @unchecked Sendable { let nodes: [SCNNode] }

    private func stand(_ wanted: [SIMD3<Float>], roots: Roots, _ built: [(SIMD3<Float>, GeometryBox?)]) {
        making = false
        var next: [(p: SIMD3<Float>, node: SCNNode)] = []
        for (p, root) in zip(wanted, roots.nodes) {
            if let there = standing.first(where: { $0.p == p }) { next.append(there); continue }
            guard let box = built.first(where: { $0.0 == p })?.1 else { continue }
            let n = box.node(material, shadow: true)
            root.addChildNode(n)
            next.append((p, n))
        }
        for s in standing where !next.contains(where: { $0.node === s.node }) { s.node.removeFromParentNode() }
        standing = next
        var hide = simd_float4x4(0)
        for (i, s) in next.prefix(4).enumerated() { hide[i] = SIMD4(s.p.x, s.p.z, 1, 0) }
        material.set("wHiders", hide)
    }
}

extension CrowdRig {
    private static let hiPeople = LockedBox<[String: Person?]>([:])

    /// A model's most detailed version (`.hi.obj`) made ready for the shader, read once; nil if it hasn't one.
    static func hi(_ ref: String) -> Person? {
        if let hit = hiPeople.withLock({ $0[ref] }) { return hit }
        let person = ModelLibrary.model(ref, exactly: .hi).flatMap { make($0) }
        hiPeople.withLock { $0[ref] = .some(person) }
        ModelLibrary.onRelease("crowd-hi") { hiPeople.withLock { $0 = [:] } }
        return person
    }

    /// A model's far version made ready for the shader (`glows`: as `make`); nil if it hasn't one or it doesn't fit.
    static func far(_ ref: String, glows: Bool = false) -> Person? { ModelLibrary.model(ref, .far).flatMap { make($0, glows: glows) } }
}

extension RouteDressing {
    /// The crowd's people's far versions (`man.far.obj`…, about 60 triangles), index for index with `crowdPeople`; their middle
    /// versions stand in for any that aren't in the bundle.
    static let crowdPeopleFar: [CrowdRig.Person] = zip(peopleModels, crowdPeopleMid).map { CrowdRig.far($0) ?? $1 }

    /// A country's own crowd's middle and far versions, model for model with `countryCrowds` (the next finer version for one
    /// that hasn't got them), and the models' names.
    static let countryLevels: [String: (refs: [String], mid: [CrowdRig.Person], far: [CrowdRig.Person])] = countryCrowds.mapValues { c in
        // (A model the shader can't move is left out of `people`; so it is here.)
        let refs = c.crowd.models.map { $0.contains(":") ? $0 : "base:" + $0 }.filter { ModelLibrary.many($0).flatMap { CrowdRig.make($0) } != nil }
        let mid = zip(refs, c.people).map { ref, full in ModelLibrary.model(ref, .mid).flatMap { CrowdRig.make($0) } ?? full }
        return (refs, mid, zip(refs, mid).map { CrowdRig.far($0) ?? $1 })
    }
}
