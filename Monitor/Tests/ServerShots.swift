import AppKit
import SwiftUI
import Testing
import BikarCore

/// Pictures of Bikar Server's window, pane by pane, with made-up riders and nothing running: no relay, no watcher, nothing
/// sent. Only when asked: `TEST_RUNNER_BIKAR_SHOTS=<folder> xcodebuild test … -scheme BikarToolsTests`.
@MainActor
struct ServerShots {
    nonisolated static let folder = ProcessInfo.processInfo.environment["BIKAR_SHOTS"]
    static let size = CGSize(width: 1360, height: 860)

    @Test(.enabled(if: folder != nil)) func everyPane() async throws {
        let to = URL(fileURLWithPath: try #require(Self.folder), isDirectory: true)
        try FileManager.default.createDirectory(at: to, withIntermediateDirectories: true)
        NSApplication.shared.setActivationPolicy(.prohibited)
        for name in ["overview", "live", "riders", "races", "records", "network", "activity", "bots", "settings"] {
            guard let pane = Pane(named: name) else { continue }
            let model = Self.busy()
            model.pane = pane
            try await shoot(MonitorView().environment(model), to.appendingPathComponent("server-\(name).png"))
        }
        // As it is when nobody's about.
        for name in ["riders", "races", "activity"] {
            let model = MonitorModel(running: false)
            model.pane = Pane(named: name)
            try await shoot(MonitorView().environment(model), to.appendingPathComponent("server-\(name)-empty.png"))
        }
    }

    /// Draws a view as a window would, in one that's never put on the screen.
    private func shoot(_ view: some View, _ file: URL) async throws {
        let host = NSHostingView(rootView: view.frame(width: Self.size.width, height: Self.size.height).preferredColorScheme(.dark))
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: Self.size), styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(1200))
        host.layoutSubtreeIfNeeded()
        let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        // See-through where the window's own ground would be: lay it over a dark one to look at it.
        try #require(rep.representation(using: .png, properties: [:])).write(to: file)
        window.contentView = nil
        window.close()
    }

    /// A server with a race on, riders on several courses and a few records.
    static func busy() -> MonitorModel {
        let model = MonitorModel(running: false)
        let courses = MapLibrary.multiplayerIDs.compactMap { MapLibrary.find($0) }
        guard let first = courses.first else { return model }
        let names = ["Ash", "Marta", "Jonas", "Priya", "Luc", "Sefa", "Wren", "Tomas", "Ines", "Kofi", "Yuki", "Bram", "Nell", "Oskar", "Dara", "Hugo", "Lena", "Milo", "Aoife", "Rafa"]
        let flags = ["🇬🇧", "🇵🇱", "🇩🇪", "🇮🇳", "🇫🇷", "🇹🇷", "🇳🇿", "🇨🇿", "🇵🇹", "🇬🇭"]
        let event = EventSpec(mode: .scratch, mapID: first.id, laps: 3, start: Date().addingTimeInterval(-1100)).race(for: .b)
        let id = event.race64
        func rider(_ i: Int) -> RiderRow {
            let racing = i < 9, d = racing ? first : courses[(i * 3) % courses.count], lap = MapLap.of(d)
            let km = racing ? 11.4 - Double(i) * 0.06 - (i > 3 ? 0.4 : 0) : Double(i) * 1.7, at = (km * 1000).truncatingRemainder(dividingBy: lap.length)
            var r = RiderRow(key: String(format: "%064x", i + 1), shortID: "K\(100 + i)", name: names[i], flag: flags[i % flags.count], category: racing ? "B" : ["A", "B", "C", "D"][i % 4],
                             mapIndex: d.index, mapName: d.name, mode: racing ? .scratch : .freeRide, race: racing ? id : 0, lap: Int(km * 1000 / lap.length), line: -1, s: at,
                             progressKm: km, speedKph: 31 + Double(i % 7), power: 210 + i * 7, wkg: 2.8 + Double(i % 6) * 0.35, cadence: 82 + i % 12, lane: 0,
                             matches: 0.2 + Double(i % 5) * 0.18, flags: i % 3 == 1 ? [.drafting] : [], linked: i % 4 != 3, viaRelay: i % 5 == 2, onLAN: i == 4,
                             rttMs: 18 + i * 6, seenAgo: Double(i % 3), endpoint: "—", app: "0.9.10", nameHidden: false, isBot: i % 3 == 2,
                             botOperator: i % 3 == 2 ? "SRV1" : nil, botStyle: i % 3 == 2 ? BotStyle.allCases[i % BotStyle.allCases.count] : nil)
            r.lapPos = at
            r.elevation = lap.road.elevation(line: -1, s: at)
            r.grade = lap.road.profile(-1).grade(at: at)
            r.ageBand = AgeBand.allCases[i % AgeBand.allCases.count]
            return r
        }
        let riders = names.indices.map(rider), racers = riders.filter { $0.race != 0 }
        var board = RaceBoard()
        let standings = board.standings(event, riding: racers.map { r in
            (Entrant(id: r.key, name: r.name, flag: r.flag, category: r.category, isYou: false, isBot: r.isBot, progress: r.progressKm * 1000, crossings: []), false)
        }, results: [:], crossings: [:], leavesOut: { _ in false }, now: 1100)
        let race = RaceView(id: id, title: event.title, subtitle: event.subtitle, event: event, riders: racers, standings: standings, raceTime: 1100, group: "demo", category: .b)
        var book = RaceBook()
        for (n, d) in courses.prefix(5).enumerated() {
            for i in 0..<5 { _ = book.add(.init(name: names[(n + i) % names.count], flag: flags[(n + i) % flags.count], category: "B", time: MapLap.of(d).length / (10.6 - Double(i) * 0.2), avgPower: 260 - i * 6, at: 1), map: d.id) }
        }
        let now = Date()
        for i in 0..<4 {
            book.add(.init(id: "\(i)", kind: [.race, .kom, .sprint, .race][i], at: now.timeIntervalSince1970 - Double(i) * 600, event: event.title, place: first.name, lap: 1,
                           name: names[i], flag: flags[i], category: "B", time: 1500 + Double(i) * 30))
        }
        var stats = ServerStats()
        stats.add(seconds: 41_000, bytes: 190_000_000, carried: 2, riders: names)
        var snap = NetSnapshot()
        snap.connected = 24
        snap.localPort = 51_820
        snap.health.state = .connected
        snap.dht.nodes = 412
        snap.dht.bootstrapped = true
        snap.bytesInPerSec = 18_400
        snap.bytesOutPerSec = 6_100
        var relay = NetSnapshot()
        relay.connected = 11
        relay.health.state = .connected
        relay.health.nat = .open
        relay.relay.seats = 15
        relay.relay.taken = 3
        relay.relayedBytes = 190_000_000
        var log: [LogLine] = [], history: [(Date, Int)] = []
        for (i, name) in names.enumerated() {
            let who = "\(flags[i % flags.count]) \(name)", at = now.addingTimeInterval(Double(-i * 47))
            switch i % 4 {
            case 0: log.append(LogLine(at: at, symbol: "person.fill.badge.plus", text: "\(who) is riding \(first.name) (free ride)"))
            case 1: log.append(LogLine(at: at, symbol: "stopwatch", text: "\(who) lapped \(first.name) in 19:4\(i % 10)"))
            case 2: log.append(LogLine(at: at, symbol: "mountain.2.fill", text: "\(who) crossed a summit (lap 2)"))
            default: log.append(LogLine(at: at, symbol: "exclamationmark.triangle", text: "The router didn't open the port"))
            }
        }
        for i in 0..<240 {
            let wave = 6 * sin(Double(i) / 22)
            history.append((now.addingTimeInterval(Double(i - 240)), 12 + Int(wave) + i / 60))
        }
        let call = LogLine(at: now, symbol: "bolt.horizontal.fill", text: "\(flags[0]) \(names[0]) and \(flags[1]) \(names[1]) go clear")
        model.pose(riders: riders, races: [race], book: book, stats: stats, snap: snap, relay: relay,
                   history: history, log: log, commentary: [id: [call]])
        return model
    }
}
