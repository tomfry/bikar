import Foundation

/// A GPX file's ride: its points in order (a track's `trkpt`s, or a route's `rtept`s), each with its latitude,
/// longitude and, if the file has it, its height (`ele`), and the names it gives (the file's, the track's and its
/// waypoints'). Foundation only: the app and `bikar map from-gpx` share it.
struct GPXTrack: Sendable, Equatable {
    struct Point: Sendable, Equatable {
        var lat: Double
        var lon: Double
        /// Metres above the sea, if the file says.
        var ele: Double?
    }
    /// A named spot the file marks (`wpt`): a summit, a café, a village.
    struct Waypoint: Sendable, Equatable {
        var lat: Double
        var lon: Double
        var name: String
    }

    /// The track's name (`trk`'s or `rte`'s `name`), else the file's (`metadata`'s).
    var name: String?
    var points: [Point]
    var waypoints: [Waypoint] = []
    /// What the maker should know about the file: it's damaged part of the way through, or has more tracks than one.
    var notes: [String] = []

    /// Every point has a height.
    var hasHeights: Bool { !points.isEmpty && points.allSatisfy { $0.ele != nil } }
    /// Most points have a height (a file that drops a few is still worth its heights: the gaps are filled).
    var mostlyHasHeights: Bool { points.filter { $0.ele != nil }.count * 10 >= points.count * 9 && points.count >= 2 }

    /// Its points' bounds: south, west, north, east (degrees).
    var bounds: (south: Double, west: Double, north: Double, east: Double) {
        var s = 90.0, w = 180.0, n = -90.0, e = -180.0
        for p in points { s = min(s, p.lat); n = max(n, p.lat); w = min(w, p.lon); e = max(e, p.lon) }
        return (s, w, n, e)
    }
}

/// Something wrong with a GPX file, said so a maker can fix it.
struct GPXError: Error, CustomStringConvertible, Sendable, Equatable {
    var description: String
    init(_ s: String) { description = s }
}

extension GPXTrack {
    /// Reads a GPX file (1.0 or 1.1): the first track's segments joined in order (the first with any points in it), or,
    /// with no track, the first route.
    /// Points without a usable latitude and longitude are skipped.
    init(data: Data) throws {
        guard !data.isEmpty else { throw GPXError("The file is empty.") }
        let reader = GPXReader()
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = true
        parser.shouldResolveExternalEntities = false
        parser.delegate = reader
        let parsed = parser.parse()
        if !parsed && reader.trackPoints.isEmpty && reader.routePoints.isEmpty {
            let why = parser.parserError.map { " (\($0.localizedDescription))" } ?? ""
            throw GPXError(reader.sawGPX ? "The GPX file is damaged and couldn't be read\(why)." : "That isn't a GPX file: it doesn't start with <gpx>\(why).")
        }
        guard reader.sawGPX else { throw GPXError("That isn't a GPX file: it doesn't start with <gpx>.") }
        let pts = reader.trackPoints.isEmpty ? reader.routePoints : reader.trackPoints
        guard !pts.isEmpty else {
            throw GPXError(reader.waypoints.isEmpty ? "The GPX file has no track or route in it."
                           : "The GPX file has only waypoints (\(reader.waypoints.count)), not a track or route to ride. Export the ride as a track.")
        }
        guard pts.count >= 4 else { throw GPXError("The track has only \(pts.count) point\(pts.count == 1 ? "" : "s"): at least 4 are needed.") }
        let name = (reader.trackPoints.isEmpty ? reader.routeName : reader.trackName) ?? reader.fileName
        var notes: [String] = []
        if !parsed { notes.append("The file is damaged: it stops part of the way through, so only the first \(pts.count.formatted()) points are used.") }
        let (count, what) = reader.trackPoints.isEmpty ? (reader.routesWithPoints, "routes") : (reader.tracksWithPoints, "tracks")
        if count > 1 { notes.append("The file has \(count) \(what): only the first is used.") }
        self.init(name: name.map(Self.tidy).flatMap { $0.isEmpty ? nil : $0 }, points: pts, waypoints: reader.waypoints, notes: notes)
    }

    init(contentsOf url: URL) throws {
        let data: Data
        do { data = try Data(contentsOf: url) } catch { throw GPXError("\(url.lastPathComponent) couldn't be read: \(error.localizedDescription)") }
        try self.init(data: data)
    }

    static func tidy(_ s: String) -> String {
        s.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

/// XMLParser's delegate for GPX: collects `trkpt`, `rtept` and `wpt`, their `ele` and `name`, and the names of the
/// file, the first track and the first route. Only the first track (all its segments) and first route are kept.
private final class GPXReader: NSObject, XMLParserDelegate {
    var sawGPX = false
    var trackPoints: [GPXTrack.Point] = []
    var routePoints: [GPXTrack.Point] = []
    var waypoints: [GPXTrack.Waypoint] = []
    var trackName: String?
    var routeName: String?
    var fileName: String?

    private var stack: [String] = []
    private var text = ""
    /// How many tracks and routes have points in them; the first of each is kept.
    private(set) var tracksWithPoints = 0, routesWithPoints = 0
    /// Whether the track or route being read has had a point yet.
    private var started = false
    private var pendingName: String?
    private var current: GPXTrack.Point?
    private var currentName: String?
    private var kind: String?   // trkpt, rtept, wpt

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
        let el = name.lowercased()
        if stack.isEmpty, el == "gpx" { sawGPX = true }
        stack.append(el)
        text = ""
        switch el {
        case "trk", "rte":
            started = false
            pendingName = nil
        case "trkpt", "rtept", "wpt":
            kind = el
            currentName = nil
            if let lat = attributes["lat"].flatMap(Self.number), let lon = attributes["lon"].flatMap(Self.number),
               (-90...90).contains(lat), (-180...180).contains(lon), !(lat == 0 && lon == 0) {
                current = GPXTrack.Point(lat: lat, lon: lon, ele: nil)
            } else {
                current = nil
            }
        default: break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }
    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) { text += String(decoding: CDATABlock, as: UTF8.self) }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        let el = name.lowercased()
        let parent = stack.count >= 2 ? stack[stack.count - 2] : ""
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch el {
        case "ele" where ["trkpt", "rtept", "wpt"].contains(parent):
            if let e = Self.number(value), (-500...9000).contains(e) { current?.ele = e }
        case "name":
            switch parent {
            // A name before the points waits for them: an empty track's isn't the ride's.
            case "trk": if started { if tracksWithPoints == 1, trackName == nil { trackName = value } } else { pendingName = pendingName ?? value }
            case "rte": if started { if routesWithPoints == 1, routeName == nil { routeName = value } } else { pendingName = pendingName ?? value }
            case "metadata" where fileName == nil: fileName = value
            case "gpx" where fileName == nil: fileName = value
            case "wpt", "trkpt", "rtept": currentName = value
            default: break
            }
        case "trkpt":
            if let p = current {
                if !started { started = true; tracksWithPoints += 1; if tracksWithPoints == 1 { trackName = pendingName } }
                if tracksWithPoints == 1 { trackPoints.append(p) }
            }
            current = nil
        case "rtept":
            if let p = current {
                if !started { started = true; routesWithPoints += 1; if routesWithPoints == 1 { routeName = pendingName } }
                if routesWithPoints == 1 { routePoints.append(p) }
            }
            current = nil
        case "wpt":
            if let p = current, let n = currentName, !n.isEmpty { waypoints.append(GPXTrack.Waypoint(lat: p.lat, lon: p.lon, name: GPXTrack.tidy(n))) }
            current = nil
        default: break
        }
        _ = stack.popLast()
        text = ""
    }

    static func number(_ s: String) -> Double? {
        guard let d = Double(s.trimmingCharacters(in: .whitespaces)), d.isFinite else { return nil }
        return d
    }
}

// MARK: - Writing

extension GPXTrack {
    /// The track as GPX 1.1 (for tests and fixtures, and to hand a made route back to the maker).
    func gpxData(creator: String = "Bikar Maps") -> Data {
        func esc(_ s: String) -> String {
            s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
                .replacingOccurrences(of: "\"", with: "&quot;")
        }
        var s = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<gpx version=\"1.1\" creator=\"\(esc(creator))\" xmlns=\"http://www.topografix.com/GPX/1/1\">\n"
        for w in waypoints { s += "  <wpt lat=\"\(w.lat)\" lon=\"\(w.lon)\"><name>\(esc(w.name))</name></wpt>\n" }
        s += "  <trk>\n"
        if let name { s += "    <name>\(esc(name))</name>\n" }
        s += "    <trkseg>\n"
        for p in points {
            s += String(format: "      <trkpt lat=\"%.7f\" lon=\"%.7f\">", p.lat, p.lon)
            if let e = p.ele { s += String(format: "<ele>%.1f</ele>", e) }
            s += "</trkpt>\n"
        }
        s += "    </trkseg>\n  </trk>\n</gpx>\n"
        return Data(s.utf8)
    }
}
