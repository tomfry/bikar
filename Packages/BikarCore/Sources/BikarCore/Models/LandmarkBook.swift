import Foundation

/// What a map's landmarks are drawn with and where they stand (`landmarks.json` beside its models): for each kind of
/// landmark its data names (a spot in the map's own list: `bigBen`, `lighthouse`), the model that is it, how its moving
/// parts turn, the ground it takes up and how it finds its place by the road or the river; the boats its river carries
/// (`"boats": ["tour-boat", "barge"]`), moored along it in turn; and models the book places itself, at points of the
/// map's own (`placed`: bridges baked to the road over them, `bikar map bake`).
///
/// ```json
/// { "landmarks": {
///     "clock-tower": { "model": "clock-tower", "footprint": [[0, 0, 7.5, 7.5]] },
///     "wheel":       { "model": "big-wheel", "turn": { "rotor": { "period": 420, "axis": "z", "direction": -1 } },
///                      "place": "facesRiver", "river": true, "footings": false },
///     "wind-farm":   { "model": "wind-farm", "turn": { "rotor": { "period": [6.5, 7.1, 7.7], "phase": [0, 0.37, 0.74] } } },
///     "palace":      { "model": "palace", "fitted": { "loop": ["palace-on-loop"] } } },
///   "placed": [ { "model": "river-bridge-loop", "routes": ["loop"], "at": [120, -40], "y": 4.5 } ] }
/// ```
///
/// A part turns about its pivot: `period` seconds a turn (a list gives each part of that name its own, in the order the
/// file has them, round again if it's short), `phase` where in its turn it starts (0–1), `axis` `z` (the way the
/// model faces: sails, a wheel) or `y` (upright: a beam), `direction` 1 or -1, and `facing` the degrees clockwise the
/// part is turned in the model (it's modelled facing the model's way).
///
/// Where a landmark stands (`place`): `spot` (where the map puts it, nudged off the road), `faceRoad` (turned to face
/// the nearest road), `faceAway` (turned away from the landmark of kind `from`), `riverFront` (its `side`, in its own
/// frame, to the river, `gap` metres from the water), `facesRiver` (turned to face the river), `ship` (afloat, along
/// the river), `onRoad` (across the road, which runs through it) or `building` (on the footprint of the map's building
/// named `building`, its front to the road). `footprint` is the ground it takes up (`[x, z, half x, half z]` in its
/// own frame), which the city's own buildings, trees and street furniture keep off.
public struct LandmarkBook: Sendable, Equatable {
    public struct Turn: Sendable, Equatable {
        public var periods: [Double]
        public var phases: [Double]
        public var vertical: Bool
        public var direction: Double
        /// Degrees clockwise the part faces in the model (its own z turned from the model's): the part is modelled
        /// facing the model's way and turned to face this way as it turns.
        public var facing: Double = 0

        public init(periods: [Double], phases: [Double] = [0], vertical: Bool = false, direction: Double = 1, facing: Double = 0) {
            self.periods = periods
            self.phases = phases
            self.vertical = vertical
            self.direction = direction
            self.facing = facing
        }

        /// The `i`th part's period and phase.
        public func period(_ i: Int) -> Double { periods[i % periods.count] }
        public func phase(_ i: Int) -> Double { phases.isEmpty ? 0 : phases[i % phases.count] }
    }

    /// How a landmark finds its place.
    public enum Placing: String, Sendable, Equatable, CaseIterable {
        case spot, faceRoad, faceAway, riverFront, facesRiver, ship, onRoad, building
    }

    /// A sign the landmark carries (a station's name sign on its roof): one of the map's sign styles (`signs.json`) with
    /// its text, at a point of the landmark's own frame, its face turned `yaw` degrees clockwise, `size` metres; on the
    /// `routes` listed (all, if none: a fitted landmark's signs can differ from route to route, as its model does).
    public struct Sign: Sendable, Equatable {
        public var style: String
        public var text: String
        public var at: SIMD3<Double>
        public var yaw: Double
        public var size: SIMD2<Double>
        public var routes: [String] = []
    }

    /// A video board: the faces of the landmark's model in the material `screen` show the map's pictures in turn.
    /// Each texture holds `frames` pictures stacked top to bottom (a 1024 × 1024 texture of two 1024 × 512 slides); the
    /// `program` is the order they come in, `dwell` seconds each, the pictures by number (counting through the
    /// textures' frames) with the ride's own panels between (`go`: your name and power; `standing`: your place in a
    /// race, or the ride's clock; `here`: "you are here" and `here`'s words, as you pass within 70 m of `centre`).
    public struct Board: Sendable, Equatable {
        /// A slide: one of its textures' pictures; a live panel (`go`, `standing`, `here`); or `billboard`, the map's
        /// billboard pictures (`billboards/`) one after another, so pictures dropped in that folder come up on the board.
        public enum Slide: Sendable, Equatable { case picture(Int), go, standing, here, billboard }
        public var textures: [String]
        public var frames: Int
        public var program: [Slide]
        public var dwell: Double
        public var here: String
        /// The board's middle in the landmark's frame, and how far off it's kept running.
        public var centre: SIMD3<Double>
        public var range: Double
        public var pictures: Int { textures.count * frames }
    }

    public struct Landmark: Sendable, Equatable {
        /// The model it's drawn with (nil for a herd).
        public var model: String?
        public var turn: [String: Turn] = [:]
        /// Models baked to the ground where it stands on each route: route id to one model per copy of the kind on that
        /// route, in the order the map lists them (`bikar map bake`). The plain `model` elsewhere.
        public var fitted: [String: [String]] = [:]
        /// The model it's drawn with on the map's table (the overview), if not `model`.
        public var table: String?
        /// A herd of the base's (`Base/herds.json`) grazing round the spot, instead of a model.
        public var herd: String?
        /// Centre x, z and half extents x, z, in its own frame.
        public var footprint: [SIMD4<Double>] = []
        public var place: Placing = .spot
        /// `faceAway`: the kind it turns away from.
        public var from: String?
        /// `riverFront`: the metres between it and the water, and the side of it (in its frame) that faces the river.
        public var gap: Double = 0
        public var side: SIMD2<Double> = SIMD2(1, 0)
        /// `building`: the map's building it stands on, how far its ground reaches past the footprint (across and
        /// along, metres) and how far that ground is moved forward (towards the road).
        public var building: String?
        public var margin: SIMD2<Double> = SIMD2(2.5, 6)
        public var shift: Double = 4
        /// It stands by or over the water (a wheel on the bank, a moored ship, an arch the road runs through): left
        /// where the map puts it rather than pushed clear of the road and the river.
        public var river = false
        /// Walls down to the lowest ground under its footprint, so it never floats.
        public var footings = true
        /// A sight from the road: trees between it and the road are thinned.
        public var sight = true
        /// Metres round it kept clear of trees.
        public var clearTrees: Double = 0
        /// A tower: the city's plain blocks stay low round it (`heights.skyscraper`); with `cluster`, tall blocks are
        /// allowed in its quarter (`heights.cluster`).
        public var skyscraper = false
        public var cluster = false
        public var signs: [Sign] = []
        public var board: Board?
    }

    /// A ceremonial avenue the race finishes along: from `start` metres past where the road passes the landmark `from`
    /// to `end` metres after the line, when the map also has `to`.
    public struct Avenue: Sendable, Equatable {
        public var from: String
        public var to: String
        public var start: Double
        public var end: Double
    }

    /// How tall the roadside's own blocks may be on a map with landmarks: `cap` metres plus `share` of the rest, up to
    /// `cluster.x` within `cluster.y` metres of a cluster tower, and `skyscraper.x` within `skyscraper.y` of any tower.
    public struct Heights: Sendable, Equatable {
        public var cap: Double
        public var share: Double
        public var cluster: SIMD2<Double>
        public var skyscraper: SIMD2<Double>
    }

    /// A model the book places itself: on these routes (all, if empty), its origin at `at` (the map's metres) and `y`
    /// metres up, turned `yaw` degrees clockwise; drawn in its `far` version from far off, and (`table` false) only in
    /// the ride, not on the map's table. `footway`: a bridge the road rides over says where people may stand on it, either
    /// side: from how far to how far out from the road's middle (metres), clear of its kerb and of its parapet.
    public struct Placed: Sendable, Equatable {
        public var model: String
        public var far: String?
        public var routes: [String]
        public var at: SIMD2<Double>
        public var y: Double
        public var yaw: Double
        public var table: Bool
        public var footway: SIMD2<Double>?
    }

    public var landmarks: [String: Landmark] = [:]
    /// The boats a map's river carries, moored along it in turn (model references).
    public var boats: [String] = []
    public var avenue: Avenue?
    public var heights: Heights?
    public var placed: [Placed] = []

    /// A set piece: one of the book's kinds standing at a fixed place of the map, drawn with the kind's model, its
    /// parts turning as the kind says (`SetPieces`). Its origin is at `at` (the map's metres), `y` metres up, or (with
    /// no `y`) `lift` metres above the ground under `at`; turned `yaw` degrees clockwise; `height` metres tall (for
    /// the far view, the map's badges and the cameras). `paths` are lines in its own frame that things travel along
    /// (a cable car's ropes: `up` and `down`). On these routes only, if `routes` isn't empty.
    public struct Site: Sendable, Equatable {
        public var kind: String
        public var at: SIMD2<Double>
        public var y: Double?
        public var lift: Double
        public var yaw: Double
        public var height: Double
        public var routes: [String]
        public var paths: [String: [SIMD3<Double>]]

        public init(kind: String, at: SIMD2<Double>, y: Double? = nil, lift: Double = 0, yaw: Double = 0, height: Double = 10,
                    routes: [String] = [], paths: [String: [SIMD3<Double>]] = [:]) {
            self.kind = kind
            self.at = at
            self.y = y
            self.lift = lift
            self.yaw = yaw
            self.height = height
            self.routes = routes
            self.paths = paths
        }
    }

    public var sites: [Site] = []

    public init(landmarks: [String: Landmark] = [:], boats: [String] = []) {
        self.landmarks = landmarks
        self.boats = boats
    }

    static func numbers(_ v: JSONValue, _ path: String, count: Int) throws -> [Double] {
        let list = try JSONValue.list(v, path, JSONValue.number)
        guard list.count == count, list.allSatisfy({ $0.isFinite && abs($0) <= 100_000 }) else {
            throw MapDecodeError(path: path, message: "expected \(count) numbers")
        }
        return list
    }

    public static func read(_ data: Data) throws -> LandmarkBook {
        guard data.count <= 1 << 20 else { throw MapDecodeError(path: "", message: "landmarks.json is over 1 MB") }
        let json: JSONValue
        do { json = try JSONValue.parse(data, limits: .init(depth: 8, values: 50_000, stringBytes: 256)) } catch let e as JSONParseError {
            throw MapDecodeError(path: "", message: e.description)
        }
        var top = try JSONFields(json, "")
        guard case .object(let list) = try top.need("landmarks") else { throw MapDecodeError(path: "landmarks", message: "expected { \"kind\": { … } }") }
        var out = LandmarkBook()
        out.boats = try top.strings("boats")
        guard out.boats.count <= 64, out.boats.allSatisfy(MapProps.validRef) else { throw MapDecodeError(path: "boats", message: "up to 64 models, each its name or \"library:name\"") }
        if let a = top.value("avenue") {
            var f = try JSONFields(a, "avenue")
            out.avenue = Avenue(from: try f.string("from"), to: try f.string("to"), start: try f.number("start", default: 0), end: try f.number("end", default: 0))
            if let extra = f.unknownKeys().first { throw MapDecodeError(path: f.at(extra), message: "isn't a field of the avenue (from, to, start, end)") }
        }
        if let h = top.value("heights") {
            var f = try JSONFields(h, "heights")
            let cl = try numbers(try f.need("cluster"), f.at("cluster"), count: 2), sk = try numbers(try f.need("skyscraper"), f.at("skyscraper"), count: 2)
            out.heights = Heights(cap: try f.number("cap"), share: try f.number("share"), cluster: SIMD2(cl[0], cl[1]), skyscraper: SIMD2(sk[0], sk[1]))
            if let extra = f.unknownKeys().first { throw MapDecodeError(path: f.at(extra), message: "isn't a field of the heights (cap, share, cluster, skyscraper)") }
        }
        out.placed = try top.optList("placed") { v, path in
            var f = try JSONFields(v, path)
            let model = try f.string("model")
            let far = try f.optString("far")
            guard MapProps.validRef(model), far.map(MapProps.validRef) ?? true else { throw MapDecodeError(path: f.at("model"), message: "a model is its name, or \"library:name\"") }
            let walk = try f.value("footway").map { try numbers($0, f.at("footway"), count: 2) }
            if let walk, !(walk[0] >= 5 && walk[0] < walk[1] && walk[1] <= 50) {
                throw MapDecodeError(path: f.at("footway"), message: "a footway is [from, to]: metres out from the road's middle, 5–50, nearer first")
            }
            let p = Placed(model: model, far: far, routes: try f.strings("routes"), at: try f.point("at"), y: try f.number("y"),
                           yaw: try f.number("yaw", default: 0), table: try f.bool("table", default: true), footway: walk.map { SIMD2($0[0], $0[1]) })
            if let extra = f.unknownKeys().first { throw MapDecodeError(path: f.at(extra), message: "isn't a field of a placed model (model, far, routes, at, y, yaw, table, footway)") }
            return p
        }
        guard out.placed.count <= 4096 else { throw MapDecodeError(path: "placed", message: "up to 4,096 placed models") }
        out.sites = try top.optList("sites") { v, path in
            var f = try JSONFields(v, path)
            let kind = try f.string("kind")
            let at = try f.point("at")
            guard abs(at.x) <= 1_000_000, abs(at.y) <= 1_000_000 else { throw MapDecodeError(path: f.at("at"), message: "a point is within 1,000 km of the map's origin") }
            var site = Site(kind: kind, at: at)
            site.y = try f.value("y").map { try JSONValue.number($0, f.at("y")) }
            site.lift = try f.number("lift", default: 0)
            site.yaw = try f.number("yaw", default: 0)
            site.height = try f.number("height", default: 10)
            site.routes = try f.strings("routes")
            guard abs(site.y ?? 0) <= 20_000, abs(site.lift) <= 1000, abs(site.yaw) <= 3600, (0...2000).contains(site.height) else {
                throw MapDecodeError(path: path, message: "y within 20 km, lift within 1,000 m, yaw -3600–3600 degrees, height 0–2,000 m")
            }
            guard site.routes.allSatisfy(MapWad.isName) else { throw MapDecodeError(path: f.at("routes"), message: "routes are the map's routes' ids") }
            if let p = f.value("paths") {
                guard case .object(let lines) = p, lines.count <= 16 else { throw MapDecodeError(path: f.at("paths"), message: "paths is { \"name\": [[x, y, z], …] }, up to 16") }
                for (name, list) in lines {
                    let pts = try JSONValue.list(list, f.at("paths") + "." + name, JSONValue.point3)
                    guard MapWad.isName(name), (2...4096).contains(pts.count), pts.allSatisfy({ max(abs($0.x), abs($0.y), abs($0.z)) <= 100_000 }) else {
                        throw MapDecodeError(path: f.at("paths") + "." + name, message: "a path is a name and 2–4,096 points within 100 km")
                    }
                    site.paths[name] = pts
                }
            }
            if let extra = f.unknownKeys().first { throw MapDecodeError(path: f.at(extra), message: "isn't a field of a site (kind, at, y, lift, yaw, height, routes, paths)") }
            return site
        }
        guard out.sites.count <= 1024 else { throw MapDecodeError(path: "sites", message: "up to 1,024 sites") }
        if let extra = top.unknownKeys().first { throw MapDecodeError(path: extra, message: "isn't a field of landmarks.json (landmarks, boats, avenue, heights, placed, sites)") }
        for (kind, value) in list {
            let path = "landmarks." + kind
            guard (1...64).contains(kind.utf8.count), kind.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }) else {
                throw MapDecodeError(path: path, message: "a kind is 1–64 letters, digits and hyphens")
            }
            var f = try JSONFields(value, path)
            let model = try f.optString("model")
            let herd = try f.optString("herd")
            guard model != nil || herd != nil else { throw MapDecodeError(path: f.at("model"), message: "a landmark is a model (or a herd)") }
            if let model, !MapProps.validRef(model) { throw MapDecodeError(path: f.at("model"), message: "a model is its name, or \"library:name\"") }
            if let herd, !MapWad.isName(herd) { throw MapDecodeError(path: f.at("herd"), message: "a herd is the base's herd's name") }
            var lm = Landmark(model: model)
            lm.herd = herd
            if let t = f.value("turn") {
                guard case .object(let parts) = t else { throw MapDecodeError(path: f.at("turn"), message: "turn is { \"part\": { \"period\": seconds } }") }
                for (part, spec) in parts {
                    var g = try JSONFields(spec, f.at("turn") + "." + part)
                    func numbers(_ key: String) throws -> [Double]? {
                        guard let v = g.value(key) else { return nil }
                        if case .number(let n) = v { return [n] }
                        let list = try JSONValue.list(v, g.at(key), JSONValue.number)
                        guard (1...64).contains(list.count) else { throw MapDecodeError(path: g.at(key), message: "1–64 numbers") }
                        return list
                    }
                    let periods = try numbers("period") ?? []
                    guard !periods.isEmpty, periods.allSatisfy({ (0.5...86_400).contains($0) }) else {
                        throw MapDecodeError(path: g.at("period"), message: "period is seconds a turn, 0.5–86,400 (or a list of them)")
                    }
                    let phases = try numbers("phase") ?? [0]
                    guard phases.allSatisfy({ (0...1).contains($0) }) else { throw MapDecodeError(path: g.at("phase"), message: "phase is 0–1") }
                    let axis = try g.optString("axis") ?? "z"
                    guard axis == "z" || axis == "y" else { throw MapDecodeError(path: g.at("axis"), message: "axis is z (the way it faces) or y (upright)") }
                    let direction = try g.number("direction", default: 1)
                    guard direction == 1 || direction == -1 else { throw MapDecodeError(path: g.at("direction"), message: "direction is 1 or -1") }
                    let facing = try g.number("facing", default: 0)
                    guard abs(facing) <= 360 else { throw MapDecodeError(path: g.at("facing"), message: "facing is degrees, -360–360") }
                    if let extra = g.unknownKeys().first { throw MapDecodeError(path: g.at(extra), message: "isn't a field of a turn (period, phase, axis, direction, facing)") }
                    lm.turn[part] = Turn(periods: periods, phases: phases, vertical: axis == "y", direction: direction, facing: facing)
                }
            }
            if let v = f.value("fitted") {
                guard case .object(let routes) = v else { throw MapDecodeError(path: f.at("fitted"), message: "fitted is { \"route\": [\"model\", …] }") }
                for (route, models) in routes {
                    let list = try JSONValue.list(models, f.at("fitted") + "." + route, JSONValue.string)
                    guard MapWad.isName(route), (1...64).contains(list.count), list.allSatisfy(MapProps.validRef) else {
                        throw MapDecodeError(path: f.at("fitted") + "." + route, message: "a route's id and 1–64 models")
                    }
                    lm.fitted[route] = list
                }
            }
            lm.table = try f.optString("table")
            if let t = lm.table, !MapProps.validRef(t) { throw MapDecodeError(path: f.at("table"), message: "a model is its name, or \"library:name\"") }
            lm.footprint = try f.optList("footprint") { v, p in
                let n = try numbers(v, p, count: 4)
                guard n[2] >= 0, n[3] >= 0 else { throw MapDecodeError(path: p, message: "half extents are 0 or more") }
                return SIMD4(n[0], n[1], n[2], n[3])
            }
            if let p = try f.optString("place") {
                guard let placing = Placing(rawValue: p) else {
                    throw MapDecodeError(path: f.at("place"), message: "place is one of \(Placing.allCases.map(\.rawValue).joined(separator: ", "))")
                }
                lm.place = placing
            }
            lm.from = try f.optString("from")
            lm.gap = try f.number("gap", default: 0)
            if let s = f.value("side") { let n = try numbers(s, f.at("side"), count: 2); lm.side = SIMD2(n[0], n[1]) }
            lm.building = try f.optString("building")
            if let m = f.value("margin") { let n = try numbers(m, f.at("margin"), count: 2); lm.margin = SIMD2(n[0], n[1]) }
            lm.shift = try f.number("shift", default: 4)
            if lm.place == .faceAway, lm.from == nil { throw MapDecodeError(path: f.at("from"), message: "faceAway needs the kind it turns from") }
            if lm.place == .building, lm.building == nil { throw MapDecodeError(path: f.at("building"), message: "building needs the map's building's name") }
            lm.river = try f.bool("river", default: false)
            lm.footings = try f.bool("footings", default: true)
            lm.sight = try f.bool("sight", default: true)
            lm.clearTrees = try f.number("clearTrees", default: 0)
            guard (0...2000).contains(lm.clearTrees) else { throw MapDecodeError(path: f.at("clearTrees"), message: "0–2,000 metres") }
            lm.skyscraper = try f.bool("skyscraper", default: false)
            lm.cluster = try f.bool("cluster", default: false)
            lm.signs = try f.optList("signs") { v, p in
                var g = try JSONFields(v, p)
                let at = try numbers(try g.need("at"), g.at("at"), count: 3), size = try numbers(try g.need("size"), g.at("size"), count: 2)
                let s = Sign(style: try g.string("style"), text: try g.string("text"), at: SIMD3(at[0], at[1], at[2]), yaw: try g.number("yaw", default: 0),
                             size: SIMD2(size[0], size[1]), routes: try g.strings("routes"))
                guard MapWad.isName(s.style), (1...80).contains(s.text.count), s.routes.count <= 32 else {
                    throw MapDecodeError(path: p, message: "a sign's style is a name, its text 1–80 characters, up to 32 routes")
                }
                if let extra = g.unknownKeys().first { throw MapDecodeError(path: g.at(extra), message: "isn't a field of a sign (style, text, at, yaw, size, routes)") }
                return s
            }
            if let b = f.value("board") {
                var g = try JSONFields(b, f.at("board"))
                let textures = g.value("textures") == nil ? [] : try g.strings("textures")
                guard textures.count <= 16, textures.allSatisfy({ MapWad.isName(($0 as NSString).deletingPathExtension) && $0.hasSuffix(".png") }) else {
                    throw MapDecodeError(path: g.at("textures"), message: "up to 16 pictures in textures/ (name.png)")
                }
                let frames = try g.optInteger("frames") ?? 1
                guard (1...8).contains(frames) else { throw MapDecodeError(path: g.at("frames"), message: "1–8 pictures to a texture") }
                let program: [Board.Slide] = try g.list("program") { v, p in
                    switch v {
                    case .number:
                        let i = try JSONValue.integer(v, p)
                        guard (0..<(textures.count * frames)).contains(i) else { throw MapDecodeError(path: p, message: "a picture's number, 0–\(textures.count * frames - 1)") }
                        return .picture(i)
                    case .string(let s):
                        switch s {
                        case "go": return .go
                        case "standing": return .standing
                        case "here": return .here
                        case "billboard": return .billboard
                        default: throw MapDecodeError(path: p, message: "a picture's number, or go, standing, here or billboard")
                        }
                    default: throw MapDecodeError(path: p, message: "a picture's number, or go, standing, here or billboard")
                    }
                }
                guard (1...64).contains(program.count) else { throw MapDecodeError(path: g.at("program"), message: "1–64 slides") }
                let centre = try numbers(try g.need("centre"), g.at("centre"), count: 3)
                let board = Board(textures: textures, frames: frames, program: program, dwell: try g.number("dwell", default: 4),
                                  here: try g.optString("here") ?? "", centre: SIMD3(centre[0], centre[1], centre[2]), range: try g.number("range", default: 900))
                guard (0.5...600).contains(board.dwell), board.here.count <= 40 else { throw MapDecodeError(path: g.at("dwell"), message: "dwell is 0.5–600 seconds, here up to 40 characters") }
                if let extra = g.unknownKeys().first { throw MapDecodeError(path: g.at(extra), message: "isn't a field of a board (textures, frames, program, dwell, here, centre, range)") }
                lm.board = board
            }
            if let extra = f.unknownKeys().first {
                throw MapDecodeError(path: f.at(extra), message: "isn't a field of a landmark (model, turn, fitted, table, herd, footprint, place, from, gap, side, building, margin, shift, river, footings, sight, clearTrees, skyscraper, cluster, signs, board)")
            }
            out.landmarks[kind] = lm
        }
        for (i, site) in out.sites.enumerated() where out.landmarks[site.kind]?.model == nil {
            throw MapDecodeError(path: "sites[\(i)].kind", message: "“\(site.kind)” isn't a kind of the book's landmarks with a model")
        }
        return out
    }
}

extension LandmarkBook {
    /// landmarks.json checked against a map: read, then every model it names is in `models` (or a library's,
    /// `library:name`), every picture a board shows in `textures`, every route one of `routes`, every sign's style one
    /// of signs.json's, and every kind it refers to one of its own.
    public static func check(_ data: Data, models: Set<String>, textures: Set<String>, routes: Set<String>,
                             signStyles: Set<String>?) -> (book: LandmarkBook?, issues: [MapIssue]) {
        let path = "landmarks.json"
        let book: LandmarkBook
        do { book = try read(data) } catch let e as MapDecodeError {
            return (nil, [.error(e.path.isEmpty ? path : "\(path) \(e.path)", e.message)])
        } catch {
            return (nil, [.error(path, "\(error)")])
        }
        var out: [MapIssue] = []
        func model(_ m: String, _ at: String) {
            if !m.contains(":"), !models.contains(m) { out.append(.error("\(path) \(at)", "“\(m)” isn't in models/ (or a library's, \"library:name\")")) }
        }
        func route(_ list: [String], _ at: String) {
            for id in list where !routes.contains(id) { out.append(.error("\(path) \(at)", "“\(id)” isn't one of the map's routes")) }
        }
        func kind(_ k: String, _ at: String) {
            if book.landmarks[k] == nil { out.append(.error("\(path) \(at)", "“\(k)” isn't one of the book's landmarks")) }
        }
        for (k, lm) in book.landmarks.sorted(by: { $0.key < $1.key }) {
            let at = "landmarks.\(k)"
            if let m = lm.model { model(m, at + ".model") }
            if let t = lm.table { model(t, at + ".table") }
            for (r, list) in lm.fitted.sorted(by: { $0.key < $1.key }) {
                route([r], at + ".fitted")
                for m in list { model(m, at + ".fitted." + r) }
            }
            if lm.place == .faceAway, let from = lm.from { kind(from, at + ".from") }
            // Its words, for when a map file's are drawn: a warning, since a real place's name can trip the filter.
            if let here = lm.board?.here, MapText.isAbusive(here) { out.append(.warning("\(path) \(at).board.here", MapText.abuse(here))) }
            for (i, sign) in lm.signs.enumerated() {
                if MapText.isAbusive(sign.text) { out.append(.warning("\(path) \(at).signs[\(i)].text", MapText.abuse(sign.text))) }
                route(sign.routes, at + ".signs[\(i)].routes")
                if let styles = signStyles {
                    if !styles.contains(sign.style) { out.append(.error("\(path) \(at).signs[\(i)].style", "“\(sign.style)” isn't one of signs.json's styles")) }
                } else {
                    out.append(.error("\(path) \(at).signs[\(i)]", "a sign needs the map's sign kit, signs.json, which isn't there"))
                }
            }
            for t in lm.board?.textures ?? [] where !textures.contains(t) {
                out.append(.error("\(path) \(at).board.textures", "“\(t)” isn't in textures/"))
            }
        }
        for (i, b) in book.boats.enumerated() { model(b, "boats[\(i)]") }
        // The avenue is ridden only where the map's data has both landmarks: one the book can't draw never is.
        if let a = book.avenue {
            for (k, at) in [(a.from, "avenue.from"), (a.to, "avenue.to")] where book.landmarks[k] == nil {
                out.append(.warning("\(path) \(at)", "“\(k)” isn't one of the book's landmarks, so the avenue is never ridden"))
            }
        }
        for (i, p) in book.placed.enumerated() {
            model(p.model, "placed[\(i)].model")
            if let f = p.far { model(f, "placed[\(i)].far") }
            route(p.routes, "placed[\(i)].routes")
        }
        for (i, s) in book.sites.enumerated() { route(s.routes, "sites[\(i)].routes") }
        return (book, out)
    }
}
