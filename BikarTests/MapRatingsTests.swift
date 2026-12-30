import Foundation
import Testing
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// Map ratings on the phone (`MapRatings`): which rides offer the stars, what giving them signs and keeps, what a map
/// then shows, what's handed on, and how the gallery's summary combines with ratings held.
@Suite(.serialized) @MainActor
struct MapRatingsTests {
    private var example: URL? { Bundle.main.urls(forResourcesWithExtension: MapWad.fileExtension, subdirectory: nil)?.first }

    /// The example map, added to the library as an installed map is: its routes, and its ID.
    private func addExample() throws -> (design: RouteDesign, mapID: String) {
        let report = MapValidation.check(wadData: try Data(contentsOf: try #require(example)))
        let mapID = try #require(report.contentHash).hex
        MapLibrary.addCustom(report.wadDesigns, mapID: mapID)
        return (try #require(report.wadDesigns.first), mapID)
    }

    private func ride(_ metres: Double, minutes: Double = 20) -> RideRecord {
        RideRecord(id: UUID(), date: Date().addingTimeInterval(-minutes * 60), courseName: "Test", courseSubtitle: "", courseType: .rolling,
                   movingTime: minutes * 60, distance: metres, ascent: 0, avgPower: 200, normalizedPower: 200, maxPower: 400,
                   avgCadence: 90, kilojoules: 240, tss: 30, intensityFactor: 0.8, ftp: 250, fieldSize: 1, results: [], completed: true)
    }

    private func store() -> MapRatings {
        MapRatings(folder: FileManager.default.temporaryDirectory.appendingPathComponent("ratings-\(UUID().uuidString)"))
    }

    @Test func aLongEnoughRideOnAnAddedMapOffersStarsAndGivingThemSignsARating() throws {
        let (design, mapID) = try addExample()
        defer { MapLibrary.removeDownloaded() }
        let lap = MapLap.of(design).length
        let ratings = store()
        let record = ride(lap * 1.05)
        ratings.rideEnded(record, design: design, samples: Data("samples".utf8))
        let offer = try #require(ratings.offer, "a whole lap of \(Int(lap)) m")
        #expect(offer.ride == record.id && offer.mapID == mapID && offer.proof.laps == 1)
        #expect(offer.proof.samples == RideProof.hash(Data("samples".utf8)))
        #expect(ratings.myRides[mapID] == 1)

        let me = Identity.generate()
        ratings.ownKey = me.publicKey
        let raw = try #require(ratings.rate(4, identity: me))
        #expect(ratings.offer?.given == 4)
        #expect(ratings.rate(5, identity: me) == nil, "one rating for each ride that offers it")
        #expect(ratings.book.count == 1)
        #expect(ratings.myStars(for: mapID) == 4)
        let shown = try #require(ratings.summary(for: mapID))
        #expect(shown.count == 1 && shown.mean == 4, "your own rating counts in full on your phone")
        // Handed on as new when the node starts; to a peer just linked, with no hops.
        #expect(ratings.toShare(joining: false).contains { $0.hops == 3 && RatingBook.open($0.raw)?.key == me.publicKey })
        #expect(ratings.toShare(joining: true).allSatisfy { $0.hops == 0 })
        #expect(RatingBook.open(raw)?.rating.route == String(design.id.prefix { $0 != "@" }))
    }

    @Test func shortRidesBuiltInMapsAndDemoRidesOfferNothing() throws {
        let (design, _) = try addExample()
        defer { MapLibrary.removeDownloaded() }
        let ratings = store()
        ratings.rideEnded(ride(4_000), design: design, samples: nil)
        #expect(ratings.offer == nil, "under 5 km")
        if MapLap.of(design).length > 5_000 {
            ratings.rideEnded(ride(MapLap.of(design).length * 0.9), design: design, samples: nil)
            #expect(ratings.offer == nil, "5 km but not a whole lap")
        }
        ratings.rideEnded(ride(30_000, minutes: 60), design: MapLibrary.all[0], samples: nil)
        #expect(ratings.offer == nil, "Bikar's own maps aren't rated")
        ratings.rideEnded(ride(30_000, minutes: 60), design: design, samples: nil, demo: true)
        #expect(ratings.offer == nil, "the demo bike's rides aren't kept, so they don't rate")
        #expect(ratings.myRides.isEmpty)
    }

    @Test func theGallerysSummaryAndNewerRatingsAddUp() throws {
        let mapID = String(repeating: "c3", count: 32)
        let ratings = store()
        let tallier = Identity.generate(bits: 8)
        let summary = GalleryRatings(issued: Date().timeIntervalSince1970.rounded(.down) - 3_600,
                                     maps: [mapID: .init(mean: 4, score: 3.7, count: 10, weight: 8, stars: [0, 0, 2, 6, 2], rides: 30)])
            .signed(by: tallier)
        ratings.adopt(summary)
        #expect(ratings.summary(for: mapID)?.count == 10)
        // An older summary doesn't replace it.
        ratings.adopt(GalleryRatings(issued: summary.issued - 10, maps: [:]).signed(by: tallier))
        #expect(ratings.gallery?.issued == summary.issued)
        // A rating from the network, signed after the summary, is added at its rider's weight (never seen: a twentieth).
        let rider = Identity.generate()
        let now = Date().timeIntervalSince1970
        let m = RatingMsg(map: mapID, route: "loop", stars: 1, rides: 1, pow: rider.nonce,
                          proof: RideProof(distance: 6_000, duration: 900, laps: 2, samples: String(repeating: "0", count: 64), at: now - 60))
        let raw = PeerNode.signed(m, identity: rider)
        ratings.received(from: rider.publicKey, msg: m, raw: raw, signed: now)
        let shown = try #require(ratings.summary(for: mapID))
        #expect(shown.count == 11)
        #expect(abs(shown.mean - (4 * 8 + 1 * RatingWeight.least) / (8 + RatingWeight.least)) < 0.01)
    }
}
