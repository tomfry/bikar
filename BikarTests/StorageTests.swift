import Foundation
import Testing
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// XP and records survive app updates and crashes.
struct StorageTests {
    @Test func olderProgressFilesStillDecode() throws {
        // A file from a version that had fewer fields: what it has is kept, the rest take their defaults.
        let p = try JSONDecoder().decode(Progress.self, from: Data(#"{"xp": 1234, "rideCount": 7}"#.utf8))
        #expect(p.xp == 1234)
        #expect(p.rideCount == 7)
        #expect(p.weeklyGoalKm == 50)
    }

    @Test func olderProfilesStillLoad() throws {
        // A profile saved before year of birth and gender: everything it had is kept, and both are "not given".
        let old = try JSONDecoder().decode(RiderProfile.self, from: Data(#"{"name": "Sam", "ftp": 265, "weightKg": 76.5, "maxHR": 182}"#.utf8))
        #expect(old.name == "Sam")
        #expect(old.ftp == 265)
        #expect(old.weightKg == 76.5)
        #expect(old.maxHR == 182)
        #expect(old.birthYear == nil)
        #expect(old.gender == nil)
        #expect(old.ageBand() == nil)
        // Even fewer keys: the rest take their defaults.
        let older = try JSONDecoder().decode(RiderProfile.self, from: Data(#"{"ftp": 200}"#.utf8))
        #expect(older.ftp == 200)
        #expect(older.weightKg == RiderProfile().weightKg)
        // The new fields round-trip, and the band follows the year.
        var p = old
        p.birthYear = 1981
        p.gender = .woman
        let back = try JSONDecoder().decode(RiderProfile.self, from: JSONEncoder().encode(p))
        #expect(back == p)
        #expect(back.ageBand(in: 2026) == .forties)
        #expect(back.ageBand(in: 2031) == .fifties)
        // A year out of range, or a gender this version doesn't know, counts as not given; the rest still loads.
        let odd = try JSONDecoder().decode(RiderProfile.self, from: Data(#"{"name": "Ann", "ftp": 230, "weightKg": 60, "maxHR": 190, "birthYear": 1850, "gender": "X"}"#.utf8))
        #expect(odd.name == "Ann")
        #expect(odd.ftp == 230)
        #expect(odd.birthYear == nil)
        #expect(odd.gender == nil)
    }

    @Test func aSavedRaceSwitchesBetweenItsRankings() throws {
        // A Cat B race as the ride keeps it, and the age rankings this device kept for it. Gender ranks nothing (riders'
        // genders from older cards are kept but never make a ranking).
        func row(_ id: String, _ p: Int, you: Bool = false) -> ResultRow {
            ResultRow(id: id, name: id, emoji: "", colorHex: 0, isUser: you, time: 900 + Double(p), position: p)
        }
        let results = [row("ann", 1), row("bob", 2), row("me", 3, you: true), row("dev", 4), row("eve", 5)]
        let ride = UUID()
        defer { RankingBook.remove(ride) }
        let genders: [String: RiderGender] = ["ann": .woman, "me": .woman, "eve": .woman, "bob": .man]
        let bands: [String: AgeBand] = ["bob": .forties, "me": .forties, "eve": .fifties]
        let standings = results.map { r in
            Standing(id: r.id, name: r.name, flag: "", category: "B", isYou: r.isUser, isBot: false, position: r.position, points: 0,
                     time: r.time, progress: 0, eliminatedOnLap: nil, note: nil, gender: genders[r.id], ageBand: bands[r.id])
        }
        RankingBook.save(standings, raceCategory: .b, myAgeBand: .forties, for: ride)
        let book = try #require(RankingBook.entry(for: ride))
        #expect(book.choices == [.race, .age(.forties)])
        #expect(book.places(results) == "3rd Cat B · 2nd 40–49")
        #expect(book.results(results, in: .age(.forties)).map(\.id) == ["bob", "me"])
        #expect(book.results(results, in: .race) == results)
        RankingBook.remove(ride)
        #expect(RankingBook.entry(for: ride) == nil)
    }

    @Test func aBrokenFileFallsBackToTheBackupAndIsKept() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        let url = dir.appendingPathComponent("progress.json")
        var p = Progress()
        p.xp = 500
        SafeFile.write(try JSONEncoder().encode(p), to: url)
        p.xp = 900
        SafeFile.write(try JSONEncoder().encode(p), to: url)
        #expect(SafeFile.read(Progress.self, from: url)?.xp == 900)

        // Half a file (a crash mid-write on an older version): the backup is used, the broken file kept.
        try Data("{ \"xp\": 9".utf8).write(to: url)
        #expect(SafeFile.read(Progress.self, from: url)?.xp == 500)
        #expect(try fm.contentsOfDirectory(atPath: dir.path).contains { $0.contains("unreadable") })
        // The next save doesn't touch the good backup.
        p.xp = 950
        SafeFile.write(try JSONEncoder().encode(p), to: url)
        #expect(SafeFile.read(Progress.self, from: url)?.xp == 950)
        #expect(SafeFile.read(Progress.self, from: url.appendingPathExtension("bak"))?.xp == 500)
    }
}
