import Foundation

// Private races on maps riders add (`.bikarwad`s, AGENTS.md): the longer code that carries the map, the race's link,
// and the map's identity on the network. docs/protocol.md section 7 is the specification.

/// An added map on the network. Bikar's own maps have network numbers 1–31 and bikar.app's downloads 128–255; a map a
/// rider added has none of its own, so its riders go by one in `channels`, worked out from its ID. Apps that don't
/// know the number (0.9.0, Bikar Server) see a map they don't have, and leave its riders out, as they do any such map.
/// Two added maps can share a number: riders on one only count those in their own race, whose ID covers the map's.
public enum CustomMapNet {
    /// The network numbers added maps go by.
    public static let channels: ClosedRange<Int> = 64...127

    /// The number an added map's riders go by: 64 plus the low six bits of its ID's first byte.
    public static func channel(mapID: String) -> UInt8 {
        let first = Data(hex: String(mapID.prefix(2)))?.first ?? 0
        return UInt8(channels.lowerBound) + first & 0x3F
    }

    /// A route of an added map in results and lap records: `<route>@<the map's 64-hex ID>`. Bikar's own maps' ids never
    /// have an `@`, and bikar.app's downloads have 12 hex digits after theirs, so nothing else can be called this.
    public static func name(route: String, mapID: String) -> String { "\(route)@\(mapID)" }

    /// A route and its map's ID from a name made by `name`, if it is one.
    public static func parse(_ name: String) -> (route: String, mapID: String)? {
        let parts = name.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, MapText.isIdentifier(String(parts[0])), isMapID(String(parts[1])) else { return nil }
        return (String(parts[0]), String(parts[1]))
    }

    /// 64 lower-case hex digits: what a map's ID looks like.
    public static func isMapID(_ s: String) -> Bool {
        s.utf8.count == 64 && s.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }
}

/// A private race's code as read, before its map is looked for: what the code says about the race, and which map.
public struct RaceInvite: Equatable, Sendable {
    public enum Map: Equatable, Sendable {
        /// One of Bikar's own maps, by its network number.
        case bikar(index: Int)
        /// A map a rider added: the first 12 bytes of its ID, and which of its routes (its place in map.json).
        case custom(prefix: Data, route: Int)
    }

    public var map: Map
    public var mode: RideMode
    public var laps: Int
    /// The start, or when the code was made for a race that waits for its riders.
    public var start: Date
    public var nonce: UInt32
    public var waitFor: Int?
    /// The map's whole ID, from the race's link (`?map=`), if it came with one.
    public var mapID: String?
    /// Where the map can be downloaded, from the link (`?get=`): https only.
    public var download: URL?

    /// The added map's ID, if it's on this device: the link's (which must match the code), or the one whose ID starts
    /// with the code's 12 bytes.
    public var installedMapID: String? {
        guard case .custom(let prefix, _) = map else { return nil }
        if let mapID { return MapLibrary.customRoutes(map: mapID).isEmpty ? nil : mapID }
        return MapLibrary.customMap(prefix: prefix)
    }

    /// Whether the link's map ID (if any) is the one the code names.
    public var linkMatchesCode: Bool {
        guard case .custom(let prefix, _) = map, let mapID else { return true }
        return CustomMapNet.isMapID(mapID) && mapID.hasPrefix(prefix.hex)
    }

    /// Whether a map's ID is the one this race is on (the link's whole ID if it gave one, otherwise the code's 12 bytes).
    public func wants(_ id: String) -> Bool {
        guard case .custom(let prefix, _) = map else { return false }
        if let mapID { return id == mapID }
        return id.hasPrefix(prefix.hex)
    }

    /// The race, once its map is on this device (nil if it isn't, or if the map has no such route).
    public var event: EventSpec? {
        let design: RouteDesign
        var wad: String?
        switch map {
        case .bikar(let index):
            guard let d = MapLibrary.find(index: index), MapLibrary.isMultiplayer(d.id) else { return nil }
            design = d
        case .custom(_, let route):
            guard linkMatchesCode, let id = installedMapID else { return nil }
            let routes = MapLibrary.customRoutes(map: id)
            guard routes.indices.contains(route) else { return nil }
            design = routes[route]
            wad = id
        }
        var e = EventSpec(mode: mode, mapID: design.id, laps: laps, start: start, minutes: laps == 0 ? 45 : 0, isPrivate: true, nonce: nonce)
        e.waitFor = waitFor
        e.mapWad = wad
        return e
    }

    public var isCustom: Bool { if case .custom = map { true } else { false } }
}

extension PrivateCode {
    /// What a code says, to this version.
    public enum Reading: Equatable, Sendable {
        /// A race this device can join now.
        case race(EventSpec)
        /// A race on a map a rider added, which isn't on this device (yet).
        case needsMap(RaceInvite)
        /// A code from a newer Bikar, of a kind this version doesn't know.
        case needsNewerApp
        case invalid
    }

    /// The code's own letters: upper case, `O` read as 0, `I` and `L` as 1, everything else (hyphens, spaces) dropped.
    static func letters(_ code: String) -> [Character] {
        code.uppercased().replacingOccurrences(of: "O", with: "0").replacingOccurrences(of: "I", with: "1")
            .replacingOccurrences(of: "L", with: "1").filter { codeAlphabet.contains($0) }
    }

    static let codeAlphabet = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")

    /// A code on a map a rider added is the race's 11 letters (as `make`, its map number being the route's place in the
    /// map) then 20 more: 100 bits, the code's version (4) and the first 12 bytes of the map's ID (96). 0.9.0 reads
    /// only codes of 11 letters (or 12, ending in a category), so it refuses these rather than misreading them.
    public static let customVersion = 1
    public static let customLetters = 31

    /// A private race on a map a rider added: `mapID` is its whole ID (64 hex digits), `route` its route's place in
    /// map.json (0–31).
    public static func makeCustom(mode: RideMode, mapID: String, route: Int, laps: Int, start: Date,
                                  nonce: UInt16 = .random(in: 0...UInt16.max), waitFor: Int? = nil) -> String? {
        guard CustomMapNet.isMapID(mapID), (0...31).contains(route), let id = Data(hex: mapID) else { return nil }
        let race = make(mode: mode, mapIndex: route, laps: laps, start: start, nonce: nonce, waitFor: waitFor)
        // The version on top, then the ID's first 12 bytes: 4 + 96 bits, 20 letters.
        var bits: [UInt8] = []
        for k in stride(from: 3, through: 0, by: -1) { bits.append(UInt8(customVersion >> k & 1)) }
        for byte in id.prefix(12) { for k in stride(from: 7, through: 0, by: -1) { bits.append(byte >> UInt8(k) & 1) } }
        var tail: [Character] = []
        for i in stride(from: 0, to: bits.count, by: 5) {
            let v = bits[i..<i + 5].reduce(0) { $0 << 1 | Int($1) }
            tail.append(codeAlphabet[v])
        }
        let t = String(tail)
        let groups = stride(from: 0, to: 20, by: 5).map { i in String(t.dropFirst(i).prefix(5)) }
        return ([race] + groups).joined(separator: "-")
    }

    /// A race its organiser starts, on a map a rider added (`makeOrganiserStarts`'s mark in the nonce).
    public static func makeCustomOrganiserStarts(mode: RideMode, mapID: String, route: Int, laps: Int, made: Date, organiserKey: Data) -> String? {
        makeCustom(mode: mode, mapID: mapID, route: route, laps: laps, start: made, nonce: organiserTag(organiserKey) << 6, waitFor: 1)
    }

    /// Reads any code: Bikar's own maps' (exactly as `decode`), a map a rider added (on this device or not), or one from
    /// a newer version (a code longer than 12 letters whose version this one doesn't know).
    public static func read(_ code: String) -> Reading {
        let l = letters(code)
        if l.count <= 12 { return decode(code).map { .race($0) } ?? .invalid }
        guard version(l) == customVersion else { return version(l) == 0 ? .invalid : .needsNewerApp }
        return invite(code).map(resolve) ?? .invalid
    }

    /// Reads a race's link (`RaceLink`): its code, with the map's ID and download address it carries.
    public static func read(link: RaceLink.Parts) -> Reading {
        guard letters(link.code).count > 12, var invite = invite(link.code) else { return read(link.code) }
        invite.mapID = link.mapID
        invite.download = link.download
        return resolve(invite)
    }

    private static func resolve(_ invite: RaceInvite) -> Reading {
        if let e = invite.event { return .race(e) }
        return invite.isCustom && invite.linkMatchesCode ? .needsMap(invite) : .invalid
    }

    /// Whether enough of a code has been typed to say it isn't right: 11 or 12 letters, or 31 or more (a code on a map a
    /// rider added is 31 letters, so 13 to 30 is one still being typed).
    public static func isComplete(_ code: String) -> Bool {
        let n = letters(code).count
        return n == 11 || n == 12 || n >= customLetters
    }

    /// The version a code longer than 12 letters says it is (the top 4 bits of its 12th letter on).
    private static func version(_ l: [Character]) -> Int {
        guard l.count > 11, let v = codeAlphabet.firstIndex(of: l[11]) else { return 0 }
        return v >> 1
    }

    /// A code read as far as it goes without looking for its map: nil if it isn't one this version reads.
    public static func invite(_ code: String) -> RaceInvite? {
        let l = letters(code)
        if l.count == 11 || l.count == 12 {
            guard let e = decode(code), let d = e.design else { return nil }
            return RaceInvite(map: .bikar(index: d.index), mode: e.mode, laps: e.laps, start: e.start, nonce: e.nonce, waitFor: e.waitFor)
        }
        guard l.count == customLetters, version(l) == customVersion else { return nil }
        var v: UInt64 = 0
        for c in l.prefix(11) { v = v << 5 | UInt64(codeAlphabet.firstIndex(of: c)!) }
        let nonce = UInt32(v & 0xFFFF); v >>= 16
        let minute = v & 0x7F_FFFF; v >>= 23
        let laps = Int(v & 0x3F); v >>= 6
        let route = Int(v & 0x1F); v >>= 5
        let waits = v >> 4 & 1 == 1
        guard let mode = RideMode(rawValue: UInt8(v & 0xF)) else { return nil }
        var bits: [UInt8] = []
        for c in l.dropFirst(11) {
            let x = codeAlphabet.firstIndex(of: c)!
            for k in stride(from: 4, through: 0, by: -1) { bits.append(UInt8(x >> k & 1)) }
        }
        var prefix = Data()
        for i in stride(from: 4, to: 100, by: 8) { prefix.append(bits[i..<i + 8].reduce(0) { $0 << 1 | $1 }) }
        let start = Date(timeIntervalSince1970: epoch + Double(minute) * 60)
        return RaceInvite(map: .custom(prefix: prefix, route: route), mode: mode, laps: laps, start: start, nonce: nonce,
                          waitFor: waits ? Int(nonce & 0x3F) : nil)
    }
}

/// A private race's link. The QR code holds the one the app opens (`bikar://race/<code>`); the message that's shared
/// carries the web one, bikar.app's race page, which explains, offers the app and the map, and opens the race in the
/// app. On a map a rider added, both carry the map's whole ID and, if its maker gave one, where to download it:
/// `https://www.bikar.app/race?code=<code>&map=<map ID>&get=<download address>`. The web link puts the code in the
/// query, so nothing depends on how the site's hosting redirects `/race/<code>` (whether it keeps the query);
/// `/race/<code>` links (0.9.0's, and typed ones) are still read.
public enum RaceLink {
    public static let webHost = "www.bikar.app"

    public struct Parts: Equatable, Sendable {
        public var code: String
        public var mapID: String?
        public var download: URL?

        public init(code: String, mapID: String? = nil, download: URL? = nil) {
            self.code = code
            self.mapID = mapID
            self.download = download
        }
    }

    /// The web link, for messages.
    public static func web(_ p: Parts) -> URL {
        var query = ["code=" + escape(p.code)]
        if let m = p.mapID { query.append("map=" + escape(m)) }
        if let g = p.download { query.append("get=" + escape(g.absoluteString)) }
        return URL(string: "https://\(webHost)/race?" + query.joined(separator: "&")) ?? URL(string: "https://\(webHost)/race")!
    }
    /// The link the app opens, for the QR code.
    public static func app(_ p: Parts) -> URL { url("bikar://race/", p) }

    private static func url(_ base: String, _ p: Parts) -> URL {
        var s = base + escape(p.code)
        var query: [String] = []
        if let m = p.mapID { query.append("map=" + escape(m)) }
        if let g = p.download { query.append("get=" + escape(g.absoluteString)) }
        if !query.isEmpty { s += "?" + query.joined(separator: "&") }
        return URL(string: s) ?? URL(string: base)!
    }

    /// Everything but unreserved characters percent-encoded, so an address's own `?`, `&` and `=` stay in it.
    private static func escape(_ s: String) -> String {
        var allowed = CharacterSet()
        allowed.insert(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }

    /// A download address a maker may give: https, with a host, under 1,024 characters.
    public static func downloadAddress(_ s: String) -> URL? {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.utf8.count <= 1024, let u = URL(string: t), u.scheme?.lowercased() == "https", let h = u.host, !h.isEmpty,
              u.user == nil, u.password == nil else { return nil }
        return u
    }

    /// Reads `bikar://race/<code>…`, `https://www.bikar.app/race?code=<code>…` or `https://www.bikar.app/race/<code>…`
    /// (or bikar.app without the www). A map ID
    /// that isn't one, or a download address that isn't https, is left out.
    public static func parse(_ url: URL) -> Parts? {
        guard let c = URLComponents(url: url, resolvingAgainstBaseURL: false), let scheme = c.scheme?.lowercased() else { return nil }
        let path = c.path.split(separator: "/").map(String.init)
        let code: String
        switch scheme {
        case "bikar":
            guard c.host?.lowercased() == "race", let first = path.first else { return nil }
            code = first
        case "https":
            guard let host = c.host?.lowercased(), host == webHost || host == "bikar.app", path.first == "race" else { return nil }
            if path.count >= 2 { code = path[1] }
            else if let q = c.queryItems?.first(where: { $0.name == "code" })?.value, !q.isEmpty { code = q }
            else { return nil }
        default:
            return nil
        }
        let items = c.queryItems ?? []
        let map = items.first { $0.name == "map" }?.value?.lowercased()
        let get = items.first { $0.name == "get" }?.value.flatMap(downloadAddress)
        return Parts(code: code, mapID: map.flatMap { CustomMapNet.isMapID($0) ? $0 : nil }, download: get)
    }
}

extension PrivateCode {
    /// The race in what a rider pasted: the link or the code in a friend's whole message, or the text as it is.
    public static func found(in pasted: String) -> String {
        let text = pasted.trimmingCharacters(in: .whitespacesAndNewlines)
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        guard words.count > 1 else { return text }
        return words.first { $0.contains("://") && URL(string: $0).flatMap(RaceLink.parse) != nil }
            ?? words.first { read($0) != .invalid } ?? text
    }
}
