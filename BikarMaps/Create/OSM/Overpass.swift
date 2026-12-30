import CryptoKit
import Foundation
import simd

/// OpenStreetMap's data through the public Overpass API (Foundation only: the app and `bikar map from-gpx` share it).
///
/// Every query goes to one of the public servers, the next one when a server is busy or fails, backing off between
/// tries (5 s doubling to a minute, eight tries). However many queries there are, a server is asked at most once a second
/// (`OverpassPace`), and one that says when to come back (`Retry-After`) is left alone until then. A reply is kept in an
/// on-disk cache by the query's text for 30 days, so a map made again (or another map of the same place) asks nothing of
/// the servers. Sends the query, which is only places and kinds of thing, and a generic User-Agent: nothing about the map
/// or the person making it. Data © OpenStreetMap contributors (ODbL).
struct OverpassClient: Sendable {
    /// The public servers, tried in turn (three, so a route's whereabouts go to as few as will do).
    static let endpoints = [
        "https://overpass-api.de/api/interpreter",
        "https://overpass.kumi.systems/api/interpreter",
        "https://overpass.private.coffee/api/interpreter",
    ]
    static let userAgent = "Bikar Maps"

    /// Where replies are kept, one file per query (`<sha256 of the query>.json`); nil keeps nothing.
    var cache: URL?
    /// The oldest a kept reply may be and still be used (seconds); after that the servers are asked again.
    var keptFor: TimeInterval = 30 * 86_400
    /// Notes how old the data used is.
    var age: OSMAge?
    /// When each server may next be asked, shared by every client in the app.
    var pace: OverpassPace = .shared
    var endpoints: [String] = OverpassClient.endpoints
    var tries = 8
    /// Seconds before the second try; doubled each time after, up to `longestWait`.
    var firstWait: Double = 5
    var longestWait: Double = 60
    /// The longest a server may take over one reply, all of it, before the next is asked (a busy server can hold a
    /// request open for many minutes).
    var replyWithin: Double = 200
    /// Told when a server didn't answer and another is about to be asked (what went wrong, in plain words).
    var onRetry: (@Sendable (String) -> Void)?

    init(cache: URL?, age: OSMAge? = nil, onRetry: (@Sendable (String) -> Void)? = nil) {
        self.cache = cache
        self.age = age
        self.onRetry = onRetry
    }

    enum Failure: Error, CustomStringConvertible {
        case gaveUp(String)
        var description: String {
            switch self {
            case .gaveUp(let why): "OpenStreetMap's servers didn't answer (\(why)). Check the Mac is online and try again in a few minutes."
            }
        }
    }

    /// Where a query's reply is cached.
    func cacheFile(_ ql: String) -> URL? {
        cache?.appendingPathComponent(SHA256.hash(data: Data(ql.utf8)).map { String(format: "%02x", $0) }.joined() + ".json")
    }

    /// A query's kept reply, if there's one that isn't too old.
    private func kept(_ ql: String) -> Data? {
        guard let file = cacheFile(ql),
              let written = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date,
              // (A date to come is a clock that's been put right since: there's no telling how old it is.)
              case -60...keptFor = Date().timeIntervalSince(written),
              let data = try? Data(contentsOf: file), !data.isEmpty else { return nil }
        age?.note(OSMAge.date(data) ?? written)
        return data
    }

    /// The reply to an Overpass QL query (`[out:json]`), as its JSON: from the cache if it's there, otherwise from the
    /// servers (then cached). `mustHave`: text a whole reply is likely to hold (`"way"` along a route, which is
    /// mostly on roads): a server that answers without it may be at fault, so another is asked, and what they agree on
    /// is taken (a straight line over a lake or a moor has no roads by it). Throws `CancellationError` when the task is
    /// cancelled.
    func query(_ ql: String, mustHave: String? = nil) async throws -> Data {
        if let data = kept(ql) { return data }
        var wait = firstWait
        var last = "no reply"
        // The servers that answered with nothing.
        var without = Set<URL>()
        for attempt in 0..<max(tries, 1) {
            try Task.checkCancellation()
            // The next server in turn that hasn't asked to be left alone (or the first that may be asked again).
            let turn = (0..<endpoints.count).map { URL(string: endpoints[(attempt + $0) % endpoints.count])! }
            let url = try await pace.turn(turn)
            var req = URLRequest(url: url, timeoutInterval: 120)
            req.httpMethod = "POST"
            // Nothing kept from one query to the next that a server could know this Mac by.
            req.httpShouldHandleCookies = false
            req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
            req.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
            req.httpBody = Data(("data=" + Self.formEncode(ql)).utf8)
            do {
                let (data, response) = try await Self.fetch(req, within: replyWithin)
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                if status == 200, let problem = Self.problem(data) {
                    last = problem
                } else if status == 200, let m = mustHave, data.range(of: Data(m.utf8)) == nil, without.isEmpty || without == [url] {
                    without.insert(url)
                    last = "\(url.host ?? "a server") answered with nothing"
                } else if status == 200 {
                    if let file = cacheFile(ql) {
                        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                        try? data.write(to: file, options: .atomic)
                    }
                    age?.note(OSMAge.date(data) ?? Date())
                    return data
                } else {
                    last = "\(url.host ?? "a server") said \(status)"
                    if let seconds = (response as? HTTPURLResponse).flatMap({ OverpassPace.retryAfter($0.value(forHTTPHeaderField: "Retry-After")) }) {
                        await pace.leave(url, for: seconds)
                    }
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch let e as URLError where e.code == .cancelled {
                throw CancellationError()
            } catch {
                last = "\(url.host ?? "a server"): \(error.localizedDescription)"
            }
            if attempt + 1 < tries {
                onRetry?("OpenStreetMap's server is busy (\(last)); asking another in \(Int(wait)) s…")
                try await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
                wait = min(wait * 2, longestWait)
            }
        }
        throw Failure.gaveUp(last)
    }

    struct TookTooLong: Error, LocalizedError {
        var errorDescription: String? { "it took too long" }
    }

    /// One request, given up after `seconds` whatever the server is doing.
    static func fetch(_ req: URLRequest, within seconds: Double) async throws -> (Data, URLResponse) {
        try await withThrowingTaskGroup(of: (Data, URLResponse).self) { group in
            group.addTask { try await URLSession.shared.data(for: req) }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                throw TookTooLong()
            }
            defer { group.cancelAll() }
            guard let first = try await group.next() else { throw TookTooLong() }
            return first
        }
    }

    /// What's wrong with a 200 reply: not JSON (an error page), or a runtime error in its `remark` (out of time or
    /// memory, so the data is cut short). Nil when it's whole.
    static func problem(_ data: Data) -> String? {
        guard let first = data.first(where: { !($0 == 0x20 || $0 == 0x0A || $0 == 0x0D || $0 == 0x09) }), first == UInt8(ascii: "{") else {
            return "the reply wasn't data"
        }
        // The remark sits after the elements; look at the tail only.
        let tail = String(decoding: data.suffix(2048), as: UTF8.self)
        if let r = tail.range(of: "\"remark\""), tail[r.upperBound...].contains("error") { return "the server ran out of time" }
        return nil
    }

    /// A form field's value, percent-encoded (application/x-www-form-urlencoded).
    static func formEncode(_ s: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._*")
        return s.addingPercentEncoding(withAllowedCharacters: allowed)!.replacingOccurrences(of: "%20", with: "+")
    }

    /// A query's reply, read (`OSMData`).
    func fetch(_ ql: String, mustHave: String? = nil) async throws -> OSMData { try OSMData.read(try await query(ql, mustHave: mustHave)) }

    /// A box (degrees) cut into tiles no more than `most` degrees a side, south-west first.
    static func tiles(south: Double, west: Double, north: Double, east: Double, most: Double) -> [(Double, Double, Double, Double)] {
        let rows = max(1, Int(((north - south) / most).rounded(.up))), cols = max(1, Int(((east - west) / most).rounded(.up)))
        var out: [(Double, Double, Double, Double)] = []
        for j in 0..<rows {
            for i in 0..<cols {
                out.append((south + (north - south) * Double(j) / Double(rows), west + (east - west) * Double(i) / Double(cols),
                            south + (north - south) * Double(j + 1) / Double(rows), west + (east - west) * Double(i + 1) / Double(cols)))
            }
        }
        return out
    }

    /// A box as Overpass writes one: `south,west,north,east`, to a tenth of a metre or so.
    static func bbox(_ s: Double, _ w: Double, _ n: Double, _ e: Double) -> String {
        String(format: "%.6f,%.6f,%.6f,%.6f", s, w, n, e)
    }

    /// The kinds of road a bike may ride, for routing and the side roads: everything but motorways, footways, steps,
    /// and roads being built or only planned.
    static let rideable = "^(trunk|trunk_link|primary|primary_link|secondary|secondary_link|tertiary|tertiary_link|unclassified|residential|living_street|service|road|track|cycleway|path|bridleway|pedestrian|busway)$"

    /// Every road a bike may ride in a box (degrees), with its tags, its nodes' ids and their positions (`out geom`),
    /// for routing on the roads and naming streets. Boxes over about 6 km a side are fetched in tiles; a way crossing
    /// tiles comes once.
    func highways(south: Double, west: Double, north: Double, east: Double) async throws -> [OSMWay] {
        var seen = Set<Int64>()
        var out: [OSMWay] = []
        for (s, w, n, e) in Self.tiles(south: south, west: west, north: north, east: east, most: 0.06) {
            let ql = """
            [out:json][timeout:180];
            way["highway"~"\(Self.rideable)"]["access"!~"^(private|no)$"]["bicycle"!="no"](\(Self.bbox(s, w, n, e)));
            out geom;
            """
            for way in try await fetch(ql).ways where seen.insert(way.id).inserted { out.append(way) }
        }
        return out
    }
}

/// When each Overpass server may next be asked: queries to one are at least `gap` seconds apart, and one that said when to
/// come back isn't asked before then.
actor OverpassPace {
    static let shared = OverpassPace()

    /// The least time between two queries to one server (seconds).
    let gap: Double
    /// The longest a server's `Retry-After` is waited for (seconds): some say an hour.
    static let longest: Double = 120
    private var next: [String: Date] = [:]
    /// Servers that said when to come back, and when that is.
    private var left: [String: Date] = [:]

    init(gap: Double = 1) { self.gap = gap }

    /// Waits for a server's turn and returns it: the first of `servers` not being left alone, or, if they all are, the one
    /// that may be asked soonest. Throws `CancellationError` as soon as the task is cancelled.
    func turn(_ servers: [URL]) async throws -> URL {
        let now = Date()
        func free(_ u: URL) -> Date { left[Self.key(u)] ?? .distantPast }
        let url = servers.first { free($0) <= now } ?? servers.min { free($0) < free($1) }!
        let at = max(now, free(url), next[Self.key(url)] ?? .distantPast)
        next[Self.key(url)] = at.addingTimeInterval(gap)
        let wait = at.timeIntervalSince(now)
        if wait > 0 { try await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) }
        try Task.checkCancellation()
        return url
    }

    func leave(_ url: URL, for seconds: Double) {
        left[Self.key(url)] = Date().addingTimeInterval(min(max(seconds, 0), Self.longest))
    }

    private static func key(_ url: URL) -> String { url.host ?? url.absoluteString }

    /// The seconds a `Retry-After` header asks for (a number of them, or a date), from none to `longest`; nil if there
    /// isn't one or it doesn't read.
    static func retryAfter(_ header: String?, now: Date = Date()) -> Double? {
        guard let h = header?.trimmingCharacters(in: .whitespaces), !h.isEmpty else { return nil }
        if h.allSatisfy({ $0.isASCII && $0.isNumber }) { return min(Double(h) ?? longest, longest) }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "GMT")
        f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return f.date(from: h).map { min(max($0.timeIntervalSince(now), 0), longest) }
    }
}

/// How old OpenStreetMap's data is, as it's read: the oldest of the replies used.
final class OSMAge: @unchecked Sendable {
    private let lock = NSLock()
    private var date: Date?

    var oldest: Date? { lock.withLock { date } }
    func note(_ d: Date) { lock.withLock { date = date.map { min($0, d) } ?? d } }

    /// When a reply's data was OpenStreetMap's own, by the reply (`osm3s.timestamp_osm_base`, near its start).
    static func date(_ reply: Data) -> Date? {
        let head = String(decoding: reply.prefix(2048), as: UTF8.self)
        guard let key = head.range(of: "\"timestamp_osm_base\""), let open = head[key.upperBound...].firstIndex(of: "\"") else { return nil }
        let rest = head[head.index(after: open)...]
        return rest.firstIndex(of: "\"").flatMap { ISO8601DateFormatter().date(from: String(rest[..<$0])) }
    }

    /// How old it is, to show.
    static func words(_ date: Date, now: Date = Date()) -> String {
        let days = max(0, Int(now.timeIntervalSince(date) / 86_400))
        return "OpenStreetMap's data is " + (days == 0 ? "from today." : days == 1 ? "a day old." : "\(days) days old.")
    }
}

/// A way: its tags, its nodes' ids and their positions ([latitude, longitude], in the same order).
struct OSMWay: Sendable, Hashable {
    var id: Int64
    var tags: [String: String]
    var nodes: [Int64]
    var geometry: [SIMD2<Double>]

    /// Whether it closes on itself (an area's outline).
    var closed: Bool { geometry.count >= 4 && (nodes.count >= 2 ? nodes.first == nodes.last : geometry.first == geometry.last) }
}

/// A point with tags (a tree, a village's place node).
struct OSMNode: Sendable, Hashable {
    var id: Int64
    var tags: [String: String]
    var at: SIMD2<Double>
}

/// A relation: its tags and its members, each with its geometry where the reply has it (`out geom`).
struct OSMRelation: Sendable, Hashable {
    struct Member: Sendable, Hashable {
        var type: String
        var ref: Int64
        var role: String
        var geometry: [SIMD2<Double>]
    }
    var id: Int64
    var tags: [String: String]
    var members: [Member]
}

/// An Overpass reply, read: its nodes (those with tags, or all with `out body`), ways and relations.
struct OSMData: Sendable {
    var nodes: [OSMNode] = []
    var ways: [OSMWay] = []
    var relations: [OSMRelation] = []

    private struct Reply: Decodable {
        struct Point: Decodable { var lat: Double?; var lon: Double? }
        struct Member: Decodable {
            var type: String
            var ref: Int64
            var role: String?
            var geometry: [Point?]?
            var lat: Double?
            var lon: Double?
        }
        struct Element: Decodable {
            var type: String
            var id: Int64
            var tags: [String: String]?
            var lat: Double?
            var lon: Double?
            var nodes: [Int64]?
            var geometry: [Point?]?
            var members: [Member]?
        }
        var elements: [Element]
    }

    static func read(_ data: Data) throws -> OSMData {
        let reply = try JSONDecoder().decode(Reply.self, from: data)
        var out = OSMData()
        func points(_ g: [Reply.Point?]?) -> [SIMD2<Double>] {
            (g ?? []).compactMap { p in p.flatMap { q in q.lat.flatMap { lat in q.lon.map { SIMD2(lat, $0) } } } }
        }
        for e in reply.elements {
            switch e.type {
            case "node":
                if let lat = e.lat, let lon = e.lon { out.nodes.append(OSMNode(id: e.id, tags: e.tags ?? [:], at: SIMD2(lat, lon))) }
            case "way":
                out.ways.append(OSMWay(id: e.id, tags: e.tags ?? [:], nodes: e.nodes ?? [], geometry: points(e.geometry)))
            case "relation":
                let members = (e.members ?? []).map { m in
                    OSMRelation.Member(type: m.type, ref: m.ref, role: m.role ?? "",
                                       geometry: m.type == "node" ? (m.lat.flatMap { lat in m.lon.map { [SIMD2(lat, $0)] } } ?? []) : points(m.geometry))
                }
                out.relations.append(OSMRelation(id: e.id, tags: e.tags ?? [:], members: members))
            default: break
            }
        }
        return out
    }

    /// Another reply's elements added, each element once (by type and id).
    mutating func merge(_ other: OSMData) {
        var n = Set(nodes.map(\.id)), w = Set(ways.map(\.id)), r = Set(relations.map(\.id))
        for x in other.nodes where n.insert(x.id).inserted { nodes.append(x) }
        for x in other.ways where w.insert(x.id).inserted { ways.append(x) }
        for x in other.relations where r.insert(x.id).inserted { relations.append(x) }
    }
}

/// The map's metres for a latitude and longitude and back, about `world.geo`'s origin (`MapFile.Geo.metres`: 110,574 m
/// a degree of latitude, 111,320 × cos(origin's latitude) of longitude; x east, y south).
struct OSMGeo: Sendable {
    var origin: SIMD2<Double>
    var kx: Double { cos(origin.x * .pi / 180) * 111_320 }
    static let ky = 110_574.0

    func metres(_ ll: SIMD2<Double>) -> SIMD2<Double> {
        SIMD2((ll.y - origin.y) * kx, (origin.x - ll.x) * Self.ky)
    }

    func latLon(_ m: SIMD2<Double>) -> SIMD2<Double> {
        SIMD2(origin.x - m.y / Self.ky, origin.y + m.x / kx)
    }

    /// A box in the map's metres (its north-west corner and side) as south, west, north, east in degrees.
    func degrees(origin o: SIMD2<Double>, size: Double) -> (south: Double, west: Double, north: Double, east: Double) {
        let nw = latLon(o), se = latLon(o + SIMD2(size, size))
        return (se.x, nw.y, nw.x, se.y)
    }
}
