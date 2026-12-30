import Foundation
import simd
import BikarCore
import BikarModelKit

/// A roof's form.
enum HouseRoof: String, Sendable { case hip, gable, flat }

/// One house's materials and colours, drawn from its place's style (`HouseStyles.look`).
struct HouseLook: Sendable {
    var wall: SIMD3<Float>
    var wallMat: BuildMat
    var roof: SIMD3<Float>
    var roofMat: BuildMat
    var flat: SIMD3<Float>
    var flatMat: BuildMat
    var socle: (colour: SIMD3<Float>, mat: BuildMat)?
    var shutter: SIMD3<Float>?
    var trim: SIMD3<Float>
    var surrounds: Bool
    var form: HouseRoof
    var pitch: Float
    var eaves: Float
    var chimney: (colour: SIMD3<Float>, mat: BuildMat)?
    var odd: Bool
    var seed: Float
    /// The family of house models whose roofs suit the style (`low`, `steep`…).
    var family: String = "low"
    /// The snow on its roofs, above the snow line.
    var snow: (colour: SIMD3<Float>, mat: BuildMat)?

    /// Walls of the house's own material under its roof.
    var uv: SIMD2<Float> { BuildMat.uv(wall: wallMat, roof: roofMat, seed: seed) }
    /// The same walls under a flat roof.
    var flatUV: SIMD2<Float> { BuildMat.uv(wall: wallMat, roof: flatMat, seed: seed) }
    var socleUV: SIMD2<Float> { BuildMat.uv(wall: socle?.mat ?? wallMat, roof: socle?.mat ?? wallMat, seed: seed) }
    var chimneyColour: SIMD3<Float> { chimney?.colour ?? wall * 0.92 }
    var chimneyUV: SIMD2<Float> { BuildMat.uv(wall: chimney?.mat ?? wallMat, roof: flatMat, seed: seed) }
    /// The roof's own material on a steep face too (a spire, a dormer's cheek).
    var roofOnlyUV: SIMD2<Float> { BuildMat.uv(wall: roofMat, roof: roofMat, seed: seed) }
    /// A look's surfaces in another material (a barn's boards, a timber storey over stone).
    func uv(_ wall: BuildMat) -> SIMD2<Float> { BuildMat.uv(wall: wall, roof: roofMat, seed: seed) }

    /// The stone of a garden wall: the plinth's, else the walls' own where they're stone, else rubble.
    var stone: (colour: SIMD3<Float>, mat: BuildMat) {
        let masonry = ![.weatherboard, .logs, .battens].contains(wallMat)
        let mat: BuildMat = socle?.mat ?? (masonry && wallMat != .render ? wallMat : .rubble)
        let colour = socle?.colour ?? (masonry && wallMat != .render ? wall : Atmosphere.lin(0xC8BCA6))
        return (colour, mat)
    }

    /// The ways a house model's faces take their colour and building material from the house's look (AGENTS.md,
    /// "villages.json"): a material `paint-<colour>` takes the look's colour (`wall`, `roof`, `flat`, `socle`,
    /// `shutter`, `trim`, `chimney`) and that colour's own building material; `paint-<colour>-<build>` the colour with
    /// another building material (`wr` walls under the roof, `wf` walls under a flat roof, `ws` walls under snow, `rr`
    /// the roof's own on a steep face, `ss` the plinth's, `cf` the chimney's, `boards`, `stone` a garden wall's, `wrb` a
    /// barn's, `<material>-<material>` those two, `none`); `build-<build>`
    /// keeps its own colour and takes only the building material. What the look leaves out (shutters on a house
    /// without any, a plinth on one without) takes the walls' colour and material, so it melts into them.
    static let colourRoles: Set<String> = ["wall", "roof", "flat", "socle", "shutter", "trim", "chimney"]
    static let defaultBuild = ["wall": "wr", "roof": "wr", "flat": "wf", "socle": "ss", "shutter": "none", "trim": "none", "chimney": "cf"]

    /// A building-material role's texture coordinate for this house; nil for one it doesn't know (the material's own,
    /// from materials.json, stands).
    func build(_ role: String) -> SIMD2<Float>? {
        switch role {
        case "wr": return uv
        case "wf": return flatUV
        case "rr": return roofOnlyUV
        case "ss": return socle == nil ? flatUV : socleUV
        case "cf": return chimneyUV
        case "ws": return BuildMat.uv(wall: wallMat, roof: .screed, seed: seed)
        case "boards": return uv(.battens)
        case "stone": return BuildMat.uv(wall: stone.mat, roof: .screed, seed: seed)
        // A barn's walls: rendered or limewashed houses' barns are of rubble, others of the walls' own.
        case "wrb": return BuildMat.uv(wall: wallMat == .render || wallMat == .limewash ? .rubble : wallMat, roof: roofMat, seed: seed)
        case "none": return .zero
        default:
            // Two building materials by name (`logs-shingle`, `rubble-screed`): those, in this house's own pattern.
            for w in ModelMaterials.buildMaterials where role.hasPrefix(w + "-") {
                if let wall = BuildMat.named(w), let roof = BuildMat.named(String(role.dropFirst(w.count + 1))) { return BuildMat.uv(wall: wall, roof: roof, seed: seed) }
            }
            return nil
        }
    }

    /// The colour and building material of each of `names` (a house model's materials) for this house.
    func paints(_ names: [String]) -> (tints: [String: SIMD3<Float>], builds: [String: SIMD2<Float>]) {
        var tints: [String: SIMD3<Float>] = [:], builds: [String: SIMD2<Float>] = [:]
        for name in names {
            if name.hasPrefix("build-") {
                if let uv = build(String(name.dropFirst(6))) { builds[name] = uv }
                continue
            }
            guard name.hasPrefix("paint-") else { continue }
            let rest = name.dropFirst(6)
            let role = String(rest.prefix { $0 != "-" })
            guard Self.colourRoles.contains(role) else { continue }
            let b = rest.count > role.count ? String(rest.dropFirst(role.count + 1)) : Self.defaultBuild[role]!
            var uv = build(b)
            switch role {
            case "wall": tints[name] = wall
            case "roof", "flat":
                tints[name] = role == "roof" ? roof : flat
                // The roof's own faces lie under the snow; its edges and undersides (`rr`, `boards`) stay bare.
                if let snow, b == Self.defaultBuild[role] {
                    tints[name] = snow.colour
                    uv = BuildMat.uv(wall: wallMat, roof: snow.mat, seed: seed)
                }
            case "socle": tints[name] = b == "stone" ? (socle?.colour ?? stone.colour) : (socle?.colour ?? wall)
            case "shutter":
                tints[name] = shutter ?? wall
                if shutter == nil { uv = self.uv }
            case "trim": tints[name] = trim
            default: tints[name] = chimneyColour
            }
            if let uv { builds[name] = uv }
        }
        return (tints, builds)
    }
}

/// How the houses are built where they stand: a map's ways of building (its villages.json, `VillageBook`), or the
/// base's (`Base/houses.json`) on a map without its own. Each house's look is drawn from its place's style by where
/// it stands, so the same house always looks the same.
enum HouseStyles {
    private static let cache = LockedBox<[String: VillageBook]>([:])

    /// The base's ways of building, for a map without its own.
    static let base: VillageBook = {
        guard let url = Bundle.main.url(forResource: "houses", withExtension: "json", subdirectory: BaseFolder.name)
                ?? Bundle.main.url(forResource: "houses", withExtension: "json"),
              let data = try? Data(contentsOf: url), let book = try? VillageBook.read(data) else { return VillageBook() }
        return book
    }()

    /// A file of a map's own folder: an added map's (its folder in Application Support/Maps), or the app's folder for
    /// the map's data (`Maps/<its data>/`).
    static func file(_ design: RouteDesign, _ name: String, _ ext: String) -> URL? {
        if let dir = MapPlacements.installedFolder(design.id) {
            let url = dir.appendingPathComponent(name + "." + ext)
            return FileManager.default.fileExists(atPath: url.path) ? url : nil
        }
        guard let data = design.dataFile, ModelNames.isValid(data) else { return nil }
        return Bundle.main.url(forResource: name, withExtension: ext, subdirectory: "Maps/" + data)
    }

    /// The map's villages.json, read once; nil for a map without one.
    static func book(_ design: RouteDesign) -> VillageBook? {
        let key = design.dataFile ?? design.id
        if let hit = cache.withLock({ $0[key] }) { return hit }
        guard let url = file(design, "villages", "json"), let data = try? Data(contentsOf: url) else { return nil }
        do {
            let book = try VillageBook.read(data)
            cache.withLock { $0[key] = book }
            return book
        } catch {
            print("[villages] \(key): villages.json doesn't read: \(error)")
            return nil
        }
    }

    /// The ways of building that hold on a world: its map's own, or the base's.
    static func styles(_ w: WorldModel) -> VillageBook { book(w.design) ?? base }

    /// The style a place builds in: a village's own in it and on the lanes round it (out to a bit over twice its
    /// reach), the region's further off, the book's `otherwise` anywhere else.
    static func style(_ w: WorldModel, at p: SIMD2<Float>) -> (VillageBook.Style?, VillageBook) {
        let book = styles(w)
        var near: (name: String, t: Float)?
        for village in w.villages {
            let t = simd_distance(p, village.centre) / village.radius
            if t < 2.2, near == nil || t < near!.t { near = (village.name, t) }
        }
        if let near, let s = book.villageStyles[near.name], let st = book.styles[s] { return (st, book) }
        var region: String?, best: Float = 0
        for r in w.regions {
            let d = simd_distance(p, r.centre) / r.radius
            if region == nil || d < best { region = r.name; best = d }
        }
        return (book.style(village: nil, region: region), book)
    }

    /// A house's look where it stands (its place's style, or the base's).
    static func look(_ w: WorldModel, at p: SIMD3<Float>) -> HouseLook {
        let (s, _) = style(w, at: SIMD2(p.x, p.z))
        return look(s ?? base.styles[base.otherwise], at: p)
    }

    /// A house's look in a named style of the world's book (a chalet's mountain style), or where it stands.
    static func look(_ w: WorldModel, style name: String?, at p: SIMD3<Float>) -> HouseLook {
        let book = styles(w)
        if let name, let s = book.styles[name] ?? base.styles[name] { return look(s, at: p) }
        return look(w, at: p)
    }

    /// A house of a style, from where it stands.
    static func look(_ style: VillageBook.Style?, at p: SIMD3<Float>) -> HouseLook {
        let x = UInt64(bitPattern: Int64(Int(p.x * 4))), z = UInt64(bitPattern: Int64(Int(p.z * 4)))
        let a: UInt64 = x &* 73_856_093, b: UInt64 = z &* 19_349_663
        return look(style, seed: a ^ b)
    }

    /// A house of a style that doesn't stand beside one in its own colour: from where it stands, or, where that comes out
    /// like the wall next door, the first of a few more throws that doesn't. (A place of one stone stays of one stone.)
    static func look(_ style: VillageBook.Style?, at p: SIMD3<Float>, unlike next: SIMD3<Float>?) -> HouseLook {
        let first = look(style, at: p)
        guard let next, alike(first.wall, next) else { return first }
        for k in 1...6 {
            let other = look(style, at: p + SIMD3(Float(k) * 0.25, 0, 0))
            if !alike(other.wall, next) { return other }
        }
        return first
    }

    /// Whether two walls look the same colour from the road, however light or dark each is.
    static func alike(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Bool {
        simd_distance(a / max(a.sum(), 1e-4), b / max(b.sum(), 1e-4)) < 0.05
    }

    static func mat(_ name: String) -> BuildMat { BuildMat.named(name) ?? .render }

    /// A house of a style, from `seed`: its materials (the odd one out now and then), each its own shade of the
    /// place's colour, its plinth, shutters, trim and roof.
    static func look(_ style: VillageBook.Style?, seed: UInt64) -> HouseLook {
        guard let st = style else {
            let grey = Atmosphere.lin(0xB0ACA4)
            return HouseLook(wall: grey, wallMat: .render, roof: Atmosphere.lin(0x585E68), roofMat: .slate, flat: grey, flatMat: .screed, socle: nil,
                             shutter: nil, trim: Atmosphere.lin(0xF2F0EA), surrounds: false, form: .gable, pitch: 0.4, eaves: 0.35, chimney: nil, odd: false, seed: 0)
        }
        var rng = SeededRNG(seed: seed &* 0x9E37_79B9 &+ 77)
        func f() -> Float { Float.random(in: 0..<1, using: &rng) }
        func pick(_ s: [VillageBook.Skin]) -> VillageBook.Skin { s[Int.random(in: 0..<s.count, using: &rng)] }
        func colour(_ s: VillageBook.Skin) -> SIMD3<Float> {
            // Each house its own shade of the place's colour: a touch lighter or darker, warmer or cooler.
            let base = Atmosphere.lin(s.colours[Int.random(in: 0..<s.colours.count, using: &rng)])
            let k = 0.87 + 0.21 * f(), warm = (f() - 0.5) * 0.08
            return base * k * SIMD3(1 + warm, 1, 1 - warm)
        }
        let isOdd = !st.odd.isEmpty && f() < Float(st.oddChance)
        let wall = pick(isOdd ? st.odd : st.walls)
        let roof = pick(st.roofs)
        let plinth = st.socle.flatMap { f() < Float(st.socleChance) && $0.material != wall.material ? $0 : nil }
        let shutter: SIMD3<Float>? = st.shutters.isEmpty ? nil : Atmosphere.lin(st.shutters[Int.random(in: 0..<st.shutters.count, using: &rng)])
        let form = HouseRoof(rawValue: st.forms[Int.random(in: 0..<st.forms.count, using: &rng)]) ?? .gable
        let wallColour = colour(wall), roofColour = colour(roof), flatColour = colour(st.flat)
        let socle = plinth.map { (colour: colour($0), mat: mat($0.material)) }
        let trim = Atmosphere.lin(st.trim[Int.random(in: 0..<st.trim.count, using: &rng)])
        let lo = Float(st.pitch.lowerBound), hi = Float(st.pitch.upperBound)
        let pitch = lo + (hi - lo) * f()
        let chimney = st.chimney.map { (colour: colour($0), mat: mat($0.material)) }
        let seed = f()
        return HouseLook(wall: wallColour, wallMat: mat(wall.material), roof: roofColour, roofMat: mat(roof.material), flat: flatColour,
                         flatMat: mat(st.flat.material), socle: socle, shutter: shutter, trim: trim,
                         surrounds: st.surrounds && wall.material != "limewash", form: form, pitch: pitch, eaves: Float(st.eaves),
                         chimney: chimney, odd: isOdd, seed: seed, family: st.roof)
    }

    /// The look of a house a map or a scene places by its model's name, as its country builds where it stands; nil for
    /// a model that isn't one of the houses in a place's colours (`paint-wall…`).
    static func placed(_ ref: String, _ w: WorldModel, at p: SIMD3<Float>) -> HouseLook? {
        guard let m = ModelLibrary.model(ref, exactly: .near), HouseSeating.isHouse(m) else { return nil }
        return snowed(look(w, at: p), w, at: p)
    }

    /// The colours and building materials of `ref` in a look, under the tints its placement gives it.
    static func dressed(_ ref: String, _ look: HouseLook?, _ tints: [String: SIMD3<Float>]) -> (tints: [String: SIMD3<Float>], builds: [String: SIMD2<Float>]) {
        guard let look, let m = ModelLibrary.model(ref, exactly: .near) else { return (tints, [:]) }
        let paints = look.paints(m.materialNames)
        return (paints.tints.merging(tints) { $1 }, paints.builds)
    }

    /// A look with snow on its roofs where it stands high enough: snow or mountain country, over the snow line.
    static func snowed(_ look: HouseLook, _ w: WorldModel, at p: SIMD3<Float>) -> HouseLook {
        let g = w.ground(p.x, p.z), country = w.dominant(g.weights)
        guard country == .snow || country == .alpine, g.h > w.snowline - 60, let skin = styles(w).snow ?? base.snow else { return look }
        var out = look
        let n = Int(look.seed * 997) % skin.colours.count
        out.snow = (Atmosphere.lin(skin.colours[n]), mat(skin.material))
        return out
    }

    /// The houses that share a house's plots (`VillageBook.alike`): the map's, or the base's.
    static func alike(_ house: String, _ book: VillageBook) -> [String] { book.alike[house] ?? base.alike[house] ?? [] }

    /// The families of roofs a book's styles build with, in a fixed order.
    static func families(_ book: VillageBook) -> [String] { Array(Set(book.styles.values.map(\.roof))).sorted() }

    /// The model of a house (a reference without its roof's suffix) for a look: `<house>-flat` under a flat roof,
    /// otherwise `<house>-<form>-<family>`, falling back to the other pitched form, then to the house itself.
    static func model(_ house: String, _ look: HouseLook, families: [String] = []) -> (ref: String, model: ModelLibrary.Model)? {
        let ref = house.contains(":") ? house : "base:" + house
        var tries: [String] = []
        // The look's own family of roofs first, then (a house its family isn't built in) the book's other families.
        for family in [look.family] + families where family != look.family || tries.isEmpty {
            switch look.form {
            case .flat: tries += [ref + "-flat", ref + "-hip-" + family, ref + "-gable-" + family]
            case .hip: tries += [ref + "-hip-" + family, ref + "-gable-" + family, ref + "-flat"]
            case .gable: tries += [ref + "-gable-" + family, ref + "-hip-" + family, ref + "-flat"]
            }
        }
        tries.append(ref)
        for r in tries { if let m = ModelLibrary.model(r) { return (r, m) } }
        return nil
    }
}

extension RouteDressing.Chunk {
    /// A model copied into the chunk's meshes at `t`, each face into the mesh its look is drawn with: lit, glowing,
    /// swaying, windows, halos, pools of light, boards (water and falling water lit, as a chunk has none of its own);
    /// its lamps light the road. `ground` stands its `stand` parts and `drape` faces on the ground; `builds` sets its
    /// building materials (a house's); `level` the ground its `stand` parts count from, off the ground under its origin.
    mutating func put(_ model: ModelLibrary.Model, _ t: simd_float4x4, tints: [String: SIMD3<Float>] = [:],
                      builds: [String: SIMD2<Float>] = [:], phase: Float? = nil, ground: ((Float, Float) -> Float)? = nil,
                      level: Float? = nil) {
        var sink = ModelLibrary.Sink()
        model.add(to: &sink, t, tints: tints, phase: phase, ground: ground, builds: builds, level: level)
        props.append(sink.props)
        glow.append(sink.glow)
        animated.append(sink.animated)
        sink.windows.glazeFlatWindows()
        windows.append(sink.windows)
        halos.append(sink.halos)
        pools.append(sink.pools)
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
        lamps += sink.lamps
    }
}

// MARK: Pieces every house uses

extension MeshData {
    /// A hipped roof over a `w` (x) × `d` (z) footprint whose eaves are at `base.y`, the ridge along the longer side:
    /// two trapezoids and two triangles, six triangles in all.
    mutating func hipRoof(_ base: SIMD3<Float>, width w: Float, depth d: Float, rise: Float, yaw: Float, overhang o: Float,
                          _ color: SIMD3<Float>, uv: SIMD2<Float> = .zero) {
        let c = cos(yaw), s = sin(yaw)
        let alongX = w >= d
        let hw = w / 2 + o, hd = d / 2 + o
        // Half the ridge's length: the short side's half-span in from each end (a square makes a pyramid).
        let r = alongX ? max(hw - hd, 0) : max(hd - hw, 0)
        func p(_ x: Float, _ y: Float, _ z: Float) -> SIMD3<Float> { base + SIMD3(x * c + z * s, y, -x * s + z * c) }
        let e = -o * rise / min(hw, hd)
        let k0 = p(-hw, e, -hd), k1 = p(hw, e, -hd), k2 = p(hw, e, hd), k3 = p(-hw, e, hd)
        let r0 = alongX ? p(-r, rise, 0) : p(0, rise, -r), r1 = alongX ? p(r, rise, 0) : p(0, rise, r)
        // Each face its own vertices (faceted): the two long slopes, then the two hipped ends.
        let faces: [[SIMD3<Float>]] = alongX
            ? [[k0, k1, r0, r1], [k3, k2, r0, r1], [k0, k3, r0], [k1, k2, r1]]
            : [[k0, k3, r0, r1], [k1, k2, r0, r1], [k0, k1, r0], [k3, k2, r1]]
        for f in faces {
            let ids = f.map { vertex($0, color, uv: uv) }
            if ids.count == 4 { quad(ids[0], ids[1], ids[2], ids[3]) } else { tri(ids[0], ids[1], ids[2]) }
        }
    }
}

extension RouteDressing {
    /// A roof of the look's form over a `depth` (x, across the plot) × `frontage` (z, along the road) house whose
    /// eaves are at `base.y`: a hip, a gable with its ridge along the street (or end-on to it), or a flat roof with
    /// a coping. Returns how high it rises.
    @discardableResult
    static func houseRoof(_ ch: inout Chunk, _ base: SIMD3<Float>, depth: Float, frontage: Float, yaw: Float, look: HouseLook,
                          form: HouseRoof? = nil, endOn: Bool = false) -> Float {
        let span = endOn ? frontage : depth
        let rise = look.pitch * span / 2
        switch form ?? look.form {
        case .hip:
            // The eaves' shadow line, then the roof.
            ch.props.box(base - SIMD3(0, 0.12, 0), SIMD3(depth + look.eaves * 2, 0.16, frontage + look.eaves * 2), yaw: yaw, look.roof * 0.75, uv: look.roofOnlyUV)
            ch.props.hipRoof(base + SIMD3(0, 0.04, 0), width: depth, depth: frontage, rise: rise, yaw: yaw, overhang: look.eaves, look.roof, uv: look.uv)
            return rise
        case .gable:
            if endOn {
                ch.props.gable(base, width: depth, depth: frontage, rise: rise, yaw: yaw, look.roof, gableColor: look.wall, overhang: look.eaves, uv: look.uv)
            } else {
                ch.props.gable(base, width: frontage, depth: depth, rise: rise, yaw: yaw + .pi / 2, look.roof, gableColor: look.wall, overhang: look.eaves, uv: look.uv)
            }
            return rise
        case .flat:
            // The coping round the parapet.
            ch.props.box(base, SIMD3(depth + 0.12, 0.45, frontage + 0.12), yaw: yaw, look.wall, top: look.flat, uv: look.flatUV)
            ch.props.box(base + SIMD3(0, 0.45, 0), SIMD3(depth + 0.2, 0.1, frontage + 0.2), yaw: yaw, look.trim, uv: .zero)
            return 0.55
        }
    }

    /// A pair of shutters folded back beside a window: flat panels standing off the wall (two triangles each, where a
    /// box is twelve).
    static func shutters(_ ch: inout Chunk, at q: SIMD3<Float>, out: SIMD3<Float>, width: Float, height: Float, _ colour: SIMD3<Float>) {
        let side = simd_normalize(simd_cross(SIMD3(0, 1, 0), out))
        let up = SIMD3<Float>(0, height, 0)
        let off = out * 0.04
        for s: Float in [-1, 1] {
            let a = q + side * (s * (width / 2 + 0.04)) + off, b = q + side * (s * (width / 2 + 0.42)) + off
            ch.props.panel(a, b, a + up, b + up, colour)
        }
    }
}

extension ModelLibrary.Model {
    /// Its materials' names, each once.
    var materialNames: [String] {
        var seen = Set<String>(), out: [String] = []
        for part in parts { for piece in part.pieces where seen.insert(piece.material).inserted { out.append(piece.material) } }
        return out
    }
}
