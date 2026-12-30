import Foundation
import Testing
import simd
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// The village houses as model files: each kind of house in a few sizes, for each family of roofs (`low`, `low-plain`,
/// `steep`, `steep-plain`, `mid`, `wide`: their pitch, eaves, shutters and window surrounds) and each roof form, baked
/// from the house builders (BikarTests/HouseBuilders.swift) into Content/Base/models/houses/<house>-<form>-<family>.obj
/// (`<house>-flat.obj` under a flat roof). Every face that takes a colour or a building material from the house's look
/// is in a `paint-…` or `build-…` material (AGENTS.md, "villages.json"), so one file is every house of its kind, size and
/// roof in any colour and stone.
///
/// **Both bakes are off:** the houses, furniture and squares' buildings are made by `Tools/models/gen` (houses.py,
/// street_race.py, landmarks_velora_villages.py…), and a bake would write over them. What's used here lists the houses'
/// files (`HouseBake.bakes`), which `HouseFileTests` checks.
private let villagesOut = ProcessInfo.processInfo.environment["BIKAR_VILLAGES"]

@MainActor enum HouseBake {
    struct Family {
        var name: String
        var shutters: Bool
        var surrounds: Bool
        var socle: Bool
        var pitch: Float
        var eaves: Float
        var forms: [HouseRoof]
    }

    /// The families of roofs, and the styles' looks they stand for (Maps/velora/villages.json's `roof`).
    static let families: [Family] = [
        Family(name: "low", shutters: true, surrounds: true, socle: true, pitch: 0.35, eaves: 0.4, forms: [.hip, .gable]),
        Family(name: "low-plain", shutters: true, surrounds: false, socle: false, pitch: 0.33, eaves: 0.3, forms: [.hip, .gable, .flat]),
        Family(name: "steep", shutters: false, surrounds: true, socle: false, pitch: 0.85, eaves: 0.35, forms: [.gable, .hip]),
        Family(name: "steep-plain", shutters: false, surrounds: false, socle: true, pitch: 0.9, eaves: 0.4, forms: [.gable]),
        Family(name: "mid", shutters: true, surrounds: false, socle: false, pitch: 0.575, eaves: 0.2, forms: [.gable]),
        Family(name: "wide", shutters: true, surrounds: false, socle: true, pitch: 0.525, eaves: 1.2, forms: [.gable]),
    ]

    typealias Build = (inout RouteDressing.Chunk, SIMD3<Float>, HouseLook, inout SeededRNG) -> Void

    struct House {
        var name: String
        /// Built `lift` above its lowest corner with its walls down to it (the village's houses on a slope): baked with
        /// 4.5 m of footings below the floor, the most a plot may fall.
        var lifted: Bool
        /// Built facing the road on its −x side (turned to face −z in the file); else facing −z already.
        var sideways: Bool
        var seed: UInt64
        var families: Set<String>
        /// The roof forms it's baked in (nil: its family's; one form for a house that builds its own roof).
        var forms: Set<HouseRoof>? = nil
        /// The probe's wall material, where the builder decides by it (a barn: timber or stone).
        var wall: BuildMat = .limewash
        var build: Build
    }

    static let lift: Float = 4.5
    static let low: Set<String> = ["low", "low-plain"]
    static let all: Set<String> = Set(families.map(\.name))
    typealias RD = RouteDressing

    static let houses: [House] = [
        House(name: "townhouse-2", lifted: true, sideways: true, seed: 11, families: all.subtracting(["wide", "steep-plain"])) { ch, b, l, r in
            RD.townhouse(&ch, base: b, yaw: 0, facing: 1, frontage: 7.2, depth: 8, storeys: 2, lift: lift, look: l, shop: nil, rng: &r) },
        House(name: "townhouse-3", lifted: true, sideways: true, seed: 12, families: ["low", "low-plain", "mid"]) { ch, b, l, r in
            RD.townhouse(&ch, base: b, yaw: 0, facing: 1, frontage: 7.8, depth: 9, storeys: 3, lift: lift, look: l, shop: nil, rng: &r) },
        House(name: "townhouse-2-shop", lifted: true, sideways: true, seed: 13, families: all.subtracting(["wide", "steep-plain"])) { ch, b, l, r in
            RD.townhouse(&ch, base: b, yaw: 0, facing: 1, frontage: 7.2, depth: 8, storeys: 2, lift: lift, look: l, shop: "SHOP", rng: &r) },
        House(name: "townhouse-3-shop", lifted: true, sideways: true, seed: 14, families: ["low", "low-plain", "mid"]) { ch, b, l, r in
            RD.townhouse(&ch, base: b, yaw: 0, facing: 1, frontage: 7.8, depth: 9, storeys: 3, lift: lift, look: l, shop: "SHOP", rng: &r) },
        House(name: "townhouse-3w", lifted: true, sideways: true, seed: 15, families: ["low"]) { ch, b, l, r in
            RD.townhouse(&ch, base: b, yaw: 0, facing: 1, frontage: 10, depth: 10.5, storeys: 3, lift: lift, look: l, shop: nil, rng: &r) },
        House(name: "townhouse-4w", lifted: true, sideways: true, seed: 16, families: ["low"]) { ch, b, l, r in
            RD.townhouse(&ch, base: b, yaw: 0, facing: 1, frontage: 10, depth: 10.5, storeys: 4, lift: lift, look: l, shop: nil, rng: &r) },
        House(name: "townhouse-3w-shop", lifted: true, sideways: true, seed: 17, families: ["low"]) { ch, b, l, r in
            RD.townhouse(&ch, base: b, yaw: 0, facing: 1, frontage: 10, depth: 10.5, storeys: 3, lift: lift, look: l, shop: "SHOP", rng: &r) },
        House(name: "villa", lifted: true, sideways: true, seed: 21, families: ["low", "low-plain", "mid"]) { ch, b, l, r in
            RD.villa(&ch, base: b, yaw: 0, facing: 1, frontage: 10.5, depth: 9.2, lift: lift, look: l, rng: &r) },
        House(name: "stone-cottage", lifted: true, sideways: true, seed: 22, families: ["low", "low-plain"]) { ch, b, l, r in
            RD.stoneCottage(&ch, base: b, yaw: 0, facing: 1, lift: lift, look: l, rng: &r) },
        House(name: "farmhouse", lifted: true, sideways: true, seed: 23, families: ["low", "low-plain"], wall: .ashlar) { ch, b, l, r in
            RD.farmhouse(&ch, base: b, yaw: 0, facing: 1, lift: lift, look: l, rng: &r) },
        House(name: "barn-timber", lifted: true, sideways: true, seed: 24, families: ["wide"], forms: [.gable], wall: .logs) { ch, b, l, r in
            RD.barn(&ch, base: b, yaw: 0, facing: 1, lift: lift, look: l, rng: &r) },
        House(name: "boat-shed", lifted: false, sideways: true, seed: 25, families: ["low", "low-plain", "mid"], forms: [.gable]) { ch, b, l, r in
            RD.boatShed(&ch, base: b, yaw: 0, facing: 1, look: l, rng: &r) },
        House(name: "cottage", lifted: false, sideways: false, seed: 31, families: all) { ch, b, l, r in
            RD.cottage(&ch, base: b, yaw: 0, look: l, rng: &r) },
        House(name: "cottage-b", lifted: false, sideways: false, seed: 34, families: all) { ch, b, l, r in
            RD.cottage(&ch, base: b, yaw: 0, look: l, rng: &r) },
        House(name: "chalet", lifted: false, sideways: false, seed: 32, families: ["wide"], forms: [.gable]) { ch, b, l, r in
            RD.chalet(&ch, base: b, yaw: 0, snowy: false, look: l, rng: &r) },
        House(name: "chalet-snow", lifted: false, sideways: false, seed: 33, families: ["wide"], forms: [.gable]) { ch, b, l, r in
            RD.chalet(&ch, base: b, yaw: 0, snowy: true, look: l, rng: &r) },
        House(name: "alpine-house", lifted: true, sideways: true, seed: 41, families: ["wide"], forms: [.gable]) { ch, b, l, r in
            RD.alpineHouse(&ch, base: b, yaw: 0, facing: 1, frontage: 10.5, depth: 10, lift: lift, look: l, shop: nil, rng: &r) },
        House(name: "alpine-house-2", lifted: true, sideways: true, seed: 42, families: ["wide"], forms: [.gable]) { ch, b, l, r in
            RD.alpineHouse(&ch, base: b, yaw: 0, facing: 1, frontage: 10.5, depth: 10, lift: lift, look: l, shop: nil, rng: &r) },
        House(name: "alpine-house-shop", lifted: true, sideways: true, seed: 43, families: ["wide"], forms: [.gable]) { ch, b, l, r in
            RD.alpineHouse(&ch, base: b, yaw: 0, facing: 1, frontage: 10.5, depth: 10, lift: lift, look: l, shop: "SHOP", rng: &r) },
        House(name: "timber-house", lifted: true, sideways: true, seed: 51, families: ["steep", "steep-plain"], forms: [.gable]) { ch, b, l, r in
            RD.timberHouse(&ch, base: b, yaw: 0, facing: 1, frontage: 7, depth: 7, lift: lift, look: l, shop: nil, rng: &r) },
        House(name: "timber-house-l", lifted: true, sideways: true, seed: 52, families: ["steep", "steep-plain"], forms: [.gable]) { ch, b, l, r in
            RD.timberHouse(&ch, base: b, yaw: 0, facing: 1, frontage: 8, depth: 8, lift: lift, look: l, shop: nil, rng: &r) },
        House(name: "timber-house-shop", lifted: true, sideways: true, seed: 53, families: ["steep", "steep-plain"], forms: [.gable]) { ch, b, l, r in
            RD.timberHouse(&ch, base: b, yaw: 0, facing: 1, frontage: 8, depth: 8, lift: lift, look: l, shop: "SHOP", rng: &r) },
        House(name: "cabin", lifted: false, sideways: true, seed: 54, families: ["steep", "steep-plain"], forms: [.gable]) { ch, b, l, r in
            RD.cabin(&ch, base: b, yaw: 0, facing: 1, look: l, rng: &r) },
        House(name: "adobe", lifted: true, sideways: true, seed: 61, families: ["low-plain"], forms: [.flat]) { ch, b, l, r in
            RD.adobe(&ch, base: b, yaw: 0, facing: 1, frontage: 10, depth: 9, lift: lift, look: l, rng: &r) },
        House(name: "adobe-2", lifted: true, sideways: true, seed: 62, families: ["low-plain"], forms: [.flat]) { ch, b, l, r in
            RD.adobe(&ch, base: b, yaw: 0, facing: 1, frontage: 10, depth: 9, lift: lift, look: l, rng: &r) },
        House(name: "adobe-s", lifted: true, sideways: true, seed: 63, families: ["low-plain"], forms: [.flat]) { ch, b, l, r in
            RD.adobe(&ch, base: b, yaw: 0, facing: 1, frontage: 8, depth: 8, lift: lift, look: l, rng: &r) },
    ]

    /// The probe's colours: each a hue no builder paints, so a face's colour says which of the look's it is and how
    /// much it's shaded (a face `k` times a marker is that colour, shaded `k`).
    static let markers: [(String, SIMD3<Float>)] = [
        ("wall", SIMD3(0.90, 0.20, 0.31)), ("roof", SIMD3(0.21, 0.88, 0.34)), ("flat", SIMD3(0.33, 0.23, 0.86)),
        ("socle", SIMD3(0.83, 0.79, 0.22)), ("shutter", SIMD3(0.24, 0.76, 0.81)), ("trim", SIMD3(0.79, 0.27, 0.77)),
        ("chimney", SIMD3(0.55, 0.41, 0.17)),
    ]

    /// The probe's building materials, each where nothing else is built of it: limewash walls (or the house's own),
    /// plain tiles, adobe flat roofs, a flint plinth, a weatherboard chimney.
    static func probe(_ f: Family, _ form: HouseRoof, wall: BuildMat) -> HouseLook {
        func m(_ n: String) -> SIMD3<Float> { markers.first { $0.0 == n }!.1 }
        return HouseLook(wall: m("wall"), wallMat: wall, roof: m("roof"), roofMat: .plainTile, flat: m("flat"), flatMat: .adobe,
                         socle: f.socle ? (m("socle"), .flint) : nil, shutter: f.shutters ? m("shutter") : nil, trim: m("trim"),
                         surrounds: f.surrounds, form: form, pitch: f.pitch, eaves: f.eaves, chimney: (m("chimney"), .weatherboard), odd: false,
                         seed: 0, family: f.name)
    }

    /// The building-material roles a probe's texture coordinates stand for (`HouseLook.build`).
    static func roles(_ wall: BuildMat) -> [String: (BuildMat, BuildMat)] {
        ["wr": (wall, .plainTile), "wf": (wall, .adobe), "rr": (.plainTile, .plainTile), "ss": (.flint, .flint), "cf": (.weatherboard, .adobe),
         "boards": (.battens, .plainTile), "stone": (.flint, .screed), "ws": (wall, .screed)]
    }

    /// The house built as the probe in its file's frame (front towards −z, origin on the ground at its middle).
    static func built(_ h: House, _ look: HouseLook) -> RouteDressing.Chunk {
        var ch = RouteDressing.Chunk()
        var rng = SeededRNG(seed: h.seed)
        h.build(&ch, SIMD3(0, h.lifted ? -lift : 0, 0), look, &rng)
        guard h.sideways else { return ch }
        let t: simd_float4x4 = .place(.zero, yaw: -.pi / 2)
        func turn(_ m: MeshData) -> MeshData { var o = MeshData(); o.append(m, t); return o }
        var out = ch
        out.props = turn(ch.props); out.glow = turn(ch.glow); out.windows = turn(ch.windows); out.animated = turn(ch.animated)
        out.halos = turn(ch.halos); out.pools = turn(ch.pools); out.boards = turn(ch.boards)
        return out
    }

    /// `c` as `k` times `base`, if it is.
    static func shade(_ c: SIMD3<Float>, of base: SIMD3<Float>) -> Float? {
        let r = c / base
        let s = (r.x + r.y + r.z) / 3
        guard (0.3...1.7).contains(s), simd_reduce_max(abs(r - s)) < 2e-3 * max(s, 1) else { return nil }
        return s
    }

    static func name(_ m: BuildMat) -> String { ModelMaterials.buildMaterials[m.rawValue] }

    /// Each lit face's material: `paint-<colour>[-<build>]` (and its shade), `build-<build>` or `build-<wall>-<roof>`
    /// (keeping its colour), or `plain`.
    static func material(_ c: SIMD3<Float>, _ uv: SIMD2<Float>, wall: BuildMat) -> (name: String, shade: Float?) {
        var build: String?
        if uv.y < -15.5 {
            let w = BuildMat(rawValue: Int(uv.x.rounded(.down))) ?? .render, r = BuildMat(rawValue: Int((-uv.y - 16.5).rounded())) ?? .render
            build = roles(wall).first { $0.value.0 == w && $0.value.1 == r }?.key ?? "\(name(w))-\(name(r))"
        }
        for (role, marker) in markers {
            guard let k = shade(c, of: marker) else { continue }
            let b = build ?? "none"
            return (HouseLook.defaultBuild[role] == b ? "paint-" + role : "paint-" + role + "-" + b, k)
        }
        if let build { return ("build-" + build, nil) }
        return ("plain", nil)
    }

    /// The house as a file, with its materials (defaults for what has no look).
    static func model(_ h: House, _ f: Family, _ form: HouseRoof) -> (model: OBJModel, materials: [String: ModelMaterials.Material], notes: [String]) {
        let ch = built(h, probe(f, form, wall: h.wall))
        // The same house with rendered walls: a face that turns to rubble is a barn's wall (`wrb`).
        let rendered = built(h, probe(f, form, wall: .render)).props
        let sameShape = rendered.indices == ch.props.indices
        // Everything but the lit faces as a landmark's kit is written.
        var kit = Landmarks.Kit()
        kit.windows = ch.windows; kit.glow = ch.glow; kit.halos = ch.halos; kit.animated = ch.animated
        var result = OBJExport.kit(kit)
        // The lit faces by what they take from the look.
        var meshes: [String: OBJModel.Mesh] = [:], order: [String] = []
        let m = ch.props
        for t in 0..<(m.indices.count / 3) {
            let ids = (0..<3).map { Int(m.indices[3 * t + $0]) }
            var c = SIMD3<Float>.zero
            for i in ids { c += SIMD3(m.colors[i].x, m.colors[i].y, m.colors[i].z) / 3 }
            var (mat, k) = material(c, m.uvs[ids[0]], wall: h.wall)
            if sameShape, mat.hasSuffix("-wr") || mat == "paint-wall" || mat == "paint-roof" || mat == "build-wr" {
                let uv = rendered.uvs[ids[0]]
                if uv.y < -15.5, Int(uv.x.rounded(.down)) == BuildMat.rubble.rawValue, h.wall != .rubble {
                    mat = mat.hasPrefix("build-") ? "build-wrb" : (mat == "paint-wall" || mat == "paint-roof" ? mat + "-wrb" : String(mat.dropLast(3)) + "-wrb")
                }
            }
            if meshes[mat] == nil { meshes[mat] = OBJModel.Mesh(material: mat); order.append(mat) }
            for i in ids {
                let n = UInt32(meshes[mat]!.positions.count)
                meshes[mat]!.positions.append(m.positions[i])
                let col = SIMD3(m.colors[i].x, m.colors[i].y, m.colors[i].z)
                meshes[mat]!.colors.append(simd_clamp(k.map { _ in SIMD3(repeating: shadeOf(col)) } ?? col, .zero, .one))
                meshes[mat]!.indices.append(n)
            }
        }
        if result.model.parts.isEmpty { result.model.parts = [OBJModel.Part(name: nil)] }
        result.model.parts[0].meshes = order.compactMap { meshes[$0] } + result.model.parts[0].meshes
        var mats = result.materials
        for name in order {
            if name.hasPrefix("paint-") {
                mats[name] = ModelMaterials.Material(hex: "#c8b8a0")
            } else if name.hasPrefix("build-") {
                let rest = String(name.dropFirst(6))
                if let (w, r) = roles(h.wall)[rest] {
                    mats[name] = ModelMaterials.Material(build: .init(wall: Self.name(w == h.wall ? .render : w), roof: Self.name(r)))
                } else if let dash = ModelMaterials.buildMaterials.first(where: { rest.hasPrefix($0 + "-") }) {
                    mats[name] = ModelMaterials.Material(build: .init(wall: dash, roof: String(rest.dropFirst(dash.count + 1))))
                } else {
                    mats[name] = ModelMaterials.Material()
                }
            } else {
                mats[name] = ModelMaterials.Material()
            }
        }
        return (result.model, mats, result.notes)

        func shadeOf(_ col: SIMD3<Float>) -> Float {
            for (_, marker) in markers { if let s = shade(col, of: marker) { return s } }
            return 1
        }
    }

    /// Every file to bake: each house in each of its families, in each roof form it's built with there.
    static var bakes: [(house: House, family: Family, form: HouseRoof, file: String)] {
        var out: [(House, Family, HouseRoof, String)] = []
        for h in houses {
            for f in families where h.families.contains(f.name) {
                for form in f.forms where h.forms?.contains(form) ?? true {
                    out.append((h, f, form, form == .flat ? "\(h.name)-flat" : "\(h.name)-\(form.rawValue)-\(f.name)"))
                }
            }
        }
        // A flat roof is the same in every family: once.
        var seen = Set<String>()
        return out.filter { seen.insert($0.3).inserted }.map { (house: $0.0, family: $0.1, form: $0.2, file: $0.3) }
    }

    static let header = "Baked by BikarTests/VillageExport.swift from the village house builders (BikarTests/HouseBuilders.swift)"
    /// Where the house files go, under Content: the base's folder of houses (its materials.json is Base's).
    static let folder = BaseFolder.models + "/houses"
}

@MainActor struct VillageExport {
    @Test(.disabled("The villages' models are made by Tools/models/gen now: this would write the old ones over them")) func bakeHouses() throws {
        let resources = URL(fileURLWithPath: villagesOut!, isDirectory: true)
        let matsURL = BaseFolder.book("materials.json", in: resources)
        let houses = resources.appendingPathComponent(HouseBake.folder)
        try FileManager.default.createDirectory(at: houses, withIntermediateDirectories: true)
        var book = try ModelMaterials.read(Data(contentsOf: matsURL))
        var bytes = 0, triangles = 0
        for b in HouseBake.bakes {
            let (model, mats, notes) = HouseBake.model(b.house, b.family, b.form)
            let text = OBJWriter.write(model, header: [HouseBake.header + ".", "\(b.house.name), \(b.family.name) roofs, \(b.form.rawValue)."])
            try text.write(to: houses.appendingPathComponent(b.file + ".obj"), atomically: true, encoding: .utf8)
            bytes += text.utf8.count
            triangles += model.triangles
            for (name, m) in mats {
                if let had = book.materials[name], had != m { book.materials[b.file + "/" + name] = m } else if book.materials[name] == nil { book.materials[name] = m }
            }
            for n in notes { print("[villages] \(b.file): \(n)") }
        }
        try book.encoded().write(to: matsURL)
        print("[villages] \(HouseBake.bakes.count) house files, \(triangles) triangles, \(bytes / 1024) KB")
    }
}

/// The villages' furniture, boats and street things as files, baked from their builders (BikarTests/HouseBuilders.swift)
/// with their halos, pools of light and lamps, and their colours that change from copy to copy as tints (`paint…`):
/// the same run as the houses (`TEST_RUNNER_BIKAR_VILLAGES`).
@MainActor enum FurnitureBake {
    typealias RD = RouteDressing
    struct Item {
        var file: String
        /// Where it goes: the base (`Base`, its models in `Base/models`) or a map's folder (`Maps/velora`).
        var folder: String = BaseFolder.name
        /// The tints it takes per copy, each with the marker it's built in for the bake.
        var tints: [(String, SIMD3<Float>)] = []
        /// Faces that stand on their own ground (a washing line's post): which, and the pivot.
        var stand: ((SIMD3<Float>) -> Bool, SIMD3<Float>)? = nil
        /// Turned to face −z (built facing the road on −x).
        var turn: Float = 0
        /// Builds it at a point on the bake's ground (`Bench`), in the colours given its tints.
        var build: (inout RouteDressing.Chunk, [String: SIMD3<Float>], WorldModel, SIMD3<Float>) -> Void
    }

    static let m1 = SIMD3<Float>(0.90, 0.20, 0.31), m2 = SIMD3<Float>(0.21, 0.88, 0.34), m3 = SIMD3<Float>(0.33, 0.23, 0.86), m4 = SIMD3<Float>(0.83, 0.79, 0.22)

    static let items: [Item] = {
        var out: [Item] = []
        func r(_ seed: UInt64) -> SeededRNG { SeededRNG(seed: seed) }
        out.append(Item(file: "street-lamp-ornate") { ch, _, w, o in RD.ornateLampAt(&ch, o, kind: .hill) })
        out.append(Item(file: "street-lamp-alpine") { ch, _, w, o in RD.ornateLampAt(&ch, o, kind: .alpine) })
        out.append(Item(file: "village-bench") { ch, _, w, o in RD.bench(&ch, o, yaw: 0) })
        out.append(Item(file: "bollard") { ch, _, w, o in RD.bollard(&ch, o, kind: .fishing) })
        out.append(Item(file: "quay-bollard") { ch, _, w, o in RD.bollard(&ch, o, kind: .harbour) })
        out.append(Item(file: "planter", tints: [("paint", m1)]) { ch, t, w, o in var g = r(5); RD.planter(&ch, o, yaw: 0, paint: t["paint"], rng: &g) })
        out.append(Item(file: "bike-rack") { ch, _, w, o in RD.bikeRack(&ch, o, yaw: 0) })
        out.append(Item(file: "cafe-table", tints: [("paint", m1)]) { ch, t, w, o in var g = r(5); RD.cafeTable(&ch, at: o, yaw: 0, parasol: true, paint: t["paint"], rng: &g) })
        out.append(Item(file: "market-stall", tints: [("paint", m1), ("paint-stripe", m2)]) { ch, t, w, o in
            var g = r(5); RD.marketStall(&ch, o, yaw: 0, paint: t["paint"], stripe: t["paint-stripe"], rng: &g) })
        out.append(Item(file: "fountain") { ch, _, w, o in var g = r(5); RD.fountain(&ch, o, big: false, rng: &g) })
        out.append(Item(file: "fountain-tiered") { ch, _, w, o in var g = r(5); RD.fountain(&ch, o, big: true, rng: &g) })
        out.append(Item(file: "trough") { ch, _, w, o in RD.trough(&ch, o, yaw: 0) })
        out.append(Item(file: "maypole") { ch, _, w, o in var g = r(5); RD.maypole(&ch, o, rng: &g) })
        out.append(Item(file: "flagpole") { ch, _, w, o in RD.flagpole(&ch, o) })
        out.append(Item(file: "kiosk") { ch, _, w, o in var g = r(5); RD.kiosk(&ch, o, yaw: 0, rng: &g) })
        out.append(Item(file: "moored-yacht", tints: [("paint", m1)]) { ch, t, w, o in var g = r(9); RD.yacht(&ch, at: o, yaw: 0, paint: t["paint"], rng: &g) })
        out.append(Item(file: "harbour-crane") { ch, _, w, o in RD.harbourCrane(&ch, at: o, yaw: 0, over: 1) })
        out.append(Item(file: "harbour-light") { ch, _, w, o in RD.lighthouse(&ch, at: o) })
        out.append(Item(file: "quay-crates") { ch, _, w, o in RD.quayCrates(&ch, o) })
        out.append(Item(file: "fish-stall", tints: [("paint", m1)]) { ch, t, w, o in RD.fishStall(&ch, o, awning: t["paint"]!) })
        out.append(Item(file: "quay-table", tints: [("paint", m1)]) { ch, t, w, o in RD.quayTable(&ch, o, parasol: t["paint"]!) })
        out.append(Item(file: "flower-trough", tints: [("paint", m1), ("paint-bloom-1", m2), ("paint-bloom-2", m3), ("paint-bloom-3", m4)]) { ch, t, w, o in
            RD.flowerTrough(&ch, o, pot: t["paint"]!, blooms: [t["paint-bloom-1"]!, t["paint-bloom-2"]!, t["paint-bloom-3"]!]) })
        out.append(Item(file: "washing-line", tints: [("paint-cloth-1", m1), ("paint-cloth-2", m2), ("paint-cloth-3", m3), ("paint-cloth-4", m4)],
                        stand: ({ $0.z < -3.3 && abs($0.x) < 0.3 && $0.y < 2.1 }, SIMD3(0, 0, -3.55))) { ch, t, w, o in
            RD.washingLine(&ch, cloths: [t["paint-cloth-1"]!, t["paint-cloth-2"]!, t["paint-cloth-3"]!, t["paint-cloth-4"]!], drops: [0.71, 0.87, 0.55, 1.03]) })
        out.append(Item(file: "square-paving-22x28") { ch, _, w, o in RD.paving(&ch, across: 22, along: 28, pave: Atmosphere.lin(0xCFC4AE)) })
        out.append(Item(file: "square-paving-22x28-grey") { ch, _, w, o in RD.paving(&ch, across: 22, along: 28, pave: Atmosphere.lin(0x9A9890)) })
        out.append(Item(file: "square-paving-28x34") { ch, _, w, o in RD.paving(&ch, across: 28, along: 34, pave: Atmosphere.lin(0xCFC4AE)) })
        // The squares' great buildings, Velora's own, each built facing the road on its −x side.
        out.append(Item(file: "town-hall", folder: "Maps/velora", turn: -.pi / 2) { ch, _, w, o in var g = r(7); RD.townHall(&ch, w, o, yaw: 0, facing: 1, rng: &g) })
        out.append(Item(file: "campanile", folder: "Maps/velora", turn: -.pi / 2) { ch, _, w, o in var g = r(7); RD.campanile(&ch, w, o, yaw: 0, facing: 1, rng: &g) })
        out.append(Item(file: "village-chapel", folder: "Maps/velora", turn: -.pi / 2) { ch, _, w, o in var g = r(7); RD.chapel(&ch, w, o, yaw: 0, facing: 1, rng: &g) })
        out.append(Item(file: "onion-dome-church", folder: "Maps/velora", turn: -.pi / 2) { ch, _, w, o in var g = r(7); RD.onionChurch(&ch, w, o, yaw: 0, facing: 1, rng: &g) })
        out.append(Item(file: "boathouse", folder: "Maps/velora", turn: -.pi / 2) { ch, _, w, o in var g = r(7); RD.boathouse(&ch, w, o, yaw: 0, facing: 1, rng: &g) })
        out.append(Item(file: "faro-lighthouse", folder: "Maps/velora") { ch, _, w, o in RD.lighthouse(&ch, at: o) })
        out.append(Item(file: "roadhouse") { ch, _, w, o in var g = r(11); RD.roadhouse(&ch, w, RD.Plot(o, yaw: 0), side: 1, rng: &g) })
        return out
    }()

    /// The item built with its tints' markers, turned to face −z.
    @MainActor static let bench = Bench(Atlas.world("tour")!)

    @MainActor static func built(_ item: Item, colours: [String: SIMD3<Float>]? = nil) -> RouteDressing.Chunk {
        var ch = RouteDressing.Chunk()
        item.build(&ch, colours ?? Dictionary(uniqueKeysWithValues: item.tints.map { ($0.0, $0.1) }), bench.w, bench.o)
        // Brought to the origin, turned to face −z.
        let t: simd_float4x4 = .place(.zero, yaw: item.turn) * .place(-bench.o)
        func turn(_ m: MeshData) -> MeshData { var o = MeshData(); o.append(m, t); return o }
        var out = ch
        out.props = turn(ch.props); out.glow = turn(ch.glow); out.windows = turn(ch.windows); out.animated = turn(ch.animated)
        out.halos = turn(ch.halos); out.pools = turn(ch.pools); out.boards = turn(ch.boards)
        out.lamps = ch.lamps.map { let q = t * SIMD4($0, 1); return SIMD3(q.x, q.y, q.z) }
        return out
    }

    @MainActor static func model(_ item: Item) -> (model: OBJModel, materials: [String: ModelMaterials.Material]) {
        let ch = built(item)
        var kit = Landmarks.Kit()
        kit.windows = ch.windows; kit.glow = ch.glow; kit.halos = ch.halos; kit.animated = ch.animated
        var result = OBJExport.kit(kit)
        var body: [String: OBJModel.Mesh] = [:], standing: [String: OBJModel.Mesh] = [:], order: [String] = []
        let m = ch.props
        for t in 0..<(m.indices.count / 3) {
            let ids = (0..<3).map { Int(m.indices[3 * t + $0]) }
            var c = SIMD3<Float>.zero, mid = SIMD3<Float>.zero
            for i in ids { c += SIMD3(m.colors[i].x, m.colors[i].y, m.colors[i].z) / 3; mid += m.positions[i] / 3 }
            var mat = "plain", k: Float? = nil
            for (slot, marker) in item.tints { if let s = HouseBake.shade(c, of: marker) { mat = slot; k = s; break } }
            let stands = item.stand.map { $0.0(mid) } ?? false
            let pivot = stands ? item.stand!.1 : .zero
            if body[mat] == nil, standing[mat] == nil { order.append(mat) }
            var mesh = (stands ? standing[mat] : body[mat]) ?? OBJModel.Mesh(material: mat)
            for i in ids {
                let n = UInt32(mesh.positions.count)
                mesh.positions.append(m.positions[i] - pivot)
                let col = SIMD3(m.colors[i].x, m.colors[i].y, m.colors[i].z)
                mesh.colors.append(simd_clamp(k.map { SIMD3(repeating: $0) } ?? col, .zero, .one))
                mesh.indices.append(n)
            }
            if stands { standing[mat] = mesh } else { body[mat] = mesh }
        }
        if result.model.parts.isEmpty { result.model.parts = [OBJModel.Part(name: nil)] }
        result.model.parts[0].meshes = order.compactMap { body[$0] } + result.model.parts[0].meshes
        // Pools of light (`light`) and where its lamps light the road from (`lamplight`: a triangle round each).
        if !ch.pools.isEmpty {
            var light = OBJModel.Mesh(material: "light")
            for i in ch.pools.positions.indices { light.positions.append(ch.pools.positions[i]); light.colors.append(simd_clamp(SIMD3(ch.pools.colors[i].x, ch.pools.colors[i].y, ch.pools.colors[i].z), .zero, .one)) }
            light.indices = ch.pools.indices
            light.uvs = ch.pools.uvs
            light.sway = Array(repeating: 0, count: light.positions.count)
            result.model.parts[0].meshes.append(light)
            result.materials["light"] = ModelMaterials.Material(doubleSided: true)
        }
        if !ch.lamps.isEmpty {
            var lamp = OBJModel.Mesh(material: "lamplight")
            for p in ch.lamps {
                let n = UInt32(lamp.positions.count)
                lamp.positions += [p + SIMD3(0.02, 0, 0), p + SIMD3(-0.01, 0, 0.017), p + SIMD3(-0.01, 0, -0.017)]
                lamp.indices += [n, n + 1, n + 2]
            }
            result.model.parts[0].meshes.append(lamp)
            result.materials["lamplight"] = ModelMaterials.Material()
        }
        if !standing.isEmpty, let pivot = item.stand?.1 {
            result.model.parts.append(OBJModel.Part(name: "stand", pivot: pivot, meshes: order.compactMap { standing[$0] }))
        }
        var mats = result.materials
        for name in order {
            if name == "plain" { mats[name] = ModelMaterials.Material() } else {
                let c = item.tints.first { $0.0 == name }.map { _ in SIMD3<Float>(0.8, 0.8, 0.8) } ?? .one
                mats[name] = ModelMaterials.Material(hex: OBJWriter.hex(c))
            }
        }
        return (result.model, mats)
    }
}

extension VillageExport {
    @Test(.disabled("The villages' models are made by Tools/models/gen now: this would write the old ones over them")) func bakeFurniture() throws {
        let resources = URL(fileURLWithPath: villagesOut!, isDirectory: true)
        var books: [String: ModelMaterials] = [:]
        // The base's models sit in its folders by kind (`ModelFolder`): each back where it was, a new one in street/.
        let base = ModelFolder(BaseFolder.models(in: resources))
        for item in FurnitureBake.items {
            let (model, mats) = FurnitureBake.model(item)
            let dir = resources.appendingPathComponent(item.folder)
            if books[item.folder] == nil { books[item.folder] = try ModelMaterials.read(Data(contentsOf: dir.appendingPathComponent("materials.json"))) }
            let text = OBJWriter.write(model, header: [HouseBake.header + ".", item.file + "."])
            // A map's models are in its folder's models/.
            let url = item.folder == BaseFolder.name ? base.place(item.file + ".obj", model: item.file, kind: "street")
                : dir.appendingPathComponent("models/" + item.file + ".obj")
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: url, atomically: true, encoding: .utf8)
            for (name, m) in mats {
                if let had = books[item.folder]!.materials[name], had != m { books[item.folder]!.materials[item.file + "/" + name] = m }
                else if books[item.folder]!.materials[name] == nil { books[item.folder]!.materials[name] = m }
            }
        }
        for (folder, book) in books { try book.encoded().write(to: resources.appendingPathComponent(folder).appendingPathComponent("materials.json")) }
        print("[villages] \(FurnitureBake.items.count) furniture files")
    }
}
