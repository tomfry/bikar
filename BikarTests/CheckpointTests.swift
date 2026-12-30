import Foundation
import Testing
@testable import BikarApp
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// A ride survives the app closing mid-ride, and saves later exactly as it would have then.
@MainActor
struct CheckpointTests {
    let folders = TempFolders()

    /// An hour of samples.
    private func hour() -> [RideSample] {
        (0..<3600).map { t in
            RideSample(t: Double(t), p: 200 + t % 50, c: 90, hr: 140, v: 9.5, d: Double(t) * 9.5, e: 20 + sin(Double(t) / 300) * 15, tw: 210)
        }
    }

    @Test func aCheckpointRoundTripsAndScoresLikeTheRide() throws {
        let facts = sampleFacts(distance: 34_200)
        let cp = RideCheckpoint(savedAt: Date(), facts: facts, samples: hour())
        let url = folders.make().appendingPathComponent("current-ride.json")
        #expect(RideCheckpoint.write(cp, to: url))

        let back = try #require(RideCheckpoint.read(from: url))
        #expect(back.record == facts.record)
        #expect(back.samples.count == 3600)
        #expect(back.samples.last?.d == cp.samples.last?.d)
        #expect(back.facts.segmentKeys == facts.segmentKeys)
        #expect(back.facts.powerBests == facts.powerBests)
        #expect(back.facts.segments == facts.segments)
        #expect(back.facts.biomes == facts.biomes)

        // Saved from the checkpoint, it earns what saving it at the time would have.
        let atTheTime = ProgressStore(folder: folders.make(), device: "a", cloud: nil).apply(facts)
        let recoveredFacts = back.recoveredFacts
        var record = recoveredFacts.record
        record.rewards = ProgressStore(folder: folders.make(), device: "b", cloud: nil).apply(recoveredFacts)
        #expect(record.rewards == atTheTime)
        #expect(record.recovered == true)
        #expect(record.distance == 34_200)

        // And goes into history like any other ride, samples and all, ready for Strava or a .tcx file.
        let saved = try JSONDecoder().decode(RideRecord.self, from: JSONEncoder().encode(record))
        #expect(saved.recovered == true)
        #expect(TCX.document(saved, samples: back.samples).contains("Watts>"))
    }

    /// A long ride writes less often, and no more digits than a file of it would hold.
    @Test func aLongRidesCheckpointsAreFewerAndSmaller() throws {
        #expect(RideCheckpoint.interval(elapsed: 90) == .seconds(30) && RideCheckpoint.interval(elapsed: 3600) == .seconds(30))
        #expect(RideCheckpoint.interval(elapsed: 7200) == .seconds(60) && RideCheckpoint.interval(elapsed: 36_000) == .seconds(120))
        let samples = (0..<600).map { i in
            let x = Double(i)
            var s = RideSample(t: x + sin(x) / 20, p: 200, c: 90, hr: 140, v: 9 + sin(x) / 3, d: x * 9.123456789, e: 20 + cos(x) * 7, tw: 210)
            (s.lat, s.lon) = (51.5 + sin(x) / 100, -0.12 + cos(x) / 100)
            return s
        }
        let url = folders.make().appendingPathComponent("current-ride.json")
        #expect(RideCheckpoint.write(RideCheckpoint(savedAt: Date(), facts: sampleFacts(), samples: samples), to: url))
        let back = try #require(RideCheckpoint.read(from: url)).samples
        #expect(zip(back, samples).allSatisfy { abs($0.t - $1.t) < 0.001 && abs($0.d - $1.d) < 0.006 && abs($0.v - $1.v) < 0.006
            && abs($0.lat! - $1.lat!) < 1e-7 })
        #expect(try Double(Data(contentsOf: url).count) < Double(JSONEncoder().encode(samples).count) * 0.8)
    }

    @Test func olderRidesDecodeWithoutTheRecoveredMark() throws {
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(sampleFacts().record)) as! [String: Any]
        json["recovered"] = nil
        let r = try JSONDecoder().decode(RideRecord.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(r.recovered == nil)
    }

    @Test func aLeftoverCheckpointWaitsUntilSavedOrDiscarded() async throws {
        let base = folders.make()
        let crashed = RideCheckpoint(savedAt: Date(), facts: sampleFacts(), samples: Array(hour().prefix(600)))
        let running = RideCheckpoints(base: base)
        running.save(crashed)
        running.flush()
        #expect(FileManager.default.fileExists(atPath: running.current.path))

        // Next launch: it's set aside for the home screen.
        let relaunched = RideCheckpoints(base: base)
        let found = await relaunched.interrupted()
        #expect(found.map(\.id) == [crashed.id])
        #expect(!FileManager.default.fileExists(atPath: relaunched.current.path))

        // A new ride checkpoints without touching it.
        let next = RideCheckpoint(savedAt: Date(), facts: sampleFacts(placing: 2), samples: [])
        relaunched.save(next)
        relaunched.clear()
        relaunched.flush()
        #expect(!FileManager.default.fileExists(atPath: relaunched.current.path))
        #expect(try FileManager.default.contentsOfDirectory(atPath: relaunched.folder.path).count == 1)

        // Saved or discarded, it's gone.
        relaunched.remove(crashed.id)
        #expect(await relaunched.interrupted().isEmpty)
    }

    @Test func aCheckpointNeverOutlivesTheRideThatEnded() {
        let checkpoints = RideCheckpoints(base: folders.make())
        // A checkpoint queued just before the ride ended lands before the delete, never after it.
        for _ in 0..<5 {
            checkpoints.save(RideCheckpoint(savedAt: Date(), facts: sampleFacts(), samples: hour()))
            checkpoints.clear()
        }
        checkpoints.flush()
        #expect(!FileManager.default.fileExists(atPath: checkpoints.current.path))
    }

    @Test func anUnreadableCheckpointIsSetAside() async throws {
        let base = folders.make()
        let checkpoints = RideCheckpoints(base: base)
        try Data("{ \"savedAt\": 1".utf8).write(to: checkpoints.current)
        #expect(await checkpoints.interrupted().isEmpty)
        #expect(!FileManager.default.fileExists(atPath: checkpoints.current.path))
    }
}
