import Foundation
import Testing
import simd
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// The roadside's country props from their files (CountryProps): a map's own viewpoints and picnic spots from its data,
/// none on a map without them, and a prop's `stand` parts each on the ground under them.
@MainActor struct CountryPropsTests {
    @Test func aMapsViewpointsAreItsData() throws {
        let tour = try #require(Atlas.world("tour"))
        let b = try #require(RouteDressing.boards(tour))
        #expect(b.library == "velora")
        #expect(Set(b.boards.viewpoints.keys) == [.coast, .forest, .alpine])
        #expect(b.boards.picnics[.forest]?.model == "picnic-spot")
        // Its boards' models are files, read through the library.
        for board in Array(b.boards.viewpoints.values) + Array(b.boards.picnics.values) {
            #expect(ModelLibrary.model("velora:" + board.model) != nil, "\(board.model)")
        }
        // A map without viewpoints.json has none.
        let london = try #require(Atlas.world("london"))
        #expect(RouteDressing.boards(london) == nil)
    }

    @Test func aPropsPartsStandOnTheirOwnGround() throws {
        // The picnic spot's fire ring and its fingerpost stand on the ground under them, wherever the table stands.
        let model = try #require(ModelLibrary.model("velora:picnic-spot"))
        let stands = model.parts.filter(\.stands)
        #expect(stands.count == 2)
        let ground: (Float, Float) -> Float = { x, z in 0.3 * x - 0.2 * z }
        var flat = ModelLibrary.Sink(), sloped = ModelLibrary.Sink()
        model.add(to: &flat, .place(.zero), ground: { _, _ in 0 })
        model.add(to: &sloped, .place(.zero), ground: ground)
        // Its lit faces and those in projected textures (ModelTextures), in the same order each time.
        func corners(_ s: ModelLibrary.Sink) -> [SIMD3<Float>] {
            s.props.positions + s.textured.sorted { $0.key < $1.key }.flatMap(\.value.positions)
        }
        let a0 = corners(flat), b0 = corners(sloped)
        #expect(a0.count == b0.count)
        // Every corner of a part moves by the ground under its pivot; the table (on the copy's own ground) doesn't.
        var moved = 0
        for (a, b) in zip(a0, b0) where abs(a.y - b.y) > 1e-4 {
            moved += 1
            #expect(stands.contains { abs((b.y - a.y) - ground($0.pivot.x, $0.pivot.z)) < 1e-3 })
        }
        #expect(moved > 0 && moved < a0.count)
    }

    @Test func everyCountryPropIsAFile() {
        for ref in ["base:mars-rover", "base:mars-rover-small", "base:cairn", "base:beach-boat", "base:forest-cabin", "base:forest-cabin-right",
                    "base:watchtower", "base:watchtower-right", "base:fallen-trunk", "base:beehive", "base:vine-post", "base:round-bale",
                    "base:sea-rock"] + RouteDressing.lightCycles.values.sorted() {
            #expect(ModelLibrary.model(ref) != nil, "\(ref)")
        }
        // The rover's six wheels each stand on the dust; the forester's cabin lights the road from its lantern.
        #expect(ModelLibrary.model("base:mars-rover")?.parts.filter(\.stands).count == 6)
        var sink = ModelLibrary.Sink()
        ModelLibrary.model("base:forest-cabin")?.add(to: &sink, .place(.zero))
        #expect(sink.lamps.count == 1 && !sink.halos.isEmpty)
    }
}
