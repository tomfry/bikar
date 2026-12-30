import Foundation
#if canImport(simd)
import simd
#endif

/// A map's `life.json` (AGENTS.md, "life.json: what moves"): the things that move on their own, all off the shared
/// clock so every rider sees the same at the same moment: models drifting, going round a course or along a line
/// (balloons, an airship, boats, a ferry, a cable car's cabins), flocks wheeling over a spot, copies of placed models
/// that move where they stand (a marmot popping up, a tumbleweed rolling), and timelines: a model's parts moved by
/// keys over a cycle, with their effects (a rocket's launch). Read strictly, as every map file is.
///
/// ```json
/// { "movers": [
///     { "name": "balloon", "model": "base:balloon-1", "tint": { "paint": "#d8342e" }, "height": 210,
///       "drift": { "centre": [1200, 3400], "reach": [300, 240], "rise": 22,
///                  "periods": [760, 190, 910], "phases": [0, 0, 0.3] }, "spin": 240 },
///     { "name": "ferry", "model": "base:ferry", "height": 0,
///       "path": { "points": [[0, 0], [800, 0], [800, 600]], "closed": true, "smooth": true, "speed": 7.5 },
///       "bob": { "height": 0.15, "period": 10.47 } } ],
///   "flocks": [{ "flock": "gulls", "at": [200, 450], "height": 26, "radius": 30 }],
///   "moving": [{ "model": "base:tumbleweed", "roll": { "distance": 6, "period": 14, "radius": 0.45 } }],
///   "timelines": [{ "model": "rocket", "at": [400, -900], "period": 600, "parts": [ … ], "effects": [ … ] }] }
/// ```
public struct LifeBook: Sendable, Equatable {
    /// How high a mover goes.
    public enum Height: Sendable, Equatable {
        /// Metres above the sea's datum (as map.json's heights).
        case at(Double)
        /// `by` metres above what's under it: the ground, or the water where it's over water (the lake it's over, or the
        /// sea).
        case surface(by: Double)
        /// `by` metres above the water: the lake it's over, or else the sea (a boat, whatever the ground under it).
        case water(by: Double)
        /// Over the highest ground under its course by `clear` metres, and never below `least`.
        case clear(by: Double, least: Double)
    }

    /// A wave up and down (and a lean that swings with it).
    public struct Bob: Sendable, Equatable {
        public var height: Double
        /// Seconds a wave.
        public var period: Double
        /// Where in its wave it starts, 0–1.
        public var phase: Double
    }

    /// A lean about the way it goes: degrees, positive to its left (its right side up), swinging by `sway` (a share of
    /// itself) with its bob.
    public struct Lean: Sendable, Equatable {
        public var angle: Double
        public var sway: Double
    }

    public enum Motion: Sendable, Equatable {
        /// A slow wander about a spot: across by `reach` (east, south) and up and down by `rise`, each a wave of its own
        /// period (seconds) and phase (0–1): x, rise, y.
        case drift(centre: SIMD2<Double>, reach: SIMD2<Double>, rise: Double, periods: SIMD3<Double>, phases: SIMD3<Double>)
        /// Round an ellipse (`radii` east and south), once every `period` seconds, starting `phase` (0–1) of the way round
        /// from its east end; clockwise as seen from above, or not.
        case circuit(centre: SIMD2<Double>, radii: SIMD2<Double>, period: Double, phase: Double, clockwise: Bool)
        /// Along a line of points, round and round (`closed`: the last point joins back to the first; otherwise from the
        /// start again), at `speed` m/s or once every `period` seconds, smoothed into a curve through them if `smooth`.
        /// Points with a third number are at that height. `follow` names lines a map's set pieces carry (a cable car's
        /// `up` and `down` ropes, landmarks.json's `paths`), joined in turn: where the world has them, they're the
        /// line (at `speed`), and `points` are only for where it hasn't.
        case path(points: [SIMD3<Double>], heights: Bool, closed: Bool, smooth: Bool, speed: Double?, period: Double?, follow: [String])
    }

    public struct Mover: Sendable, Equatable {
        /// What `-bikar-sight` calls it (for screenshots); optional.
        public var name: String?
        public var model: String
        /// Each copy's colours for its tint materials, in turn (one entry: every copy alike).
        public var tints: [[String: SIMD3<Float>]] = []
        public var scale: Double = 1
        /// The routes (map.json's ids) it's on; empty: all of them.
        public var routes: [String] = []
        /// Copies spaced evenly along a path.
        public var count: Int = 1
        public var motion: Motion
        public var height: Height = .at(0)
        /// Seconds a turn about its own upright, if it turns.
        public var spin: Double?
        /// Degrees clockwise from north it always faces; nil: it faces the way it goes.
        public var facing: Double?
        public var bob: Bob?
        public var lean: Lean?
    }

    /// A flock (Base/flocks.json's) wheeling over a spot.
    public struct Flock: Sendable, Equatable {
        public var flock: String
        public var at: SIMD2<Double>
        public var height: Height
        /// Metres across its rings (each ring a share of it).
        public var radius: Double
        /// Seconds added to each ring's period (a flock a little slower than another).
        public var slower: Double = 0
        /// Where in its wheel and bob it starts, 0–1.
        public var phase: Double = 0
        public var seed: UInt64 = 0
        public var routes: [String] = []
        public var name: String?
    }

    /// How placed copies of a model move where they stand.
    public enum Way: Sendable, Equatable {
        /// Down out of sight by `depth` metres for `hidden` (a share, 0–1) of every `period` seconds, then up again.
        case pop(depth: Double, period: Double, hidden: Double)
        /// Rolling `distance` metres along its own x and back every `period` seconds, turning as a ball of `radius`.
        case roll(distance: Double, period: Double, radius: Double)
        /// Wandering round where it stands and stopping to graze (`Graze`).
        case graze(Graze)
    }

    /// A grazing animal: it turns to face somewhere within `radius` metres of where it stands, walks there at `pace`
    /// metres a second, stops for `pause` seconds (least to most) with its `head` part dipped `dip` degrees (looking up
    /// now and then in a long one), then turns and walks again. Every step is drawn from the shared clock and the
    /// copy's own seed, so every rider sees each animal in the same place at the same moment.
    public struct Graze: Sendable, Equatable {
        public var radius: Double
        public var pace: Double
        public var pause: ClosedRange<Double>
        public var dip: Double = 40

        public init(radius: Double, pace: Double, pause: ClosedRange<Double>, dip: Double = 40) {
            self.radius = radius
            self.pace = pace
            self.pause = pause
            self.dip = dip
        }

        /// Where a copy is: `x` and `z` metres from where it stands, in its own frame (x to its right, z to its back, as
        /// a model's), turned `yaw` radians about up (the right-hand way: 0 faces as placed), its head dipped `dip`
        /// radians, and whether it's walking (or turning to walk) rather than standing.
        public struct Pose: Sendable, Equatable {
            public var x: Double
            public var z: Double
            public var yaw: Double
            public var dip: Double
            public var walking: Bool
        }

        /// How fast it turns on the spot before it walks, radians a second.
        public static let turnRate = 2.0

        /// The longest a walk takes (across the whole circle, after a half turn), seconds.
        public var longestWalk: Double { 2 * radius / pace + .pi / Self.turnRate }

        /// Its cycles: each a walk then a pause, `cycle` seconds apart give or take `jitter` (so the pauses run from
        /// `pause`'s least to its most).
        var jitter: Double { max(0, (pause.upperBound - pause.lowerBound - longestWalk) / 2) }
        var cycle: Double { longestWalk + pause.lowerBound + jitter }

        /// A number 0–1 drawn for the copy `seed`'s cycle `k` (one of several, `i`): the same every time.
        static func unit(_ seed: UInt64, _ k: Int64, _ i: UInt64) -> Double {
            var z = seed &+ UInt64(bitPattern: k) &* 0x9E37_79B9_7F4A_7C15 &+ i &* 0xD1B5_4A32_D192_ED03
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            z ^= z >> 31
            return Double(z >> 11) / Double(UInt64(1) << 53)
        }

        /// Where cycle `k`'s walk ends: anywhere in the circle, evenly.
        func spot(_ seed: UInt64, _ k: Int64) -> SIMD2<Double> {
            let r = radius * Self.unit(seed, k, 1).squareRoot(), a = 2 * Double.pi * Self.unit(seed, k, 2)
            return SIMD2(r * cos(a), r * sin(a))
        }

        /// When cycle `k` starts, seconds on the clock.
        func start(_ seed: UInt64, _ k: Int64) -> Double { Double(k) * cycle + jitter * Self.unit(seed, k, 3) }

        /// The turn that faces its front (-z) along `d` (x, z).
        static func heading(_ d: SIMD2<Double>) -> Double { atan2(-d.x, -d.y) }

        static func ease(_ x: Double) -> Double {
            let u = min(max(x, 0), 1)
            return u * u * (3 - 2 * u)
        }

        /// Where the copy `seed` is at `t` (seconds on the shared clock).
        public func pose(at t: Double, seed: UInt64) -> Pose {
            let c = cycle
            var k = Int64((t / c).rounded(.down))
            if t < start(seed, k) { k -= 1 }
            let from = spot(seed, k - 1), to = spot(seed, k), before = spot(seed, k - 2)
            let leg = to - from
            let length = (leg * leg).sum().squareRoot()
            let faced = (from - before) * (from - before)
            let was = faced.sum() > 1e-6 ? Self.heading(from - before) : 0
            let goes = length > 1e-3 ? Self.heading(leg) : was
            var turn = goes - was
            turn = atan2(sin(turn), cos(turn))
            let turning = abs(turn) / Self.turnRate, walking = length / pace
            let s = t - start(seed, k)
            if s < turning {
                return Pose(x: from.x, z: from.y, yaw: was + turn * Self.ease(s / turning), dip: 0, walking: true)
            }
            if s < turning + walking {
                let p = from + leg * Self.ease((s - turning) / walking)
                return Pose(x: p.x, z: p.y, yaw: goes, dip: 0, walking: true)
            }
            // Grazing: the head goes down once it's stopped and comes up just before it goes on; in a long pause it looks
            // up once, somewhere in the middle.
            let pauseLength = start(seed, k + 1) - start(seed, k) - turning - walking
            let p = s - turning - walking
            var down = Self.ease((p - 0.3) / 0.6) * Self.ease((pauseLength - p - 0.3) / 0.6)
            if pauseLength > 8 {
                let mid = pauseLength * (0.35 + 0.3 * Self.unit(seed, k, 4))
                down *= 1 - Self.ease((p - (mid - 0.9)) / 0.4) * Self.ease((mid + 0.9 - p) / 0.4)
            }
            return Pose(x: to.x, z: to.y, yaw: goes, dip: down * dip * .pi / 180, walking: false)
        }
    }

    /// Every copy the map places of `model` (props.json, scenes, the roadside's scenes) moves this way, each in its own
    /// time.
    public struct Moving: Sendable, Equatable {
        public var model: String
        public var way: Way
    }

    /// A model's parts moved by a timeline.
    public struct Timeline: Sendable, Equatable {
        /// A key: at `at` seconds into the cycle, `lift` metres up; reached from the key before along `ease`.
        public struct Key: Sendable, Equatable {
            public enum Ease: String, Sendable, Equatable, CaseIterable {
                /// Evenly.
                case linear
                /// Speeding up from rest: the share of the way is the share of the time squared.
                case `in`
                /// Slowing to rest: 1 − (1 − share of the time)³.
                case out
            }
            public var at: Double
            public var lift: Double
            public var ease: Ease
        }

        public struct Part: Sendable, Equatable {
            /// The model's named part (`o stage-1`).
            public var part: String
            /// Another part it rides on (moves with), if any.
            public var with: String?
            public var keys: [Key] = []
            /// When it's seen: spans of the cycle, [from, to) seconds; empty: always.
            public var shown: [SIMD2<Double>] = []
            /// Out of sight once lifted higher than this.
            public var hideAbove: Double?
            /// Drawn at `size` of its modelled size, flickering by up to `by` either way (a flame).
            public var flicker: SIMD2<Double>?
            /// Drawn this many times as long while the part it rides on is lifted above `above` metres.
            public var stretch: (above: Double, by: Double)?
            /// Drawn as light added to what's behind it (a flame, an exhaust), not as a solid.
            public var additive: Bool = false

            public static func == (a: Part, b: Part) -> Bool {
                a.part == b.part && a.with == b.with && a.keys == b.keys && a.shown == b.shown && a.hideAbove == b.hideAbove
                    && a.flicker == b.flicker && a.stretch?.above == b.stretch?.above && a.stretch?.by == b.stretch?.by && a.additive == b.additive
            }
        }

        /// Dust thrown up round the model's foot while a part is seen and low.
        public struct Effect: Sendable, Equatable {
            public var kind: String
            /// The part whose being seen sets it going; nil: always.
            public var with: String?
            /// Only while that part's model is lifted less than this.
            public var below: Double?
            public var colour: SIMD3<Float>
            public var opacity: Double
            public var radius: Double
            /// Particles a second.
            public var rate: Double
            public var size: Double
            /// Seconds each lasts.
            public var life: Double
            /// Metres a second they're thrown out at.
            public var speed: Double
        }

        public enum Start: Sendable, Equatable {
            /// Every `period` seconds from midnight, 1 January 1970 (UTC): every rider sees the same moment.
            case clock
            /// When the rider first comes within this many metres, then every `period` seconds.
            case near(Double)
        }

        public var model: String
        /// Where it stands, by route (map.json's ids; "" for every route not named).
        public var places: [(routes: [String], at: SIMD2<Double>)]
        public var yaw: Double = 0
        public var period: Double
        public var start: Start = .clock
        public var parts: [Part]
        public var effects: [Effect] = []
        public var name: String?
        /// Moments of the cycle by name (seconds into it), for screenshots (`-bikar-rocket ignition`).
        public var moments: [String: Double] = [:]

        public static func == (a: Timeline, b: Timeline) -> Bool {
            a.model == b.model && a.places.count == b.places.count
                && zip(a.places, b.places).allSatisfy { $0.routes == $1.routes && $0.at == $1.at }
                && a.yaw == b.yaw && a.period == b.period && a.start == b.start && a.parts == b.parts && a.effects == b.effects && a.name == b.name && a.moments == b.moments
        }

        /// Where it stands on a route, if it stands on it.
        public func place(on route: String) -> SIMD2<Double>? {
            places.first { $0.routes.contains(route) }?.at ?? places.first { $0.routes.isEmpty }?.at
        }

        /// A part's lift at a moment of the cycle (its keys').
        public static func lift(_ keys: [Key], at t: Double) -> Double {
            guard let first = keys.first else { return 0 }
            if t < first.at { return first.lift }
            for (a, b) in zip(keys, keys.dropFirst()) where t >= a.at && t < b.at {
                let u = (t - a.at) / (b.at - a.at)
                let k: Double
                switch b.ease {
                case .linear: k = u
                case .in: k = u * u
                case .out: k = 1 - (1 - u) * (1 - u) * (1 - u)
                }
                return a.lift + (b.lift - a.lift) * k
            }
            return keys[keys.count - 1].lift
        }

        /// Whether a moment of the cycle is in one of these spans (none: always).
        public static func within(_ spans: [SIMD2<Double>], _ t: Double) -> Bool {
            spans.isEmpty || spans.contains { t >= $0.x && t < $0.y }
        }
    }

    public var movers: [Mover] = []
    public var flocks: [Flock] = []
    public var moving: [Moving] = []
    public var timelines: [Timeline] = []

    public init(movers: [Mover] = [], flocks: [Flock] = [], moving: [Moving] = [], timelines: [Timeline] = []) {
        self.movers = movers
        self.flocks = flocks
        self.moving = moving
        self.timelines = timelines
    }

    public static let maxBytes = 4 << 20
    public static let maxMovers = 512
    public static let maxPoints = 4_000

    // MARK: Reading

    /// Reads life.json strictly: the first thing wrong throws, with where it is.
    public static func read(_ data: Data) throws -> LifeBook {
        guard data.count <= maxBytes else { throw MapDecodeError(path: "", message: "life.json is \(data.count) bytes; it may be \(maxBytes)") }
        let json: JSONValue
        do { json = try JSONValue.parse(data, limits: .init(depth: 10, values: 400_000, stringBytes: 256)) } catch let e as JSONParseError {
            throw MapDecodeError(path: "", message: e.description)
        }
        var top = try JSONFields(json, "")
        var out = LifeBook()
        out.movers = try top.optList("movers", mover)
        out.flocks = try top.optList("flocks", flock)
        out.moving = try top.optList("moving", moving)
        out.timelines = try top.optList("timelines", timeline)
        if let extra = top.unknownKeys().first { throw MapDecodeError(path: extra, message: "isn't a field of life.json (movers, flocks, moving, timelines)") }
        guard out.movers.count + out.flocks.count + out.timelines.count <= maxMovers else {
            throw MapDecodeError(path: "movers", message: "at most \(maxMovers) movers, flocks and timelines in all")
        }
        return out
    }

    static func ref(_ f: inout JSONFields, _ key: String = "model") throws -> String {
        let m = try f.string(key)
        guard MapProps.validRef(m) else { throw MapDecodeError(path: f.at(key), message: "a model is its name in models/ (\"ferry\") or \"base:<name>\"") }
        return m
    }

    static func optName(_ f: inout JSONFields) throws -> String? {
        guard let n = try f.optString("name") else { return nil }
        guard MapWad.isName(n) else { throw MapDecodeError(path: f.at("name"), message: "a name is 1–64 of a–z 0–9 - _") }
        return n
    }

    static func routes(_ f: inout JSONFields) throws -> [String] {
        let r = try f.strings("routes")
        for id in r where !MapWad.isName(id) { throw MapDecodeError(path: f.at("routes"), message: "“\(id)” isn't a route's id") }
        return r
    }

    static func tints(_ v: JSONValue, _ path: String) throws -> [String: SIMD3<Float>] {
        guard case .object(let list) = v else { throw MapDecodeError(path: path, message: "a tint is { \"material\": \"#rrggbb\" }") }
        var out: [String: SIMD3<Float>] = [:]
        for (k, c) in list {
            guard ModelMaterials.isTint(k) else { throw MapDecodeError(path: path + "." + k, message: "only tint materials (paint, accent, clothes… and those with a -word) take a colour") }
            guard case .string(let hex) = c, let lin = ModelMaterials.colour(hex) else { throw MapDecodeError(path: path + "." + k, message: "a colour is \"#rrggbb\"") }
            out[k] = lin
        }
        return out
    }

    static func point(_ p: SIMD2<Double>, _ path: String) throws -> SIMD2<Double> {
        try MapProps.within(p, path)
        return p
    }

    static func positive(_ f: inout JSONFields, _ key: String, _ lo: Double, _ hi: Double, default d: Double? = nil) throws -> Double {
        let x = try d.map { try f.number(key, default: $0) } ?? f.number(key)
        guard x.isFinite, x >= lo, x <= hi else {
            throw MapDecodeError(path: f.at(key), message: "\(key) is \(JSONValue.canonicalNumber(lo))–\(JSONValue.canonicalNumber(hi))")
        }
        return x
    }

    static func triple(_ f: inout JSONFields, _ key: String, _ d: SIMD3<Double>?, _ ok: ClosedRange<Double>) throws -> SIMD3<Double> {
        guard let v = f.value(key) else {
            guard let d else { throw MapDecodeError(path: f.at(key), message: "is missing") }
            return d
        }
        guard case .array(let a) = v, a.count == 3, case .number(let x) = a[0], case .number(let y) = a[1], case .number(let z) = a[2],
              ok.contains(x), ok.contains(y), ok.contains(z) else {
            throw MapDecodeError(path: f.at(key), message: "\(key) is three numbers, each \(JSONValue.canonicalNumber(ok.lowerBound))–\(JSONValue.canonicalNumber(ok.upperBound))")
        }
        return SIMD3(x, y, z)
    }

    static func height(_ v: JSONValue, _ path: String) throws -> Height {
        if case .number(let h) = v {
            guard abs(h) <= 20_000 else { throw MapDecodeError(path: path, message: "a height is within 20,000 m") }
            return .at(h)
        }
        var f = try JSONFields(v, path)
        func metres(_ key: String, default d: Double? = nil) throws -> Double {
            let h = try d.map { try f.number(key, default: $0) } ?? f.number(key)
            guard abs(h) <= 20_000 else { throw MapDecodeError(path: f.at(key), message: "a height is within 20,000 m") }
            return h
        }
        let out: Height
        if f.value("surface") != nil {
            out = .surface(by: try metres("surface"))
        } else if f.value("water") != nil {
            out = .water(by: try metres("water"))
        } else if f.value("clear") != nil {
            out = .clear(by: try positive(&f, "clear", 0, 5000), least: try metres("least", default: -20_000))
        } else {
            throw MapDecodeError(path: path, message: "a height is metres, { \"surface\": m } (above the ground or water under it), { \"water\": m } (above the water) or { \"clear\": m, \"least\": m } (over the ground)")
        }
        if let extra = f.unknownKeys().first { throw MapDecodeError(path: f.at(extra), message: "isn't a field of a height (surface, water, clear, least)") }
        return out
    }

    static func mover(_ v: JSONValue, _ path: String) throws -> Mover {
        var f = try JSONFields(v, path)
        let name = try optName(&f)
        let model = try ref(&f)
        let kinds = ["drift", "circuit", "path"].filter { f.value($0) != nil }
        guard kinds.count == 1 else { throw MapDecodeError(path: path, message: "a mover has one of \"drift\", \"circuit\" or \"path\"") }
        let motion: Motion
        var g = try JSONFields(try f.need(kinds[0]), f.at(kinds[0]))
        switch kinds[0] {
        case "drift":
            let reach = try g.point("reach")
            guard reach.x >= 0, reach.y >= 0, reach.x <= 50_000, reach.y <= 50_000 else { throw MapDecodeError(path: g.at("reach"), message: "reach is 0–50,000 m") }
            motion = .drift(centre: try point(try g.point("centre"), g.at("centre")), reach: reach, rise: try positive(&g, "rise", 0, 5000, default: 0),
                            periods: try triple(&g, "periods", nil, 1...100_000), phases: try triple(&g, "phases", .zero, -1000...1000))
        case "circuit":
            let radii = try g.point("radii")
            guard radii.x > 0, radii.y > 0, radii.x <= 50_000, radii.y <= 50_000 else { throw MapDecodeError(path: g.at("radii"), message: "radii are 0–50,000 m") }
            motion = .circuit(centre: try point(try g.point("centre"), g.at("centre")), radii: radii, period: try positive(&g, "period", 1, 100_000),
                              phase: try g.number("phase", default: 0), clockwise: try g.bool("clockwise", default: true))
        default:
            var heights = false
            let follow = try g.strings("follow")
            for f in follow where !MapWad.isName(f) { throw MapDecodeError(path: g.at("follow"), message: "“\(f)” isn't a path's name") }
            let pts: [SIMD3<Double>] = try g.optList("points") { v, p in
                guard case .array(let a) = v, a.count == 2 || a.count == 3 else { throw MapDecodeError(path: p, message: "a point is [x, y] or [x, y, height]") }
                if a.count == 3 {
                    heights = true
                    let q = try JSONValue.point3(v, p)
                    _ = try point(SIMD2(q.x, q.y), p)
                    return q
                }
                let q = try point(try JSONValue.point(v, p), p)
                return SIMD3(q.x, q.y, 0)
            }
            guard (2...maxPoints).contains(pts.count) || (pts.isEmpty && !follow.isEmpty) else {
                throw MapDecodeError(path: g.at("points"), message: "a path is 2–\(maxPoints) points (or follows a set piece's paths)")
            }
            var speed: Double?, period: Double?
            if g.value("speed") != nil { speed = try positive(&g, "speed", 0.01, 500) }
            if g.value("period") != nil { period = try positive(&g, "period", 1, 1_000_000) }
            guard speed != nil || period != nil else { throw MapDecodeError(path: path + "." + kinds[0], message: "a path has a speed (m/s) or a period (seconds a lap)") }
            guard follow.isEmpty || speed != nil else { throw MapDecodeError(path: path + "." + kinds[0], message: "a path that follows a set piece's lines goes at a speed") }
            motion = .path(points: pts, heights: heights, closed: try g.bool("closed", default: true), smooth: try g.bool("smooth", default: false),
                           speed: speed, period: period, follow: follow)
        }
        if let extra = g.unknownKeys().first { throw MapDecodeError(path: g.at(extra), message: "isn't a field of \(kinds[0])") }
        var out = Mover(name: name, model: model, motion: motion)
        if let t = f.value("tint") { out.tints = [try tints(t, f.at("tint"))] }
        if f.value("tints") != nil {
            guard out.tints.isEmpty else { throw MapDecodeError(path: f.at("tints"), message: "give tint (every copy alike) or tints (each copy in turn), not both") }
            out.tints = try f.list("tints", tints)
            guard (1...64).contains(out.tints.count) else { throw MapDecodeError(path: f.at("tints"), message: "1–64 tints") }
        }
        out.scale = try positive(&f, "scale", 0.01, 100, default: 1)
        out.routes = try routes(&f)
        out.count = Int(try positive(&f, "count", 1, 64, default: 1))
        if out.count > 1, case .path = motion {} else if out.count > 1 {
            throw MapDecodeError(path: f.at("count"), message: "copies are spaced along a path: count is for a path")
        }
        if let h = f.value("height") { out.height = try height(h, f.at("height")) }
        if f.value("spin") != nil { out.spin = try positive(&f, "spin", 1, 100_000) }
        if f.value("facing") != nil { out.facing = try positive(&f, "facing", -3600, 3600) }
        if let b = f.value("bob") {
            var h = try JSONFields(b, f.at("bob"))
            out.bob = Bob(height: try positive(&h, "height", 0, 1000), period: try positive(&h, "period", 0.1, 100_000), phase: try h.number("phase", default: 0))
            if let extra = h.unknownKeys().first { throw MapDecodeError(path: h.at(extra), message: "isn't a field of bob (height, period, phase)") }
        }
        if let l = f.value("lean") {
            var h = try JSONFields(l, f.at("lean"))
            out.lean = Lean(angle: try positive(&h, "angle", -90, 90), sway: try positive(&h, "sway", 0, 10, default: 0))
            if let extra = h.unknownKeys().first { throw MapDecodeError(path: h.at(extra), message: "isn't a field of lean (angle, sway)") }
        }
        if let extra = f.unknownKeys().first {
            throw MapDecodeError(path: f.at(extra), message: "isn't a field of a mover (name, model, tint, tints, scale, routes, count, drift, circuit, path, height, spin, facing, bob, lean)")
        }
        return out
    }

    static func flock(_ v: JSONValue, _ path: String) throws -> Flock {
        var f = try JSONFields(v, path)
        let kind = try f.string("flock")
        guard MapWad.isName(kind) else { throw MapDecodeError(path: f.at("flock"), message: "a flock is its name in Bikar's flocks.json (\"gulls\")") }
        var out = Flock(flock: kind, at: try point(try f.point("at"), f.at("at")), height: try height(try f.need("height"), f.at("height")),
                        radius: try positive(&f, "radius", 1, 2000))
        out.slower = try positive(&f, "slower", -1000, 1000, default: 0)
        out.phase = try f.number("phase", default: 0)
        out.seed = UInt64(try positive(&f, "seed", 0, 1_000_000, default: 0))
        out.routes = try routes(&f)
        out.name = try optName(&f)
        if let extra = f.unknownKeys().first { throw MapDecodeError(path: f.at(extra), message: "isn't a field of a flock (flock, at, height, radius, slower, phase, seed, routes, name)") }
        return out
    }

    static func moving(_ v: JSONValue, _ path: String) throws -> Moving {
        var f = try JSONFields(v, path)
        let model = try ref(&f)
        let ways = ["pop", "roll", "graze"].filter { f.value($0) != nil }
        guard ways.count == 1 else { throw MapDecodeError(path: path, message: "moving copies \"pop\", \"roll\" or \"graze\" (one of them)") }
        var g = try JSONFields(try f.need(ways[0]), f.at(ways[0]))
        let way: Way
        if ways[0] == "pop" {
            way = .pop(depth: try positive(&g, "depth", 0, 100), period: try positive(&g, "period", 0.5, 10_000), hidden: try positive(&g, "hidden", 0, 1))
        } else if ways[0] == "roll" {
            way = .roll(distance: try positive(&g, "distance", 0, 1000), period: try positive(&g, "period", 0.5, 10_000), radius: try positive(&g, "radius", 0.01, 100))
        } else {
            let radius = try positive(&g, "radius", 0.1, 100), pace = try positive(&g, "pace", 0.05, 10)
            // Its pauses: seconds, or [least, most].
            let pause: ClosedRange<Double>
            let wrong = MapDecodeError(path: g.at("pause"), message: "pause is seconds, or [least, most], each 0–3600")
            switch g.value("pause") {
            case .number(let n)?:
                guard n.isFinite, n >= 0, n <= 3600 else { throw wrong }
                pause = n...n
            case .array(let a)? where a.count == 2:
                guard case .number(let lo) = a[0], case .number(let hi) = a[1], lo.isFinite, hi.isFinite, lo >= 0, lo <= hi, hi <= 3600 else { throw wrong }
                pause = lo...hi
            default:
                throw wrong
            }
            way = .graze(Graze(radius: radius, pace: pace, pause: pause, dip: try positive(&g, "dip", 0, 90, default: 40)))
        }
        if let extra = g.unknownKeys().first { throw MapDecodeError(path: g.at(extra), message: "isn't a field of \(ways[0])") }
        if let extra = f.unknownKeys().first { throw MapDecodeError(path: f.at(extra), message: "isn't a field of moving (model, pop, roll, graze)") }
        return Moving(model: model, way: way)
    }

    static func spans(_ f: inout JSONFields, _ key: String, period: Double) throws -> [SIMD2<Double>] {
        try f.optList(key) { v, p in
            let s = try JSONValue.point(v, p)
            guard s.x >= 0, s.y > s.x, s.y <= period else { throw MapDecodeError(path: p, message: "a span is [from, to] seconds, within the period") }
            return s
        }
    }

    static func timeline(_ v: JSONValue, _ path: String) throws -> Timeline {
        var f = try JSONFields(v, path)
        let model = try ref(&f)
        let period = try positive(&f, "period", 1, 1_000_000)
        var places: [(routes: [String], at: SIMD2<Double>)] = []
        if f.value("at") != nil { places.append(([], try point(try f.point("at"), f.at("at")))) }
        places += try f.optList("places") { v, p in
            var g = try JSONFields(v, p)
            let r = try routes(&g)
            let at = try point(try g.point("at"), g.at("at"))
            if let extra = g.unknownKeys().first { throw MapDecodeError(path: g.at(extra), message: "isn't a field of a place (routes, at)") }
            return (r, at)
        }
        guard !places.isEmpty else { throw MapDecodeError(path: path, message: "a timeline stands \"at\" a spot, or in \"places\" by route") }
        let parts: [Timeline.Part] = try f.list("parts") { v, p in
            var g = try JSONFields(v, p)
            var part = Timeline.Part(part: try g.string("part"))
            guard ModelNames.isValid(part.part) else { throw MapDecodeError(path: g.at("part"), message: "a part is its o name in the model") }
            part.with = try g.optString("with")
            part.keys = try g.optList("keys") { v, kp in
                guard case .array(let a) = v, (2...3).contains(a.count), case .number(let at) = a[0], case .number(let lift) = a[1], at >= 0, at <= period, abs(lift) <= 1_000_000 else {
                    throw MapDecodeError(path: kp, message: "a key is [seconds, metres] or [seconds, metres, \"in\"|\"out\"|\"linear\"], within the period")
                }
                var ease = Timeline.Key.Ease.linear
                if a.count == 3 {
                    guard case .string(let e) = a[2], let k = Timeline.Key.Ease(rawValue: e) else { throw MapDecodeError(path: kp, message: "ease is \"in\", \"out\" or \"linear\"") }
                    ease = k
                }
                return Timeline.Key(at: at, lift: lift, ease: ease)
            }
            for (a, b) in zip(part.keys, part.keys.dropFirst()) where b.at < a.at { throw MapDecodeError(path: g.at("keys"), message: "keys go in order of time") }
            part.shown = try spans(&g, "shown", period: period)
            if g.value("hideAbove") != nil { part.hideAbove = try positive(&g, "hideAbove", 0, 1_000_000) }
            if let fl = g.value("flicker") {
                let q = try JSONValue.point(fl, g.at("flicker"))
                guard q.x > 0, q.x <= 10, q.y >= 0, q.y <= q.x else { throw MapDecodeError(path: g.at("flicker"), message: "flicker is [size, by]: by up to size") }
                part.flicker = q
            }
            if let st = g.value("stretch") {
                let q = try JSONValue.point(st, g.at("stretch"))
                guard q.y > 0, q.y <= 100 else { throw MapDecodeError(path: g.at("stretch"), message: "stretch is [above metres, times as long]") }
                part.stretch = (q.x, q.y)
            }
            part.additive = try g.bool("additive", default: false)
            if let extra = g.unknownKeys().first {
                throw MapDecodeError(path: g.at(extra), message: "isn't a field of a timeline's part (part, with, keys, shown, hideAbove, flicker, stretch, additive)")
            }
            return part
        }
        guard (1...16).contains(parts.count) else { throw MapDecodeError(path: f.at("parts"), message: "1–16 parts") }
        let names = Set(parts.map(\.part))
        for (i, p) in parts.enumerated() {
            // A part rides on one given before it.
            if let w = p.with, !parts[..<i].contains(where: { $0.part == w }) {
                throw MapDecodeError(path: f.at("parts") + "[\(i)].with", message: "“\(w)” isn't one of the parts before it")
            }
        }
        var out = Timeline(model: model, places: places, period: period, parts: parts)
        out.yaw = try positive(&f, "yaw", -3600, 3600, default: 0)
        out.name = try optName(&f)
        if let m = f.value("moments") {
            guard case .object(let list) = m, list.count <= 32 else { throw MapDecodeError(path: f.at("moments"), message: "moments are { \"name\": seconds }, at most 32") }
            for (k, v) in list {
                guard MapWad.isName(k), case .number(let x) = v, x >= 0, x <= period else {
                    throw MapDecodeError(path: f.at("moments") + "." + k, message: "a moment is a name and its seconds into the cycle")
                }
                out.moments[k] = x
            }
        }
        if let s = f.value("start") {
            if case .string("clock") = s { out.start = .clock } else {
                var g = try JSONFields(s, f.at("start"))
                out.start = .near(try positive(&g, "near", 1, 50_000))
                if let extra = g.unknownKeys().first { throw MapDecodeError(path: g.at(extra), message: "isn't a field of start (near)") }
            }
        }
        out.effects = try f.optList("effects") { v, p in
            var g = try JSONFields(v, p)
            let kind = try g.string("kind")
            guard kind == "dust" else { throw MapDecodeError(path: g.at("kind"), message: "the effects are: dust") }
            guard let c = try g.optString("color").flatMap(ModelMaterials.colour) else { throw MapDecodeError(path: g.at("color"), message: "a colour is \"#rrggbb\"") }
            let e = Timeline.Effect(kind: kind, with: try g.optString("with"), below: try g.value("below").map { try JSONValue.number($0, g.at("below")) },
                                    colour: c, opacity: try positive(&g, "opacity", 0, 1, default: 1), radius: try positive(&g, "radius", 0.1, 1000),
                                    rate: try positive(&g, "rate", 0, 2000), size: try positive(&g, "size", 0.01, 100),
                                    life: try positive(&g, "life", 0.1, 60), speed: try positive(&g, "speed", 0, 500))
            if let w = e.with, !names.contains(w) { throw MapDecodeError(path: g.at("with"), message: "“\(w)” isn't one of the timeline's parts") }
            if let extra = g.unknownKeys().first {
                throw MapDecodeError(path: g.at(extra), message: "isn't a field of an effect (kind, with, below, color, opacity, radius, rate, size, life, speed)")
            }
            return e
        }
        guard out.effects.count <= 8 else { throw MapDecodeError(path: f.at("effects"), message: "at most 8 effects") }
        if let extra = f.unknownKeys().first {
            throw MapDecodeError(path: f.at(extra), message: "isn't a field of a timeline (name, model, at, places, yaw, period, start, parts, effects, moments)")
        }
        return out
    }

    /// life.json checked against a map: read, then every model it names is the map's own or the base's (or a built-in
    /// map's), every route one of the map's.
    public static func check(_ data: Data, models: Set<String>, routes: Set<String>) -> (book: LifeBook?, issues: [MapIssue]) {
        let path = "life.json"
        let book: LifeBook
        do { book = try read(data) } catch let e as MapDecodeError {
            return (nil, [.error(e.path.isEmpty ? path : "\(path) \(e.path)", e.message)])
        } catch {
            return (nil, [.error(path, "\(error)")])
        }
        var out: [MapIssue] = []
        func model(_ m: String, _ at: String) {
            if !m.contains(":"), !models.contains(m) { out.append(.error("\(path) \(at)", "“\(m)” isn't in models/ (or a base model, \"base:<name>\")")) }
        }
        func route(_ r: [String], _ at: String) {
            for id in r where !routes.contains(id) { out.append(.error("\(path) \(at)", "“\(id)” isn't one of the map's routes")) }
        }
        for (i, m) in book.movers.enumerated() { model(m.model, "movers[\(i)].model"); route(m.routes, "movers[\(i)].routes") }
        for (i, f) in book.flocks.enumerated() { route(f.routes, "flocks[\(i)].routes") }
        for (i, m) in book.moving.enumerated() { model(m.model, "moving[\(i)].model") }
        for (i, t) in book.timelines.enumerated() {
            model(t.model, "timelines[\(i)].model")
            for p in t.places { route(p.routes, "timelines[\(i)].places") }
        }
        return (book, out)
    }
}
