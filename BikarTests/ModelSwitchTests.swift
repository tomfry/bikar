import CryptoKit
import Foundation
import simd
import Testing
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// These models are files, each proved the same as the code it was made from, face for face as the world places it;
/// the file is where the model is made. `Fixtures/models-proved.json` holds each file's SHA-256 as it was proved, so a
/// file can't change by accident: change one on purpose (in a 3D tool, or by hand), look at it in the game, and put its
/// new hash there.
private final class ProvedAnchor {}

struct ModelSwitchTests {
    @Test func windTurbineTurnsAboutTheShaft() throws {
        for level in [ModelLibrary.Level.near, .far] {
            let model = try #require(ModelLibrary.model("base:wind-turbine", exactly: level))
            let rotor = try #require(model.part("rotor"))
            let hub = rotor.pieces.flatMap { $0.mesh.positions }.filter { $0.z > 1.2 }
            // The circular mounting face must stay centred at every angle,
            // even though the three blades have an asymmetric bounding box.
            let left = try #require(hub.map { $0.x }.min())
            let right = try #require(hub.map { $0.x }.max())
            let top = try #require(hub.map { $0.y }.max())
            let bottom = try #require(hub.map { $0.y }.min())
            #expect(abs(left + right) < 0.01 && abs(top + bottom) < 0.01)
            let back = try #require(hub.map { $0.z }.max())
            let body = model.parts.filter { $0.name == nil }.flatMap { $0.pieces }.flatMap { $0.mesh.positions }
            let face = try #require(body.map { $0.z }.min())
            #expect(abs(rotor.pivot.z + back - face) < 0.02)
            #expect(rotor.pivot.y < (body.map { $0.y }.max() ?? 0))
        }
    }


    struct Proved: Decodable {
        let note: String
        let files: [String: String]
        /// The relief the files baked to the drawn ground (London's bridges: fitted to the road over them and the water
        /// under them) were baked at (`RouteMap.relief`; true height if it says none).
        let relief: Double?
    }

    static func proved() throws -> Proved {
        let url = try #require(Bundle(for: ProvedAnchor.self).url(forResource: "models-proved", withExtension: "json"))
        return try JSONDecoder().decode(Proved.self, from: Data(contentsOf: url))
    }

    /// `library:file` (`base:pine.far`) to the file in the app.
    static func url(_ key: String) -> URL? {
        let (library, file) = ModelLibrary.split(key)
        let parts = file.split(separator: ".", maxSplits: 1).map(String.init)
        let level = ModelLibrary.Level(rawValue: parts.count > 1 ? "." + parts[1] : "") ?? .near
        return ModelLibrary.url(library + ":" + parts[0], level)
    }

    /// The bridges were baked at the relief the world is drawn at (`RouteMap.relief`): baked at another, their decks miss
    /// the road and their piers the water. Change the relief, and bake them again (BridgeBake), look at them, and put the
    /// relief and the new files' hashes here.
    @Test func theBakesAreAtTheDrawnRelief() throws {
        let list = try Self.proved()
        #expect((list.relief ?? 1) == RouteMap.relief, """
            London's bridges were baked at relief \(list.relief ?? 1) (Fixtures/models-proved.json) but the world is drawn at \
            \(RouteMap.relief): bake them again (TEST_RUNNER_BIKAR_BAKE_BRIDGES="$PWD/Content", BridgeBake), look at \
            them, then put the relief and their new hashes in models-proved.json.
            """)
    }

    @Test func theSwitchedModelsAreTheFilesProved() throws {
        let list = try Self.proved()
        #expect(list.files.count > 100)
        var changed: [String] = []
        for (key, hash) in list.files.sorted(by: { $0.key < $1.key }) {
            // The file as written (the app carries its models compressed: `ModelLibrary.data` unpacks them).
            guard let url = Self.url(key), let data = ModelLibrary.data(url) else { changed.append("\(key): missing"); continue }
            let got = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            if got != hash { changed.append("\(key): changed") }
            // And it reads, as the game reads it.
            #expect(ModelLibrary.model(key.split(separator: ".").first.map(String.init) ?? key) != nil, "\(key) doesn't read")
        }
        #expect(changed.isEmpty, """
            \(changed.count) of the files proved the same as the code they replaced aren't the files proved: \(changed.prefix(5)). \
            If you changed one on purpose, look at it in the game, then put its new SHA-256 in BikarTests/Fixtures/models-proved.json.
            """)
    }

    /// Two meshes with the same faces, in any order: each face's corners (in their order), colours and flags the same
    /// to within what a file's decimals hold.
    static func sameFaces(_ a: MeshData, _ b: MeshData, tolerance: Float = 2e-4) -> String? {
        let na = a.indices.count / 3, nb = b.indices.count / 3
        guard na == nb else { return "\(nb) faces, not \(na)" }
        func centre(_ m: MeshData, _ t: Int) -> SIMD3<Float> {
            (m.positions[Int(m.indices[3 * t])] + m.positions[Int(m.indices[3 * t + 1])] + m.positions[Int(m.indices[3 * t + 2])]) / 3
        }
        func cell(_ p: SIMD3<Float>) -> SIMD3<Int32> { SIMD3<Int32>(p * 200, rounding: .down) }
        var grid: [SIMD3<Int32>: [Int]] = [:]
        for t in 0..<nb { grid[cell(centre(b, t)), default: []].append(t) }
        var used = [Bool](repeating: false, count: nb)
        func same(_ s: Int, _ t: Int) -> Bool {
            for j in 0..<3 {
                let x = Int(a.indices[3 * s + j]), y = Int(b.indices[3 * t + j])
                if simd_reduce_max(abs(a.positions[x] - b.positions[y])) > tolerance { return false }
                if simd_reduce_max(abs(a.colors[x] - b.colors[y])) > 4e-4 * max(1, simd_reduce_max(a.colors[x])) { return false }
                // A flag's corner at weight 0 (kind 4) is as still as a plain one (kind 0): the shader moves it by nothing.
                func flag(_ u: SIMD2<Float>) -> SIMD2<Float> { u.y >= 4 && u.y < 4.0002 ? SIMD2(u.x, 0) : u }
                if simd_reduce_max(abs(flag(a.uvs[x]) - flag(b.uvs[y]))) > 2e-4 { return false }
            }
            return true
        }
        for s in 0..<na {
            let c = cell(centre(a, s))
            var found = false
            search: for dx: Int32 in -1...1 { for dy: Int32 in -1...1 { for dz: Int32 in -1...1 {
                for t in grid[c &+ SIMD3(dx, dy, dz)] ?? [] where !used[t] && same(s, t) {
                    used[t] = true
                    found = true
                    break search
                }
            } } }
            if !found { return "face \(s) has no match" }
        }
        return nil
    }

    /// Richmond Park's deer, a herd from data (Base/herds.json): seven, never two closer than their spacing, each
    /// standing in the grass, the same herd every time for a seed.
    @MainActor @Test func theHerdIsItsNumbers() throws {
        let herd = try #require(Herds.base.herds["deer"])
        let deer = try #require(ModelLibrary.model("base:deer"))
        let g: (Float, Float) -> Float = { x, z in sin(x * 0.1) * 2 + cos(z * 0.07) }
        var a = MeshData(), b = MeshData()
        Herds.place(herd, &a, g, seed: 7)
        Herds.place(herd, &b, g, seed: 7)
        #expect(Self.sameFaces(a, b) == nil)
        #expect(a.indices.count == deer.merged.indices.count * herd.count)
    }

    /// The ground's scenery reads whole from the files: every kind at every level it's drawn at, the right ones swaying.
    @Test func theGroundsSceneryIsInItsFiles() {
        let lib = PropKit.library
        for k in PropKit.Kind.allCases {
            #expect(!lib.mesh(k, .near).isEmpty && !lib.mesh(k, .far).isEmpty, "\(k)")
            #expect(lib.mesh(k, .distant).isEmpty == (PropKit.models[k]?.distant == false), "\(k)")
        }
        let swaying = Set(PropKit.Kind.allCases.filter(PropKit.sways))
        #expect(swaying == [.pine, .pineSnow, .oak, .autumn, .birch, .palm, .bush, .reed, .cypress, .olive, .fir, .willow, .poplar, .fern])
        // A tree's leaf cards and swaying trunk, with normals to shade it round.
        let oak = lib.mesh(.oak, .near)
        #expect(oak.normals.count == oak.positions.count)
        #expect(oak.uvs.contains { $0.y >= 6 } && oak.uvs.contains { $0.y >= 1 && $0.y < 2 })
    }

    /// Letting go of the models a world read: they're read again when next wanted.
    @Test func theLibraryLetsGo() {
        _ = ModelLibrary.model("base:heron")
        #expect(ModelLibrary.isLoaded("base:heron"))
        ModelLibrary.release()
        #expect(!ModelLibrary.isLoaded("base:heron"))
        #expect(ModelLibrary.model("base:heron") != nil)
    }
}

/// The spacesuit crowd (Base/crowds.json) as the roadside stands it: each suit in its file's colours.
@MainActor struct MarsCrowdTests {
    @Test func theSuitsStandInTheirColours() throws {
        let crowd = try #require(RouteDressing.countryCrowds["mars"])
        #expect(crowd.people.count == 6)
        for (i, person) in crowd.people.enumerated() {
            let ref = "base:spectator-mars-\(i + 1)"
            let model = try #require(ModelLibrary.model(ref))
            // The file's faces in their colours, and the crowd's in the colours it draws them in.
            var file = SIMD3<Float>.zero, fileN: Float = 0, drawn = SIMD3<Float>.zero, drawnN: Float = 0
            for part in model.parts { for piece in part.pieces {
                let k = piece.tint == nil ? SIMD3<Float>.one : piece.colour
                for c in piece.mesh.colors { file += SIMD3(c.x, c.y, c.z) * k; fileN += 1 }
            } }
            var rng = SeededRNG(seed: 1)
            let (_, tints) = crowd.crowd.vary.draw(&rng)
            for part in person.parts {
                let k = tints[part.name] ?? part.colour
                for c in part.mesh.colors { drawn += SIMD3(c.x, c.y, c.z) * k; drawnN += 1 }
            }
            print("[mars] \(ref): file \(file / fileN), drawn \(drawn / drawnN), parts \(person.parts.map(\.name))")
            // The same colour, a little darker for the soft shade under the arms, between the legs and at the shoes (`CrowdRig`).
            let a = file / fileN, b = drawn / drawnN
            #expect(simd_distance(simd_normalize(a), simd_normalize(b)) < 0.03)
            #expect(simd_length(b) / simd_length(a) > 0.85 && simd_length(b) / simd_length(a) < 1.03)
        }
    }
}
