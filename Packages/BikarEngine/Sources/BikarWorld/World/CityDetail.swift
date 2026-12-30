import Foundation
import simd
import BikarCore

/// The small things along a real city's ridden roads, from OpenStreetMap (ODbL) and bundled beside the city's own
/// data as `<name>-detail.json` (written by Content/tools/london/detail.py): traffic signals, crossings, bus stops, post
/// boxes, benches, bollards, cycle stands and hire stations, bins, statues, railings, walls and hedges, pitches,
/// playgrounds, and the shops and pubs with their real names. Coordinates are metres east/south of the map's
/// origin, as in `CityData`; `World` lays them into one course's world. A map without the file simply has none.
public struct CityDetail: Sendable {
    /// A point with what the data says about it (`a`, `b`: see each list).
    struct Spot: Sendable {
        var at: SIMD2<Double>
        var a: Double = 0
        var b: Double = 0
        var name: Int = -1
    }
    /// Something that lies along or across a street: where, and a point one metre along the street from there.
    struct Aligned: Sendable {
        var at: SIMD2<Double>
        var ahead: SIMD2<Double>
        var halfWidth: Double
        var kind: Int
    }
    struct Barrier: Sendable {
        /// 0 wall, 1 fence, 2 hedge, 3 railing, 4 retaining wall.
        var kind: Int
        var height: Double
        var line: [SIMD2<Double>]
    }
    struct Pitch: Sendable {
        var centre: SIMD2<Double>
        var ahead: SIMD2<Double>
        var halfLength: Double
        var halfWidth: Double
        /// 0 other, 1 tennis, 2 football or hockey, 3 cricket, 4 basketball or netball, 5 rugby, 6 multi, 7 bowls.
        var sport: Int
        /// 0 grass, 1 asphalt, 2 court paint, 3 clay, 4 artificial turf, 5 sand.
        var surface: Int
    }
    struct Shop: Sendable {
        /// The middle of its front, on the wall, and a point one metre out from the wall.
        var at: SIMD2<Double>
        var out: SIMD2<Double>
        var width: Double
        /// 0 shop, 1 pub, 2 café, 3 restaurant, 4 bar, 5 fast food, 6 bank, 7 pharmacy.
        var kind: Int
        var name: Int
    }

    var names: [String] = []
    var signals: [Aligned] = []
    /// kind: 0 zebra, 1 signal-controlled, 2 marked.
    var crossings: [Aligned] = []
    /// a: 1 with a shelter.
    var stops: [Spot] = []
    var postboxes: [Spot] = []
    var benches: [Spot] = []
    var bollards: [Spot] = []
    /// a: how many bikes.
    var bikeParking: [Spot] = []
    var bins: [Spot] = []
    var cabinets: [Spot] = []
    var lamps: [Spot] = []
    var flagpoles: [Spot] = []
    var clocks: [Spot] = []
    /// a: 1 a red box.
    var phones: [Spot] = []
    /// a: 1 a fountain, 0 a drinking fountain.
    var fountains: [Spot] = []
    /// a: how many docks.
    var hire: [Spot] = []
    /// a: 0 a figure, 1 an obelisk or column, 2 a bust, 3 a sculpture.
    var statues: [Spot] = []
    var barriers: [Barrier] = []
    var pitches: [Pitch] = []
    var playgrounds: [[SIMD2<Double>]] = []
    /// a: radius.
    var bandstands: [Spot] = []
    var kiosks: [Spot] = []
    var shops: [Shop] = []

    private static let cache = LockedBox<[String: CityDetail?]>([:])

    /// The detail file beside a map's data file, decoded once; nil when the map has none.
    static func load(_ design: RouteDesign) -> CityDetail? {
        guard let name = design.dataFile else { return nil }
        if let hit = cache.withLock({ $0[name] }) { return hit }
        let file = name + "-detail"
        var out: CityDetail?
        // Downloaded maps have no street detail of their own yet.
        if !name.hasPrefix("maps/"), let url = Bundle.main.url(forResource: file, withExtension: "json")
            ?? Bundle.main.url(forResource: file, withExtension: "json", subdirectory: name.capitalized),
           let data = try? Data(contentsOf: url),
           let raw = try? JSONDecoder().decode(Raw.self, from: data) {
            out = CityDetail(raw)
        } else if LaunchFlags.perf {
            print("[detail] no street detail for \(name)")
        }
        cache.withLock { $0[name] = .some(out) }
        return out
    }

    // MARK: JSON

    private struct Raw: Decodable {
        struct Line: Decodable { var k: Int; var h: Double?; var p: [[Double]] }
        struct Ring: Decodable { var p: [[Double]] }
        var names: [String]?
        var signals: [[Double]]?
        var crossings: [[Double]]?
        var stops: [[Double]]?
        var postboxes: [[Double]]?
        var benches: [[Double]]?
        var bollards: [[Double]]?
        var bikeParking: [[Double]]?
        var bins: [[Double]]?
        var cabinets: [[Double]]?
        var lamps: [[Double]]?
        var flagpoles: [[Double]]?
        var clocks: [[Double]]?
        var phones: [[Double]]?
        var fountains: [[Double]]?
        var hire: [[Double]]?
        var statues: [[Double]]?
        var barriers: [Line]?
        var pitches: [[Double]]?
        var playgrounds: [Ring]?
        var bandstands: [[Double]]?
        var kiosks: [[Double]]?
        var shops: [[Double]]?
    }

    private init(_ r: Raw) {
        func v(_ a: [Double]) -> SIMD2<Double> { SIMD2(a[0], a[1]) }
        func ahead(_ a: [Double], _ deg: Double) -> SIMD2<Double> { v(a) + SIMD2(cos(deg * .pi / 180), sin(deg * .pi / 180)) }
        /// x, y, then up to two numbers; `name` says which of them (if any) is an index into the names.
        func spots(_ list: [[Double]]?, name: Int? = nil) -> [Spot] {
            (list ?? []).filter { $0.count >= 2 }.map { a in
                var s = Spot(at: v(a))
                if a.count > 2 { s.a = a[2] }
                if a.count > 3 { s.b = a[3] }
                if let name, a.count > name { s.name = Int(a[name]) }
                return s
            }
        }
        names = r.names ?? []
        signals = (r.signals ?? []).filter { $0.count >= 4 }.map { Aligned(at: v($0), ahead: ahead($0, $0[2]), halfWidth: $0[3], kind: 0) }
        crossings = (r.crossings ?? []).filter { $0.count >= 5 }.map { Aligned(at: v($0), ahead: ahead($0, $0[2]), halfWidth: $0[3], kind: Int($0[4])) }
        stops = spots(r.stops, name: 3)
        postboxes = spots(r.postboxes)
        benches = spots(r.benches)
        bollards = spots(r.bollards)
        bikeParking = spots(r.bikeParking)
        bins = spots(r.bins)
        cabinets = spots(r.cabinets)
        lamps = spots(r.lamps)
        flagpoles = spots(r.flagpoles)
        clocks = spots(r.clocks)
        phones = spots(r.phones)
        fountains = spots(r.fountains)
        hire = spots(r.hire, name: 3)
        statues = spots(r.statues, name: 3)
        barriers = (r.barriers ?? []).filter { $0.p.count >= 2 }.map { Barrier(kind: $0.k, height: $0.h ?? 0, line: $0.p.map(v)) }
        pitches = (r.pitches ?? []).filter { $0.count >= 7 }.map {
            Pitch(centre: v($0), ahead: ahead($0, $0[4]), halfLength: $0[2], halfWidth: $0[3], sport: Int($0[5]), surface: Int($0[6]))
        }
        playgrounds = (r.playgrounds ?? []).map { $0.p.map(v) }.filter { $0.count >= 3 }
        bandstands = spots(r.bandstands)
        kiosks = spots(r.kiosks)
        shops = (r.shops ?? []).filter { $0.count >= 6 }.map {
            Shop(at: v($0), out: ahead($0, $0[2]), width: $0[3], kind: Int($0[4]), name: Int($0[5]))
        }
    }

    // MARK: In the world

    /// The same things in one course's world metres (x/z), with directions as unit vectors.
    public struct World: Sendable {
        public struct Spot: Sendable {
            public var at: SIMD2<Float>
            public var a: Float
            var b: Float
            public var name: String?
        }
        public struct Aligned: Sendable {
            public var at: SIMD2<Float>
            public var along: SIMD2<Float>
            public var halfWidth: Float
            public var kind: Int
        }
        public struct Barrier: Sendable {
            public var kind: Int
            public var height: Float
            public var line: [SIMD2<Float>]
        }
        public struct Pitch: Sendable {
            public var centre: SIMD2<Float>
            public var along: SIMD2<Float>
            public var halfLength: Float
            public var halfWidth: Float
            public var sport: Int
            public var surface: Int
        }
        public struct Shop: Sendable {
            public var at: SIMD2<Float>
            public var out: SIMD2<Float>
            public var width: Float
            public var kind: Int
            public var name: String
        }

        public var signals: [Aligned]
        public var crossings: [Aligned]
        public var stops: [Spot]
        public var postboxes: [Spot]
        public var benches: [Spot]
        public var bollards: [Spot]
        public var bikeParking: [Spot]
        public var bins: [Spot]
        public var cabinets: [Spot]
        public var lamps: [Spot]
        public var flagpoles: [Spot]
        public var clocks: [Spot]
        public var phones: [Spot]
        public var fountains: [Spot]
        public var hire: [Spot]
        public var statues: [Spot]
        public var barriers: [Barrier]
        public var pitches: [Pitch]
        public var playgrounds: [[SIMD2<Float>]]
        public var bandstands: [Spot]
        public var kiosks: [Spot]
        public var shops: [Shop]

        /// `place` turns the data's metres into world x/z; `scale` is world metres per data metre.
        init(_ d: CityDetail, scale: Float, place: (SIMD2<Double>) -> SIMD2<Float>) {
            func dir(_ a: SIMD2<Double>, _ b: SIMD2<Double>) -> SIMD2<Float> {
                let v = place(b) - place(a)
                let l = simd_length(v)
                return l > 1e-5 ? v / l : SIMD2(1, 0)
            }
            func spots(_ s: [CityDetail.Spot]) -> [Spot] {
                s.map { Spot(at: place($0.at), a: Float($0.a), b: Float($0.b), name: $0.name >= 0 && $0.name < d.names.count ? d.names[$0.name] : nil) }
            }
            func aligned(_ s: [CityDetail.Aligned]) -> [Aligned] {
                s.map { Aligned(at: place($0.at), along: dir($0.at, $0.ahead), halfWidth: Float($0.halfWidth) * scale, kind: $0.kind) }
            }
            signals = aligned(d.signals)
            crossings = aligned(d.crossings)
            stops = spots(d.stops)
            postboxes = spots(d.postboxes)
            benches = spots(d.benches)
            bollards = spots(d.bollards)
            bikeParking = spots(d.bikeParking)
            bins = spots(d.bins)
            cabinets = spots(d.cabinets)
            lamps = spots(d.lamps)
            flagpoles = spots(d.flagpoles)
            clocks = spots(d.clocks)
            phones = spots(d.phones)
            fountains = spots(d.fountains)
            hire = spots(d.hire)
            statues = spots(d.statues)
            barriers = d.barriers.map { Barrier(kind: $0.kind, height: Float($0.height), line: $0.line.map(place)) }
            pitches = d.pitches.map {
                Pitch(centre: place($0.centre), along: dir($0.centre, $0.ahead), halfLength: Float($0.halfLength) * scale,
                      halfWidth: Float($0.halfWidth) * scale, sport: $0.sport, surface: $0.surface)
            }
            playgrounds = d.playgrounds.map { $0.map(place) }
            bandstands = spots(d.bandstands)
            kiosks = spots(d.kiosks)
            shops = d.shops.compactMap { s in
                guard s.name >= 0, s.name < d.names.count else { return nil }
                return Shop(at: place(s.at), out: dir(s.at, s.out), width: Float(s.width) * scale, kind: s.kind, name: d.names[s.name])
            }
        }
    }
}
