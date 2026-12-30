import Foundation
import Testing
import simd
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// What `ModelExport` writes: every model the game builds in code, each with the fixed parameters a typical one has,
/// its category in Bikar Models, and the maps (`MapLibrary`) it appears on. Maps worked out from the world (`Atlas`)
/// where the place decides; "*" where it's every map (the race furniture, the crowds).
@MainActor enum ModelExportList {
    enum Category: String { case riders, people, animals, vehicles, boats, buildings, monuments, bridges, trees, props }

    struct Entry {
        var id: String
        var name: String
        var category: Category
        var maps: [String]
        var near: ExportMesh
        var far: ExportMesh? = nil
        var distant: ExportMesh? = nil
        /// Colours the code sets per copy (a car's paint), by the tint material they become.
        var tints: [String: TintProbe] = [:]
        /// Written with the world shaders' flags (`OBJExport.flagged`): what sways, the leaf cards, the normals. Every
        /// level is written as it is, even one no lighter than the last (it's still a different model).
        var flags = false
        /// The colours a figure drawn in code takes its tints from, by tint (`OBJExport.convert`): the crowd's.
        var palette: [(String, [UInt32])]? = nil
        var file: String { id }
    }

    typealias Emit = (Entry) throws -> Void

    /// The levels written, by their USDZ suffix: a lighter version that isn't lighter is no version at all.
    static func levels(_ e: Entry) -> [(String, ExportMesh)] {
        var out: [(String, ExportMesh)] = []
        for (suffix, mesh) in [("", e.near), ("-far", e.far), ("-distant", e.distant)] {
            guard let mesh, !mesh.isEmpty else { continue }
            if !e.flags, let last = out.last, mesh.triangles >= last.1.triangles { continue }
            out.append((suffix, mesh))
        }
        return out
    }

    /// A USDZ level's suffix as the OBJ's: `-far` → `.far`, `-distant` → `.distant`.
    static func objLevel(_ suffix: String) -> String { suffix.isEmpty ? "" : "." + suffix.dropFirst() }

    static func build(_ a: Atlas, _ emit: Emit) throws {
        try london(a, emit)
        try londonBuildings(a, emit)
        try velora(a, emit)
        try villages(a, emit)
        try roadside(a, emit)
        try race(a, emit)
        try craft(a, emit)
    }

    static func slug(_ s: String) -> String {
        let folded = s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
        var out = ""
        for ch in folded { out += ch.isLetter || ch.isNumber ? String(ch) : "-" }
        while out.contains("--") { out = out.replacingOccurrences(of: "--", with: "-") }
        return out.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    }

    /// The landmarks' own dice (`Landmarks.stableSeed`): FNV-1a of the kind.
    static func rng(_ s: String) -> SeededRNG {
        var h: UInt64 = 1469598103934665603
        for b in s.utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
        return SeededRNG(seed: h)
    }

    static func lin(_ hex: UInt32, _ k: Float = 1) -> SIMD3<Float> { Atmosphere.lin(hex, k) }

    // The ground's trees, plants and rocks (PropKit) and the animals are files (OBJFolders.kept).

    // MARK: London's landmarks

    static func london(_ a: Atlas, _ emit: Emit) throws {
        // London's landmarks are files (OBJFolders.kept, drawn by its landmark book): those that stand alone, those
        // fitted to their ground (one per route where it stands, the book's `fitted`), the board at Piccadilly Circus
        // with its screen, the park gates and the station. Richmond Park's deer are a herd in data (Base/herds.json).
    }

    // MARK: London's buildings: the city's blocks, terraces, houses, churches and shop parades

    static func londonBuildings(_ a: Atlas, _ emit: Emit) throws {
        guard let w = Atlas.world("london"), let city = w.city else { Issue.record("no London"); return }
        typealias CB = Landmarks.CityBuild
        let look = MapKits.city("london") ?? CityLook()
        let bench = Bench(w)
        let o = SIMD2(bench.o.x, bench.o.z)
        let back = simd_float4x4.place(SIMD3(-o.x, 0, -o.y))
        /// A footprint `long` along x and `deep` along z round the bench's middle.
        func ring(_ long: Float, _ deep: Float) -> [SIMD2<Float>] {
            var r = [SIMD2<Float>(-long / 2, -deep / 2), SIMD2(long / 2, -deep / 2), SIMD2(long / 2, deep / 2), SIMD2(-long / 2, deep / 2)].map { $0 + o }
            if CB.signedArea(r) < 0 { r.reverse() }
            return r
        }
        func building(_ r: [SIMD2<Float>], height: Float, style: Int, hipped: Bool = false, kind: Int = 0) -> CityWorld.Building {
            CityWorld.Building(ring: r, height: height, minHeight: 0, style: style, hipped: hipped, name: nil, kind: kind)
        }
        let h: UInt32 = 0x5EED_1234
        func put(_ id: String, _ name: String, _ near: Landmarks.Kit, far: Landmarks.Kit? = nil) throws {
            try emit(Entry(id: id, name: name, category: .buildings, maps: a.london, near: ExportMesh(near, back), far: far.map { ExportMesh($0, back) }))
        }
        // The plain block, in each of the map's styles, at a typical height for it.
        let styles: [(Int, String, Float, Bool)] = [(0, "stucco", 16, false), (1, "brick", 14, true), (2, "Portland stone", 24, false), (3, "glass", 48, false),
                                                    (4, "concrete", 22, false), (6, "industrial brick", 11, false), (7, "station brick", 12, true),
                                                    (8, "new apartments", 30, false)]
        for (style, called, height, hipped) in styles {
            var k = Landmarks.Kit()
            let r = ring(24, 16)
            let b = building(r, height: height, style: style, hipped: hipped)
            CB.building(&k, b, ring: r, gmin: 0, gmax: 0, hash: h, look: look)
            try put("london-block-" + slug(called), "London block, \(called)", k)
        }
        // A terrace of houses: walls to the eaves, a pitched slate roof with stacks, the back additions behind.
        for (style, called) in [(1, "brick"), (0, "stucco")] {
            let r = ring(31.5, 14)
            let b = building(r, height: 8.5, style: style, kind: 1)
            // The street side: +1 is the side towards the box's axis turned a quarter left; the street is on -z.
            let box = CB.obb(r)
            let front: Float = box.axis.x > 0 ? -1 : 1
            var k = Landmarks.Kit(), lite = Landmarks.Kit()
            CB.house(&k, b, ring: r, gmin: 0, gmax: 0, hash: h, front: front, look: look)
            CB.house(&lite, b, ring: r, gmin: 0, gmax: 0, hash: h, front: front, lite: true, look: look)
            try put("london-houses-" + slug(called), "London terrace of houses, \(called)", k, far: lite)
        }
        // Period terraces and mansion blocks (CityTerraces.swift): a plain three-storey terrace, a grand stucco one
        // with its mansard, and a mansion block long enough for its end pavilions.
        let period: [(String, String, Float, Float, Float, Int)] = [
            ("london-terrace-brick", "London period terrace, brick", 30, 12, 11, 1),
            ("london-terrace-stucco", "London period terrace, stucco, with a mansard", 36, 14, 17, 0),
            ("london-mansion-block", "London mansion block", 46, 16, 22, 1),
        ]
        for (id, name, long, deep, height, style) in period {
            let r = ring(long, deep)
            let b = building(r, height: height, style: style)
            var k = Landmarks.Kit(), lite = Landmarks.Kit()
            CB.terraceBlock(&k, b, ring: r, gmin: 0, gmax: 0, hash: h, look: look)
            CB.terraceBlock(&lite, b, ring: r, gmin: 0, gmax: 0, hash: h, lite: true, look: look)
            try put(id, name, k, far: lite)
        }
        do {
            let r = ring(30, 13)
            var k = Landmarks.Kit()
            CB.church(&k, w, city, r, gmin: 0, gmax: 0, hash: h, look: look)
            try put("london-church", "London church", k)
        }
        do {
            let r = ring(7, 5)
            let b = building(r, height: 3.6, style: 1, kind: 3)
            var k = Landmarks.Kit(), lite = Landmarks.Kit()
            CB.shopExtension(&k, w, b, ring: r, gmin: 0, gmax: 0, hash: h, look: look)
            CB.shopExtension(&lite, w, b, ring: r, gmin: 0, gmax: 0, hash: h, lite: true, look: look)
            try put("london-shop-front", "London shop parade extension", k, far: lite)
        }
        // Duck Island's cottage is a file at its island's size (the kit's `island.cottage`).

        // Street furniture with builders of its own (the rest of London's is drawn straight from the map's data).
        // The phone box is a file (the city kit's `phone-box`, kept as it is: OBJFolders.kept).
        // So are the traffic signals and the Belisha beacon (its `traffic-signal`, `traffic-signal-red` and `belisha-beacon`).
        // London's traffic as drawn in code and the first, simpler bus and cab (the authored bus and cab are what's
        // drawn) are files (OBJFolders.kept), and so are the Thames's boats (moored by London's landmarks.json).
    }

    // London's bridges are files baked where they stand (BridgeBake, with the builders in BridgeTool.swift and their looks
    // in Maps/london/tools/bridges.json), placed by London's landmark book.

    // MARK: Velora's landmarks and road structures

    static func velora(_ a: Atlas, _ emit: Emit) throws {
        guard let w = Atlas.world("tour"), let v = w.velora else { Issue.record("no Velora"); return }
        let names: [String: String] = [
            "lighthouse": "Capo Bianco Light", "castle": "Rocca di Trefoglio", "chapel": "Cappella del Colle", "windmill": "Mulino Otto",
            "observatory": "Osservatorio Géant", "cablecar": "Funivia del Géant (cable car)", "waterfall": "Cascata del Lago",
            "harbour": "Molo Nuovo (container mole)", "telescope": "Fuego Array (radio telescope)", "arch": "Arco Rosso",
            "spire": "Pulse Tower", "marsbase": "Olympus Base", "windfarm": "Secca wind farm",
        ]
        let plan = SetPieces.plan(w)
        // The landmarks Velora's landmarks.json draws are files (OBJFolders.kept). The rest (the cable car, Olympus
        // Base, the wind farm) are fitted to their ground and their world.
        let book = LandmarkModels.book("velora")?.book
        for p in plan.pieces where book?.landmarks[p.name] == nil {
            var m = ExportMesh(p.kit)
            m.solid.append(ExportMesh.painted(p.falls, lin(0xE8F0F4)))
            m.falls = p.falls
            // What turns on it (sails, rotors), stopped, each a part turning about its hub; the lighthouse's beam is
            // only light.
            for s in plan.spinners where !s.light && (s.name.hasPrefix(p.name) || (p.name == "windfarm" && s.name.hasPrefix("turbine"))) {
                var spin = ExportMesh()
                spin.parts = [ExportPart(name: s.name.hasPrefix("windmill") ? "sails" : "rotor", pivot: .zero, mesh: ExportMesh(solid: s.mesh))]
                // Upright, it's turned as it stands; otherwise modelled facing the landmark's way (the book's `facing`
                // turns it to its own: LandmarkBook.Turn).
                if !s.vertical, abs(s.yaw - p.yaw) > 1e-6 {
                    print(String(format: "[landmarks] %@: facing %.4f degrees in the landmark", s.name, -(s.yaw - p.yaw) * 180 / .pi))
                }
                m.add(spin, p.transform.inverse * .place(s.hub, yaw: s.vertical ? s.yaw : p.yaw))
            }
            let name = names[p.name] ?? p.name
            try emit(Entry(id: slug(name.components(separatedBy: " (").first ?? name), name: name, category: .monuments, maps: a.routes(sight: p.name), near: m))
        }
        // The cable car's cabin is a file (OBJFolders.kept).

        // The bridges between the islands, each by its name; a warp tunnel; an avalanche gallery; the overpass where a
        // road flies over itself. Built along the road they carry, then brought to the origin.
        let wl = w.waterLevel ?? 0
        let roads = RouteDressing.roads(w)
        // Each bridge where a road runs over the whole of it: the longest stretch of any road on it.
        var spans: [String: (road: Int, s0: Double, s1: Double)] = [:]
        for (ri, road) in roads.enumerated() {
            var s = 0.0
            var on: (name: String, s0: Double)?
            while s <= road.line.length + 2 {
                let name = s <= road.line.length ? v.bridgeFrame(road.line.position(s))?.name : nil
                if name != on?.name {
                    if let o = on, s - o.s0 > (spans[o.name].map { $0.s1 - $0.s0 } ?? 0) { spans[o.name] = (ri, o.s0, s) }
                    on = name.map { ($0, s) }
                }
                s += 2
            }
        }
        for (name, span) in spans.sorted(by: { $0.key < $1.key }) {
            let road = roads[span.road]
            var ch = RouteDressing.Chunk()
            var t = span.s0
            while t < span.s1, let g = v.bridgeFrame(road.line.position(t)) {
                // (Its deck only: where its road runs over level ground there's none to show.)
                if let deck = RouteDressing.span(w, road, t) {
                    RouteDressing.viaductStep(&ch, w, road, t, road.frame(t), toEnd: deck.toEnd, name: g.name)
                }
                t += 2
            }
            try emit(Entry(id: slug(name), name: name, category: .bridges, maps: a.routes(bridge: name), near: ExportMesh(ch).centred(floor: wl)))
        }
        var tunnel = false, gallery = false
        for road in roads {
            let galleries = RouteDressing.Galleries(w, road, 0, road.line.length)
            var s = 0.0
            while s < road.line.length {
                let p = road.line.position(s)
                if !tunnel, v.tunnelFrame(p) != nil {
                    var ch = RouteDressing.Chunk()
                    var t = s
                    while t < road.line.length, let g = v.tunnelFrame(road.line.position(t)) {
                        RouteDressing.warpTunnel(&ch, road, t, road.frame(t), toEnd: g.toEnd)
                        t += 2
                    }
                    tunnel = true
                    try emit(Entry(id: "warp-tunnel", name: "Warp tunnel", category: .bridges, maps: a.routes([.grid, .mars]), near: ExportMesh(ch).centred(floor: wl)))
                    s = t
                    continue
                }
                if !gallery, let hill = galleries.side(s) {
                    var ch = RouteDressing.Chunk()
                    var t = s
                    while t < road.line.length, let side = galleries.side(t), side == hill {
                        RouteDressing.galleryStep(&ch, w, road, t, road.frame(t), hill: side, first: t == s, last: galleries.side(t + 2) == nil)
                        t += 2
                    }
                    gallery = true
                    try emit(Entry(id: "avalanche-gallery", name: "Avalanche gallery", category: .bridges, maps: a.routes([.alpine, .snow]), near: ExportMesh(ch).centred()))
                    s = t
                    continue
                }
                s += 2
            }
        }
        if let id = a.overpasses.sorted().first, let ow = Atlas.world(id), let x = ow.route.crossings.first(where: \.isBridge) {
            let road = RouteDressing.roads(ow)[0]
            var ch = RouteDressing.Chunk()
            RouteDressing.overpass(&ch, ow, road, x.highS, half: x.deckHalf, chunk: (0, road.line.length))
            try emit(Entry(id: "overpass", name: "Overpass", category: .bridges, maps: a.overpasses.sorted(), near: ExportMesh(ch).centred()))
        }
    }

    // MARK: Velora's villages: houses in each place's own way of building, the squares' great buildings and furniture

    static func villages(_ a: Atlas, _ emit: Emit) throws {
        // The villages' houses (each kind in a few sizes, for each family of roofs, in the colours and stone of any house),
        // the squares' great buildings and furniture, the boats and the street's things are baked by VillageExport from
        // their builders (BikarTests/HouseBuilders.swift) and drawn from their files: nothing to export here.
        _ = (a, emit)
    }

    // MARK: Along the roads, country by country

    static func roadside(_ a: Atlas, _ emit: Emit) throws {
        guard let w = Atlas.world("tour") else { return }
        let bench = Bench(w)
        typealias RD = RouteDressing
        let f = bench.frame
        let f4 = (p: f.p + SIMD3(0, 0, -4), d: f.d, r: f.r)
        typealias Side = (inout RD.Chunk, inout SeededRNG) -> Void
        let list: [(String, String, Category, Set<Biome>, Side)] = [
            ("stone-wall", "Stone wall (4 m)", .props, [.village], { ch, _ in RD.wall(&ch, w, f, f4, side: -1) }),
            ("vineyard", "Vineyard rows", .props, [.village], { ch, r in RD.vineyard(&ch, w, f, side: -1, rng: &r) }),
            ("hay-bales", "Hay bales in a field", .props, [.village], { ch, r in RD.hayBales(&ch, w, f, side: -1, anywhere: true, rng: &r) }),
            // The street lamps, the warning sign, the bunting, the boat on the beach, the viewpoint, the cairn, the forester's cabin, the picnic spot, the hide, the
            // fallen trunk and the beehives are files (OBJFolders.kept), and so are the log pile, the snow pole, the neon posts and pyramid,
            // the solar farm's tables, and Mars's marker lights, habitat and dish.
        ]
        for (id, name, category, countries, build) in list {
            var r = SeededRNG(seed: 3)
            // What turns on it (a turbine's rotor, a windmill's sails, a dish), a part turning about its hub.
            try emit(Entry(id: id, name: name, category: category, maps: a.routes(countries), near: bench.roadside(spinners: true) { build(&$0, &r) }))
        }
        // Harbour City's blocks.
        for (id, name, height, pitched, tint) in [("city-block", "City block", Float(28), false, UInt32(0xC9B8A0)), ("city-tower", "City tower", 72, false, 0x9FB4C8),
                                                  ("harbour-block", "Harbour block with a terracotta roof", 14, true, 0xE0B070)] {
            func block(_ tint: UInt32) -> ExportMesh {
                var r = SeededRNG(seed: 21)
                let m = bench.chunk { RD.building(&$0, base: bench.o, width: 18, depth: 16, height: height, yaw: 0, tint: tint, facing: 1, pitched: pitched,
                                                       on: TownBlock(low: bench.o.y, high: bench.o.y, hash: 0), rng: &r) }
                return m.moved(.place(.zero, yaw: -.pi / 2))
            }
            try emit(Entry(id: id, name: name, category: .buildings, maps: a.routes([.city]), near: block(tint),
                           tints: ["paint": TintProbe(colour: lin(tint), probe: block(0xFFFFFF))]))
        }
        // Mars's rovers and the Neon Quarter's light cycles are files (OBJFolders.kept).
    }

    /// The parts that turn on a roadside turbine, windmill or dish, stopped (RideSceneView.spinner draws them), each
    /// about its hub, in the chunk's frame.
    static func rotors(_ ch: RouteDressing.Chunk) -> [ExportPart] {
        let white = lin(0xF2F4F6)
        var parts: [ExportPart] = []
        for s in ch.spinners {
            var m = MeshData()
            switch s.kind {
            case .turbine:
                m.prism(SIMD3(0, 0, -0.6), r0: 0.7, r1: 0.4, height: 1.2, sides: 8, white)
                for k in 0..<3 {
                    let a = Float(k) / 3 * 2 * .pi
                    let dir = SIMD3<Float>(cos(a), sin(a), 0)
                    m.frustum(dir * 0.5, dir * 21, r0: 0.55, r1: 0.12, sides: 4, white)
                }
            case .windmill:
                let wood = lin(0x6A4A30), sail = lin(0xEDE4D2)
                for k in 0..<4 {
                    let a = Float(k) / 4 * 2 * .pi
                    let dir = SIMD3<Float>(cos(a), sin(a), 0)
                    let side = SIMD3<Float>(-sin(a), cos(a), 0)
                    m.beam(.zero, dir * 9, width: 0.3, wood)
                    m.panel(dir * 2 + side * 0.2, dir * 2 + side * 1.6, dir * 9 + side * 0.2, dir * 9 + side * 1.6, sail)
                }
            case .beacon, .dustDevil, .dishScan:
                continue
            }
            parts.append(ExportPart(name: s.kind == .windmill ? "sails" : "rotor", pivot: s.position, mesh: ExportMesh(solid: m).moved(.place(.zero, yaw: s.yaw))))
        }
        return parts
    }

    // MARK: Race furniture and the crowd: on every map

    static func race(_ a: Atlas, _ emit: Emit) throws {
        guard let w = Atlas.world("tour") else { return }
        let bench = Bench(w)
        typealias RD = RouteDressing
        let road = bench.road, s = bench.s
        // The road runs towards -z; turned round, what faces the riders faces -z.
        func over(_ build: (inout RD.Chunk) -> Void) -> ExportMesh { bench.overRoad(build).moved(.place(.zero, yaw: .pi)) }
        // (The race's arches, its boost gate, sprint line and fork gantry are files, OBJFolders.kept.)
        try emit(Entry(id: "crowd-barriers", name: "Crowd barriers (20 m each side)", category: .props, maps: ["*"], near: over {
            RD.barriers(w, road, s - 10, s + 10, 0, road.line.length, &$0)
        }))
        var r = SeededRNG(seed: 1)
        try emit(Entry(id: "sponsor-boards", name: "Sponsor boards (24 m each side)", category: .props, maps: ["*"], near: over {
            RD.boards(w, road, s - 12, s + 12, 0, road.line.length, &$0, &r)
        }))
        // The crowd's old figure (base:spectator) is a file: its code is only what a crowd without its models falls back to.
        // The spacesuit crowd: six files (Base/models/people/spectator-mars-*.obj, varied by Base/crowds.json).
        // The flag a spectator waves is a file (Base/models/people/crowd-flag.obj, kept by OBJFolders).
    }

    // The gull is a file (OBJFolders.kept; the flocks are data, Base/flocks.json).

    // MARK: What moves on the island: balloons, the airship, boats offshore, vehicles in the scenes

    static func craft(_ a: Atlas, _ emit: Emit) throws {
        // The balloons, the airship, the ferry and the yacht under sail are files (OBJFolders.kept).
        // The rowing boats, upright and upturned, are adapted from an open model (Tools/models/adapted.json).
        // The boat on its trailer is a file too (OBJFolders.kept).
        _ = (a, emit)
    }

}
