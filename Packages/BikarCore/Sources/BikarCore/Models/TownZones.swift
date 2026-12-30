import Foundation

/// Which shops open where in a map's villages and towns (villages.json's `zones`, optional). A zone is a kind of place (a
/// parade of nice shops, a quarter for the evening, a working edge), with the trades that open in it; a village has
/// its zones as circles on the map, and its own shops by trade. Without it a village's shops are its kind's, by chance.
///
/// ```json
/// "zones": {
///   "kinds": { "parade": { "trades": ["baker", "cafe"], "every": 13, "boards": [["#7a1f2b", "#fff4dc"]], "neon": ["#ffb03a"] },
///              "homes": { "trades": ["grocer"], "every": 90 } },
///   "otherwise": "homes",
///   "places": { "Hillton": { "zones": [{ "zone": "parade", "at": [440, -640], "radius": 90 }],
///                            "shops": { "baker": ["PANE E SOLE"], "cafe": ["CAFFÈ DEL COLLE"] } } } }
/// ```
public struct TownZones: Sendable, Equatable {
    public struct Kind: Sendable, Equatable {
        public var trades: [String]
        /// Metres along the street from one shop to the next on the same side.
        public var every = 14.0
        /// The colours of its shops' boards, each its fill and its letters; none for the house's own.
        public var boards: [Board] = []
        /// The colours of its signs' light; none for the village's own.
        public var neon: [UInt32] = []
    }
    public struct Board: Sendable, Equatable {
        public var fill: UInt32
        public var ink: UInt32
    }
    /// A circle of the map's ground, in its metres.
    public struct Area: Sendable, Equatable {
        public var zone: String
        public var at: SIMD2<Double>
        public var radius: Double
    }
    public struct Place: Sendable, Equatable {
        /// The first that holds a spot is its zone.
        public var zones: [Area] = []
        /// The names over its shops, by trade, each opened once.
        public var shops: [String: [String]] = [:]
    }

    public var kinds: [String: Kind] = [:]
    /// The zone of everywhere else in a place that has zones.
    public var otherwise: String?
    public var places: [String: Place] = [:]

    public init() {}

    /// The zone at a spot of the map: a place's own there, else `otherwise`; nil where neither says.
    public func zone(at p: SIMD2<Double>) -> String? {
        for (_, place) in places.sorted(by: { $0.key < $1.key }) {
            for a in place.zones {
                let d = p - a.at
                if d.x * d.x + d.y * d.y < a.radius * a.radius { return a.zone }
            }
        }
        return otherwise
    }

    /// A trade's name: 1–32 of a–z 0–9 -.
    public static func isTrade(_ s: String) -> Bool { MapWad.isName(s) && s.utf8.count <= 32 }

    static func read(_ v: JSONValue, _ path: String) throws -> TownZones {
        var f = try JSONFields(v, path), out = TownZones()
        guard case .object(let kinds) = try f.need("kinds"), (1...16).contains(kinds.count) else {
            throw MapDecodeError(path: f.at("kinds"), message: "expected { \"zone\": { … } }, 1–16 zones")
        }
        for (name, v) in kinds {
            let path = f.at("kinds") + "." + name
            guard MapWad.isName(name) else { throw MapDecodeError(path: path, message: "a zone's name is 1–64 of a–z 0–9 - _") }
            var k = try JSONFields(v, path)
            let trades = try k.strings("trades")
            guard trades.count <= 64, trades.allSatisfy(isTrade), Set(trades).count == trades.count else {
                throw MapDecodeError(path: k.at("trades"), message: "up to 64 trades, each once and 1–32 of a–z 0–9 -")
            }
            var kind = Kind(trades: trades)
            kind.every = try k.number("every", default: 14)
            guard (6...1000).contains(kind.every) else { throw MapDecodeError(path: k.at("every"), message: "6–1,000 metres from shop to shop") }
            kind.boards = try k.optList("boards") { v, p in
                let c = try VillageBook.colours(v, p)
                guard c.count == 2 else { throw MapDecodeError(path: p, message: "a board's colour and its letters'") }
                return Board(fill: c[0], ink: c[1])
            }
            guard kind.boards.count <= 32 else { throw MapDecodeError(path: k.at("boards"), message: "at most 32") }
            kind.neon = try k.value("neon").map { try VillageBook.colours($0, k.at("neon")) } ?? []
            if let extra = k.unknownKeys().first { throw MapDecodeError(path: k.at(extra), message: "isn't a field of a zone (trades, every, boards, neon)") }
            out.kinds[name] = kind
        }
        out.otherwise = try f.optString("otherwise")
        if let o = out.otherwise, out.kinds[o] == nil { throw MapDecodeError(path: f.at("otherwise"), message: "“\(o)” isn't one of the zones") }
        if let v = f.value("places") {
            guard case .object(let d) = v, d.count <= 256 else { throw MapDecodeError(path: f.at("places"), message: "expected { \"village\": { … } }, at most 256") }
            for (name, v) in d {
                var p = try JSONFields(v, f.at("places") + "." + name)
                var place = Place()
                place.zones = try p.optList("zones") { v, path in
                    var a = try JSONFields(v, path)
                    let area = Area(zone: try a.string("zone"), at: try a.point("at"), radius: try a.number("radius"))
                    guard out.kinds[area.zone] != nil else { throw MapDecodeError(path: a.at("zone"), message: "“\(area.zone)” isn't one of the zones") }
                    guard (5...5000).contains(area.radius) else { throw MapDecodeError(path: a.at("radius"), message: "5–5,000 m") }
                    if let extra = a.unknownKeys().first { throw MapDecodeError(path: a.at(extra), message: "isn't a field of a place's zone (zone, at, radius)") }
                    return area
                }
                guard place.zones.count <= 32 else { throw MapDecodeError(path: p.at("zones"), message: "at most 32") }
                if let v = p.value("shops") {
                    guard case .object(let d) = v else { throw MapDecodeError(path: p.at("shops"), message: "expected { \"trade\": [\"NAME\"] }") }
                    var seen: Set<String> = []
                    for (trade, v) in d {
                        let path = p.at("shops") + "." + trade
                        let names = try JSONValue.list(v, path, JSONValue.string)
                        guard out.kinds.values.contains(where: { $0.trades.contains(trade) }) else { throw MapDecodeError(path: path, message: "no zone has this trade") }
                        guard (1...16).contains(names.count), names.allSatisfy({ (1...32).contains($0.count) }) else { throw MapDecodeError(path: path, message: "1–16 names, each 1–32 characters") }
                        guard names.allSatisfy({ seen.insert($0).inserted }) else { throw MapDecodeError(path: path, message: "a name is one shop's in a village") }
                        place.shops[trade] = names
                    }
                }
                if let extra = p.unknownKeys().first { throw MapDecodeError(path: p.at(extra), message: "isn't a field of a place (zones, shops)") }
                out.places[name] = place
            }
        }
        if let extra = f.unknownKeys().first { throw MapDecodeError(path: f.at(extra), message: "isn't a field of zones (kinds, otherwise, places)") }
        return out
    }
}
