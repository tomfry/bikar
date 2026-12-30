import Foundation
import Metal
import SceneKit
import UIKit
import simd
import BikarCore
import BikarModelKit

/// The roads' furniture: street lamps, the race's arches, bunting and warning signs, each a model of the base's
/// (`Base/furniture.json`, `FurnitureBook`). There are hundreds of them along a ride, so each is drawn by how near it is:
/// its far version, in the chunk's own meshes at no draw of its own, and close to its full one (its most detailed on
/// Ultra), all of those near you together in one node (`FurnitureLevels`).
enum Furniture {
    static let book: FurnitureBook = {
        guard let url = Bundle.main.url(forResource: "furniture", withExtension: "json", subdirectory: BaseFolder.name),
              let data = try? Data(contentsOf: url) else { return FurnitureBook() }
        do { return try FurnitureBook.read(data) } catch {
            print("[furniture] furniture.json doesn't read: \(error)")
            return FurnitureBook()
        }
    }()

    /// The part of an arch its lettering is in, where the ride writes its own.
    static let words = "words"

    /// The arch for `kind`, if the app's content has it: its model with a far version (older content has one without,
    /// drawn at another size), and its lettering in a part that can be left out where the ride writes its own.
    static func arch(_ kind: FurnitureBook.ArchKind, in book: FurnitureBook = book) -> FurnitureBook.Arch? {
        guard let arch = book.arches[kind], let near = ModelLibrary.model(arch.model, exactly: .near), let far = ModelLibrary.model(arch.model, exactly: .far),
              arch.words == nil || (near.part(words) != nil && far.part(words) != nil) else { return nil }
        return arch
    }

    /// One piece where it stands.
    struct Copy: Sendable {
        var model: String
        var transform: simd_float4x4
        /// Where its cloth is in its beat (0–1).
        var phase: Float = 0
        /// A part left out (`words`).
        var without: String?
        /// Over the road, and seen from further off than what stands beside it.
        var arch = false
        /// One of many in a row (a fence's lengths, boards end to end): those in one 24 m square step up and down together,
        /// so riding along a row doesn't build what's near afresh at every length.
        var row = false
        /// Under a roof (`WorldSurfaces.covered`): a gallery's.
        var covered = false

        var at: SIMD3<Float> {
            let c = transform.columns.3
            func middle(_ x: Float) -> Float { ((x / 24).rounded(.down) + 0.5) * 24 }
            return row ? SIMD3(middle(c.x), c.y, middle(c.z)) : SIMD3(c.x, c.y, c.z)
        }
    }

    /// A chunk's copy in its far version: which of the chunk's meshes' triangles are its own (`Chunk.geos`' numbers), so
    /// they can be folded away while it's drawn closer to.
    struct Far: Sendable {
        var copy: Copy
        var faces: [(mesh: Int, from: Int, indices: [UInt32])] = []
    }

    /// The indices a chunk's mesh is drawn with, where the CPU can change them.
    struct Indices: @unchecked Sendable {
        let buffer: any MTLBuffer

        init?(_ m: MeshData) {
            guard !m.indices.isEmpty, let b = m.indices.withUnsafeBytes({ TableGeometry.device?.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared) }) else { return nil }
            buffer = b
        }

        /// Draws these triangles, or folds each to a point.
        func set(_ indices: [UInt32], from: Int, shown: Bool) {
            let at = buffer.contents().advanced(by: 4 * from).assumingMemoryBound(to: UInt32.self)
            for i in indices.indices { at[i] = shown ? indices[i] : indices[0] }
        }
    }

    // MARK: What a copy is drawn with

    private static let made = LockedBox<[String: ModelLibrary.Model?]>([:])

    /// A model's solid faces at `level`, without the part `without` and without its light (its halo, its pool of light, where
    /// it lights the road from), which are the chunk's at every distance. A part named `flag` beats in the wind, each strip
    /// of its cloth from where it hangs.
    static func solid(_ ref: String, _ level: ModelLibrary.Level, without: String?) -> ModelLibrary.Model? {
        let key = "\(ref)\(level.rawValue)|\(without ?? "")"
        if let hit = made.withLock({ $0[key] }) { return hit }
        ModelLibrary.onRelease("furniture") { made.withLock { $0 = [:] } }
        var model = ModelLibrary.model(ref, exactly: level)
        let parts = model?.parts ?? []
        model?.parts = parts.compactMap { part in
            guard without == nil || part.name != without else { return nil }
            var part = part
            part.pieces.removeAll { shines($0) }
            if part.name == "flag" { part.pieces = beating(part.pieces) }
            return part.pieces.isEmpty ? nil : part
        }
        made.withLock { $0[key] = .some(model) }
        return model
    }

    static func shines(_ p: ModelLibrary.Piece) -> Bool { [.halo, .light, .lamplight].contains(p.look) }

    /// A string of pennants as the world's swaying things draw one (kind 4): still where it hangs from the string, the most
    /// at its lowest corner, each a little after the one beside it. In its colours: the wind's shader takes no picture.
    private static func beating(_ pieces: [ModelLibrary.Piece]) -> [ModelLibrary.Piece] {
        let all = pieces.flatMap(\.mesh.positions)
        /// The string's height at `x`: the cloth's highest corner about there.
        func top(_ x: Float) -> Float { all.reduce(-Float.infinity) { abs($1.x - x) < 0.35 ? max($0, $1.y) : $0 } }
        let long = max(all.map { top($0.x) - $0.y }.max() ?? 1, 0.01)
        return pieces.map { p in
            var p = p
            p.look = .flutter
            p.texture = nil
            p.surface = nil
            p.mesh.uvs = p.mesh.positions.map { SIMD2($0.x * 0.09, 4 + 0.98 * min(max((top($0.x) - $0.y) / long, 0), 1)) }
            return p
        }
    }

    /// A copy's faces by how the chunk's meshes draw them: lit, glowing, moving in the wind, and in projected textures.
    static func pour(_ copy: Copy, _ level: ModelLibrary.Level, into sink: inout ModelLibrary.Sink) {
        guard let model = solid(copy.model, level, without: copy.without) else { return }
        let from = sink.animated.uvs.count, lit = sink.props.colors.count
        model.add(to: &sink, copy.transform)
        if copy.covered { sink.props.cover(from: lit) }
        for i in from..<sink.animated.uvs.count { sink.animated.uvs[i].x += copy.phase }
        // (None of them has windows, water or a screen: such faces would be lit in their colours.)
        for var m in [sink.windows, sink.water, sink.falls, sink.boards, sink.screens] where !m.isEmpty {
            m.uvs = Array(repeating: .zero, count: m.positions.count)
            sink.props.append(m)
        }
        sink.windows = MeshData(); sink.water = MeshData(); sink.falls = MeshData(); sink.boards = MeshData(); sink.screens = MeshData()
    }

    /// `Chunk.geos`' numbers for the meshes furniture's far versions go in: glow, props, animated.
    static let meshes = [1, 2, 3]

    /// The chunk's furniture in its far versions, added at the end of the chunk's meshes.
    static func lay(_ ch: inout RouteDressing.Chunk) -> [Far] {
        ch.furniture.map { copy in
            var sink = ModelLibrary.Sink()
            pour(copy, .far, into: &sink)
            // (A far version's faces are in their colours: nothing is textured.)
            var far = Far(copy: copy)
            func add(_ m: MeshData, _ to: inout MeshData, _ mesh: Int) {
                guard !m.isEmpty else { return }
                let from = to.indices.count
                to.append(m)
                far.faces.append((mesh, from, Array(to.indices[from...])))
            }
            add(sink.glow, &ch.glow, 1)
            add(sink.props, &ch.props, 2)
            add(sink.animated, &ch.animated, 3)
            return far
        }
    }

    /// The copies near the camera, together: a mesh for each way of drawing them.
    struct Near: Sendable {
        var props: GeometryBox?
        var glow: GeometryBox?
        var animated: GeometryBox?
        var textured: [(key: String, box: GeometryBox)] = []
        var triangles = 0

        init(_ copies: [(copy: Copy, level: ModelLibrary.Level)]) {
            var sink = ModelLibrary.Sink()
            for c in copies { Furniture.pour(c.copy, c.level, into: &sink) }
            triangles = sink.triangles
            props = sink.props.makeGeometry()
            glow = sink.glow.makeGeometry()
            animated = sink.animated.makeGeometry()
            textured = sink.textured.sorted { $0.key < $1.key }.compactMap { k, m in m.makeGeometry().map { (k, $0) } }
        }
    }
}

extension GraphicsProfile {
    /// How near furniture is drawn in full, in metres from the camera, and in its far version beyond: what stands beside the
    /// road, the arches over it, and (Ultra) either in its most detailed version.
    struct FurnitureReach: Sendable {
        var near: Float
        var arch: Float
        var hi: Float = 0
    }

    var furnitureReach: FurnitureReach {
        switch quality {
        case .ultra: FurnitureReach(near: 110, arch: 160, hi: 30)
        case .spectacular: FurnitureReach(near: 60, arch: 100)
        case .balanced: FurnitureReach(near: 0, arch: 40)
        case .smooth: FurnitureReach(near: 0, arch: 0)
        }
    }
}

/// Draws the furniture near the camera in full, in place of its far versions (`Furniture`). What's near is looked at four
/// times a second and built off the main thread when it changes; the far versions are folded away once the full ones are up.
@MainActor
final class FurnitureLevels {
    /// The full versions, in the world.
    let root = SCNNode()
    /// The view, for uploading geometry before it's shown.
    weak var view: SCNView?

    private final class Entry {
        weak var node: SCNNode?
        let far: [Furniture.Far]
        let indices: [Int: Furniture.Indices]
        init(_ n: SCNNode, _ c: RouteDressing.Chunk) { node = n; far = c.furnitureFar; indices = c.furnitureIndices }

        func show(_ i: Int, _ shown: Bool) {
            for f in far[i].faces { indices[f.mesh]?.set(f.indices, from: f.from, shown: shown) }
        }
    }

    struct Key: Hashable { var chunk: Int; var copy: Int }

    private let reach: GraphicsProfile.FurnitureReach
    private let world: WorldModel
    private let mats: WorldMaterials
    private var entries: [Int: Entry] = [:]
    private var next = 0
    private(set) var shown: [Key: ModelLibrary.Level] = [:]
    private var building = false
    private var lastLook = -Double.infinity
    private var then: (at: Double, body: () -> Void)?

    init(_ reach: GraphicsProfile.FurnitureReach, world: WorldModel, mats: WorldMaterials) {
        self.reach = reach
        self.world = world
        self.mats = mats
        root.name = "#furniture"
    }

    /// A chunk's furniture, as it's put in the world.
    func add(_ node: SCNNode, _ c: RouteDressing.Chunk) {
        // (Without a buffer to fold its far versions in, they're what's drawn, at any distance.)
        guard reach.near > 0 || reach.arch > 0, !c.furnitureFar.isEmpty, c.furnitureFar.allSatisfy({ $0.faces.allSatisfy { c.furnitureIndices[$0.mesh] != nil } }) else { return }
        entries[next] = Entry(node, c)
        next += 1
    }

    /// How a copy `d` metres off is drawn, `now` drawn so (nil: its far version): it steps down a little further out than it
    /// steps up, so nothing flickers between two at the line.
    nonisolated static func level(_ d: Float, arch: Bool, _ reach: GraphicsProfile.FurnitureReach, now: ModelLibrary.Level?) -> ModelLibrary.Level? {
        func within(_ r: Float, _ has: Bool) -> Bool { r > 0 && d < (has ? r * 1.1 + 2 : r) }
        if within(reach.hi, now == .hi) { return .hi }
        return within(arch ? reach.arch : reach.near, now != nil) ? .near : nil
    }

    func update(camera: SIMD3<Float>, now: Double) {
        if let t = then, now >= t.at { then = nil; t.body() }
        guard reach.near > 0 || reach.arch > 0, !building, then == nil, now - lastLook > 0.25 else { return }
        lastLook = now
        entries = entries.filter { $0.value.node != nil }
        var wanted: [Key: ModelLibrary.Level] = [:]
        for (c, e) in entries {
            for (i, f) in e.far.enumerated() {
                let key = Key(chunk: c, copy: i)
                guard let level = Self.level(simd_distance(f.copy.at, camera), arch: f.copy.arch, reach, now: shown[key]) else { continue }
                wanted[key] = level == .hi && ModelLibrary.model(f.copy.model, exactly: .hi) == nil ? .near : level
            }
        }
        guard wanted != shown else { return }
        guard !wanted.isEmpty else { return swap([:], nil, now) }
        building = true
        let copies = wanted.sorted { ($0.key.chunk, $0.key.copy) < ($1.key.chunk, $1.key.copy) }.map { (copy: entries[$0.key.chunk]!.far[$0.key.copy].copy, level: $0.value) }
        Task.detached(priority: .utility) { [weak self] in
            let near = Furniture.Near(copies)
            await self?.install(wanted, near)
        }
    }

    private func install(_ wanted: [Key: ModelLibrary.Level], _ near: Furniture.Near) {
        let group = SCNNode()
        if let g = near.props { group.addChildNode(g.node(mats.props, shadow: true)) }
        if let g = near.glow { group.addChildNode(g.node(mats.glow)) }
        if let g = near.animated { group.addChildNode(g.node(mats.animated, shadow: true)) }
        for n in ModelTextureShader.nodes(near.textured, world: world, mats: mats) { group.addChildNode(n) }
        guard let view else { return swap(wanted, group, lastLook) }
        // Uploaded off the main thread first: no hitch as it comes up.
        view.prepareKeepingAlive([group]) { [weak self] _ in self?.swap(wanted, group, ProcessInfo.processInfo.systemUptime) }
    }

    /// Puts the new full versions up and what's no longer near back in its far one; a moment later, once that's been
    /// drawn, takes down those they replace and folds the far versions of what's near. Both are up for that moment:
    /// nothing is ever missing.
    private func swap(_ wanted: [Key: ModelLibrary.Level], _ group: SCNNode?, _ now: Double) {
        building = false
        let old = root.childNodes
        for k in shown.keys where wanted[k] == nil { entries[k.chunk]?.show(k.copy, true) }
        if let group { root.addChildNode(group) }
        let new = wanted.keys.filter { shown[$0] == nil }
        shown = wanted
        then = (now + 0.05, { [weak self] in
            for n in old { n.removeFromParentNode() }
            for k in new { self?.entries[k.chunk]?.show(k.copy, false) }
        })
    }
}

// MARK: An arch's own words

/// What an arch says where its model leaves room for it: a climb's name, a sprint's time, a route's name, drawn on nothing
/// (so the cloth shows round the letters) and hung just clear of the banner's cloth, front and back.
enum ArchWords {
    /// The banner's cloth in the arch's own frame (metres, x from its middle, y up): half its width at some heights, and the
    /// picture's place on it.
    static let cloth: [(y: CGFloat, half: CGFloat)] = [(3.73, 4.07), (4.2, 4.07), (4.8, 3.38), (5.1, 2.92), (5.5, 2.13)]
    static let area = CGRect(x: -2.85, y: 3.9, width: 5.7, height: 1.55)
    /// How far in front of the banner's middle the letters hang: its cloth is 0.02 either side of it.
    static let clear: Float = 0.06

    struct Line: Equatable {
        var text: String
        /// The capitals' box, in the arch's metres.
        var box: CGRect
        var font: UIFont
    }

    /// The lines as they fit: the title 0.72 m high up to 8 letters, 0.6 up to 11 and 0.5 beyond, the line under it 0.36; a
    /// long one is made smaller until it fits across, never cut.
    static func lines(_ title: String, _ under: String?) -> [Line] {
        func line(_ s: String, middle: CGFloat, high: CGFloat, widest: CGFloat) -> Line {
            func font(_ caps: CGFloat) -> UIFont {
                let one = UIFont.systemFont(ofSize: 100, weight: .black, width: .condensed)
                return one.withSize(100 * caps / one.capHeight)
            }
            // Measured at 100 pixels to a metre.
            func wide(_ caps: CGFloat) -> CGFloat { (s as NSString).size(withAttributes: [.font: font(caps * 100)]).width / 100 }
            let caps = high * min(1, widest / max(wide(high), 0.01)), w = wide(caps)
            return Line(text: s, box: CGRect(x: -w / 2, y: middle - caps / 2, width: w, height: caps), font: font(caps * pixels))
        }
        let n = title.count
        let top = n <= 8 ? line(title, middle: 4.83, high: 0.72, widest: 3.9)
            : n <= 11 ? line(title, middle: 4.74, high: 0.6, widest: 4.7) : line(title, middle: 4.74, high: 0.5, widest: 5.3)
        return [top] + (under.map { [line($0, middle: 4.21, high: 0.36, widest: 5.5)] } ?? [])
    }

    /// Pixels to a metre.
    static let pixels: CGFloat = 200

    /// The words' material: a sign's, clear where there's no letter.
    @MainActor static func material(_ image: UIImage, glow: Float, _ mats: WorldMaterials) -> SCNMaterial {
        let m = mats.sign(image, glow: CGFloat(glow))
        m.isDoubleSided = false
        m.blendMode = .alpha
        m.writesToDepthBuffer = false
        m.diffuse.wrapS = .clamp
        m.diffuse.wrapT = .clamp
        m.diffuse.maxAnisotropy = 8
        // The picture's colours come times its alpha: lit and fogged as they are, then laid over what's behind by it.
        var mods = m.shaderModifiers ?? [:]
        mods[.surface] = """
        #pragma transparent
        #pragma body
        float bkInk = max(_surface.diffuse.a, 0.004);
        _surface.diffuse.rgb /= bkInk;
        _surface.emission.rgb /= bkInk;
        """
        mods[.fragment] = (mods[.fragment] ?? "") + "\n_output.color = float4(_output.color.rgb * _surface.diffuse.a, _surface.diffuse.a);\n"
        m.shaderModifiers = mods
        return m
    }

    /// The words over `b`'s place, front and back, in one draw.
    @MainActor static func node(_ b: RouteDressing.Banner, _ material: SCNMaterial) -> SCNNode {
        var m = MeshData()
        let w = b.width / 2, h = b.height / 2
        for side: Float in [-1, 1] {
            // Seen from in front (−z), the picture's left is at +x.
            func corner(_ u: Float, _ v: Float) -> UInt32 {
                m.vertex(SIMD3(side * (2 * u - 1) * w, (1 - 2 * v) * h, side * clear), .one, uv: SIMD2(u, v))
            }
            m.quad(corner(0, 1), corner(1, 1), corner(0, 0), corner(1, 0))
        }
        let n = m.node(material) ?? SCNNode()
        n.simdPosition = b.position
        n.simdOrientation = simd_quatf(angle: b.yaw, axis: SIMD3(0, 1, 0)) * simd_quatf(angle: b.roll, axis: SIMD3(0, 0, 1))
        n.renderingOrder = 4
        return n
    }
}

extension RouteDressing {
    /// A piece of furniture in the chunk, drawn by how near it is (`Furniture`), its light (if the model has its own) at any
    /// distance; one without a far version is drawn in full at any distance. False, and nothing placed, where the app has no
    /// such model.
    @discardableResult
    static func furnish(_ ch: inout Chunk, _ ref: String, _ t: simd_float4x4, phase: Float = 0, without: String? = nil, arch: Bool = false, row: Bool = false, covered: Bool = false) -> Bool {
        guard let full = ModelLibrary.model(ref, exactly: .near) else { return false }
        var light = full
        light.parts = full.parts.compactMap { part in
            var part = part
            part.pieces.removeAll { !Furniture.shines($0) }
            return part.pieces.isEmpty ? nil : part
        }
        if !light.parts.isEmpty { ch.put(light, t) }
        if ModelLibrary.model(ref, exactly: .far) != nil {
            ch.furniture.append(Furniture.Copy(model: ref, transform: t, phase: phase, without: without, arch: arch, row: row, covered: covered))
        } else if let model = Furniture.solid(ref, .near, without: without) {
            ch.put(model, t)
        }
        return true
    }

    /// One of the race's arches at `s`: its model (`Furniture.arch`) across the road, each foot on the ground it comes down
    /// on and leaning with the road's slope, its words the model's or, where they change, the ride's own. With content from
    /// before the models, the plain arch drawn in code says it instead: a race is never without its finish, nor a climb
    /// under another's name. `color`: its words' own (a workout's rep, in its zone's).
    static func raceArch(_ ch: inout Chunk, _ w: WorldModel, _ road: Road, _ s: Double, _ kind: FurnitureBook.ArchKind, _ title: String, _ under: String?, color: UInt32? = nil,
                         book: FurnitureBook = Furniture.book) {
        guard let style = Furniture.arch(kind, in: book) else {
            return plainArch(&ch, road, s, title, under, color)
        }
        let f = road.frame(s), t = archStand(w, road, s)
        furnish(&ch, style.model, t, without: style.words == nil ? nil : Furniture.words, arch: true)
        if let words = style.words {
            let area = ArchWords.area, at = t * SIMD4(Float(area.midX), Float(area.midY), 0, 1)
            ch.banners.append(Banner(art: .words(title, under, color: color ?? words.color, under: words.under, glow: words.glow), position: SIMD3(at.x, at.y, at.z),
                                     yaw: yawFacing(-f.d), width: Float(area.width), height: Float(area.height), roll: atan(t.columns.0.y)))
        }
        // Its feet, tube and plates, where it comes down either side (up to about head height it stays this far out).
        for x: Float in [-1, 1] {
            let foot = t * SIMD4(x * 6.225, -0.3, 0, 1)
            ch.note(.oblong(.race, "arch", SIMD3(foot.x, foot.y, foot.z), SIMD3(1.45, 3.5, 1.24), yaw: yawFacing(f.d)))
        }
    }

    /// A model stood upright at `p`, its +x pointing along `out` (away from the road, for what lies beside it).
    static func upright(_ p: SIMD3<Float>, out: SIMD2<Float>) -> simd_float4x4 {
        simd_float4x4(columns: (SIMD4(out.x, 0, out.y, 0), SIMD4(0, 1, 0, 0), SIMD4(-out.y, 0, out.x, 0), SIMD4(p, 1)))
    }

    /// A length of something laid along the road on `side`, from `a` on to `b` the way the road goes: a model `long` metres
    /// down its own +z, +x away from the road, drawn out to reach from one end to the other and leaning with the ground,
    /// its uprights upright. Its 0 end is at `b` on the right, at `a` on the left (so it's turned round, never mirrored).
    static func length(_ a: SIMD3<Float>, _ b: SIMD3<Float>, across r: SIMD2<Float>, side: Float, long: Float) -> simd_float4x4 {
        let from = side > 0 ? b : a, to = side > 0 ? a : b
        return simd_float4x4(columns: (SIMD4(r.x * side, 0, r.y * side, 0), SIMD4(0, 1, 0, 0), SIMD4((to - from) / long, 0), SIMD4(from, 1)))
    }

    /// How far out from the road's middle an arch's feet stand.
    static let archFoot: Float = 6.5

    /// Where an arch stands over the road at `s`: its front (−z) to the riders coming, its legs upright, its base tilted
    /// across to put each foot on the ground (or a city's pavement) and along to the road's slope.
    static func archStand(_ w: WorldModel, _ road: Road, _ s: Double) -> simd_float4x4 {
        let f = road.frame(s), drawn = Landmarks.CityBuild.DrawnGround(w)
        func foot(_ side: Float) -> Float { kerbside(w, road, s, drawn, off(f, side, archFoot)).y - f.p.y }
        let left = foot(-1), right = foot(1)
        let s0 = max(s - 1, 0), s1 = min(s + 1, road.line.length)
        let rise = s1 > s0 ? (road.line.point(s1).y - road.line.point(s0).y) / Float(s1 - s0) : 0
        return simd_float4x4(columns: (SIMD4(-f.r.x, (left - right) / (2 * archFoot), -f.r.y, 0), SIMD4(0, 1, 0, 0),
                                       SIMD4(f.d.x, rise, f.d.y, 0), SIMD4(f.p + SIMD3(0, (left + right) / 2, 0), 1)))
    }
}
