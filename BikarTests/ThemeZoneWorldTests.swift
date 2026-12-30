import Foundation
import SceneKit
import Testing
import simd
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// A map's theme zones in the world (AGENTS.md, "Zones"): its zones' roads from their edges exactly, the ground and water
/// by place, its own gates at the zones' edges, and the doors of its placed models, which open as riders come.
@MainActor
@Suite(.serialized)
struct ThemeZoneWorldTests {
    /// A PNG's signature and header, which is all the checks read.
    private static func png(_ side: Int) -> Data {
        var d = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 13, 0x49, 0x48, 0x44, 0x52])
        for _ in 0..<2 { d.append(contentsOf: [UInt8(side >> 24 & 0xFF), UInt8(side >> 16 & 0xFF), UInt8(side >> 8 & 0xFF), UInt8(side & 0xFF)]) }
        d.append(contentsOf: [8, 6, 0, 0, 0, 0, 0, 0, 0])
        return d
    }

    /// The template's loop with a hellish stretch (a gate at each end, its own ground and road) and an indoor stretch
    /// (its own floor), and a blast door model.
    private static func world() throws -> WorldModel {
        var files = try MapTemplate.make(id: "zone-test").files
        files["textures/floor.png"] = Self.png(64)
        files["textures/earth.png"] = Self.png(64)
        files["theme.json"] = Data(##"""
        { "time": "sunset", "ground": { "color": "#a09080" }, "road": { "lines": "#ffd020" },
          "zones": [
            { "route": "loop", "from": 0.3, "to": 0.6, "blend": 4,
              "gate": { "at": "both", "color": "#ff4010", "accent": "#ffc040", "radius": 7 },
              "sky": { "zenith": "#200000", "horizon": "#a01808" }, "ground": { "texture": "earth.png", "color": "#ff8060" },
              "water": { "color": "#ff5a00", "glow": 1.6 } },
            { "route": "loop", "from": 0.7, "to": 0.8, "blend": 10,
              "indoors": { "light": "#c0c8d0", "ceiling": 5, "width": 12 },
              "road": { "texture": "floor.png", "tile": 4, "lines": "#20ff40" } } ] }
        """##.utf8)
        let report = MapValidation.check(wad: MapWad(files: files))
        #expect(report.ok, "\(report.errors)")
        let design = try #require(report.wadDesigns.first)
        MapLibrary.addCustom([design])
        var req = CourseRequest(mapID: design.id)
        req.solo = SoloPlan()
        let course = CourseGenerator.make(req, ftp: 250, mass: 80)
        return WorldModel(course: course, choice: SceneryChoice(world: .auto, time: .auto, weather: .auto))
    }

    @Test func zonesReachTheWorld() throws {
        defer { MapLibrary.removeDownloaded() }
        let w = try Self.world()
        let zones = try #require(w.zones, "the theme's zones on the route ridden")
        #expect(zones.length == w.route.main.length)
        let L = w.route.main.length
        // The indoor zone's floor, from its edges exactly; the hellish zone gives no road.
        #expect(w.roadSlot(line: -1, s: 0.75 * L) == 1)
        #expect(w.roadSlot(line: -1, s: 0.7 * L - 0.1) == 0)
        #expect(w.roadSlot(line: -1, s: 0.45 * L) == 0)
        // The road's steps land on the floor's edges.
        let before = 0.7 * L - 2
        #expect(abs((w.roadEdge(line: -1, after: before) ?? 0) - 0.7 * L) < 1e-6)
        #expect(w.roadEdge(line: -1, after: 0.5 * L) == nil)
        // The glowing lines: the theme's, and the indoor floor's own.
        #expect(w.roadLines(line: -1, s: 0.2 * L) == Atmosphere.lin(0xffd020, 1.6))
        #expect(w.roadLines(line: -1, s: 0.75 * L) == Atmosphere.lin(0x20ff40, 1.6))
        // Inside, the camera's rider is indoors; out in the hellish stretch, not.
        #expect(zones.indoors(zones.weights(at: 0.75 * L)).weight == 1)
        #expect(zones.indoors(zones.weights(at: 0.45 * L)).weight == 0)
    }

    @Test func theGroundAndWaterAreByPlace() throws {
        defer { MapLibrary.removeDownloaded() }
        let w = try Self.world()
        let map = try #require(ThemeZoneLook.map(w))
        #expect(map.bytes.count == map.side * map.side * 4)
        func red(at s: Double) -> UInt8 {
            let p = w.route.main.position(s)
            let i = Int((p.x - map.origin.x) / map.size * Float(map.side)), j = Int((p.y - map.origin.y) / map.size * Float(map.side))
            return map.bytes[(j * map.side + i) * 4]
        }
        let L = w.route.main.length
        #expect(red(at: 0.45 * L) > 240, "beside the hellish stretch's road, its ground")
        #expect(red(at: 0.1 * L) < 15, "elsewhere, the theme's own")
    }

    @Test func aZoneHasItsOwnGatesThatChangeNoOnesLook() throws {
        defer { MapLibrary.removeDownloaded() }
        let w = try Self.world()
        let gates = WarpGates.make(w)
        let own = gates.gates.filter { $0.own != nil }
        let L = w.route.main.length
        #expect(own.count == 2)
        #expect(own.map(\.s).sorted().elementsEqual([0.3 * L, 0.6 * L]) { abs($0 - $1) < 1e-6 })
        #expect(own.allSatisfy { $0.before == $0.after }, "riders keep what they wear")
        #expect(own.first?.own?.radius == 7)
        #expect(WarpGateRig.arch(own[0]).radius == 7)
    }

    @Test func aRiderWearsTheSkinsArmourCloseToAndNotFarOff() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("armour-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("models"), withIntermediateDirectories: true)
        let tri = "v 0 0 0\nv 0.1 0 0\nv 0 0.1 0\nusemtl kit\nf 1 2 3\n"
        try Data(tri.utf8).write(to: dir.appendingPathComponent("models/greave.obj"))
        try Data(tri.utf8).write(to: dir.appendingPathComponent("models/greave.far.obj"))
        try Data(tri.utf8).write(to: dir.appendingPathComponent("models/visor.obj"))
        ModelLibrary.register("armour-test", folder: dir)
        var look = RiderNode.Look(jersey: .red)
        look.armour = [.shinLeft: "armour-test:greave", .helmet: "armour-test:visor"]
        let rider = RiderNode(look: look, label: nil)
        var worn: [SCNNode] = []
        rider.root.enumerateHierarchy { n, _ in if n.name == "armour" { worn.append(n) } }
        #expect(worn.count == 3, "the greave, its far version, the helmet (the body's pieces are one)")
        #expect(worn.filter { !$0.isHidden }.count == 2, "close to: in full")
        rider.setCameraDistance(30)
        #expect(worn.filter { !$0.isHidden }.count == 1, "in the pack: the greave's far version, no helmet (it has none)")
        rider.setCameraDistance(200)
        #expect(worn.filter { !$0.isHidden }.isEmpty, "up the road: none")
        // Handed to a rider in no armour: it comes off.
        rider.setLook(RiderNode.Look(jersey: .blue))
        var after = 0
        rider.root.enumerateHierarchy { n, _ in if n.name == "armour" { after += 1 } }
        #expect(after == 0)
    }

    /// A skin's armour in its colours: faces in `shorts` and `socks` take the skin's shorts and socks (the rider's own
    /// where the skin gives none, as Bikar's kit has them), as `kit` takes its jersey; handed another look, the armour
    /// takes that one's.
    @Test func armourTakesTheSkinsShortsAndSocks() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("armour-tints-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("models"), withIntermediateDirectories: true)
        try Data("""
        v 0 0 0
        v 0.1 0 0
        v 0 0.1 0
        v 0 0.2 0
        v 0.1 0.2 0
        v 0 0.3 0
        usemtl shorts
        f 1 2 3
        usemtl socks
        f 4 5 6
        """.utf8).write(to: dir.appendingPathComponent("models/legs.obj"))
        ModelLibrary.register("armour-tints", folder: dir)
        func colours(_ r: RiderNode) -> [SIMD3<Float>] {
            var out: [SIMD3<Float>] = []
            r.root.enumerateHierarchy { n, _ in
                guard n.parent?.name == "armour", let s = n.geometry?.sources(for: .color).first else { return }
                s.data.withUnsafeBytes { raw in
                    for i in 0..<s.vectorCount {
                        let c = raw.loadUnaligned(fromByteOffset: s.dataOffset + i * s.dataStride, as: SIMD4<Float>.self)
                        out.append(SIMD3(c.x, c.y, c.z))
                    }
                }
            }
            return out
        }
        func wears(_ r: RiderNode, _ hex: UInt32) -> Bool { colours(r).contains { simd_distance($0, Atmosphere.lin(hex)) < 2e-3 } }
        var look = RiderNode.Look(jersey: .red)
        look.shorts = UIColor(hex: 0x494697)
        look.socks = UIColor(hex: 0x0EAEAE)
        look.armour = [.thighLeft: "armour-tints:legs"]
        let rider = RiderNode(look: look, label: nil)
        #expect(wears(rider, 0x494697) && wears(rider, 0x0EAEAE), "\(colours(rider))")
        // The kit's own shorts and socks where a skin gives none.
        let kit = MapSkin(id: "plain", name: "Plain", color: 0x3366FF).kit
        var plain = kit.look
        plain.armour = look.armour
        rider.setLook(plain)
        #expect(wears(rider, kit.shortsHex) && wears(rider, kit.socksHex) && !wears(rider, 0x494697))
    }

    /// A skin's own bike and shoes (`gear`) take the place of Bikar's under armour that stands in for the rider, at each
    /// distance with a version of them, and only there; without `hides`, or without gear, Bikar's bike is as it was.
    @Test func aSkinsGearTakesTheBikesPlace() throws {
        guard RiderModel.levels != nil else { return }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("gear-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("models"), withIntermediateDirectories: true)
        let tri = Data("v 0 0 0\nv 0.1 0 0\nv 0 0.1 0\nusemtl paint\nf 1 2 3\n".utf8)
        for name in MapSkin.Part.allCases.map(\.rawValue) + MapSkin.Gear.allCases.map(\.rawValue) {
            for level in ["", ".far", ".distant"] where !(name == "wheel" && level == ".distant") {
                try tri.write(to: dir.appendingPathComponent("models/a-\(name)\(level).obj"))
            }
        }
        ModelLibrary.register("gear", folder: dir)
        var look = RiderNode.Look(jersey: .red)
        look.armour = Dictionary(uniqueKeysWithValues: MapSkin.Part.allCases.map { ($0, "gear:a-\($0.rawValue)") })
        look.gear = Dictionary(uniqueKeysWithValues: MapSkin.Gear.allCases.map { ($0, "gear:a-\($0.rawValue)") })
        let bikes = ["statics", "rearWheel", "frontWheel", "crank", "shoeL", "shoeR"]
        func part(_ r: RiderNode, _ name: String) -> SCNNode? { r.root.childNode(withName: name, recursively: true) }
        func own(_ r: RiderNode, _ name: String) -> Bool {
            part(r, name)?.childNodes.contains { $0.name == "armour" && !$0.isHidden } ?? false
        }
        let plain = RiderNode(look: look, label: nil)
        for b in bikes { #expect(part(plain, b)?.geometry != nil && !own(plain, b), "\(b) without `hides`") }
        look.hidesRider = true
        let rider = RiderNode(look: look, label: nil)
        for b in bikes { #expect(part(rider, b)?.geometry == nil && own(rider, b), "\(b) close to") }
        rider.setCameraDistance(30)
        for b in bikes { #expect(part(rider, b)?.geometry == nil && own(rider, b), "\(b) in the pack") }
        rider.setCameraDistance(200)
        for b in bikes {
            let bikars = b.hasSuffix("Wheel")
            #expect((part(rider, b)?.geometry != nil) == bikars && own(rider, b) == !bikars, "\(b) up the road: no distant wheel of its own")
        }
        // Handed a look without gear, close to: Bikar's own bike and shoes again.
        rider.setCameraDistance(2)
        look.gear = [:]
        rider.setLook(look)
        for b in bikes { #expect(part(rider, b)?.geometry != nil && !own(rider, b), "\(b) back") }
        // And short of the whole body, Bikar's bike stays with Bikar's rider.
        var short = look
        short.gear = [.bike: "gear:a-bike", .wheel: "gear:a-wheel"]
        short.armour[.torso] = nil
        let bare = RiderNode(look: short, label: nil)
        #expect(part(bare, "statics")?.geometry != nil && part(bare, "rearWheel")?.geometry != nil && !own(bare, "rearWheel"))
    }

    /// Armour with distant versions keeps a rider in it all the way up the road; and a skin whose armour stands in for
    /// the rider (`hides`) leaves out, at each distance, just what the armour showing there covers: the body as the bike
    /// alone, a covered thigh or shin as nothing, the shoes and wheels always. Handed a look that doesn't hide, all of
    /// Bikar's rider comes back.
    @Test func armourCanStandInForTheRiderAtEveryDistance() throws {
        guard RiderModel.levels != nil else { return }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("armour-hides-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("models"), withIntermediateDirectories: true)
        let tri = "v 0 0 0\nv 0.1 0 0\nv 0 0.1 0\nusemtl kit\nf 1 2 3\n"
        // Far versions of every part; distant versions of the body's six only.
        for part in MapSkin.Part.allCases {
            try Data(tri.utf8).write(to: dir.appendingPathComponent("models/a-\(part.rawValue).obj"))
            try Data(tri.utf8).write(to: dir.appendingPathComponent("models/a-\(part.rawValue).far.obj"))
            if MapSkin.bodyParts.contains(part) { try Data(tri.utf8).write(to: dir.appendingPathComponent("models/a-\(part.rawValue).distant.obj")) }
        }
        ModelLibrary.register("armour-hides", folder: dir)
        var look = RiderNode.Look(jersey: .red)
        look.armour = Dictionary(uniqueKeysWithValues: MapSkin.Part.allCases.map { ($0, "armour-hides:a-\($0.rawValue)") })
        func part(_ r: RiderNode, _ name: String) -> SCNNode? { r.root.childNode(withName: name, recursively: true) }
        func triangles(_ n: SCNNode?) -> Int { n?.geometry?.elements.reduce(0) { $0 + $1.primitiveCount } ?? 0 }
        func showing(_ r: RiderNode) -> Int {
            var n = 0
            r.root.enumerateHierarchy { node, _ in if node.name == "armour", !node.isHidden { n += 1 } }
            return n
        }
        // Without `hides` Bikar's rider is all there under the armour; up the road the body's distant armour shows.
        let plain = RiderNode(look: look, label: nil)
        let whole = [triangles(part(plain, "statics"))]
        #expect(whole[0] > 0 && part(plain, "thighL")?.geometry != nil)
        #expect(showing(plain) == 6, "close to: the body's pieces, the helmet and each leg bone's, in full")
        plain.setCameraDistance(30)
        let wholeFar = triangles(part(plain, "statics"))
        plain.setCameraDistance(200)
        #expect(showing(plain) == 1, "up the road: the body's distant versions")
        let wholeDistant = triangles(part(plain, "statics"))
        #expect(part(plain, "thighL")?.geometry != nil)
        // Standing in for the rider.
        look.hidesRider = true
        let rider = RiderNode(look: look, label: nil)
        let bike = triangles(part(rider, "statics"))
        #expect(bike > 0 && bike < whole[0], "close to: the bike alone (\(bike) of \(whole[0]))")
        for leg in ["thighL", "thighR", "shinL", "shinR"] { #expect(part(rider, leg)?.geometry == nil, "\(leg) under its armour") }
        for kept in ["shoeL", "shoeR", "rearWheel", "frontWheel", "crank"] { #expect(part(rider, kept)?.geometry != nil, "\(kept) stays") }
        rider.setCameraDistance(30)
        #expect(triangles(part(rider, "statics")) < wholeFar && part(rider, "shinR")?.geometry == nil, "in the pack: far armour on all of it")
        rider.setCameraDistance(200)
        #expect(triangles(part(rider, "statics")) < wholeDistant, "up the road: the body's distant armour, the bike alone")
        #expect(part(rider, "thighL")?.geometry != nil && part(rider, "shinR")?.geometry != nil, "no distant armour on the legs: Bikar's own")
        // Handed a look that doesn't hide.
        var other = look
        other.hidesRider = false
        rider.setLook(other)
        #expect(triangles(part(rider, "statics")) == wholeDistant && part(rider, "thighL")?.geometry != nil)
        // Nor does a rider whose armour doesn't cover the body: one forearm short, the body stays.
        var short = look
        short.armour[.forearmLeft] = nil
        let bare = RiderNode(look: short, label: nil)
        #expect(triangles(part(bare, "statics")) == whole[0] && part(bare, "thighL")?.geometry == nil)
    }

    @Test func aDoorOpensAsARiderComesAndClosesAfter() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("doors-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("models"), withIntermediateDirectories: true)
        try Data("""
        v -6 0 0
        v 6 0 0
        v 6 8 0
        v -6 8 0
        f 1 2 3 4
        o door
        # pivot 0 0 0
        # opens up 4 20
        v -5 0 0
        v 5 0 0
        v 5 6 0
        v -5 6 0
        f 1 2 3 4
        """.utf8).write(to: dir.appendingPathComponent("models/blast.obj"))
        ModelLibrary.register("door-test", folder: dir)
        let model = try #require(ModelLibrary.model("door-test:blast"))
        let index = try #require(model.parts.firstIndex { $0.isDoor })
        #expect(model.parts[index].opens == OBJModel.Opening(way: .up, amount: 4, reach: 20))
        // Placed by MapPlacements, the door goes aside.
        var sink = ModelLibrary.Sink()
        model.add(to: &sink, .place(SIMD3(100, 0, 50)), doors: true)
        #expect(sink.doors.count == 1)
        #expect(sink.props.indices.count == 6, "the frame stays in the copy's meshes, the door doesn't")
        sink.doors[0].model = "door-test:blast"
        let doors = MapDoors(sink.doors, material: { _ in SCNMaterial() }, drawable: { _ in false })
        let node = try #require(doors.root.childNodes.first)
        #expect(node.simdPosition == SIMD3(100, 0, 50))
        doors.update(riders: [SIMD3(100, 0, 90)], dt: 2)
        #expect(node.simdPosition.y == 0, "a rider 40 m off: shut")
        doors.update(riders: [SIMD3(100, 0, 60)], dt: 2)
        #expect(abs(node.simdPosition.y - 4) < 1e-4, "within its reach: open, 4 m up")
        doors.update(riders: [], dt: 0.75)
        #expect(node.simdPosition.y > 0 && node.simdPosition.y < 4, "closing")
        doors.update(riders: [], dt: 2)
        #expect(node.simdPosition.y == 0)
    }
}
