import Foundation
import Testing
import simd
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// The island's set pieces stand where Velora's landmark book says (`Maps/velora/landmarks.json`, its `sites`), drawn
/// from their files by `SetPieces`; the book is where they're changed.
@MainActor struct SetPieceTests {
    static let names = ["lighthouse", "castle", "chapel", "windmill", "observatory", "cablecar", "waterfall", "harbour", "telescope",
                        "arch", "spire", "marsbase", "windfarm"]

    @Test func theIslandsSetPiecesStandWhereTheBookSays() throws {
        let w = try #require(Atlas.world("tour"))
        SetPieces.forget()
        let plan = SetPieces.plan(w)
        #expect(plan.pieces.map(\.name) == Self.names)
        for p in plan.pieces {
            #expect(!p.kit.props.isEmpty || !p.kit.textured.isEmpty, "\(p.name): nothing lit")
            #expect(p.height > 5, "\(p.name)")
        }
        // What turns: the windmill's sails, the five rotors, the lighthouse's beam (light, about the upright).
        #expect(plan.spinners.filter { $0.name.hasPrefix("windfarm-rotor") }.count == 5)
        #expect(plan.spinners.contains { $0.name.hasPrefix("windmill-sails") })
        let beam = try #require(plan.spinners.first { $0.name.hasPrefix("lighthouse-beam") })
        #expect(beam.light && beam.vertical && beam.period == 12)
        let lighthouse = try #require(plan.piece("lighthouse"))
        #expect(simd_distance(beam.hub, lighthouse.origin + SIMD3(0, 48, 0)) < 0.01)
        // The cable car's ropes, from its valley station up to the observatory's shoulder and back down.
        #expect(plan.cableUp.count >= 3 && plan.cableDown.count == plan.cableUp.count)
        #expect(plan.cableUp.last!.y > plan.cableUp.first!.y + 200)
    }

    /// Olympus Base's domes, tanks, mast and panels each stand on their own ground (`stand` parts): wherever the ground
    /// under them is, each thing's foot is on it.
    @Test func theBasesThingsStandOnTheirOwnGround() throws {
        let model = try #require(ModelLibrary.model("velora:olympus-base"))
        let stands = model.parts.filter(\.stands)
        #expect(stands.count >= 20)
        // On a slope (1 in 10 across the base), each stand part sits as much higher as the ground is under its pivot.
        var flat = ModelLibrary.Sink(), sloped = ModelLibrary.Sink()
        model.add(to: &flat, matrix_identity_float4x4, ground: { _, _ in 0 })
        model.add(to: &sloped, matrix_identity_float4x4, ground: { x, _ in x * 0.1 })
        // Its lit faces and those in projected textures (ModelTextures), in the same order each time.
        func corners(_ s: ModelLibrary.Sink) -> [SIMD3<Float>] {
            s.props.positions + s.textured.sorted { $0.key < $1.key }.flatMap(\.value.positions)
        }
        let a0 = corners(flat), b0 = corners(sloped)
        #expect(a0.count == b0.count)
        var moved = 0
        for (a, b) in zip(a0, b0) where abs((b.y - a.y) - 0) > 1e-4 { moved += 1 }
        #expect(moved > a0.count / 2)
    }

    /// On Ultra, and only there, a site is drawn from its model's most detailed version, whatever level the last plan of the
    /// same world was for: its body, its `stand` parts on their own ground, and what turns on it.
    @Test func ultraDrawsTheMostDetailedSetPieces() throws {
        let w = try #require(Atlas.world("tour")), book = try #require(LandmarkModels.book("velora"))
        // Velora's models as they are, but for two with a detailed version: the full one, with a square on a post of its own
        // on the base, and a sail of its own on the windmill.
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("velora-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("models"), withIntermediateDirectories: true)
        let square = "v 0 0 0\nv 1 0 0\nv 1 1 0\nv 0 1 0\nusemtl detail\nf -4 -3 -2 -1\n"
        let more = ["marsbase": "o stand-detail\n# pivot 40 0 40\n", "windmill": "o sails\n# pivot 0 20 0\n"]
        for site in Set(book.book.sites.map(\.kind)) {
            let name = try #require(book.book.landmarks[site]?.model), ref = LandmarkModels.ref(name, library: book.library)
            for level in [ModelLibrary.Level.near, .far] {
                guard let url = ModelLibrary.url(ref, level), let text = ModelLibrary.data(url) else { continue }
                try text.write(to: dir.appendingPathComponent("models/\(name)\(level.rawValue).obj"))
                if level == .near, let part = more[site] {
                    try (text + Data("\n\(part)\(square)".utf8)).write(to: dir.appendingPathComponent("models/\(name).hi.obj"))
                }
            }
        }
        func fresh(_ folder: URL?) {
            ModelLibrary.prefersHi = false
            ModelLibrary.register(book.library, folder: folder)
            ModelLibrary.release()
            SetPieces.forget()
        }
        fresh(dir)
        defer { fresh(nil); try? FileManager.default.removeItem(at: dir) }
        func counts(_ p: SetPieces.Plan) -> [String: Int] { Dictionary(uniqueKeysWithValues: p.pieces.map { ($0.name, $0.triangles) }) }

        let plain = SetPieces.plan(w)
        ModelLibrary.prefersHi = true
        let ultra = SetPieces.plan(w)
        ModelLibrary.prefersHi = false
        let after = SetPieces.plan(w)

        var wanted = counts(plain)
        wanted["marsbase"]! += 2
        #expect(counts(ultra) == wanted)
        #expect(counts(after) == counts(plain))
        func far(_ p: SetPieces.Plan) -> [Int?] { p.pieces.map { $0.far == nil ? nil : $0.farTriangles } }
        #expect(far(ultra) == far(plain))
        // The detailed version's own sail turns too.
        func sails(_ p: SetPieces.Plan) -> [SetPieces.Spinner] { p.spinners.filter { $0.name.hasPrefix("windmill-sails") } }
        #expect(sails(ultra).count == sails(plain).count + 1 && sails(after).count == sails(plain).count)
        #expect(sails(ultra).last?.mesh.indices.count == 6)
        // Its post stands on the ground under it, not at the height of the base's middle.
        let base = try #require(ultra.piece("marsbase")), foot = base.transform * SIMD4(40, 0, 40, 1)
        let height = w.ground(foot.x, foot.z).h - base.origin.y
        #expect(abs(height) > 0.05, "the ground there is level with the middle: it proves nothing")
        let post = base.kit.props.positions.suffix(4)
        #expect(abs((post.map(\.y).min() ?? .infinity) - height) < 0.01)
    }

    /// A book's sites read strictly: a site's kind must be one of the book's landmarks.
    @Test func aSiteIsOneOfTheBooksKinds() throws {
        let good = #"{ "landmarks": { "tower": { "model": "tower" } }, "sites": [{ "kind": "tower", "at": [10, -20], "lift": -0.5, "yaw": 90, "height": 30, "paths": { "up": [[0, 0, 0], [0, 10, 5]] } }] }"#
        let book = try LandmarkBook.read(Data(good.utf8))
        #expect(book.sites.count == 1 && book.sites[0].paths["up"]?.count == 2 && book.sites[0].y == nil && book.sites[0].lift == -0.5)
        let bad = #"{ "landmarks": { "tower": { "model": "tower" } }, "sites": [{ "kind": "spire", "at": [0, 0] }] }"#
        #expect(throws: (any Error).self) { try LandmarkBook.read(Data(bad.utf8)) }
    }

    /// A placed bridge's footway: from how far to how far out, off the road and the nearer first; none if it isn't given.
    @Test func aPlacedBridgesFootway() throws {
        func placed(_ extra: String) throws -> LandmarkBook.Placed? {
            let text = #"{ "landmarks": {}, "placed": [{ "model": "bridge", "routes": ["loop"], "at": [10, -20], "y": 0"# + extra + " }] }"
            return try LandmarkBook.read(Data(text.utf8)).placed.first
        }
        #expect(try placed(#", "footway": [6, 8.1]"#)?.footway == SIMD2(6, 8.1))
        #expect(try placed("") != nil && placed("")?.footway == nil)
        for bad in ["[8.1, 6]", "[2, 8]", "[6, 80]", "[6]", "6"] {
            #expect(throws: (any Error).self, "\(bad)") { try placed(#", "footway": "# + bad) }
        }
    }
}
