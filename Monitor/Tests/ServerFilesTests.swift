import Foundation
import Observation
import Testing
import BikarCore

/// What the server keeps on disk, and what it holds of what riders send it.
@Suite(.serialized) struct ServerFilesTests {
    /// A records.json that doesn't read is kept, not written over with an empty one.
    @Test func aFileThatDoesntReadIsKept() throws {
        let dir = try TemporaryFolder()
        let was = Data(#"{"laps":{"city":[{"name":"Ash","ti"#.utf8)
        try was.write(to: dir.file("records.json"))
        #expect(ServerFiles.load(RaceBook.self, "records.json", in: dir.url) == nil)
        ServerFiles.save(RaceBook(), "records.json", in: dir.url)
        ServerFiles.finish()
        let aside = try #require(dir.names.first { $0.hasPrefix("records.json.unreadable-") })
        #expect(try Data(contentsOf: dir.file(aside)) == was)
        #expect(ServerFiles.load(RaceBook.self, "records.json", in: dir.url) != nil)
        #expect(ServerFiles.problems().contains { $0.contains(aside) })
    }

    @Test func noFileIsNoProblem() throws {
        let dir = try TemporaryFolder()
        #expect(ServerFiles.load(RaceBook.self, "records.json", in: dir.url) == nil)
        #expect(dir.names.isEmpty)
    }

    @Test func oneRiderCantFillTheMemory() {
        var heard = HeardCrossings()
        func m(_ race: UInt64, _ lap: Int) -> CrossingMsg { CrossingMsg(race: race, kind: .lap, index: 0, lap: lap, time: Double(lap)) }
        let first = heard.add(m(1, 0), from: "a"), again = heard.add(m(1, 0), from: "a")
        #expect(first && !again, "heard again, counted once")
        for lap in 0..<HeardCrossings.perRider * 2 { heard.add(m(1, lap), from: "a") }
        #expect(heard[1]["a"]?.count == HeardCrossings.perRider)
        for race in 2..<100 { heard.add(m(UInt64(race), 0), from: "a") }
        #expect(heard.races.count == HeardCrossings.racesPerRider)
        // Anyone else's still count, in that race and any other.
        let same = heard.add(m(1, 3), from: "b"), other = heard.add(m(500, 0), from: "b")
        #expect(same && other)
        heard.keep([1])
        #expect(Array(heard.races.keys) == [1])
        let later = heard.add(m(200, 0), from: "a")
        #expect(later, "room again once old races are gone")
    }

    @MainActor @Test func ridersAreFoundByAnyOfTheirWords() throws {
        let riders = ServerShots.busy().riders
        let one = try #require(riders.first)
        #expect(RiderFilter().of(riders).count == riders.count)
        #expect(RiderFilter(search: one.name.lowercased()).of(riders).contains { $0.key == one.key })
        #expect(RiderFilter(search: "\(one.name) no-such-word").of(riders).isEmpty)
        let bots = RiderFilter(who: .bots).of(riders), people = RiderFilter(who: .people).of(riders)
        #expect(bots.allSatisfy(\.isBot) && !bots.isEmpty)
        #expect(bots.count + people.count == riders.count)
    }

    /// Switched on but not started, the window doesn't say "Relaying".
    @MainActor @Test func aRelayThatIsntRunningIsntSaidToBe() {
        let model = MonitorModel(running: false)
        #expect(!model.relayRuns && !model.relayReachable)
        #expect(!model.relayWords.hasPrefix("Relaying"))
    }

    /// A relay that starts at a later try takes the line off the menu bar's icon: what it reads has changed.
    @MainActor @Test func aRelayThatStartsLaterIsSeen() {
        let model = MonitorModel(running: false), was = Flag()
        withObservationTracking { _ = model.relayLook } onChange: { was.set() }
        model.pose(riders: [], races: [], book: RaceBook(), stats: model.stats, snap: NetSnapshot(), relay: NetSnapshot(), history: [], log: [], commentary: [:])
        #expect(was.isSet && model.relayRuns)
    }

    private final class Flag: @unchecked Sendable {
        private let lock = NSLock()
        private var on = false
        var isSet: Bool { lock.withLock { on } }
        func set() { lock.withLock { on = true } }
    }

    @Test func oneRidersResultsCantFillTheMemory() {
        var heard = HeardResults()
        func m(_ race: UInt64, place: Int = 1) -> ResultMsg {
            ResultMsg(race: race, map: "city", mode: "scratch", name: "Ash", flag: "GB", category: "B", time: 60, laps: 1, place: place,
                      points: 0, avgPower: 200, best20: 0, best5: 0)
        }
        heard.add(m(1), from: "b")
        for race in 1...UInt64(HeardResults.racesPerRider) { heard.add(m(race), from: "a") }
        #expect((1...UInt64(HeardResults.racesPerRider)).allSatisfy { heard[$0]["a"] != nil }, "every one of a busy rider's kept")
        heard.add(m(1, place: 2), from: "a")
        #expect(heard[1]["a"]?.place == 2, "put right, and nothing lost for it")
        #expect(heard[2]["a"] != nil)
        for race in 1_000..<UInt64(2_000) { heard.add(m(race), from: "a") }
        #expect((1..<UInt64(2_000)).count { heard[$0]["a"] != nil } == HeardResults.racesPerRider)
        #expect(heard[1_999]["a"] != nil)
        #expect(heard[1]["b"] != nil, "nobody else's goes")
        heard.keep([1])
        #expect(heard[1_999].isEmpty && heard[1].count == 1)
    }

    /// Every pane in the View menu has its own title and symbol, and launch arguments know them by name.
    @Test func everyPaneIsNamed() {
        #expect(Set(Pane.listed.map(\.title)).count == Pane.listed.count)
        #expect(Set(Pane.listed.map(\.symbol)).count == Pane.listed.count)
        #expect(Pane(named: "settings") == .settings)
        #expect(Pane(named: "nonsense") == nil)
    }
}
