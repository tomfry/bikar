import Foundation
import BikarCore

/// A private race on a map, made exactly as Bikar's own Private race page makes one (`PrivateCode`, `RaceLink`): the
/// code, the link in the message, and the link the QR code holds, which opens the race in Bikar.
///
/// On a map file (yours, or a rider's) the code carries the first 12 bytes of the map's ID and the route's place in
/// map.json, and the links carry the whole ID and, if you give one, where friends can download it; on one of Bikar's
/// own maps it carries the route's network number.
struct RaceMaker: Equatable {
    /// When the race starts.
    enum Start: Hashable {
        /// When everyone in the pen is ready.
        case ready
        /// Once this many riders are in the pen (or sooner, if everyone there is ready).
        case riders(Int)
        /// At a set time.
        case at(Date)
    }

    /// The map the race is on.
    enum Map: Equatable {
        /// One of Bikar's own routes, by its network number (every phone has it).
        case bikar(index: Int, designID: String)
        /// A map file: its whole ID (64 hex digits) and the route's place among its routes.
        case file(mapID: String, route: Int)

        var mapID: String? { if case .file(let id, _) = self { id } else { nil } }
    }

    /// The race made.
    struct Race: Equatable {
        let code: String
        let parts: RaceLink.Parts
        let mode: RideMode
        let laps: Int
        let start: Start
        let map: Map
        /// The QR code's text: the link the app opens.
        var appLink: URL { RaceLink.app(parts) }
        /// The link for messages: bikar.app's page, which offers the app and the map and opens the race.
        var webLink: URL { RaceLink.web(parts) }
    }

    var mode: RideMode = .scratch
    var laps = 3
    var start: Start = .ready

    /// The kinds of race to choose from: as Bikar's page offers.
    static let modes = RideMode.allCases.filter { $0 != .ghost && $0 != .freeRide }

    /// The most laps a code can hold, and riders a race can wait for.
    static let maxLaps = 40
    static let maxRiders = 40

    /// The map a route is raced on: a map file's route by its place in map.json, or a route of Bikar's own maps by its
    /// network number (only its multiplayer routes can be raced). Nil if this route can't have a private race, or the map
    /// doesn't check out.
    static func map(_ report: MapReport, routeID: String, builtIn: Bool) -> Map? {
        guard report.ok, let route = report.routes.first(where: { $0.id == routeID }) else { return nil }
        if builtIn {
            guard let d = MapLibrary.find(route.id), MapLibrary.isMultiplayer(d.id), d.index > 0 else { return nil }
            return .bikar(index: d.index, designID: d.id)
        }
        guard let id = report.contentHash?.hex else { return nil }
        // Its place among the routes as the app has them (map.json's order): what Bikar's own page puts in the code.
        let designs = report.wadDesigns
        guard let i = designs.firstIndex(where: { $0.id == route.designID }), i <= 31 else { return nil }
        return .file(mapID: id, route: i)
    }

    /// The race's code and links. `download` is where friends without the map can get its file (https), if anywhere.
    func make(on map: Map, download: URL?, now: Date = Date(), nonce: UInt16 = .random(in: 0...UInt16.max)) -> Race? {
        let raceLaps = mode.isRace ? min(max(laps, 1), Self.maxLaps) : 0
        let (when, waits): (Date, Int?) = switch start {
        case .ready: (now, 0)
        case .riders(let n): (now, min(max(n, 2), Self.maxRiders))
        case .at(let date): (date, nil)
        }
        let code: String?
        let parts: (String) -> RaceLink.Parts
        switch map {
        case .bikar(let index, _):
            code = PrivateCode.make(mode: mode, mapIndex: index, laps: raceLaps, start: when, nonce: nonce, waitFor: waits)
            parts = { RaceLink.Parts(code: $0) }
        case .file(let id, let route):
            code = PrivateCode.makeCustom(mode: mode, mapID: id, route: route, laps: raceLaps, start: when, nonce: nonce, waitFor: waits)
            parts = { RaceLink.Parts(code: $0, mapID: id, download: download) }
        }
        guard let code else { return nil }
        return Race(code: code, parts: parts(code), mode: mode, laps: raceLaps, start: start, map: map)
    }

    /// Reads a made code back as a phone would before it has the map: whether it names this map, route, kind of race,
    /// laps and start. A check that what's shared is what was asked for.
    static func verify(_ race: Race) -> Bool {
        guard let invite = PrivateCode.invite(race.code) else { return false }
        guard invite.mode == race.mode, invite.laps == race.laps else { return false }
        switch (race.map, invite.map) {
        case (.file(let id, let route), .custom(let prefix, let r)):
            guard id.hasPrefix(prefix.hex), r == route else { return false }
        case (.bikar(let index, _), .bikar(let i)):
            guard index == i else { return false }
        default:
            return false
        }
        switch race.start {
        case .ready: return invite.waitFor == 0
        case .riders(let n): return invite.waitFor == min(max(n, 2), maxRiders)
        case .at(let date): return invite.waitFor == nil && abs(invite.start.timeIntervalSince(date)) < 60
        }
    }

    /// The download address typed, if it's one a race can carry (https, with a host); nil for an empty field too.
    static func address(_ typed: String) -> URL? { RaceLink.downloadAddress(typed.trimmingCharacters(in: .whitespacesAndNewlines)) }

    /// Why the typed download address can't be used, if it can't.
    static func addressProblem(_ typed: String) -> String? {
        let t = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty || address(t) != nil ? nil : "A download address starts with https:// (or leave it empty)."
    }

    /// When the race starts, in words.
    static func startText(_ start: Start) -> String {
        switch start {
        case .ready: "Starts when everyone in the pen is ready"
        case .riders(let n): "Starts when \(n) riders are in, or sooner if everyone's ready"
        case .at(let d):
            "Starts \(d.formatted(date: Calendar.current.isDateInToday(d) ? .omitted : .abbreviated, time: .shortened))"
        }
    }

    /// How long the code can be joined with.
    static func lasts(_ start: Start) -> String {
        switch start {
        case .ready, .riders: "The code works for three hours."
        case .at: "The pen opens ten minutes before the start."
        }
    }

    /// The message Share sends: the race, when it starts, how to get the map, the link and the code.
    static func message(_ race: Race, mapName: String, routeName: String) -> String {
        let what = race.laps > 0 ? "\(race.mode.title), \(race.laps) lap\(race.laps == 1 ? "" : "s") of \(routeName)" : "\(race.mode.title) on \(routeName)"
        var s = "Race me on Bikar: \(what). \(startText(race.start))."
        if race.map.mapID != nil {
            s += race.parts.download != nil
                ? " It's on a map I made, \(mapName), and the link gets it for you."
                : " It's on a map I made, \(mapName): open its file (sent with this) in Bikar to add it."
            s += " Join at \(race.webLink.absoluteString) or enter the code \(race.code) in Private race (on the newest Bikar)."
        } else {
            s += " Join at \(race.webLink.absoluteString) or enter the code \(race.code) in Private race."
        }
        return s + " Got Bikar? \(race.appLink.absoluteString)"
    }
}
