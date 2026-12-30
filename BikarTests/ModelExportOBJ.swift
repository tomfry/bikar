import Foundation
import ModelIO
import simd
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

// MARK: - Where each model's file goes

/// Where a model's file goes: the base (`Content/Base/models`, any map's by `base:<name>`), London's or Velora's map
/// folder, or nowhere because it isn't a model but a generator, which shapes itself to a map's data and stays code
/// (placing file models where it repeats something fixed).
enum ModelHome: String, CaseIterable {
    case base, london, velora, generator

    /// The folder its files go in, under Content, and where its materials.json is.
    var folder: (models: String, materials: String)? {
        switch self {
        case .base: (BaseFolder.models, BaseFolder.name + "/materials.json")
        case .london: ("Maps/london/models", "Maps/london/materials.json")
        case .velora: ("Maps/velora/models", "Maps/velora/materials.json")
        case .generator: nil
        }
    }

    /// How a map names a model here.
    var library: String {
        switch self {
        case .base: "base"
        case .london: "london"
        case .velora: "velora"
        case .generator: ""
        }
    }
}

extension ModelExportList {
    /// The London maps (on London's data, and Richmond Park's).
    static let londonMaps: Set<String> = Set(MapLibrary.all.filter { $0.dataFile == "london" || $0.dataFile == "richmond" }.map(\.id))

    /// Velora's own things: its landmarks, the villages' buildings, its Mars and Neon Quarter, and anything that
    /// carries its place names.
    static let veloraOnly: [String: String] = {
        var d: [String: String] = [:]
        for id in ["capo-bianco-light", "rocca-di-trefoglio", "cappella-del-colle", "mulino-otto", "osservatorio-geant", "funivia-del-geant",
                   "cascata-del-lago", "molo-nuovo", "fuego-array", "arco-rosso", "pulse-tower", "olympus-base", "secca-wind-farm"] {
            d[id] = "one of the island's landmarks"
        }
        d["cable-car-cabin"] = "the Funivia del Géant's cabin"
        for id in ["town-hall", "campanile", "village-chapel", "onion-dome-church", "boathouse", "faro-lighthouse"] {
            d[id] = "a Velora village's building, in the island's own style"
        }
        // Boards that name the island's places are Velora's. The chalets are the base's, and so is the
        // scenery of the Mars and neon-grid countries (rocks, habitats, rovers, neon posts, dishes, marker lights, the
        // spacesuit crowd): any map with those countries gets it.
        d["viewpoint"] = "its map board names Velora's places"
        d["picnic-spot"] = "its sign names Velora's places"
        for id in ["city-block", "city-tower", "harbour-block"] { d[id] = "Harbour City's blocks" }
        return d
    }()

    /// What shapes itself to a map's data, and so stays code, and what (fixed) it places.
    static func generator(_ e: Entry) -> (reason: String, places: String)? {
        let id = e.id
        if e.category == .bridges {
            switch id {
            case "warp-tunnel": return ("follows the road through the warp gate", "nothing fixed")
            case "avalanche-gallery": return ("follows the road along the hillside", "nothing fixed (its bays are cut to the road)")
            case "overpass": return ("where a road flies over itself, fitted to both", "nothing fixed")
            default:
                if e.maps.allSatisfy(londonMaps.contains) && !e.maps.isEmpty || id.contains("railway") || id == "river-bridge" {
                    return ("fitted to its river and the road over it", "lamp posts along the parapet")
                }
                return ("built along the road it carries, between the islands", "lamp posts and railings")
            }
        }
        if id.hasPrefix("london-block-") || id.hasPrefix("london-houses-") || id.hasPrefix("london-terrace-") || id == "london-mansion-block"
            || id == "london-church" || id == "london-shop-front" {
            return ("raised from its real footprint in the map's data", "nothing fixed today (stacks, bays and shop fronts are cut to the footprint)")
        }
        if id.hasPrefix("square-") || id == "fuego-roadhouse" {
            return ("laid out round the village's square on the road", "fountain, village-bench, street-lamp-ornate, planter, cafe-table, bike-rack, trees, the great building")
        }
        if id.hasPrefix("scene-") {
            return ("stands its pieces on the ground at a site the planner picks", "its pieces (sheds, carts, fences, animals)")
        }
        switch id {
        case "stone-wall": return ("runs along the road between two points", "nothing fixed")
        case "vineyard": return ("rows laid out in a field by the road", "a vine row end post")
        case "hay-bales": return ("bales scattered in a field by the road", "hay-bale")
        case "crowd-barriers": return ("barriers along the road between two points", "a barrier section")
        case "sponsor-boards": return ("boards along the road, each with its own sponsor", "a board")
        case "gulls": return ("a flock wheeling in a ring", "a gull")
        default: return nil
        }
    }

    /// Where a code-built model's file goes, and why.
    static func home(_ e: Entry) -> (home: ModelHome, reason: String, places: String?) {
        if let g = generator(e) { return (.generator, g.reason, g.places) }
        if let why = veloraOnly[e.id] { return (.velora, why, nil) }
        let veloraHouse = ["townhouse-", "villa-", "stone-cottage-", "farmhouse-", "cottage-", "alpine-house-", "barn-", "timber-house-",
                           "cabin-", "boat-shed-", "adobe-"].contains { e.id.hasPrefix($0) }
        if veloraHouse { return (.velora, "a Velora village's house, in the island's own style", nil) }
        let london = !e.maps.isEmpty && e.maps.allSatisfy(londonMaps.contains)
        let londonOnly: Set<String> = ["county-hall", "the-shard", "tower-of-london", "the-gherkin-30-st-mary-axe", "the-walkie-talkie-20-fenchurch-street",
                                       "the-monument", "st-paul-s-cathedral", "royal-courts-of-justice", "hms-belfast"]
        if london || londonOnly.contains(e.id) {
            return (.london, e.maps.isEmpty ? "a London landmark (on no map yet)" : "only London's maps", nil)
        }
        let worlds = Set(e.maps.map { $0 == "*" ? "every" : londonMaps.contains($0) ? "london" : "velora" })
        if worlds.contains("every") { return (.base, "on every map", nil) }
        if worlds.count > 1 { return (.base, "on London's and Velora's maps", nil) }
        return (.base, "generic: any map's scenery could use it", nil)
    }
}

// MARK: - Colours the game sets per copy

/// A colour the code takes per copy (a car's paint, a balloon's stripes): the colour the model was exported with, and
/// the same model built with that colour white, so the faces it paints, and how much each is shaded, can be found.
struct TintProbe {
    var colour: SIMD3<Float>
    var probe: ExportMesh
}

// MARK: - A code-built model as OBJ

enum OBJExport {
    /// The crowd figure drawn in code takes its colours from these (RouteDressing.crowdFigure): shirts and hats,
    /// trousers, skin.
    static let shirts: [UInt32] = [0xFF2E88, 0x22E4FF, 0xFFE45E, 0x3DFF9A, 0xFF8A3D, 0x8B5CFF, 0xFFFFFF, 0xE0203A, 0x2B59FF, 0x1A1A22, 0xF2A0C0, 0x6AD0A0]
    static let trousers: [UInt32] = [0x2A2E3A, 0x3A4A6A, 0x5A4A3A, 0x1A1A1A]
    static let skins: [UInt32] = [0xF1C9A5, 0xE0AC80, 0xC98E68, 0xA8704C, 0x7A4A32, 0xF6D5BC]

    struct Result {
        var model = OBJModel()
        /// The model's materials (glows and its own tint colours), to go in its folder's materials.json.
        var materials: [String: ModelMaterials.Material] = [:]
        var notes: [String] = []
    }

    /// One output mesh being filled: each source vertex copied once.
    private struct Fill {
        var mesh: OBJModel.Mesh
        var copies: [Int: UInt32] = [:]
    }

    private static func kind(_ uv: SIMD2<Float>) -> Int { Int((uv.y + 0.001).rounded(.down)) }

    private static func faceColour(_ m: MeshData, _ t: Int) -> SIMD3<Float> {
        var c = SIMD3<Float>.zero
        for k in 0..<3 { let v = m.colors[Int(m.indices[3 * t + k])]; c += SIMD3(v.x, v.y, v.z) }
        return c / 3
    }

    /// `c` is `s` times `base` for one shade `s` (in `range`), to within a little.
    private static func shade(_ c: SIMD3<Float>, of base: SIMD3<Float>, range: ClosedRange<Float> = 0.5...1.6) -> Float? {
        guard simd_reduce_min(base) > 1e-4 else { return simd_distance(c, base) < 1e-5 ? 1 : nil }
        let r = c / base
        let s = (r.x + r.y + r.z) / 3
        guard range.contains(s), simd_reduce_max(abs(r - s)) < 2e-3 * max(s, 1) else { return nil }
        return s
    }

    static func glowName(_ k: Float) -> String { k <= 1 ? "glow" : "glow-" + OBJWriter.fixed(k, 1) }

    /// The model as OBJ: lit faces in `plain` (`{}` in materials.json: their vertex colours as they are; named, since in
    /// OBJ a material carries on into the next part), glowing ones in `glow` materials (the
    /// colour over 1 as the material's strength), faces in a colour the game sets in that tint's material (their
    /// vertex colour the shading, the colour the model was exported with as its own), and the parts: those the
    /// builders name (sails, rotors), a crowd figure's arms (`arm-left`, `arm-right`, turning at the shoulder) and
    /// flags (`flag`), found by the crowd shader's flags in the texture coordinates.
    /// The crowd figure's colours by tint (`RouteDressing.crowdFigure`): trousers, skin, shirts.
    static let crowdPalette: [(String, [UInt32])] = [("clothes-legs", trousers), ("skin", skins), ("clothes", shirts)]
    /// The spacesuit's: its legs, its visor and gloves (the code's skin), the suit.
    static let marsPalette: [(String, [UInt32])] = [("clothes-legs", [0xDAD6CE]), ("skin", [0xE8B030]), ("clothes", [0xEDEAE4])]

    static func convert(_ e: ExportMesh, id: String, tints: [String: TintProbe], palette: [(String, [UInt32])]?) -> Result {
        var out = Result()
        // Which tint, and its shading, for each lit and glowing face.
        // (Each corner's own shade, as the probe has it: a sail shaded from foot to head keeps its shading.)
        var tinted: [[(slot: String, shade: SIMD3<Float>, corners: [SIMD3<Float>])?]] = [Array(repeating: nil, count: e.solid.indices.count / 3),
                                                                                        Array(repeating: nil, count: e.glow.indices.count / 3)]
        var defaults: [String: SIMD3<Float>] = [:]
        var untinted = 0
        for (slot, probe) in tints.sorted(by: { $0.key < $1.key }) {
            for (which, (m, p)) in [(e.solid, probe.probe.solid), (e.glow, probe.probe.glow)].enumerated() {
                guard m.indices == p.indices, m.colors.count == p.colors.count else {
                    out.notes.append("\(slot): the probe isn't the same shape; left untinted")
                    continue
                }
                for t in 0..<(m.indices.count / 3) {
                    let a = faceColour(m, t), b = faceColour(p, t)
                    guard simd_distance(a, b) > 1e-6 else { continue }
                    // Painted as the tint times a shade: the probe (white) is the shade, which a vertex colour can hold
                    // up to 1 (faces the code brightens past the tint stay as they are).
                    if simd_distance(a, b * probe.colour) < 2e-3 * max(simd_reduce_max(a), 1), simd_reduce_max(b) <= 1.0001 {
                        let corners = (0..<3).map { j -> SIMD3<Float> in let c = p.colors[Int(p.indices[3 * t + j])]; return SIMD3(c.x, c.y, c.z) }
                        tinted[which][t] = (slot, b, corners)
                        defaults[slot] = probe.colour
                    } else {
                        untinted += 1
                    }
                }
            }
        }
        if untinted > 0 { out.notes.append("\(untinted) faces change with a tint but aren't the tint times a shade of at most 1: left as they are") }
        // The crowd figure: its colours from the palettes it draws them from.
        if let roles = palette {
            for t in 0..<(e.solid.indices.count / 3) where tinted[0][t] == nil {
                let c = faceColour(e.solid, t)
                let k = kind(e.solid.uvs[Int(e.solid.indices[3 * t])])
                for (role, list) in roles {
                    let slot = k == 5 ? "paint-flag" : role
                    guard let base = list.map({ Atmosphere.lin($0) }).first(where: { shade(c, of: $0, range: 0.85...1.0001) != nil }) else { continue }
                    if let d = defaults[slot], shade(c, of: d, range: 0.85...1.0001) == nil { break }
                    let s = min(shade(c, of: defaults[slot] ?? base, range: 0.85...1.0001) ?? 1, 1)
                    defaults[slot] = defaults[slot] ?? base
                    tinted[0][t] = (slot, SIMD3(repeating: s), [SIMD3<Float>](repeating: SIMD3(repeating: s), count: 3))
                    break
                }
            }
        }
        for (slot, c) in defaults { out.materials[slot] = ModelMaterials.Material(hex: OBJWriter.hex(c)) }

        // The body's faces into parts and materials.
        struct Key: Hashable { var part: String?; var material: String }
        var order: [Key] = []
        var fills: [Key: Fill] = [:]
        var pivots: [String: SIMD3<Float>] = [:]
        var clamped = 0
        func target(_ m: MeshData, _ t: Int, glow: Bool) -> (part: String?, material: String, scale: Float, shade: [SIMD3<Float>]?) {
            let i0 = Int(m.indices[3 * t])
            let k = kind(m.uvs[i0])
            var part: String? = nil
            if k == 4 || k == 5 { part = "flag" }
            if k == 3 {
                var x: Float = 0
                for j in 0..<3 { x += m.positions[Int(m.indices[3 * t + j])].x }
                part = x < 0 ? "arm-left" : "arm-right"
            }
            if let (slot, _, corners) = tinted[glow ? 1 : 0][t] { return (part, slot, 1, corners) }
            if glow {
                var top: Float = 0
                for j in 0..<3 { let c = m.colors[Int(m.indices[3 * t + j])]; top = max(top, c.x, c.y, c.z) }
                var k: Float = top <= 1.0001 ? 1 : (top * 10).rounded(.up) / 10
                if k > 4 { k = 4; clamped += 1 }
                return (part, glowName(k), k, nil)
            }
            return (part, "plain", 1, nil)
        }
        // Each uv-found part turns about where its weight is least: the shoulder, the flag's pole.
        for (m, glow) in [(e.solid, false), (e.glow, true)] {
            var sums: [String: (sum: SIMD3<Float>, n: Float, w: Float)] = [:]
            var counted = Set<Int>()
            for t in 0..<(m.indices.count / 3) {
                guard let part = target(m, t, glow: glow).part else { continue }
                for j in 0..<3 {
                    let i = Int(m.indices[3 * t + j])
                    guard counted.insert(i).inserted else { continue }
                    let w = m.uvs[i].y - Float(kind(m.uvs[i]))
                    let cur = sums[part] ?? (.zero, 0, .greatestFiniteMagnitude)
                    if w < cur.w - 1e-4 { sums[part] = (m.positions[i], 1, w) } else if abs(w - cur.w) <= 1e-4 { sums[part] = (cur.sum + m.positions[i], cur.n + 1, cur.w) }
                }
            }
            for (name, s) in sums where pivots[name] == nil { pivots[name] = s.sum / s.n }
        }
        for (m, glow) in [(e.solid, false), (e.glow, true)] {
            for t in 0..<(m.indices.count / 3) {
                let to = target(m, t, glow: glow)
                let key = Key(part: to.part, material: to.material)
                if fills[key] == nil { fills[key] = Fill(mesh: OBJModel.Mesh(material: to.material)); order.append(key) }
                let pivot = to.part.flatMap { pivots[$0] } ?? .zero
                for j in 0..<3 {
                    let i = Int(m.indices[3 * t + j])
                    let source = glow ? -1 - i : i
                    if let n = fills[key]!.copies[source] { fills[key]!.mesh.indices.append(n); continue }
                    let n = UInt32(fills[key]!.mesh.positions.count)
                    fills[key]!.copies[source] = n
                    fills[key]!.mesh.positions.append(m.positions[i] - pivot)
                    let c = m.colors[i]
                    var colour = to.shade?[j] ?? SIMD3(c.x, c.y, c.z) / to.scale
                    if simd_reduce_max(colour) > 1.001 { clamped += 1 }
                    colour = simd_clamp(colour, .zero, .one)
                    fills[key]!.mesh.colors.append(colour)
                    fills[key]!.mesh.indices.append(n)
                }
            }
        }
        if clamped > 0 { out.notes.append("\(clamped) colours brighter than glow 4 or a lit 1, clamped") }
        // The named parts the builders made, each with its glows.
        var named: [(String, SIMD3<Float>, [OBJModel.Mesh])] = []
        for p in e.parts {
            let f = p.mesh.flattened
            var meshes: [String: Fill] = [:], names: [String] = []
            for (m, glow) in [(f.solid, false), (f.glow, true)] {
                for t in 0..<(m.indices.count / 3) {
                    var top: Float = 0
                    for j in 0..<3 { let c = m.colors[Int(m.indices[3 * t + j])]; top = max(top, c.x, c.y, c.z) }
                    let k: Float = !glow || top <= 1.0001 ? 1 : min((top * 10).rounded(.up) / 10, 4)
                    let name = glow ? glowName(k) : "plain"
                    if meshes[name] == nil { meshes[name] = Fill(mesh: OBJModel.Mesh(material: name)); names.append(name) }
                    for j in 0..<3 {
                        let i = Int(m.indices[3 * t + j])
                        let source = glow ? -1 - i : i
                        if let n = meshes[name]!.copies[source] { meshes[name]!.mesh.indices.append(n); continue }
                        let n = UInt32(meshes[name]!.mesh.positions.count)
                        meshes[name]!.copies[source] = n
                        let c = m.colors[i]
                        meshes[name]!.mesh.indices.append(n)
                        meshes[name]!.mesh.positions.append(m.positions[i])
                        meshes[name]!.mesh.colors.append(simd_clamp(SIMD3(c.x, c.y, c.z) / k, .zero, .one))
                    }
                }
            }
            named.append((p.name, p.pivot, names.compactMap { meshes[$0]?.mesh }))
        }
        // The body first (unnamed), then the parts in the order met.
        var parts: [OBJModel.Part] = [OBJModel.Part(name: nil)]
        for key in order {
            guard let fill = fills[key] else { continue }
            if key.part == nil {
                parts[0].meshes.append(fill.mesh)
            } else if let i = parts.firstIndex(where: { $0.name == key.part }) {
                parts[i].meshes.append(fill.mesh)
            } else {
                parts.append(OBJModel.Part(name: key.part, pivot: key.part.flatMap { pivots[$0] } ?? .zero, meshes: [fill.mesh]))
            }
        }
        for (name, pivot, meshes) in named { parts.append(OBJModel.Part(name: name, pivot: pivot, meshes: meshes)) }
        out.model.parts = parts.filter { !$0.meshes.isEmpty }
        if out.model.materials.contains("plain") { out.materials["plain"] = ModelMaterials.Material() }
        for m in out.model.materials where m.hasPrefix("glow") {
            let k = m == "glow" ? 1 : Float(m.dropFirst(5)) ?? 1
            out.materials[m] = ModelMaterials.Material(glow: k)
        }
        return out
    }

    /// A landmark as the world draws it (its kit: `Landmarks.Kit`), as OBJ, every face in the material its look needs
    /// (`ModelMaterials.Look`), so the file draws exactly as the code did:
    /// - lit faces `plain`; glowing ones `glow`/`glow-<k>` (the strength over 1);
    /// - windows `windows`, with the window texture's coordinates; still water `water`; falling water `falls`;
    /// - halos `halo`/`halo-<k>`: the four corners at the glow's middle, `vt` the corner and the size (hundreds of metres);
    /// - what moves in the wind by its kind: `sway` (the phase in u, the weight in the third number), `leaves` (as
    ///   `flagged` writes them), `flutter` (flags: the phase in u, the weight in the third number);
    /// - the parts (a wheel's `rotor`, sails) lit and glowing, about their pivots.
    /// Each mesh keeps its normals where the code gave it some. Lit colours over 1 are noted and held at 1.
    static func kit(_ k: Landmarks.Kit, falls: MeshData = MeshData(), parts: [ExportPart] = []) -> Result {
        var out = Result()
        var meshes: [OBJModel.Mesh] = [], clamped = 0, odd = 0
        func glowName(_ top: Float, halo: Bool) -> (String, Float) {
            let k: Float = top <= 1.0001 ? 1 : min((top * 10).rounded(.up) / 10, 4)
            let base = halo ? "halo" : "glow"
            return (k <= 1 ? base : base + "-" + OBJWriter.fixed(k, 1), k)
        }
        /// Faces of `m` into meshes by material: `pick` names each face's material and how its corners are written.
        func split(_ m: MeshData, _ pick: (Int) -> (String, Float), uv: (SIMD2<Float>, Float) -> (SIMD2<Float>, Float)?) {
            guard !m.isEmpty else { return }
            let normals = m.normals.count == m.positions.count
            var fills: [String: Fill] = [:], order: [String] = []
            for t in 0..<(m.indices.count / 3) {
                let (name, scale) = pick(t)
                if fills[name] == nil {
                    var mesh = OBJModel.Mesh(material: name)
                    mesh.normalsFromFile = normals
                    fills[name] = Fill(mesh: mesh)
                    order.append(name)
                }
                for j in 0..<3 {
                    let i = Int(m.indices[3 * t + j])
                    if let n = fills[name]!.copies[i] { fills[name]!.mesh.indices.append(n); continue }
                    let n = UInt32(fills[name]!.mesh.positions.count)
                    fills[name]!.copies[i] = n
                    fills[name]!.mesh.positions.append(m.positions[i])
                    let c = SIMD3(m.colors[i].x, m.colors[i].y, m.colors[i].z) / scale
                    if simd_reduce_max(c) > 1.001 { clamped += 1 }
                    fills[name]!.mesh.colors.append(simd_clamp(c, .zero, .one))
                    if let (t, w) = uv(m.uvs[i], m.colors[i].w) {
                        fills[name]!.mesh.uvs.append(t)
                        fills[name]!.mesh.sway.append(w)
                    }
                    if normals { fills[name]!.mesh.normals.append(m.normals[i]) }
                    fills[name]!.mesh.indices.append(n)
                }
            }
            for name in order {
                guard var mesh = fills[name]?.mesh else { continue }
                // Texture coordinates only where the look reads them; a third number only where it means something.
                if mesh.uvs.count != mesh.positions.count { mesh.uvs = []; mesh.sway = [] }
                if !["sway", "leaves", "flutter"].contains(name) && !name.hasPrefix("halo") { mesh.sway = [] }
                if name == "light" { mesh.sway = [] }
                meshes.append(mesh)
            }
        }
        func top(_ m: MeshData, _ t: Int) -> Float {
            var v: Float = 0
            for j in 0..<3 { let c = m.colors[Int(m.indices[3 * t + j])]; v = max(v, c.x, c.y, c.z) }
            return v
        }
        split(k.props, { _ in ("plain", 1) }, uv: { _, _ in nil })
        split(k.windows, { _ in ("windows", 1) }, uv: { t, _ in (t, 0) })
        split(k.glow, { t in glowName(top(k.glow, t), halo: false) }, uv: { _, _ in nil })
        split(k.halos, { t in glowName(top(k.halos, t), halo: true) }, uv: { t, a in (t, a / 10) })
        split(k.animated, { t in
            let uv = k.animated.uvs[Int(k.animated.indices[3 * t])]
            switch kind(uv) {
            case 1: return ("sway", 1)
            case 6: return ("leaves", 1)
            case 4, 5: return ("flutter", 1)
            default: odd += 1; return ("plain", 1)
            }
        }, uv: { uv, _ in
            switch kind(uv) {
            case 1: return (SIMD2(uv.x, 0), min(max((uv.y - 1) / 0.98, 0), 1))
            case 6:
                let packed = (uv.y - 6) * 16
                let level = (packed + 1e-4).rounded(.down)
                return (SIMD2(uv.x / 0.99, (packed - level) / 0.98), level / 15)
            case 4, 5: return (SIMD2(uv.x, 0), uv.y - Float(kind(uv)))
            default: return (.zero, 0)
            }
        })
        split(k.water, { _ in ("water", 1) }, uv: { _, _ in nil })
        split(falls, { _ in ("falls", 1) }, uv: { _, _ in nil })
        if odd > 0 { out.notes.append("\(odd) moving faces of an unknown kind, written plain") }
        var model = OBJModel()
        model.parts = [OBJModel.Part(name: nil, meshes: meshes)]
        // The parts, lit and glowing.
        for p in parts {
            meshes = []
            let f = p.mesh.flattened
            split(f.solid, { _ in ("plain", 1) }, uv: { _, _ in nil })
            split(f.glow, { t in glowName(top(f.glow, t), halo: false) }, uv: { _, _ in nil })
            split(p.mesh.light, { _ in ("light", 1) }, uv: { t, _ in (t, 0) })
            model.parts.append(OBJModel.Part(name: p.name, pivot: p.pivot, meshes: meshes))
        }
        model.parts.removeAll { $0.meshes.isEmpty }
        // In OBJ a material carries on past an `o`: only the first part's first mesh may go unnamed, and none do here.
        out.model = model
        if clamped > 0 { out.notes.append("\(clamped) colours over 1, held at 1") }
        for m in model.materials {
            if m.hasPrefix("glow") || m.hasPrefix("halo") {
                let strength = m.contains("-") ? Float(m.split(separator: "-").last!) ?? 1 : 1
                out.materials[m] = ModelMaterials.Material(glow: m.hasPrefix("halo") && strength <= 1 ? 0 : strength)
            } else {
                out.materials[m] = ModelMaterials.Material(doubleSided: ["leaves", "flutter", "falls", "light"].contains(m))
            }
        }
        return out
    }

    /// A mesh the world draws with its shaders' flags in its texture coordinates (the trees, plants and rocks:
    /// `PropKit`), as OBJ: its faces by kind into `plain` (still), `sway` (kind 1: each corner's weight its `vt`'s
    /// third number) and `leaves` (kind 6, the leaf cards: the leaf texture's u and v, and the card's weight), in the
    /// order met, keeping its normals where it has them. Colours over 1 are noted and clamped.
    static func flagged(_ m: MeshData, id: String) -> Result {
        var out = Result()
        var fills: [String: Fill] = [:], order: [String] = []
        let normals = m.normals.count == m.positions.count
        var clamped = 0
        for t in 0..<(m.indices.count / 3) {
            // A face with a corner that beats (a gull's wing from its body out) beats; its still corners at weight 0.
            let kinds = (0..<3).map { kind(m.uvs[Int(m.indices[3 * t + $0])]) }
            let k = kinds.contains(4) ? 4 : kinds[0]
            let name = k == 6 ? "leaves" : (k == 1 ? "sway" : (k == 4 ? "flutter" : "plain"))
            if k != 0 && k != 1 && k != 4 && k != 6 { out.notes.append("a face of kind \(k), written plain") }
            if fills[name] == nil {
                var mesh = OBJModel.Mesh(material: name)
                mesh.normalsFromFile = normals
                fills[name] = Fill(mesh: mesh)
                order.append(name)
            }
            for j in 0..<3 {
                let i = Int(m.indices[3 * t + j])
                if let n = fills[name]!.copies[i] { fills[name]!.mesh.indices.append(n); continue }
                let n = UInt32(fills[name]!.mesh.positions.count)
                fills[name]!.copies[i] = n
                fills[name]!.mesh.positions.append(m.positions[i])
                let c = SIMD3(m.colors[i].x, m.colors[i].y, m.colors[i].z)
                if simd_reduce_max(c) > 1.001 { clamped += 1 }
                fills[name]!.mesh.colors.append(simd_clamp(c, .zero, .one))
                let uv = m.uvs[i]
                switch name {
                case "sway":
                    fills[name]!.mesh.uvs.append(.zero)
                    fills[name]!.mesh.sway.append(min(max((uv.y - 1) / 0.98, 0), 1))
                case "flutter":
                    // y = 4 + the weight, x the phase (a still corner: weight 0).
                    fills[name]!.mesh.uvs.append(SIMD2(uv.x, 0))
                    fills[name]!.mesh.sway.append(kind(uv) == 4 ? uv.y - 4 : 0)
                case "leaves":
                    // y = 6 + (level + v · 0.98) / 16, x = u · 0.99 (ModelLibrary.flags undoes it).
                    let packed = (uv.y - 6) * 16
                    let level = (packed + 1e-4).rounded(.down)
                    fills[name]!.mesh.uvs.append(SIMD2(uv.x / 0.99, (packed - level) / 0.98))
                    fills[name]!.mesh.sway.append(level / 15)
                default: break
                }
                if normals { fills[name]!.mesh.normals.append(m.normals[i]) }
                fills[name]!.mesh.indices.append(n)
            }
        }
        if clamped > 0 { out.notes.append("\(clamped) colours over 1, clamped") }
        var part = OBJModel.Part(name: nil)
        for name in order {
            guard var mesh = fills[name]?.mesh else { continue }
            if name == "plain" { mesh.uvs = []; mesh.sway = [] }
            part.meshes.append(mesh)
        }
        out.model.parts = [part]
        for name in order { out.materials[name] = name == "leaves" || name == "flutter" ? ModelMaterials.Material(doubleSided: true) : ModelMaterials.Material() }
        return out
    }
}

// MARK: - A Blender-made model (USDZ) as OBJ

enum USDZToOBJ {
    /// The people's materials as the crowd's tints (`RouteDressing.outfitSlots`): their clothes and skin are set per
    /// spectator from outfits.json.
    static let people: Set<String> = ["man", "woman", "child"]

    /// The rider's kit as the rider's tints (RiderModel's paints): the jersey, its trim, shorts and gloves, socks,
    /// shoes and helmet from the kit; the frame from the bike.
    static let riderSlots: [String: String] = [
        "jersey": "kit", "jersey_trim": "accent", "sock_stripe": "kit-stripe", "accent": "kit-bike", "helmet": "kit-helmet", "helmet_stripe": "accent",
        "shorts": "kit-shorts", "shorts_side": "kit-side", "hem": "kit-hem", "glove": "kit-gloves", "socks": "kit-socks", "shoes": "kit-shoes", "frame": "paint",
        "paint_top": "kit-bike", "paint_fork": "kit-bike", "paint_lug": "accent", "paint_head": "paint", "paint_stay": "paint",
        "paint_down": "paint", "paint_band": "paint",
    ]

    /// A rider's parts by the meshes' names: `thigh_L` → `thigh-left`.
    static func partName(_ s: String) -> String {
        var n = s
        if n.hasSuffix("_L") { n = String(n.dropLast(2)) + "-left" }
        if n.hasSuffix("_R") { n = String(n.dropLast(2)) + "-right" }
        return n.replacingOccurrences(of: "_", with: "-").lowercased()
    }

    struct Result {
        var model = OBJModel()
        var materials: [String: ModelMaterials.Material] = [:]
    }

    /// The rider's other frames of bike (`BikeFrame`): the ride reads them from its USDZ, and its OBJ, a rider placed as a
    /// model, has only the aero one.
    static func spare(_ mesh: String) -> Bool { mesh.hasPrefix("frame_") && mesh != "frame_aero" }

    /// Reads a model as the app does (ModelAsset: z-up turned to y-up, each material's colour) and writes it as OBJ,
    /// every position exactly: riders in their parts; the people with their arms as `arm-left` and `arm-right`
    /// turning at the shoulder as the crowd turns them; materials renamed to the tints where the game sets them.
    static func convert(_ url: URL, id: String) -> Result? {
        let base = id.components(separatedBy: "-mid").first!.components(separatedBy: "-far").first!.components(separatedBy: "-distant").first!
        let rider = base.hasPrefix("rider")
        let person = people.contains(base)
        let asset = MDLAsset(url: url)
        let zUp = asset.upAxis.z > 0.5
        struct Key: Hashable { var part: String?; var material: String }
        var order: [Key] = []
        var meshes: [Key: OBJModel.Mesh] = [:]
        var out = Result()
        for case let mesh as MDLMesh in asset.childObjects(of: MDLMesh.self) where !spare(mesh.name) {
            guard let pos = mesh.vertexAttributeData(forAttributeNamed: MDLVertexAttributePosition, as: .float3) else { continue }
            let t = MDLTransform.globalTransform(with: mesh, atTime: 0)
            let points = (0..<mesh.vertexCount).map { i -> SIMD3<Float> in
                let f = pos.dataStart.advanced(by: i * pos.stride).assumingMemoryBound(to: Float.self)
                let p = t * SIMD4(f[0], f[1], f[2], 1)
                return zUp ? SIMD3(p.x, p.z, -p.y) : SIMD3(p.x, p.y, p.z)
            }
            let partName = rider ? partName(mesh.name.isEmpty ? mesh.parent?.name ?? "part" : mesh.name) : nil
            for case let sub as MDLSubmesh in mesh.submeshes ?? [] where sub.geometryType == .triangles {
                let lit = colour(sub.material, .emission)
                let glows = simd_reduce_max(lit) > 0.001
                let c = glows ? lit : colour(sub.material, .baseColor)
                var name = sub.material?.name ?? mesh.name
                if rider, partName?.hasPrefix("shoe") == true, name == "skin" { name = "shoes" }
                if person, let slot = RouteDressing.outfitSlots[name] { name = slot }
                if rider, let slot = riderSlots[name] { name = slot }
                name = name.replacingOccurrences(of: " ", with: "_")
                // The material: its colour, and what glows at its strength over 1.
                let k = glows ? max(simd_reduce_max(c), 1) : 1
                let m = ModelMaterials.Material(hex: OBJWriter.hex(c / k), glow: glows ? k : 0)
                if let had = out.materials[name], had != m { name += "-\(out.materials.count)" }
                out.materials[name] = m
                let key = Key(part: partName, material: name)
                if meshes[key] == nil { meshes[key] = OBJModel.Mesh(material: name); order.append(key) }
                let buffer = sub.indexBuffer(asIndexType: .uInt32)
                let raw = buffer.map().bytes.assumingMemoryBound(to: UInt32.self)
                var copies: [UInt32: UInt32] = [:]
                var list: [UInt32] = []
                for k in 0..<sub.indexCount {
                    let i = raw[k]
                    guard Int(i) < points.count else { continue }
                    if let j = copies[i] { list.append(j); continue }
                    let j = UInt32(meshes[key]!.positions.count)
                    meshes[key]!.positions.append(points[Int(i)])
                    copies[i] = j
                    list.append(j)
                }
                list.removeLast(list.count % 3)
                meshes[key]!.indices += list
            }
        }
        var parts: [OBJModel.Part] = []
        for key in order {
            guard let m = meshes[key], !m.indices.isEmpty else { continue }
            if let i = parts.firstIndex(where: { $0.name == key.part }) { parts[i].meshes.append(m) } else { parts.append(OBJModel.Part(name: key.part, meshes: [m])) }
        }
        if person { parts = splitArms(parts) }
        out.model.parts = parts
        return out.model.triangles > 0 ? out : nil
    }

    /// The arms' materials out of the body into `arm-left` (x < 0) and `arm-right`, each about its shoulder (the
    /// middle of the top of that side's arm), as `RouteDressing.crowdPose` found them.
    static func splitArms(_ parts: [OBJModel.Part]) -> [OBJModel.Part] {
        guard var body = parts.first else { return parts }
        let arms = Set(RouteDressing.armSlots)
        func side(_ p: SIMD3<Float>) -> Int { p.x < 0 ? 0 : 1 }
        var top: [Float] = [-.infinity, -.infinity]
        for m in body.meshes where arms.contains(m.material) { for p in m.positions { top[side(p)] = max(top[side(p)], p.y) } }
        var pivot: [SIMD3<Float>] = [.zero, .zero], count: [Float] = [0, 0]
        for m in body.meshes where arms.contains(m.material) {
            for p in m.positions where p.y > top[side(p)] - 0.05 { pivot[side(p)] += p; count[side(p)] += 1 }
        }
        for i in 0..<2 { pivot[i] /= max(count[i], 1) }
        var sides = [OBJModel.Part(name: "arm-left", pivot: pivot[0]), OBJModel.Part(name: "arm-right", pivot: pivot[1])]
        var rest: [OBJModel.Mesh] = []
        for m in body.meshes {
            guard arms.contains(m.material) else { rest.append(m); continue }
            for s in 0..<2 {
                var out = OBJModel.Mesh(material: m.material)
                var copies: [UInt32: UInt32] = [:]
                for t in stride(from: 0, to: m.indices.count, by: 3) {
                    let tri = (0..<3).map { m.indices[t + $0] }
                    guard side(m.positions[Int(tri[0])]) == s else { continue }
                    for i in tri {
                        if let j = copies[i] { out.indices.append(j); continue }
                        let j = UInt32(out.positions.count)
                        copies[i] = j
                        out.positions.append(m.positions[Int(i)] - pivot[s])
                        out.indices.append(j)
                    }
                }
                if !out.indices.isEmpty { sides[s].meshes.append(out) }
            }
        }
        body.meshes = rest
        return [body] + sides + parts.dropFirst()
    }

    private static func colour(_ material: MDLMaterial?, _ semantic: MDLMaterialSemantic) -> SIMD3<Float> {
        guard let p = material?.property(with: semantic) else { return .zero }
        switch p.type {
        case .float3, .color: return p.float3Value
        case .float4: return SIMD3(p.float4Value.x, p.float4Value.y, p.float4Value.z)
        case .float: return SIMD3(repeating: p.floatValue)
        default: return .zero
        }
    }

    /// The Blender-made models, by file, and where each goes.
    static func home(_ id: String) -> (home: ModelHome, reason: String) {
        let base = id.components(separatedBy: "-far").first!.components(separatedBy: "-mid").first!.components(separatedBy: "-distant").first!
        switch base {
        case "rider-mars", "rider-neon": return (.velora, "Velora's Mars and Neon Quarter riders")
        case "starship": return (.velora, "Velora's starship")
        case "black-cab", "routemaster": return (.london, "London's traffic")
        case "river-bus": return (.london, "the Thames's river bus")
        case "rider": return (.base, "every map's rider")
        case "man", "woman", "child": return (.base, "the crowds' people, on every map")
        case "dog": return (.base, "beside the crowds, on every map")
        case "velora-car": return (.velora, "the island's own car")
        case "tractor": return (.base, "an everyday vehicle (everyday vehicles are base)")
        case "yacht", "barge": return (.base, "a generic boat (boats are base)")
        default: return (.base, "generic")
        }
    }

    /// A Blender file's level suffix as the OBJ's: `-far` → `.far`, `-mid` → `.mid`, `-distant` → `.distant`.
    static func split(_ file: String) -> (model: String, level: String) {
        for (suffix, level) in [("-distant", ".distant"), ("-far", ".far"), ("-mid", ".mid"), ("-hi", ".hi")] where file.hasSuffix(suffix) {
            return (String(file.dropLast(suffix.count)), level)
        }
        return (file, "")
    }
}

// MARK: - The folders

/// Writes models into their folders under Content, and each folder's materials.json at the end: a material
/// the folder's models share by name, with `model/name` for a model whose own differs from the first one met.
final class OBJFolders {
    let resources: URL
    private var materials: [ModelHome: [String: ModelMaterials.Material]] = [:]
    /// What each folder's materials.json held before this run, for the models kept as they are.
    private var before: [ModelHome: ModelMaterials] = [:]
    /// Each folder's files when this run began (the base's in its folders by kind, `ModelFolder`): a model is written
    /// back where it was.
    private var trees: [ModelHome: ModelFolder] = [:]
    private(set) var written: [(home: ModelHome, file: String, bytes: Int, triangles: Int)] = []

    /// The base's folder for a new model of a category (one that's there already stays where it is).
    static func kind(_ c: ModelExportList.Category) -> String {
        switch c {
        case .riders, .people, .animals, .vehicles, .boats, .buildings: c.rawValue
        case .monuments, .bridges: "buildings"
        case .trees: "trees-and-plants"
        case .props: "street"
        }
    }

    /// Models made as files (changed by hand, or in a 3D tool), not from code: they're kept as they are, with their
    /// materials.
    static let kept: [ModelHome: Set<String>] = [.base: [
        "crowd-flag", "spectator",
        // The gull (the flocks are data, Base/flocks.json), and what moves on the island.
        "gull", "ferry", "yacht-sailing", "airship", "balloon-1", "balloon-2", "balloon-3", "balloon-4", "balloon-5",
        // The ground's trees, plants and rocks (PropKit) and the animals.
        "pine", "pine-snow", "broadleaf-tree", "autumn-tree", "birch", "palm", "cactus", "rock", "boulder", "bush", "dead-tree",
        "hay-bale", "reeds", "snow-rock", "mars-rock", "mars-boulder", "cypress", "olive", "fir", "willow", "poplar", "fern", "deer",
        "sheep", "sheep-black", "sheep-grazing", "sheep-black-grazing", "cow-friesian", "cow-friesian-grazing",
        "cow-chestnut-and-white", "cow-chestnut-and-white-grazing", "cow-jersey", "cow-jersey-grazing", "cow-black",
        "cow-black-grazing", "ibex", "marmot", "marmot-upright", "hen", "heron",
        // Adapted from open models (Tools/models/adapted.json), placed by the roadside and the villages.
        "pickup", "pickup-rusty", "tractor", "beach-hut", "country-church", "country-windmill", "rowing-boat",
        "rowing-boat-upturned", "dinghy", "fishing-boat", "motel", "wind-turbine", "dog",
        // The spacesuit crowd.
        "spectator-mars-1", "spectator-mars-2", "spectator-mars-3", "spectator-mars-4", "spectator-mars-5", "spectator-mars-6",
        // The roadside's country props (CountryProps).
        "mars-rover", "mars-rover-small", "light-cycle-cyan", "light-cycle-magenta", "light-cycle-orange", "cairn", "beach-boat",
        "forest-cabin", "forest-cabin-right", "watchtower", "watchtower-right", "fallen-trunk", "beehive", "vine-post", "round-bale",
        "sea-rock", "boat-on-trailer",
        // Vehicles and boats of Tools/models/gen.
        "yacht", "barge",
        // The roads' furniture (Base/furniture.json).
        "street-lamp-city", "street-lamp-village", "street-lamp-coast", "bunting", "warning-sign", "arch-roll-out", "arch-race-start",
        "arch-finish", "arch-flamme-rouge", "arch-king-of-the-hill", "arch-sprint", "arch-line", "arch-effort",
        // What lines the course (Tools/models/gen/street_race_course.py).
        "crowd-barrier", "sponsor-board", "distance-marker", "distance-pylon", "bend-board-left", "bend-board-right", "lamp-banner", "road-stripes", "road-flash",
        "figure-0", "figure-1", "figure-2", "figure-3", "figure-4", "figure-5", "figure-6", "figure-7", "figure-8", "figure-9", "figure-km", "figure-mi", "figure-percent", "climb-board", "fork-marker", "post-rail-fence", "solar-table",
        "telegraph-pole",
        "boost-gate", "sprint-line", "fork-gantry",
        // The roadside's posts and lights, and what stands on Mars and in the grid country.
        "log-pile", "snow-pole", "neon-post", "neon-post-cyan", "neon-pyramid", "marker-light", "marker-light-amber",
        "mars-habitat", "mars-habitat-right", "dish-mast",
    ], .london: [
        "traffic-signal", "traffic-signal-red", "belisha-beacon",
        // London's traffic drawn in code, and the first bus and cab.
        "routemaster", "black-cab", "river-bus",
        // London's landmarks and the Thames's boats.
        "admiralty-arch", "albert-memorial", "battersea-power-station", "big-ben-elizabeth-tower", "bt-tower", "the-cenotaph",
        "london-central-mosque-dome-and-minaret", "county-hall", "eros-shaftesbury-memorial-fountain", "the-gherkin-30-st-mary-axe",
        "hms-belfast", "horse-guards-clock-tower", "london-eye", "marble-arch", "the-monument", "peace-pagoda", "royal-albert-hall",
        "royal-courts-of-justice", "the-shard", "somerset-house", "st-paul-s-cathedral", "tower-of-london", "us-embassy",
        "victoria-memorial", "the-walkie-talkie-20-fenchurch-street", "wellington-arch", "thames-tour-boat", "thames-river-bus-coded",
        "thames-barge-and-tug",
    ], .velora: [
        // Velora's landmarks and the cable car's cabin.
        "arco-rosso", "rocca-di-trefoglio", "cappella-del-colle", "molo-nuovo", "capo-bianco-light", "osservatorio-geant", "pulse-tower",
        "fuego-array", "cascata-del-lago", "mulino-otto", "cable-car-cabin", "starship", "velora-car",
        // The viewpoint and the picnic spot (their boards name the island's places, viewpoints.json).
        "viewpoint", "picnic-spot",
    ]]

    init(resources: URL) throws {
        self.resources = resources
        // Start clean: only what this run writes stays, and the models kept as files.
        for home in ModelHome.allCases {
            guard let f = home.folder else { continue }
            let dir = resources.appendingPathComponent(f.models)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            before[home] = (try? Data(contentsOf: resources.appendingPathComponent(f.materials))).flatMap { try? ModelMaterials.read($0) }
            trees[home] = ModelFolder(dir)
            let keep = kept(home)
            for (name, url) in trees[home]!.files where name.hasSuffix(".obj") {
                let model = String(name.dropLast(4))
                if keep.contains(model) || keep.contains(model.replacingOccurrences(of: ".far", with: "")) { continue }
                if keep.contains(USDZToOBJ.split(model.replacingOccurrences(of: ".", with: "-")).model) { continue }
                try? FileManager.default.removeItem(at: url)
            }
        }
    }

    /// The models kept as they are: those above, and every model a folder's landmark book (`landmarks.json`: its
    /// landmarks, fitted, table, placed and far models, its boats) and building kit (`city-kit.json`: its parts) name:
    /// baked where they stand, or the city's parts.
    func kept(_ home: ModelHome) -> Set<String> {
        var out = Self.kept[home] ?? []
        guard let f = home.folder else { return out }
        let dir = resources.appendingPathComponent(f.models).deletingLastPathComponent()
        var named: [String] = []
        if let data = try? Data(contentsOf: dir.appendingPathComponent("landmarks.json")), let book = try? LandmarkBook.read(data) {
            for lm in book.landmarks.values {
                named += [lm.model, lm.table].compactMap { $0 }
                named += lm.fitted.values.flatMap { $0 }
            }
            for p in book.placed { named += [p.model] + (p.far.map { [$0] } ?? []) }
            named += book.boats
        }
        if let data = try? Data(contentsOf: dir.appendingPathComponent("city-kit.json")), let kit = try? CityKit.read(data) {
            named += kit.parts.values
        }
        for n in named where !n.contains(":") { out.insert(n) }
        // The models any map's books name from this library (Richmond Park's `london:` gates, the scenes' and roadside's
        // `base:` pieces), and those the folder's own books name (Velora's life.json, its launch's starship).
        out.formUnion(Self.named(resources, library: home.library, own: home == .base ? nil : dir))
        // The villages' houses, furniture and boats, baked by VillageExport: kept as they are.
        for (name, url) in (trees[home] ?? ModelFolder(resources.appendingPathComponent(f.models))).files where name.hasSuffix(".obj") {
            guard let h = FileHandle(forReadingAtPath: url.path) else { continue }
            let head = String(decoding: h.readData(ofLength: 160), as: UTF8.self)
            try? h.close()
            if head.contains("Baked by BikarTests/VillageExport.swift") { out.insert(String(name.dropLast(4))) }
        }
        return out
    }

    /// Every model of `library` a map folder's books name (any JSON file at its top or in its scenes/) as
    /// `"library:name"`, and every model in `own` (a map's folder) that its own books name plainly (`"name"`).
    static func named(_ resources: URL, library: String, own: URL?) -> Set<String> {
        let fm = FileManager.default
        func texts(_ dir: URL) -> [String] {
            var urls = ((try? fm.contentsOfDirectory(atPath: dir.path)) ?? []).filter { $0.hasSuffix(".json") }.map { dir.appendingPathComponent($0) }
            let scenes = dir.appendingPathComponent("scenes")
            urls += ((try? fm.contentsOfDirectory(atPath: scenes.path)) ?? []).filter { $0.hasSuffix(".json") }.map { scenes.appendingPathComponent($0) }
            return urls.compactMap { try? String(contentsOf: $0, encoding: .utf8) }
        }
        var out = Set<String>()
        let maps = resources.appendingPathComponent("Maps")
        for map in (try? fm.contentsOfDirectory(atPath: maps.path)) ?? [] {
            for text in texts(maps.appendingPathComponent(map)) {
                var rest = Substring(text)
                while let r = rest.range(of: "\"" + library + ":") {
                    rest = rest[r.upperBound...]
                    guard let end = rest.firstIndex(of: "\"") else { break }
                    out.insert(String(rest[..<end]))
                }
            }
        }
        if let own {
            let models = ((try? fm.contentsOfDirectory(atPath: own.appendingPathComponent("models").path)) ?? []).filter { $0.hasSuffix(".obj") }
                .map { String($0.dropLast(4)) }.filter { !$0.contains(".") }
            let books = texts(own)
            for m in models where books.contains(where: { $0.contains("\"" + m + "\"") }) { out.insert(m) }
        }
        return out
    }

    /// Where a file goes: a map's flat in its models/; the base's beside its model's other files when this run began,
    /// or in the folder `kind` (`OBJFolders.kind`) for a model new to it.
    func url(_ home: ModelHome, _ file: String, kind: String = "") -> URL? {
        guard let f = home.folder else { return nil }
        let dir = resources.appendingPathComponent(f.models)
        guard home == .base else { return dir.appendingPathComponent(file) }
        return (trees[home] ?? ModelFolder(dir)).place(file, model: String(file.prefix { $0 != "." }), kind: kind)
    }

    func add(_ home: ModelHome, model: String, materials m: [String: ModelMaterials.Material]) {
        for (name, mat) in m {
            if let had = materials[home]?[name] {
                if had != mat { materials[home, default: [:]][model + "/" + name] = mat }
            } else {
                materials[home, default: [:]][name] = mat
            }
        }
    }

    func write(_ home: ModelHome, file: String, model: OBJModel, header: [String], precision: OBJWriter.Precision, kind: String) throws {
        guard let url = url(home, file, kind: kind) else { return }
        let text = OBJWriter.write(model, header: header, precision: precision)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
        written.append((home, file, text.utf8.count, model.triangles))
    }

    func finish() throws {
        for home in ModelHome.allCases {
            guard let f = home.folder else { continue }
            // A kept model's materials as they were: its own entries, and the folder's for any name it uses that this
            // run didn't write.
            for model in kept(home).sorted() {
                guard let old = before[home], let url = url(home, model + ".obj"), let data = try? Data(contentsOf: url),
                      let obj = try? OBJModel.read(data) else { continue }
                for name in obj.materials where !name.isEmpty {
                    let mine = model + "/" + name
                    let theirs = old.materials[mine] ?? old.materials[name]
                    guard let theirs else { continue }
                    if let shared = materials[home]?[name] {
                        if shared != theirs { materials[home, default: [:]][mine] = theirs }
                    } else {
                        materials[home, default: [:]][name] = theirs
                    }
                }
            }
            let file = ModelMaterials(materials: materials[home] ?? [:])
            try file.encoded().write(to: resources.appendingPathComponent(f.materials), options: .atomic)
            // What's written reads back.
            _ = try ModelMaterials.read(file.encoded())
        }
    }
}
