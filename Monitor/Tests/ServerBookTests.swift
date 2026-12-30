import Foundation
import ServiceManagement
import Testing
import BikarCore

/// The server's lap records and its tally of what it has relayed.
struct ServerBookTests {
    private func lap(_ name: String, _ time: Double, key: String? = nil) -> RaceBook.Lap {
        RaceBook.Lap(name: name, flag: "", category: "B", time: time, avgPower: 250, at: 1, key: key)
    }

    @Test func theFastestTenAreKept() {
        var b = RaceBook()
        for i in 0..<12 { _ = b.add(lap("Rider \(i)", 900 - Double(i)), map: "city") }
        #expect(b.laps["city"]?.count == RaceBook.kept)
        #expect(b.laps["city"]?.first?.name == "Rider 11")
        // Heard twice, counted once; too slow; the new record.
        let places = [lap("Rider 11", 889), lap("Slow", 2_000), lap("Quick", 880)].map { b.add($0, map: "city") }
        #expect(places == [nil, nil, 1])
    }

    /// A lap nobody could ride (21 seconds round a 10 km course) is refused: it would be the record for good.
    @Test func aLapNobodyCouldRideIsRefused() {
        #expect(!RaceBook.isPossible(21, length: 10_000))
        #expect(!RaceBook.isPossible(15, length: 100), "nor a lap of a few seconds, however short")
        #expect(RaceBook.isPossible(600, length: 10_000), "60 km/h is a fast lap")
        #expect(!RaceBook.isPossible(.nan, length: 10_000))
    }

    @Test func onesAlreadyKeptGo() {
        var b = RaceBook()
        _ = b.add(lap("Cheat", 21), map: "city")
        _ = b.add(lap("Honest", 700), map: "city")
        _ = b.add(lap("Elsewhere", 21), map: "a-map-long-gone")
        let first = b.dropImpossible { $0 == "city" ? 10_000 : nil }, again = b.dropImpossible { $0 == "city" ? 10_000 : nil }
        #expect(first && !again, "nothing more to save the second time")
        #expect(b.laps["city"]?.map(\.name) == ["Honest"])
        #expect(b.laps["a-map-long-gone"]?.count == 1, "a course this server doesn't know can't be judged")
    }

    @Test func aBarredRidersRecordsGo() {
        var b = RaceBook()
        _ = b.add(lap("One", 700, key: "aa"), map: "city")
        _ = b.add(lap("Two", 710, key: "bb"), map: "city")
        b.add(RaceBook.Win(id: "1|race", kind: .race, at: 1, event: "", place: "", name: "One", flag: "", category: "B", key: "aa"))
        let first = b.drop { key, _ in key == "aa" }, again = b.drop { key, _ in key == "aa" }
        #expect(first && !again)
        #expect(b.laps["city"]?.map(\.name) == ["Two"] && b.wins.isEmpty)
    }

    /// records.json as older servers write it, without riders' keys.
    @Test func anOlderBookStillReads() throws {
        let old = #"{"laps":{"city":[{"name":"One","flag":"","category":"B","time":700,"avgPower":250,"at":1}]},"day":"2026-12-01","wins":[]}"#
        let b = try JSONDecoder().decode(RaceBook.self, from: Data(old.utf8))
        #expect(b.laps["city"]?.first?.name == "One" && b.laps["city"]?.first?.key == nil)
    }

    @Test func aFasterWinnerReplacesTheOneHeardFirst() {
        var b = RaceBook()
        func win(_ name: String, _ time: Double) -> RaceBook.Win {
            RaceBook.Win(id: "1|kom|0|0", kind: .kom, at: 1, event: "", place: "", name: name, flag: "", category: "B", time: time)
        }
        let changed = [win("Late", 100), win("First", 99), win("Later", 101)].map { b.add($0) }
        #expect(changed == [true, true, false])
        #expect(b.wins.map(\.name) == ["First"])
    }

    @Test func theTallyNeverGoesBackwards() {
        var s = ServerStats()
        s.add(seconds: 10, bytes: 1_000, carried: 2, riders: ["a", "b"])
        s.add(seconds: -5, bytes: -1, carried: 1, riders: ["b"])
        s.add(seconds: .nan, bytes: 0, carried: 0, riders: [])
        #expect(s.all.bytes == 1_000 && s.all.riderSeconds == 20 && s.all.relaySeconds == 10 && s.all.peak == 2)
        #expect(s.ridersEver == 2 && s.today == s.all)
    }

    @Test func theLastSaveIsTheOneOnDisk() throws {
        let t = try TemporaryFolder()
        for i in 1...50 { ServerFiles.save([i], "n.json", in: t.url) }
        ServerFiles.finish()
        #expect(ServerFiles.load([Int].self, "n.json", in: t.url) == [50])
        let failed = LockedBox(false)
        ServerFiles.save([1], "n.json", in: t.file("nowhere")) { ok in failed.withLock { $0 = !ok } }
        ServerFiles.finish()
        #expect(failed.withLock { $0 }, "a write that fails says so, to be tried again")
    }
}

struct LoginItemTests {
    @Test func turnedOffInSystemSettingsIsSaid() throws {
        for failure in [nil, "Operation not permitted"] {
            let said = try #require(LoginItem.problem(on: true, status: .requiresApproval, failure: failure))
            #expect(said.contains("System Settings") && !said.contains("Applications folder"))
        }
        #expect(LoginItem.problem(on: true, status: .enabled, failure: nil) == nil)
        #expect(LoginItem.problem(on: true, status: .notRegistered, failure: "x")?.contains("Applications folder") == true)
        #expect(LoginItem.problem(on: false, status: .requiresApproval, failure: nil) == nil)
    }
}
