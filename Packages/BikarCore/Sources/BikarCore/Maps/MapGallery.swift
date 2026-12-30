import Foundation

// MARK: - The gallery's index

/// bikar.app's map gallery (docs/map-gallery.md): `gallery.json`, an index of community maps that a maintainer signs,
/// beside the status file and in the same spirit. Each entry is a map that passed review: its ID, name, author, blurb,
/// routes (length, climb, KOM and sprint, a profile), tags, size, preview, and where to download it. The files are
/// content-addressed (the map's ID), so any host will do: the app refuses a file whose ID isn't the entry's.
///
/// The app never needs it. With no file (offline, bikar.app down, a bad signature) the gallery shows the copy saved
/// last time, or nothing, and every map a rider already has keeps working.
///
/// Two parts are signed, each on its own:
/// - **the index** (everything but `signature` and `ratings`), by a maintainer key (`ModerationBook.maintainerKeys`):
///   the maps, the curators the maintainer vouches for, and the keys allowed to sign ratings (`tallies`);
/// - **`ratings`** (`GalleryRatings`), by a maintainer or a key in `tallies`, so a volunteer node can refresh the
///   ratings without the maintainer key.
///
/// Each signature is over a prefix and the RFC 8785 canonical JSON of what it covers (`JSONValue.canonicalData`), so the
/// file's spacing and key order don't matter, and fields a newer version adds are covered too.
public struct MapGallery: Sendable, Equatable {
    public static let format = "bikar-gallery"
    public static let formatVersion = 1
    /// Where the app reads it (HubSpot File Manager, folder `bikar/app`).
    public static let liveURL = URL(string: "https://www.bikar.app/hubfs/bikar/app/gallery.json")!
    /// Where `bikar gallery add` says a map's file and preview go by default (File Manager `bikar/downloads`, `bikar/gallery`).
    public static let downloadsURL = URL(string: "https://www.bikar.app/hubfs/bikar/downloads/")!
    public static let previewsURL = URL(string: "https://www.bikar.app/hubfs/bikar/gallery/")!
    /// The most the file may be: about 2,000 entries.
    public static let maxBytes = 4 << 20
    public static let maxEntries = 2_000
    public static let maxCurators = 64
    public static let maxTallies = 16
    /// The rule for being listed: at least one route of 5 km or more (short circuits are fine as extra routes).
    public static let listedLap = 5_000.0
    /// What the index's signature signs, before the canonical JSON.
    public static let signedPrefix = "bikar-gallery-v1:"

    /// Goes up with every publish. An app keeps the highest it has seen, so an old file can't be put back.
    public var serial: Int
    /// When it was published (seconds since 1970).
    public var issued: Double
    public var maps: [Entry]
    public var curators: [Curator]
    /// Keys (hex) besides the maintainers' allowed to sign `ratings`: volunteer nodes that tally.
    public var tallies: [String]
    /// The maintainer key that signed the index (hex).
    public var maintainer: String
    /// The ratings summary, if it's there and its signature checks out.
    public var ratings: GalleryRatings?
    /// What was left out on reading, and why (an entry that doesn't make sense, a ratings part that isn't signed).
    public var problems: [String] = []

    public static func == (a: MapGallery, b: MapGallery) -> Bool {
        a.serial == b.serial && a.issued == b.issued && a.maps == b.maps && a.curators == b.curators && a.tallies == b.tallies
            && a.maintainer == b.maintainer && a.ratings == b.ratings
    }

    public struct Failure: Error, CustomStringConvertible, Equatable, Sendable {
        public let message: String
        public init(_ m: String) { message = m }
        public var description: String { message }
    }

    // MARK: Reading

    /// The file, read and checked: the right format, an index signed by one of `keys`, and every entry that makes sense
    /// (the rest are left out, in `problems`). Throws when the whole file can't be taken.
    public static func read(_ data: Data, trusting keys: [String]) throws -> MapGallery {
        let (doc, check) = try inspect(data)
        guard check.signed else { throw Failure("the index's signature doesn't check out (it was changed after it was signed, or never signed)") }
        guard keys.contains(check.maintainer) else {
            throw Failure("the index is signed by \(check.maintainer.prefix(12))…, which isn't a maintainer key this build trusts")
        }
        return try decode(doc, trusting: keys)
    }

    /// Whose signature the index carries and whether it checks out, without asking whether the key is trusted: for
    /// `bikar gallery check`, and the first step of `read`.
    public static func inspect(_ data: Data) throws -> (doc: [String: JSONValue], check: (maintainer: String, signed: Bool)) {
        guard data.count <= maxBytes else { throw Failure("the file is \(data.count) bytes; a gallery can be at most \(maxBytes)") }
        let value: JSONValue
        do {
            value = try JSONValue.parse(data, limits: JSONValue.ParseLimits(depth: 12, values: 2_000_000, stringBytes: 8 * 1024))
        } catch {
            throw Failure("it isn't JSON (\(error))")
        }
        guard case .object(let doc) = value else { throw Failure("it isn't a JSON object") }
        guard doc["format"] == .string(format) else { throw Failure("its format isn't \"\(format)\"") }
        guard doc["version"] == .number(Double(formatVersion)) else { throw Failure("it's a version of the gallery this build doesn't read; update Bikar") }
        guard case .string(let maintainer)? = doc["maintainer"], case .string(let sig)? = doc["signature"],
              let key = Data(hex: maintainer), key.count == 32, let s = Data(hex: sig), s.count == 64 else {
            var named = ""
            if case .string(let m)? = doc["maintainer"] { named = m.lowercased() }
            return (doc, (named, false))
        }
        return (doc, (maintainer.lowercased(), Identity.verify(s, signedBytes(doc), key: key)))
    }

    /// What the index's signature signs: the prefix and the canonical JSON of the file without `signature` and
    /// `ratings`.
    public static func signedBytes(_ doc: [String: JSONValue]) -> Data {
        var d = doc
        d["signature"] = nil
        d["ratings"] = nil
        return Data(signedPrefix.utf8) + JSONValue.object(d).canonicalData
    }

    private static func decode(_ doc: [String: JSONValue], trusting keys: [String]) throws -> MapGallery {
        var problems: [String] = []
        func int(_ k: String) -> Int? { if case .number(let n)? = doc[k], n == n.rounded(), abs(n) < 1e15 { Int(n) } else { nil } }
        guard let serial = int("serial"), serial >= 0 else { throw Failure("serial must be a whole number") }
        let issued: Double = if case .number(let n)? = doc["issued"], n.isFinite { n } else { 0 }
        guard case .string(let maintainer)? = doc["maintainer"] else { throw Failure("no maintainer") }

        var curators: [Curator] = []
        if case .array(let list)? = doc["curators"] {
            for (i, v) in list.prefix(maxCurators).enumerated() {
                do {
                    let c = try Curator(json: v, "curators[\(i)]")
                    if c.isValid(trusting: keys) { curators.append(c) } else { problems.append("curators[\(i)]: its signature doesn't check out; left out") }
                } catch { problems.append("\(error); left out") }
            }
        }
        var tallies: [String] = []
        if case .array(let list)? = doc["tallies"] {
            for case .string(let k) in list.prefix(maxTallies) where Data(hex: k)?.count == 32 { tallies.append(k.lowercased()) }
        }
        var maps: [Entry] = []
        if case .array(let list)? = doc["maps"] {
            if list.count > maxEntries { problems.append("maps: only the first \(maxEntries) are read") }
            for (i, v) in list.prefix(maxEntries).enumerated() {
                do {
                    let e = try Entry(json: v, "maps[\(i)]")
                    if maps.contains(where: { $0.id == e.id }) { problems.append("maps[\(i)]: the same map twice; left out"); continue }
                    maps.append(e)
                } catch { problems.append("\(error); left out") }
            }
        }
        var gallery = MapGallery(serial: serial, issued: issued, maps: maps, curators: curators, tallies: tallies,
                                 maintainer: maintainer.lowercased(), ratings: nil, problems: problems)
        if let r = doc["ratings"], r != .null {
            do {
                let ratings = try GalleryRatings(json: r)
                if ratings.isValid(trusting: keys + tallies) { gallery.ratings = ratings } else {
                    gallery.problems.append("ratings: not signed by a maintainer or a tally key the index names; left out")
                }
            } catch { gallery.problems.append("ratings: \(error); left out") }
        }
        return gallery
    }

    // MARK: Writing (`bikar gallery`)

    /// An empty index, not yet signed.
    public static func emptyDocument() -> [String: JSONValue] {
        ["format": .string(format), "version": .number(Double(formatVersion)), "serial": .number(0), "issued": .number(0),
         "maps": .array([]), "curators": .array([]), "tallies": .array([])]
    }

    /// The index signed by `key`: `maintainer` set to it and `signature` over the rest (`ratings` aside).
    public static func signed(_ doc: [String: JSONValue], by key: Identity) -> [String: JSONValue] {
        var d = doc
        d["maintainer"] = .string(key.publicKey.hex)
        d["signature"] = .string(key.sign(signedBytes(d)).hex)
        return d
    }

    /// The next version of the index: one serial up, dated `at`, and signed.
    public static func published(_ doc: [String: JSONValue], by key: Identity, at: Date = Date()) -> [String: JSONValue] {
        var d = doc
        let serial: Int = if case .number(let n)? = doc["serial"], n >= 0, n < 1e15 { Int(n) } else { 0 }
        d["serial"] = .number(Double(serial + 1))
        d["issued"] = .number(at.timeIntervalSince1970.rounded())
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd"
        d["updated"] = .string(f.string(from: at))
        return signed(d, by: key)
    }

    // MARK: Browsing

    public enum Sort: String, CaseIterable, Sendable, Identifiable {
        case rating, newest, mostRidden
        public var id: String { rawValue }
        public var title: String {
            switch self {
            case .rating: tr("Top rated", comment: "Map gallery: sort by rating. Under 16 characters.")
            case .newest: tr("Newest", comment: "Map gallery: sort by newest. Under 16 characters.")
            case .mostRidden: tr("Most ridden", comment: "Map gallery: sort by how often maps are ridden. Under 16 characters.")
            }
        }
    }

    /// The maps to show: those with `tag` (any, if nil), matching every word of `search` (in a name, the author, the
    /// blurb, a route or a tag, ignoring case and accents), never one in `hidden` (the rider's, and the maintainers' hide
    /// list), in `sort`'s order. `rating` gives a map's ratings: the summary merged with what the phone has seen.
    public func browse(tag: Tag? = nil, search: String = "", sort: Sort = .rating, hidden: Set<String> = [],
                       rating: ((String) -> GalleryRatings.Map?)? = nil) -> [Entry] {
        let rate = rating ?? { self.ratings?.maps[$0] }
        let words = Self.fold(search).split(separator: " ").map(String.init)
        let list = maps.filter { e in
            guard !hidden.contains(e.id) else { return false }
            if let tag, !e.tags.contains(tag) { return false }
            guard !words.isEmpty else { return true }
            let hay = Self.fold(([e.name, e.author.name, e.blurb] + e.routes.map(\.name) + e.tags.map(\.title) + e.tags.map(\.rawValue)).joined(separator: " "))
            return words.allSatisfy { hay.contains($0) }
        }
        return list.sorted { (a: Entry, b: Entry) -> Bool in
            switch sort {
            case .rating:
                let sa = rate(a.id)?.score ?? GalleryRatings.prior, sb = rate(b.id)?.score ?? GalleryRatings.prior
                if sa != sb { return sa > sb }
                let ca = rate(a.id)?.count ?? 0, cb = rate(b.id)?.count ?? 0
                if ca != cb { return ca > cb }
            case .mostRidden:
                let ra = rate(a.id)?.rides ?? 0, rb = rate(b.id)?.rides ?? 0
                if ra != rb { return ra > rb }
            case .newest:
                break
            }
            if a.added != b.added { return a.added > b.added }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }

    /// Every map by one author: by their key (signed maps), or by their name for maps with no key.
    public func maps(by author: Entry.Author, hidden: Set<String> = []) -> [Entry] {
        maps.filter { !hidden.contains($0.id) && $0.author.page == author.page }.sorted { $0.added > $1.added }
    }

    /// A curator the index vouches for.
    public func curator(_ key: String) -> Curator? { curators.first { $0.key == key.lowercased() } }

    /// Lower case, no accents, letters and digits with single spaces between words.
    static func fold(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
            .split { !($0.isLetter || $0.isNumber) }.joined(separator: " ")
    }

    /// Why a map can't be listed, if it can't: it needs at least one route of 5 km or more.
    public static func listingProblem(lapLengths: [Double]) -> String? {
        guard !lapLengths.contains(where: { $0 >= listedLap - 0.5 }) else { return nil }
        let longest = lapLengths.max() ?? 0
        return tr("The gallery lists maps with at least one route of 5 km or more; this map's longest is \(String(format: "%.1f", longest / 1000)) km. Short circuits are fine as extra routes.",
                  comment: "Map gallery rules: why a map can't be listed. %@ is the longest route in km, such as 2.1.")
    }
}

// MARK: - An entry

extension MapGallery {
    /// The tags a map is browsed by.
    public enum Tag: String, CaseIterable, Sendable, Identifiable, Codable {
        case climbing, flat, crit, realPlace = "real-place", fantasy
        public var id: String { rawValue }
        public var title: String {
            switch self {
            case .climbing: tr("Climbing", comment: "Map gallery tag: maps with a lot of climbing. Under 14 characters.")
            case .flat: tr("Flat", comment: "Map gallery tag: flat maps. Under 14 characters.")
            case .crit: tr("Crit", comment: "Map gallery tag: maps with a short circuit for criterium races. Under 14 characters.")
            case .realPlace: tr("Real place", comment: "Map gallery tag: maps of real roads (from OpenStreetMap). Under 14 characters.")
            case .fantasy: tr("Fantasy", comment: "Map gallery tag: made-up, fantastical worlds. Under 14 characters.")
            }
        }
        public var symbol: String {
            switch self {
            case .climbing: "mountain.2.fill"
            case .flat: "road.lanes"
            case .crit: "arrow.triangle.2.circlepath"
            case .realPlace: "mappin.and.ellipse"
            case .fantasy: "sparkles"
            }
        }
    }

    /// How far a map has been checked.
    public enum Status: String, Sendable, Codable {
        /// Signed by a maintainer (the app says **Checked by Bikar**, and installs it with no warning).
        case checked
        /// Reviewed and countersigned by a curator the maintainer vouches for, but not signed by a maintainer: the app
        /// shows who reviewed it, and the usual warning before it's added.
        case community
    }

    public struct Entry: Sendable, Equatable, Identifiable {
        /// The map's ID: 64 lower-case hex digits (`bikar map hash`).
        public var id: String
        /// map.json's own `id` ("inferno-run"): the same for every version of a map.
        public var slug: String
        public var name: String
        public var blurb: String
        /// map.json's `version`.
        public var version: Int
        public var author: Author
        public var license: String?
        /// When it was listed (seconds since 1970): "newest".
        public var added: Double
        public var status: Status
        /// The curator who countersigned a community map (hex key).
        public var reviewer: String?
        public var tags: [Tag]
        /// The `.bikarwad`'s size.
        public var bytes: Int
        /// Where to download it, tried in order. Any host: the file must have this entry's ID.
        public var urls: [URL]
        public var preview: Preview?
        public var routes: [Route]
        /// The version before this one, and how it was rated.
        public var previous: Previous?

        public struct Author: Sendable, Equatable, Hashable {
            public var name: String
            /// Ed25519 public key (hex), for a map its author signed.
            public var key: String?
            public init(name: String, key: String?) {
                self.name = name
                self.key = key?.lowercased()
            }
            /// What an author page groups by: the key, or the name for maps with none.
            public var page: String { key.map { "key:\($0)" } ?? "name:\(MapGallery.fold(name))" }
        }

        public struct Preview: Sendable, Equatable {
            public var url: URL
            /// The picture's SHA-256 (hex): a different picture at the address isn't shown.
            public var sha256: String
            public init(url: URL, sha256: String) {
                self.url = url
                self.sha256 = sha256.lowercased()
            }
        }

        public struct Route: Sendable, Equatable, Identifiable {
            public var id: String
            public var name: String
            /// A lap, metres.
            public var length: Double
            /// Climbing in a lap, metres.
            public var climb: Double
            /// Heights along the lap, evenly spaced, start to finish (for the card's profile).
            public var profile: [Double]
            public var segments: [Segment]
        }

        public struct Segment: Sendable, Equatable {
            public var kind: RaceSegment.Kind
            public var name: String
            /// Metres from the start line.
            public var start: Double
            public var end: Double
        }

        public struct Previous: Sendable, Equatable {
            public var id: String
            public var version: Int
            public var mean: Double?
            public var count: Int?
            public init(id: String, version: Int, mean: Double?, count: Int?) {
                self.id = id
                self.version = version
                self.mean = mean
                self.count = count
            }
        }

        /// What a card shows first: the first route of 5 km or more (the map's own, usually), or the longest.
        public var main: Route? { routes.first { $0.length >= MapGallery.listedLap - 0.5 } ?? routes.max { $0.length < $1.length } }
        public var koms: [String] { routes.flatMap { $0.segments.filter { $0.kind == .kom }.map(\.name) }.uniqued() }
        public var sprints: [String] { routes.flatMap { $0.segments.filter { $0.kind == .sprint }.map(\.name) }.uniqued() }
    }
}

extension MapGallery.Entry {
    static let maxText = 600
    static let profilePoints = 64

    /// Reads one entry. A field that can't be right throws (and the entry is left out); text is cut to its length, and
    /// tags and links this version doesn't know are skipped, so a newer index still reads.
    public init(json v: JSONValue, _ path: String) throws {
        var o = try JSONFields(v, path)
        let id = try o.string("id").lowercased()
        guard id.count == 64, id.allSatisfy(\.isHexDigit) else { throw MapDecodeError(path: o.at("id"), message: "must be a map's ID, 64 hex digits") }
        self.id = id
        slug = String((try o.optString("slug") ?? "").prefix(40))
        name = String(try o.string("name").prefix(80))
        guard !name.isEmpty else { throw MapDecodeError(path: o.at("name"), message: "can't be empty") }
        blurb = String((try o.optString("blurb") ?? "").prefix(Self.maxText))
        version = max(1, try o.optInteger("version") ?? 1)
        var a = try JSONFields(try o.need("author"), o.at("author"))
        let key = try a.optString("key").flatMap { Data(hex: $0)?.count == 32 ? $0 : nil }
        author = Author(name: String(try a.string("name").prefix(40)), key: key)
        license = try o.optString("license").map { String($0.prefix(64)) }
        added = try o.number("added", default: 0)
        guard let status = MapGallery.Status(rawValue: try o.string("status")) else {
            throw MapDecodeError(path: o.at("status"), message: "must be checked or community")
        }
        self.status = status
        reviewer = try o.optString("reviewer").flatMap { Data(hex: $0)?.count == 32 ? $0.lowercased() : nil }
        tags = try o.strings("tags").compactMap(MapGallery.Tag.init(rawValue:)).uniqued()
        bytes = max(0, try o.optInteger("bytes") ?? 0)
        urls = try o.strings("urls").prefix(8).compactMap(Self.httpsURL)
        guard !urls.isEmpty else { throw MapDecodeError(path: o.at("urls"), message: "needs at least one https address") }
        if let p = o.value("preview") {
            var q = try JSONFields(p, o.at("preview"))
            let sha = try q.string("sha256").lowercased()
            if let url = Self.httpsURL(try q.string("url")), sha.count == 64, sha.allSatisfy(\.isHexDigit) { preview = Preview(url: url, sha256: sha) }
        }
        routes = try o.list("routes") { v, p -> Route in
            var r = try JSONFields(v, p)
            let length = try r.number("length"), climb = try r.number("climb", default: 0)
            guard length.isFinite, length > 0, length < 1e6, climb.isFinite, climb >= 0, climb < 1e5 else {
                throw MapDecodeError(path: p, message: "its length or climb isn't a lap's")
            }
            let profile = try r.optList("profile") { try JSONValue.number($0, $1) }.prefix(512).filter(\.isFinite)
            let segments = try r.optList("segments") { v, p -> Segment? in
                var s = try JSONFields(v, p)
                guard let kind = RaceSegment.Kind(rawValue: try s.string("kind")) else { return nil }
                return Segment(kind: kind, name: String(try s.string("name").prefix(48)), start: try s.number("start", default: 0),
                               end: try s.number("end", default: 0))
            }.compactMap { $0 }.prefix(32)
            return Route(id: String(try r.string("id").prefix(40)), name: String(try r.string("name").prefix(80)), length: length,
                         climb: climb, profile: Array(profile), segments: Array(segments))
        }.prefix(32).map { $0 }
        guard !routes.isEmpty else { throw MapDecodeError(path: o.at("routes"), message: "needs at least one route") }
        if let p = o.value("previous") {
            var q = try JSONFields(p, o.at("previous"))
            let pid = try q.string("id").lowercased()
            if pid.count == 64, pid.allSatisfy(\.isHexDigit) {
                previous = Previous(id: pid, version: try q.optInteger("version") ?? 0, mean: try q.value("mean").map { try JSONValue.number($0, "mean") },
                                    count: try q.optInteger("count"))
            }
        }
    }

    static func httpsURL(_ s: String) -> URL? {
        guard let u = URL(string: s.trimmingCharacters(in: .whitespaces)), u.scheme?.lowercased() == "https", u.host?.isEmpty == false else { return nil }
        return u
    }

    /// As gallery.json writes it.
    public var json: JSONValue {
        var o: [String: JSONValue] = [
            "id": .string(id), "slug": .string(slug), "name": .string(name), "blurb": .string(blurb), "version": .number(Double(version)),
            "added": .number(added), "status": .string(status.rawValue), "tags": .array(tags.map { .string($0.rawValue) }),
            "bytes": .number(Double(bytes)), "urls": .array(urls.map { .string($0.absoluteString) }),
        ]
        var a: [String: JSONValue] = ["name": .string(author.name)]
        if let k = author.key { a["key"] = .string(k) }
        o["author"] = .object(a)
        if let license { o["license"] = .string(license) }
        if let reviewer { o["reviewer"] = .string(reviewer) }
        if let preview { o["preview"] = .object(["url": .string(preview.url.absoluteString), "sha256": .string(preview.sha256)]) }
        o["routes"] = .array(routes.map { r in
            .object(["id": .string(r.id), "name": .string(r.name), "length": .number(r.length), "climb": .number(r.climb),
                     "profile": .array(r.profile.map { .number($0) }),
                     "segments": .array(r.segments.map { s in
                         .object(["kind": .string(s.kind.rawValue), "name": .string(s.name), "start": .number(s.start), "end": .number(s.end)])
                     })])
        })
        if let previous {
            var p: [String: JSONValue] = ["id": .string(previous.id), "version": .number(Double(previous.version))]
            if let m = previous.mean { p["mean"] = .number(m) }
            if let c = previous.count { p["count"] = .number(Double(c)) }
            o["previous"] = .object(p)
        }
        return .object(o)
    }

    /// An entry for a map that has passed `bikar map check` (`report`, its `.bikarwad` `bytes` long), or why it can't be
    /// listed: it must check out, have a route of 5 km or more, and be signed by a maintainer (`checked`) or countersigned
    /// by one of `curators` (`community`). Tags are worked out from the map unless given.
    public static func make(report: MapReport, bytes: Int, urls: [URL], preview: Preview?, tags: [MapGallery.Tag]? = nil,
                            added: Date = Date(), maintainerKeys: [String], curators: [MapGallery.Curator]) throws -> MapGallery.Entry {
        guard report.ok, let file = report.file, let id = report.contentHash?.hex else {
            let first = report.errors.first.map { "\($0)" } ?? "it can't be read"
            throw MapGallery.Failure("it doesn't pass `bikar map check`: \(first)")
        }
        if let why = MapGallery.listingProblem(lapLengths: report.routes.map(\.lapLength)) { throw MapGallery.Failure(why) }
        guard !urls.isEmpty, urls.allSatisfy({ $0.scheme?.lowercased() == "https" }) else { throw MapGallery.Failure("it needs at least one https download address") }
        let good = (report.wad?.signatureCheck().good ?? report.package?.signatureCheck().good ?? []).map(\.key.hex)
        let status: MapGallery.Status, reviewer: String?
        if good.contains(where: maintainerKeys.contains) {
            (status, reviewer) = (.checked, nil)
        } else if let c = curators.first(where: { good.contains($0.key) }) {
            (status, reviewer) = (.community, c.key)
        } else {
            throw MapGallery.Failure("no maintainer or curator has signed it: a maintainer signs it (`bikar map sign <map> --key ~/.bikar/maintainer.key --countersign`), or a curator countersigns it (`bikar gallery countersign <map> --key <curator key>`)")
        }
        let routes = report.routes.map { s -> Route in
            Route(id: s.id, name: s.name, length: s.lapLength.rounded(), climb: s.ascent.rounded(), profile: Self.profile(s.lap.course.elevations),
                  segments: s.lap.segments.map { Segment(kind: $0.kind, name: $0.name, start: $0.start.rounded(), end: $0.end.rounded()) })
        }
        return MapGallery.Entry(id: id, slug: file.id, name: file.name, blurb: file.blurb, version: file.version,
                                author: Author(name: file.author.name, key: report.signedBy?.hex), license: file.license,
                                added: added.timeIntervalSince1970.rounded(), status: status, reviewer: reviewer,
                                tags: tags ?? Self.tags(report), bytes: bytes, urls: urls, preview: preview, routes: routes, previous: nil)
    }

    /// The lap's heights at `profilePoints` evenly spaced places, to a tenth of a metre.
    static func profile(_ heights: [Double]) -> [Double] {
        guard heights.count > 1 else { return heights.map { ($0 * 10).rounded() / 10 } }
        let n = profilePoints
        return (0..<n).map { k in
            let x = Double(k) / Double(n - 1) * Double(heights.count - 1)
            let i = min(Int(x), heights.count - 2), f = x - Double(i)
            return ((heights[i] * (1 - f) + heights[i + 1] * f) * 10).rounded() / 10
        }
    }

    /// The tags a map gets unless a curator says otherwise: climbing (a long route that climbs 12 m a km or more),
    /// flat (every route under 5 m a km), crit (a route under 5 km), a real place (it has a place on the globe, or
    /// OpenStreetMap's licence) and fantasy (not a real place, in a made-up country: Mars, the grid, or glowing water).
    static func tags(_ report: MapReport) -> [MapGallery.Tag] {
        var out: [MapGallery.Tag] = []
        let routes = report.routes
        func perKm(_ r: MapRouteSummary) -> Double { r.ascent / max(r.lapLength / 1000, 0.1) }
        if routes.contains(where: { $0.lapLength >= MapGallery.listedLap && perKm($0) >= 12 }) { out.append(.climbing) }
        if !routes.isEmpty, routes.allSatisfy({ perKm($0) < 5 }) { out.append(.flat) }
        if routes.contains(where: { $0.lapLength < MapGallery.listedLap }) { out.append(.crit) }
        let real = report.file?.world.geo != nil || (report.file?.license ?? "").uppercased().hasPrefix("ODBL")
        if real {
            out.append(.realPlace)
        } else {
            let biomes = Set(report.file?.world.regions.map(\.biome) ?? [])
            if !biomes.isDisjoint(with: ["mars", "grid"]) || (report.theme?.water.glow ?? 0) > 0 { out.append(.fantasy) }
        }
        return out
    }
}

// MARK: - Curators

extension MapGallery {
    /// Someone the maintainer vouches for: their countersignature on a map lists it as a community map. The maintainer
    /// signs `signedBytes` (`bikar gallery curator`), so the certificate travels on its own.
    public struct Curator: Sendable, Equatable {
        /// Ed25519 public key (hex).
        public var key: String
        public var name: String
        /// When the maintainer signed it (seconds since 1970).
        public var since: Double
        public var maintainer: String
        public var signature: String

        public var signedBytes: Data { Data("bikar-gallery-curator|\(key)|\(name)|\(Int(clamped: since))".utf8) }

        public func isValid(trusting keys: [String]) -> Bool {
            guard since.isFinite, abs(since) < 1e15, keys.contains(maintainer), let k = Data(hex: maintainer), let s = Data(hex: signature),
                  Data(hex: key)?.count == 32 else { return false }
            return Identity.verify(s, signedBytes, key: k)
        }

        public static func signed(key: String, name: String, since: Date = Date(), by maintainer: Identity) -> Curator {
            var c = Curator(key: key.lowercased(), name: name, since: since.timeIntervalSince1970.rounded(), maintainer: maintainer.publicKey.hex, signature: "")
            c.signature = maintainer.sign(c.signedBytes).hex
            return c
        }

        init(key: String, name: String, since: Double, maintainer: String, signature: String) {
            self.key = key
            self.name = name
            self.since = since
            self.maintainer = maintainer
            self.signature = signature
        }

        public init(json v: JSONValue, _ path: String) throws {
            var o = try JSONFields(v, path)
            key = try o.string("key").lowercased()
            name = String(try o.string("name").prefix(40))
            since = try o.number("since", default: 0)
            maintainer = try o.string("maintainer").lowercased()
            signature = try o.string("signature").lowercased()
        }

        public var json: JSONValue {
            .object(["key": .string(key), "name": .string(name), "since": .number(since), "maintainer": .string(maintainer), "signature": .string(signature)])
        }
    }
}

// MARK: - Ratings

/// The ratings summary in gallery.json (`ratings`), tallied from riders' signed ratings by a maintainer or a volunteer
/// node (`bikar gallery ratings`, the ratings code's `RatingTally`) and signed by it, so a new phone sees ratings at once.
/// `issued` means every rating signed at or before then that the tallier held is in it: a phone adds the ratings it holds
/// that were signed later on top, by weight.
public struct GalleryRatings: Sendable, Equatable {
    public static let signedPrefix = "bikar-gallery-ratings-v1:"
    /// What an unrated map counts as when maps are sorted by rating: the phantom votes' stars, where a rated map's
    /// Bayesian score starts (`RatingTally`).
    public static var prior: Double { RatingTally.phantomStars }
    public static let maxMaps = 4_000

    public var issued: Double
    /// By map ID.
    public var maps: [String: Map]
    /// The key that tallied and signed it (hex).
    public var by: String
    public var signature: String

    public struct Map: Sendable, Equatable {
        /// The weighted mean of the stars, 1 to 5 ("4.3").
        public var mean: Double
        /// The Bayesian average the gallery sorts by (three phantom 3-star votes, riders weighted).
        public var score: Double
        /// Riders whose rating counted (weight above 0).
        public var count: Int
        /// The sum of their weights.
        public var weight: Double
        /// Riders per star, 1 to 5, unweighted.
        public var stars: [Int]
        /// Qualifying rides seen (each rider's capped), for "most ridden".
        public var rides: Int
        /// By route id, if the tally gives them.
        public var routes: [String: Route]

        public struct Route: Sendable, Equatable {
            public var mean: Double
            public var count: Int
            public var weight: Double
            public init(mean: Double, count: Int, weight: Double) {
                self.mean = mean
                self.count = count
                self.weight = weight
            }
        }

        public init(mean: Double, score: Double, count: Int, weight: Double, stars: [Int], rides: Int, routes: [String: Route] = [:]) {
            self.mean = mean
            self.score = score
            self.count = count
            self.weight = weight
            self.stars = stars
            self.rides = rides
            self.routes = routes
        }
    }

    public init(issued: Double, maps: [String: Map], by: String = "", signature: String = "") {
        self.issued = issued
        self.maps = maps
        self.by = by
        self.signature = signature
    }

    // The raw part as read, so the signature is checked over exactly what was signed (fields a newer tally adds too).
    private var raw: JSONValue?

    public static func == (a: GalleryRatings, b: GalleryRatings) -> Bool {
        a.issued == b.issued && a.maps == b.maps && a.by == b.by && a.signature == b.signature
    }

    public init(json v: JSONValue) throws {
        var o = try JSONFields(v, "ratings")
        issued = try o.number("issued")
        by = try o.string("by").lowercased()
        signature = try o.string("signature").lowercased()
        guard case .object(let list) = try o.need("maps") else { throw MapDecodeError(path: "ratings.maps", message: "expected an object { … }") }
        var maps: [String: Map] = [:]
        for (id, m) in list.prefix(Self.maxMaps) {
            let id = id.lowercased()
            guard id.count == 64, id.allSatisfy(\.isHexDigit) else { continue }
            guard var f = try? JSONFields(m, "ratings.maps.\(id.prefix(12))") else { continue }
            // Counts as whole numbers up to a billion: the part's signature is checked after it's read.
            func whole(_ k: String) -> Int { min(max(Int(clamped: n(k)), 0), 1_000_000_000) }
            func n(_ k: String) -> Double { (try? f.number(k, default: 0)).flatMap { $0.isFinite ? $0 : nil } ?? 0 }
            let stars = ((try? f.optList("stars") { try JSONValue.integer($0, $1) }) ?? []).prefix(5).map { max(0, $0) }
            var routes: [String: Map.Route] = [:]
            if case .object(let rs)? = f.value("routes") {
                for (rid, rv) in rs.prefix(32) {
                    guard var g = try? JSONFields(rv, "route") else { continue }
                    routes[rid] = Map.Route(mean: (try? g.number("mean", default: 0)) ?? 0, count: max(0, (try? g.optInteger("count")).flatMap { $0 } ?? 0),
                                            weight: (try? g.number("weight", default: 0)) ?? 0)
                }
            }
            maps[id] = Map(mean: min(max(n("mean"), 0), 5), score: min(max(n("score"), 0), 5), count: whole("count"),
                           weight: max(0, n("weight")), stars: Array(stars), rides: whole("rides"), routes: routes)
        }
        self.maps = maps
        raw = v
    }

    /// As gallery.json writes it (with `by` and `signature` once signed).
    public var json: JSONValue {
        var o = unsigned
        o["by"] = .string(by)
        o["signature"] = .string(signature)
        return .object(o)
    }

    private var unsigned: [String: JSONValue] {
        var maps: [String: JSONValue] = [:]
        for (id, m) in self.maps {
            var o: [String: JSONValue] = ["mean": .number(m.mean), "score": .number(m.score), "count": .number(Double(m.count)),
                                          "weight": .number(m.weight), "stars": .array(m.stars.map { .number(Double($0)) }), "rides": .number(Double(m.rides))]
            if !m.routes.isEmpty {
                o["routes"] = .object(m.routes.mapValues { .object(["mean": .number($0.mean), "count": .number(Double($0.count)), "weight": .number($0.weight)]) })
            }
            maps[id] = .object(o)
        }
        return ["issued": .number(issued), "maps": .object(maps), "by": .string(by)]
    }

    /// What the signature signs: the prefix and the canonical JSON of the part without `signature`.
    public var signedBytes: Data {
        if let raw, case .object(var o) = raw {
            o["signature"] = nil
            return Data(Self.signedPrefix.utf8) + JSONValue.object(o).canonicalData
        }
        return Data(Self.signedPrefix.utf8) + JSONValue.object(unsigned).canonicalData
    }

    /// Signed by `key`.
    public func signed(by key: Identity) -> GalleryRatings {
        var r = self
        r.raw = nil
        r.by = key.publicKey.hex
        r.signature = key.sign(r.signedBytes).hex
        return r
    }

    /// Signed by one of `keys` (the maintainers' and the index's tallies).
    public func isValid(trusting keys: [String]) -> Bool {
        guard issued.isFinite, keys.contains(by), let k = Data(hex: by), k.count == 32, let s = Data(hex: signature) else { return false }
        return Identity.verify(s, signedBytes, key: k)
    }
}

extension Array where Element: Hashable {
    /// Each element once, first come first kept.
    func uniqued() -> [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}
