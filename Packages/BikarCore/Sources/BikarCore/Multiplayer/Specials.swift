import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A special: a one-off event that bikar.app's status file puts on the calendar (`specials`, docs/status-file.md),
/// such as a Saturday grand prix or a group ride with the maintainers. It takes the place of the calendar's own event
/// in its half-hour slot, so riders who know about it aren't split between it and the regular race.
///
/// Everything that defines the race is in its fields, and its id goes into the race id, so every app that reads the
/// same file works out the same race, with no server, exactly as the calendar does from the clock. An app that hasn't
/// read the file (or doesn't have the special's map) rides the regular event in that slot instead.
public struct SpecialEvent: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var about: String
    public var start: Date
    public var mode: RideMode
    public var mapID: String
    /// Laps for a race (0 for a ride by time, or for a race given in km until the map is known).
    public var laps: Int
    /// A race's distance, when the file gives km rather than laps: the laps are worked out from the map (`resolved`).
    public var km: Double?
    /// Minutes for a ride by time (group rides, group workouts, free rides).
    public var minutes: Int
    public var workout: IntervalStyle?
    public var link: URL?

    /// What a special adds to the calendar event it becomes: its id (which goes into the race id) and its words.
    public struct Tag: Codable, Hashable, Sendable {
        public var id: String
        public var title: String
        public var about: String
        public var link: URL?
    }

    /// The calendar event this special is (resolve it first: `resolved`).
    public var event: EventSpec {
        var e = EventSpec(mode: mode, mapID: mapID, laps: laps, start: start, minutes: laps > 0 ? 0 : minutes, workout: workout)
        e.special = Tag(id: id, title: title, about: about, link: link)
        return e
    }

    // MARK: Reading

    public static let maxCount = 50
    public static let titleLimit = 40
    public static let aboutLimit = 240
    /// The modes a special can be: any ride with others but the ghost race (which is you against your own laps).
    public static let modes: [String: RideMode] = Dictionary(uniqueKeysWithValues: RideMode.allCases.filter { $0 != .ghost }.map { ("\($0)", $0) })

    /// One special as the file writes it, every field optional so a bad one is left out with a reason.
    public struct Raw: Decodable, Sendable {
        public var id: String?
        public var title: String?
        public var about: String?
        public var start: String?
        public var ride: String?
        public var map: String?
        public var laps: Int?
        public var km: Double?
        public var minutes: Int?
        public var workout: String?
        public var link: String?
    }

    /// Reads a list of specials, leaving out (and saying why) any that don't make sense. Whether the map is one this
    /// app has is decided when the calendar is asked, since a downloaded map can arrive later.
    public static func read(_ raws: [Raw?]) -> (specials: [SpecialEvent], problems: [String]) {
        var out: [SpecialEvent] = [], problems: [String] = []
        for (i, raw) in raws.prefix(maxCount).enumerated() {
            let name = "specials[\(i)]"
            guard let raw else { problems.append("\(name): unreadable; left out"); continue }
            switch make(raw) {
            case .success(let s):
                if out.contains(where: { $0.id == s.id }) {
                    problems.append("\(name): the id \"\(s.id)\" is already used; left out")
                } else if let other = out.first(where: { $0.start == s.start }) {
                    problems.append("\(name): \"\(other.id)\" already has that slot; left out")
                } else {
                    out.append(s)
                }
            case .failure(let why):
                problems.append("\(name)\(raw.id.map { " (\($0.prefix(48)))" } ?? ""): \(why.message); left out")
            }
        }
        if raws.count > maxCount { problems.append("specials: only the first \(maxCount) are read") }
        return (out, problems)
    }

    public struct Problem: Error { public let message: String; public init(_ m: String) { message = m } }

    public static func make(_ raw: Raw) -> Result<SpecialEvent, Problem> {
        let id = raw.id?.trimmingCharacters(in: .whitespaces) ?? ""
        guard !id.isEmpty, id.count <= 48, id.range(of: #"^[a-z0-9]+(-[a-z0-9]+)*$"#, options: .regularExpression) != nil else {
            return .failure(Problem("needs an id of lowercase letters, digits and single hyphens, like \"london-gp-2026-11\""))
        }
        let title = raw.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !title.isEmpty, title.count <= titleLimit else { return .failure(Problem("needs a title of up to \(titleLimit) characters")) }
        let about = raw.about?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard about.count <= aboutLimit else { return .failure(Problem("about is longer than \(aboutLimit) characters")) }
        guard let text = raw.start, let start = parseDate(text) else {
            return .failure(Problem("start isn't a date and time like \"2026-11-21T14:00:00Z\""))
        }
        let t = start.timeIntervalSince1970
        guard t.truncatingRemainder(dividingBy: EventCalendar.slot) == 0 else {
            return .failure(Problem("starts at \(text), which isn't on the hour or half past (the calendar's slots)"))
        }
        if EventCalendar.isSeriesSlot(start) {
            return .failure(Problem("19:00 UTC is the weekly series' slot"))
        }
        if Worlds.isSlot(start) {
            return .failure(Problem("the last Saturday of the month at 18:00 UTC is the World Championships' slot"))
        }
        guard let rideName = raw.ride, let mode = modes[rideName] else {
            return .failure(Problem("ride is \(raw.ride.map { "\"\($0)\"" } ?? "missing"), not one of \(modes.keys.sorted().joined(separator: ", "))"))
        }
        let map = raw.map?.trimmingCharacters(in: .whitespaces) ?? ""
        guard !map.isEmpty, map.count <= 80 else { return .failure(Problem("needs a map")) }
        var laps = 0, minutes = 0, distance: Double?
        if mode.isRace {
            if let l = raw.laps {
                guard (1...200).contains(l) else { return .failure(Problem("laps must be 1 to 200")) }
                laps = l
            } else if let km = raw.km {
                guard km.isFinite, (1...300).contains(km) else { return .failure(Problem("km must be 1 to 300")) }
                // Turned into laps when the calendar is asked (`resolved`), from the map's lap: every app gets the same.
                distance = km
            } else {
                return .failure(Problem("a race needs laps (or km)"))
            }
        } else {
            guard let m = raw.minutes, (15...240).contains(m) else { return .failure(Problem("a \(mode.title.lowercased()) needs minutes, 15 to 240")) }
            minutes = m
        }
        var workout: IntervalStyle?
        if mode == .groupWorkout {
            guard let w = raw.workout, let style = IntervalStyle(rawValue: w) else {
                return .failure(Problem("a group workout needs a workout: \(IntervalStyle.allCases.map(\.rawValue).joined(separator: ", "))"))
            }
            workout = style
        }
        var link: URL?
        if let s = raw.link?.trimmingCharacters(in: .whitespaces), !s.isEmpty {
            guard let url = URL(string: s), url.scheme?.lowercased() == "https", url.host?.isEmpty == false else {
                return .failure(Problem("link \"\(s.prefix(80))\" isn't an https link"))
            }
            link = url
        }
        return .success(SpecialEvent(id: id, title: title, about: about, start: start, mode: mode, mapID: map, laps: laps,
                                     km: distance, minutes: minutes, workout: workout, link: link))
    }

    /// "2026-11-21T14:00:00Z", or with an offset ("+01:00"), with or without seconds.
    public static func parseDate(_ s: String) -> Date? {
        let s = s.trimmingCharacters(in: .whitespaces)
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        if let d = f.date(from: s) { return d }
        // Without seconds: "2026-11-21T14:00Z".
        if s.count >= 16, let colon = s.index(s.startIndex, offsetBy: 16, limitedBy: s.endIndex) {
            return f.date(from: String(s[..<colon]) + ":00" + String(s[colon...]))
        }
        return nil
    }

    /// The special as the calendar rides it: a distance in km becomes laps of the map (the calendar's own rounding),
    /// once the map is known. Nil if this app doesn't have the map.
    public var resolved: SpecialEvent? {
        guard MapLibrary.find(mapID) != nil else { return nil }
        guard let km, laps == 0 else { return self }
        var s = self
        s.laps = EventCalendar.race(mode, mapID, km: km, start).laps
        return s
    }
}

/// A list element that may not decode: nil instead of failing the whole list, so one bad entry is left out alone.
public struct Lenient<T: Decodable>: Decodable {
    public let value: T?
    public init(from decoder: Decoder) throws { value = try? T(from: decoder) }
}

/// The specials in bikar.app's status file, for the Monitor and the `bikar` tool: their bots and calendars then ride
/// the same events as the app's riders. (The app reads the whole file: BikarApp's Services/AppStatus.swift.)
public enum SpecialsFeed {
    public static let liveURL = URL(string: "https://www.bikar.app/hubfs/bikar/app/status.json")!
    /// One session for every refresh (a session lives until it's invalidated, so a new one each time would leak).
    private static let session = URLSession(configuration: .ephemeral)

    private struct File: Decodable {
        var format: String?
        var version: Int?
        var specials: [Lenient<SpecialEvent.Raw>]?
    }

    /// The specials in a status file's bytes, or nil if it isn't one.
    public static func read(_ data: Data) -> (specials: [SpecialEvent], problems: [String])? {
        guard data.count <= 64 * 1024, let f = try? JSONDecoder().decode(File.self, from: data),
              f.format == "bikar-status", f.version == 1 else { return nil }
        return SpecialEvent.read((f.specials ?? []).map(\.value))
    }

    /// Reads the file (a local path, an address, or "live" for bikar.app's) and puts its specials on the calendar.
    /// Returns what it read, or a reason it couldn't; the calendar keeps what it had if the file can't be read.
    @discardableResult
    public static func refresh(from source: String = "live") async -> String {
        let url: URL
        if source == "live" {
            url = URL(string: liveURL.absoluteString + "?t=\(Int(Date().timeIntervalSince1970) / 900)")!
        } else if source.contains("://") {
            guard let u = URL(string: source) else { return "can't read \(source)" }
            url = u
        } else {
            url = URL(fileURLWithPath: (source as NSString).expandingTildeInPath)
        }
        let data: Data
        do {
            if url.isFileURL {
                data = try Data(contentsOf: url)
            } else {
                var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
                request.setValue("Bikar", forHTTPHeaderField: "User-Agent")
                data = try await session.data(for: request).0
            }
        } catch {
            return "couldn't read \(url.absoluteString): \(error.localizedDescription)"
        }
        guard let (specials, problems) = read(data) else { return "\(url.absoluteString) isn't a status file" }
        EventCalendar.specials = specials
        return "\(specials.count) special\(specials.count == 1 ? "" : "s")" + (problems.isEmpty ? "" : "; " + problems.joined(separator: "; "))
    }
}
