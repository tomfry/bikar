import Foundation
import Testing
import BikarCore

struct RaceBoardTests {
    private let race = EventSpec(mode: .elimination, mapID: "harbour", laps: 4, start: Date(timeIntervalSince1970: 1_800_000_000), minutes: 30)

    private func line(_ lap: Int, _ t: Double) -> CrossingMsg { CrossingMsg(race: 1, kind: .lap, index: lap, lap: lap, time: t) }

    /// Who's out, by the board, with only `heard` in sight.
    private func out(_ b: inout RaceBoard, _ heard: [String], pen: Set<String> = [], _ crossed: [String: [CrossingMsg]], at t: Double, progress: Double) -> Set<String> {
        let riding = heard.map {
            (Entrant(id: $0, name: $0, flag: "", category: "B", isYou: false, isBot: false, progress: progress, crossings: crossed[$0] ?? []), pen.contains($0))
        }
        return Set(b.standings(race, riding: riding, results: [:], crossings: crossed, leavesOut: { _ in false }, now: t)
            .filter { $0.eliminatedOnLap != nil }.map(\.id))
    }

    @Test func aDropoutDoesntPutTheNextRiderOut() {
        var b = RaceBoard()
        var crossed: [String: [CrossingMsg]] = [:]
        // One rider never leaves the pen, and isn't in the race.
        let start = out(&b, ["a", "b", "c", "x", "p"], pen: ["p"], crossed, at: 590, progress: 5_880)
        crossed = ["a": [line(1, 600)], "b": [line(1, 601)], "c": [line(1, 603)]]
        // X, last on the road, goes quiet: C is the last one heard to cross, but not out.
        let quiet = out(&b, ["a", "b", "c", "p"], pen: ["p"], crossed, at: 604, progress: 5_930)
        crossed["x"] = [line(1, 606)]
        let back = out(&b, ["a", "b", "c", "x", "p"], pen: ["p"], crossed, at: 610, progress: 5_990)
        #expect(start.isEmpty && quiet.isEmpty && back == ["x"])
    }

    @Test func aRaceThatsGoneIsForgotten() {
        var b = RaceBoard()
        _ = out(&b, ["a", "b"], [:], at: 10, progress: 50)
        #expect(b.races == [race.race64])
        b.keep([race.race64, 5])
        #expect(b.races == [race.race64])
        b.keep([5])
        #expect(b.races.isEmpty)
    }
}
