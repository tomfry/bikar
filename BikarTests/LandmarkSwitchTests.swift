import CryptoKit
import Foundation
import Testing
import simd
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// The landmarks, the Thames's boats, the island's moving things and the gulls are files, each proved the same as the
/// code it was made from, face for face in every mesh it's drawn with, where every map that has it places it. What's
/// left to check: the maps' landmark books name files that are the ones proved, and the world draws them where the
/// maps put them.
@MainActor struct LandmarkSwitchTests {
    static func proved() throws -> Set<String> { Set(try ModelSwitchTests.proved().files.keys) }

    /// Every landmark and boat a book names is a proved file, and reads.
    @Test func theBooksNameTheProvedFiles() throws {
        let proved = try Self.proved()
        var kinds = 0
        for data in ["london", "velora"] {
            let (library, book) = try #require(LandmarkModels.book(data), "Maps/\(data)/landmarks.json")
            for (kind, lm) in book.landmarks {
                guard let model = lm.model else { continue }
                let ref = model.contains(":") ? model : library + ":" + model
                // A landmark fitted to its ground is its fitted files where the book has them; its plain model
                // stands anywhere else, and only has to read.
                for name in lm.fitted.values.flatMap({ $0 }) {
                    #expect(proved.contains(name.contains(":") ? name : library + ":" + name), "\(data) \(kind): \(name) isn't a proved file")
                }
                #expect(proved.contains(ref) || !lm.fitted.isEmpty || lm.board != nil, "\(data) \(kind): \(ref) isn't a proved file")
                let k = try #require(LandmarkModels.kit(kind, data: data), "\(data) \(kind): doesn't read")
                #expect(!k.kit.props.isEmpty || !k.kit.textured.isEmpty, "\(data) \(kind): nothing lit")
                kinds += 1
            }
            for b in book.boats { #expect(proved.contains(b.contains(":") ? b : library + ":" + b), "\(b)") }
        }
        // London's 32 kinds, the City Loop's 7 modelled for it (Lloyd's, the Leadenhall Building, the Bank of England,
        // the Royal Exchange, Mansion House, Southwark Cathedral, City Hall), Tate Modern on Bankside and St
        // Martin-in-the-Fields; Velora's are its own (10 at least).
        #expect(kinds >= 41 + 10)
        #expect(try #require(LandmarkModels.book("london")).book.landmarks.values.filter { $0.model != nil }.count == 41)
        #expect(LandmarkModels.boats("london").count == 3)
    }

    /// London's landmarks stand where the maps put them, drawn from their files: the book's kinds in the world's
    /// meshes, and the Eye's wheel turning about its hub, 72 m up.
    @Test func londonsLandmarksAreBuiltFromTheirFiles() throws {
        let w = try #require(Atlas.world("london"))
        let site = try #require(Landmarks.Site.make(w))
        let built = Landmarks.build(w)
        let book = try #require(LandmarkModels.book("london")).book
        let placed = site.placed.filter { book.landmarks[$0.kind] != nil }
        #expect(placed.count >= 15)
        let eye = try #require(site.placed.first { $0.kind == "londonEye" })
        let wheel = try #require(built.wheels.first)
        #expect(simd_distance(wheel.hub, SIMD3(eye.at.x, eye.y + 72, eye.at.y)) < 0.01)
        #expect(wheel.turn.period(0) == 420 && wheel.turn.direction == -1)
    }

    /// Velora's landmarks come from their files, and what turns on them (the windmill's sails) turns as the book says.
    @Test func veloraLandmarksAreBuiltFromTheirFiles() throws {
        let w = try #require(Atlas.world("tour"))
        let plan = SetPieces.plan(w)
        let book = try #require(LandmarkModels.book("velora")).book
        for p in plan.pieces where book.landmarks[p.name] != nil {
            // (A model whose things stand on their own ground, `stand` parts, isn't its flat file where it stands.)
            if let name = book.landmarks[p.name]?.model, ModelLibrary.model("velora:" + name)?.parts.contains(where: \.stands) == true { continue }
            let file = try #require(LandmarkModels.kit(p.name, data: "velora", parts: false))
            #expect(ModelSwitchTests.sameFaces(p.kit.props, file.kit.props) == nil, "\(p.name)")
        }
        let sails = try #require(plan.spinners.first { $0.name.hasPrefix("windmill-sails") })
        #expect(sails.period == 15 && abs(sails.phase - 0.1) < 1e-9)
        #expect(plan.piece("waterfall")?.falls.isEmpty == false)
    }

    /// The gulls: a flock from data (Base/flocks.json), the same ring every time for a seed, every gull there.
    @Test func theGullsAreAFlock() throws {
        let flock = try #require(Flocks.base.flocks["gulls"])
        let gull = try #require(ModelLibrary.model("base:gull"))
        for ring in 0..<flock.rings.count {
            let a = Flocks.ring(flock, ring, radius: 26, seed: 3), b = Flocks.ring(flock, ring, radius: 26, seed: 3)
            #expect(ModelSwitchTests.sameFaces(a, b) == nil)
            #expect(a.indices.count == gull.triangles * 3 * flock.rings[ring].count)
            // The wing tips beat (the flag kind), the bodies don't.
            #expect(a.uvs.contains { $0.y > 4.9 && $0.y < 5 })
        }
    }
}
