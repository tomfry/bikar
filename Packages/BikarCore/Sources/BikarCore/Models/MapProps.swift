import Foundation
#if canImport(simd)
import simd
#endif

/// A map's `props.json` (AGENTS.md, "props.json: where models go"): every model or scene the map places, at a spot,
/// along a route, or scattered in a circle. Read strictly (unknown fields, values out of range and names that aren't
/// names are errors, each with where it is), since a map comes from anyone.
///
/// ```json
/// { "props": [
///     { "model": "gate", "at": [0, -260], "yaw": 0, "scale": 1, "clear": 15 },
///     { "scene": "roadhouse", "at": [420, 80], "yaw": 90, "clear": 30 },
///     { "model": "brazier", "along": { "route": "loop", "from": 0, "to": 1, "every": 40, "side": "both", "offset": 7 } },
///     { "model": "wall", "along": { "route": "loop", "from": 0.2, "to": 0.3, "side": "left", "offset": 8, "bend": true } },
///     { "model": "rock", "scatter": { "centre": [0, 0], "radius": 450, "count": 150, "seed": 7, "scale": [0.7, 1.5] } } ] }
/// ```
///
/// Positions are the map's metres (x east, y south); yaws are degrees clockwise from north. `along` places copies on
/// a route between two fractions of its lap, in the road's frame: a copy's front (−z) points the way the riders go,
/// its +x away from the road (on the left side it's turned round, so its +x still points away), and `yaw` turns it
/// further. With `"bend": true` the model is a segment of something that follows the road (a wall, a fence, a
/// barrier, a gallery): copies end to end (or `every` metres apart), each bent to the road's curve and its rise.
public struct MapProps: Sendable, Equatable {
    public enum Side: String, Sendable, Equatable, CaseIterable { case left, right, both }

    public struct Along: Sendable, Equatable {
        public var route: String
        /// Fractions of the lap, 0–1; `to` below `from` runs on through the start line.
        public var from: Double
        public var to: Double
        /// Metres between copies; nil for a bent segment, laid end to end.
        public var every: Double?
        public var side: Side
        /// Metres from the road's centre line.
        public var offset: Double
        public var bend: Bool
    }

    public struct Scatter: Sendable, Equatable {
        public var centre: SIMD2<Double>
        public var radius: Double
        public var count: Int
        public var seed: UInt64
        public var scale: ClosedRange<Float>?
    }

    public enum Place: Sendable, Equatable {
        case at(SIMD2<Double>)
        case along(Along)
        case scatter(Scatter)
    }

    /// A billboard: a picture from the map's `billboards/` on a board `size` metres across and high, its bottom `lift`
    /// metres up (the placement's own `lift`). `mount` is what holds it: `stand` (its own legs, from the ground), `wall`
    /// (flat on a wall behind it) or `bridge` (on a bridge's face, over the road). `image` names its picture
    /// (`name.jpg`); without one it shows one of the folder's by where it stands, so pictures dropped in the folder are
    /// shown. `sides` 2 is a picture on its back too; `lit` puts lamps over it that shine at night.
    public struct Billboard: Sendable, Equatable, Hashable {
        public enum Mount: String, Sendable, CaseIterable { case stand, wall, bridge }
        public var size: SIMD2<Double>
        public var mount: Mount
        public var image: String?
        public var sides: Int
        public var lit: Bool

        public init(size: SIMD2<Double>, mount: Mount = .stand, image: String? = nil, sides: Int = 1, lit: Bool = false) {
            self.size = size
            self.mount = mount
            self.image = image
            self.sides = sides
            self.lit = lit
        }
    }

    /// What's placed: a model (`name` from the map's models/, `base:<name>`, or a built-in map's `<map>:<name>`), a
    /// scene (`scenes/<name>.json`) or a billboard.
    public enum Thing: Sendable, Equatable, Hashable {
        case model(String)
        case scene(String)
        case billboard(Billboard)

        public var name: String {
            switch self {
            case .model(let n), .scene(let n): n
            case .billboard: "billboard"
            }
        }
    }

    public struct Placement: Sendable, Equatable {
        public var thing: Thing
        public var place: Place
        /// Degrees clockwise (from north for `at`; from the road's own frame for `along`).
        public var yaw: Double = 0
        public var scale: Double = 1
        /// Metres round each copy kept clear of the base scenery (trees, houses).
        public var clear: Double = 0
        /// Metres above the ground (or the road, for a bent segment).
        public var lift: Double = 0
        public var vary: ModelVary?

        public init(thing: Thing, place: Place, yaw: Double = 0, scale: Double = 1, clear: Double = 0, lift: Double = 0, vary: ModelVary? = nil) {
            self.thing = thing
            self.place = place
            self.yaw = yaw
            self.scale = scale
            self.clear = clear
            self.lift = lift
            self.vary = vary
        }
    }

    public var props: [Placement] = []

    public init(props: [Placement] = []) { self.props = props }

    /// How much a props.json may hold (AGENTS.md, "Limits").
    public struct Limits: Sendable {
        public var bytes = 16 << 20
        public var placements = 20_000
        /// Copies one `scatter` may make.
        public var scatter = 5_000
        /// Copies all of them make together, once `along` and `scatter` are worked out.
        public var copies = 50_000
        public init() {}
        public static let standard = Limits()
    }

    /// A model's or scene's reference: a name, or `library:name`.
    public static func validRef(_ s: String) -> Bool {
        let halves = s.split(separator: ":", omittingEmptySubsequences: false)
        switch halves.count {
        case 1: return MapWad.isName(s)
        case 2: return MapWad.isName(halves[0]) && MapWad.isName(halves[1])
        default: return false
        }
    }

    /// Reads props.json strictly: the first thing wrong throws, with where it is.
    public static func read(_ data: Data, limits: Limits = .standard) throws -> MapProps {
        guard data.count <= limits.bytes else { throw MapDecodeError(path: "", message: "props.json is \(data.count) bytes; it may be \(limits.bytes)") }
        let json: JSONValue
        do { json = try JSONValue.parse(data, limits: .init(depth: 8, values: 2_000_000, stringBytes: 256)) } catch let e as JSONParseError {
            throw MapDecodeError(path: "", message: e.description)
        }
        var top = try JSONFields(json, "")
        let list = try JSONValue.array(try top.need("props"), "props")
        if let extra = top.unknownKeys().first { throw MapDecodeError(path: extra, message: "isn't a field of props.json (props)") }
        guard list.count <= limits.placements else {
            throw MapDecodeError(path: "props", message: "\(list.count) placements; a map may have \(limits.placements)")
        }
        var out = MapProps()
        var copies = 0
        for (i, v) in list.enumerated() {
            let p = try placement(v, at: "props[\(i)]", limits: limits)
            switch p.place {
            case .at: copies += 1
            case .scatter(let s): copies += s.count
            case .along: copies += 1
            }
            out.props.append(p)
        }
        guard copies <= limits.copies else { throw MapDecodeError(path: "props", message: "\(copies) copies scattered; a map may have \(limits.copies)") }
        return out
    }

    static func placement(_ v: JSONValue, at path: String, limits: Limits) throws -> Placement {
        var f = try JSONFields(v, path)
        let model = try f.optString("model"), scene = try f.optString("scene"), board = f.value("billboard")
        let thing: Thing
        switch (model, scene, board) {
        case let (m?, nil, nil):
            guard validRef(m) else { throw MapDecodeError(path: f.at("model"), message: "a model is its name in models/ (\"gate\") or \"base:<name>\"") }
            thing = .model(m)
        case let (nil, s?, nil):
            guard validRef(s) else { throw MapDecodeError(path: f.at("scene"), message: "a scene is its name in scenes/ (\"roadhouse\")") }
            thing = .scene(s)
        case let (nil, nil, b?):
            thing = .billboard(try billboard(b, at: f.at("billboard")))
        default:
            throw MapDecodeError(path: path, message: "a placement has a \"model\", a \"scene\" or a \"billboard\" (one of them)")
        }
        let wheres = ["at", "along", "scatter"].filter { f.value($0) != nil }
        guard wheres.count == 1 else { throw MapDecodeError(path: path, message: "a placement has one of \"at\", \"along\" or \"scatter\"") }
        let place: Place
        switch wheres[0] {
        case "at":
            let p = try f.point("at")
            try within(p, f.at("at"))
            place = .at(p)
        case "along":
            place = .along(try along(try f.need("along"), at: f.at("along")))
        default:
            place = .scatter(try scatter(try f.need("scatter"), at: f.at("scatter"), limits: limits))
        }
        var out = Placement(thing: thing, place: place)
        out.yaw = try f.number("yaw", default: 0)
        guard abs(out.yaw) <= 3600 else { throw MapDecodeError(path: f.at("yaw"), message: "yaw is degrees, -3600–3600") }
        out.scale = try f.number("scale", default: 1)
        guard (0.01...100).contains(out.scale) else { throw MapDecodeError(path: f.at("scale"), message: "scale is 0.01–100") }
        out.clear = try f.number("clear", default: 0)
        guard (0...500).contains(out.clear) else { throw MapDecodeError(path: f.at("clear"), message: "clear is 0–500 m") }
        out.lift = try f.number("lift", default: 0)
        guard abs(out.lift) <= 1000 else { throw MapDecodeError(path: f.at("lift"), message: "lift is within 1,000 m") }
        if let v = f.value("vary") {
            if case .scene = thing { throw MapDecodeError(path: f.at("vary"), message: "a scene doesn't vary (its pieces are as the scene lays them out)") }
            if case .billboard = thing { throw MapDecodeError(path: f.at("vary"), message: "a billboard doesn't vary (its size and picture are its own)") }
            if case .at = place { throw MapDecodeError(path: f.at("vary"), message: "vary is for many copies (along or scatter)") }
            out.vary = try ModelVary.read(v, at: f.at("vary"))
        }
        if case .billboard = thing, case .along(let a) = place, a.bend {
            throw MapDecodeError(path: f.at("along"), message: "a billboard isn't a bent segment")
        }
        if let extra = f.unknownKeys().first {
            throw MapDecodeError(path: f.at(extra), message: "isn't a field of a placement (model, scene, billboard, at, along, scatter, yaw, scale, clear, lift, vary)")
        }
        return out
    }

    static func billboard(_ v: JSONValue, at path: String) throws -> Billboard {
        var f = try JSONFields(v, path)
        let size = try f.point("size")
        guard (0.5...40).contains(size.x), (0.5...20).contains(size.y) else {
            throw MapDecodeError(path: f.at("size"), message: "size is [across, high] in metres: 0.5–40 by 0.5–20")
        }
        let mountName = try f.optString("mount") ?? "stand"
        guard let mount = Billboard.Mount(rawValue: mountName) else { throw MapDecodeError(path: f.at("mount"), message: "mount is stand, wall or bridge") }
        let image = try f.optString("image")
        if let image {
            guard image.hasSuffix(".jpg") || image.hasSuffix(".png"), MapWad.isName(image.dropLast(4)) else {
                throw MapDecodeError(path: f.at("image"), message: "a picture in billboards/: name.jpg or name.png")
            }
        }
        let sides = try f.optInteger("sides") ?? 1
        guard sides == 1 || sides == 2 else { throw MapDecodeError(path: f.at("sides"), message: "sides is 1 or 2") }
        let lit = try f.bool("lit", default: false)
        if let extra = f.unknownKeys().first { throw MapDecodeError(path: f.at(extra), message: "isn't a field of a billboard (size, mount, image, sides, lit)") }
        return Billboard(size: size, mount: mount, image: image, sides: sides, lit: lit)
    }

    static func within(_ p: SIMD2<Double>, _ path: String) throws {
        guard p.x.isFinite, p.y.isFinite, abs(p.x) <= 1_000_000, abs(p.y) <= 1_000_000 else {
            throw MapDecodeError(path: path, message: "a point is within 1,000 km of the map's origin")
        }
    }

    static func along(_ v: JSONValue, at path: String) throws -> Along {
        var f = try JSONFields(v, path)
        let route = try f.string("route")
        guard MapWad.isName(route) else {
            throw MapDecodeError(path: f.at("route"), message: "a route's id, as map.json names it")
        }
        let from = try f.number("from", default: 0), to = try f.number("to", default: 1)
        guard (0...1).contains(from), (0...1).contains(to) else { throw MapDecodeError(path: f.at("from"), message: "from and to are fractions of the lap, 0–1") }
        let bend = try f.bool("bend", default: false)
        let every = try f.value("every").map { try JSONValue.number($0, f.at("every")) }
        if let every { guard (1...100_000).contains(every) else { throw MapDecodeError(path: f.at("every"), message: "every is 1–100,000 m") } }
        guard every != nil || bend else { throw MapDecodeError(path: f.at("every"), message: "is missing: how many metres between copies (a bent segment may leave it out)") }
        let sideName = try f.optString("side") ?? "right"
        guard let side = Side(rawValue: sideName) else { throw MapDecodeError(path: f.at("side"), message: "side is left, right or both") }
        let offset = try f.number("offset", default: 0)
        guard abs(offset) <= 2000 else { throw MapDecodeError(path: f.at("offset"), message: "offset is within 2,000 m") }
        if let extra = f.unknownKeys().first { throw MapDecodeError(path: f.at(extra), message: "isn't a field of along (route, from, to, every, side, offset, bend)") }
        return Along(route: route, from: from, to: to, every: every, side: side, offset: offset, bend: bend)
    }

    static func scatter(_ v: JSONValue, at path: String, limits: Limits) throws -> Scatter {
        var f = try JSONFields(v, path)
        let centre = try f.point("centre")
        try within(centre, f.at("centre"))
        let radius = try f.number("radius")
        guard radius > 0, radius <= 50_000 else { throw MapDecodeError(path: f.at("radius"), message: "radius is up to 50,000 m") }
        let count = try f.integer("count")
        guard (1...limits.scatter).contains(count) else { throw MapDecodeError(path: f.at("count"), message: "count is 1–\(limits.scatter)") }
        let seed = try f.optInteger("seed") ?? 1
        guard seed >= 0 else { throw MapDecodeError(path: f.at("seed"), message: "seed is a whole number, 0 or more") }
        var out = Scatter(centre: centre, radius: radius, count: count, seed: UInt64(seed), scale: nil)
        if let s = f.value("scale") {
            guard case .array(let a) = s, a.count == 2, case .number(let lo) = a[0], case .number(let hi) = a[1], lo >= 0.01, hi <= 100, lo <= hi else {
                throw MapDecodeError(path: f.at("scale"), message: "scale is [smallest, largest], each 0.01–100")
            }
            out.scale = Float(lo)...Float(hi)
        }
        if let extra = f.unknownKeys().first { throw MapDecodeError(path: f.at(extra), message: "isn't a field of scatter (centre, radius, count, seed, scale)") }
        return out
    }

    /// props.json checked against a map: read, then every model it places is the map's own (in `models`) or the
    /// base's (`base:`), every scene in `scenes`, every route one of `routes`. The props when they read, and the
    /// issues (empty when it's all right).
    public static func check(_ data: Data, models: Set<String>, scenes: Set<String>, routes: Set<String>, billboards: Set<String> = [],
                             limits: Limits = .standard) -> (props: MapProps?, issues: [MapIssue]) {
        let path = "props.json"
        let props: MapProps
        do { props = try read(data, limits: limits) } catch let e as MapDecodeError {
            return (nil, [.error(e.path.isEmpty ? path : "\(path) \(e.path)", e.message)])
        } catch {
            return (nil, [.error(path, "\(error)")])
        }
        var out: [MapIssue] = [], missing = Set<String>()
        for (i, p) in props.props.enumerated() {
            switch p.thing {
            case .model(let m):
                if !m.hasPrefix("base:"), !models.contains(m), missing.insert(m).inserted {
                    out.append(.error("\(path) props[\(i)].model", "“\(m)” isn't in models/ (or a base model, \"base:<name>\")"))
                }
            case .scene(let s):
                if !scenes.contains(s), missing.insert("scene " + s).inserted {
                    out.append(.error("\(path) props[\(i)].scene", "“\(s)” isn't in scenes/"))
                }
            case .billboard(let b):
                if let image = b.image, !billboards.contains(image), missing.insert("billboard " + image).inserted {
                    out.append(.error("\(path) props[\(i)].billboard.image", "“\(image)” isn't in billboards/"))
                } else if b.image == nil, billboards.isEmpty, missing.insert("billboards").inserted {
                    out.append(.warning("\(path) props[\(i)].billboard", "the map has no pictures in billboards/, so its billboards are blank"))
                }
            }
            if case .along(let a) = p.place, !routes.contains(a.route) {
                out.append(.error("\(path) props[\(i)].along.route", "“\(a.route)” isn't one of the map's routes"))
            }
        }
        return (props, out)
    }
}

/// A scene: `scenes/<name>.json`, a small layout of models (a farmstead, a café's terrace, a village square) that
/// props.json places like one model (`"scene": "<name>"`). Each piece is a model at a spot in the scene's own frame
/// (metres: x to the right and y towards the back when the scene faces north, as a model's x and z), turned and sized,
/// standing on the ground under its own spot (or, `"flat": true`, at the scene's own height, for a piece that sits on
/// another; or, `"slope": true`, leaning with the ground, for a piece on wheels), `lift` above it; `tint` sets its tint materials' colours.
///
/// ```json
/// { "pieces": [
///     { "model": "base:fountain", "at": [0, 0] },
///     { "model": "base:village-bench", "at": [4, -2], "yaw": 90 },
///     { "model": "base:pickup", "at": [-8, 3], "yaw": 200, "tint": { "paint": "#2e5a8a" } } ] }
/// ```
public struct PropScene: Sendable, Equatable {
    public struct Piece: Sendable, Equatable {
        public var model: String
        public var at: SIMD2<Double>
        /// Degrees clockwise.
        public var yaw: Double = 0
        public var scale: Double = 1
        public var lift: Double = 0
        public var flat = false
        /// Leans with the ground under it, so that its wheels both stand on a slope; never with `flat`.
        public var slope = false
        /// Tint materials' colours, linear.
        public var tint: [String: SIMD3<Float>] = [:]
        /// The lowest graphics level that draws it (`"from"`); nil, every level.
        public var from: GraphicsQuality?

        /// Whether a graphics level draws it: an extra (`from`) is left out below its own.
        public func drawn(on level: GraphicsQuality) -> Bool {
            guard let from else { return true }
            let order: [GraphicsQuality] = [.smooth, .balanced, .spectacular, .ultra]
            return order.firstIndex(of: level)! >= order.firstIndex(of: from)!
        }

        public init(model: String, at: SIMD2<Double>, yaw: Double = 0, scale: Double = 1, lift: Double = 0, flat: Bool = false,
                    tint: [String: SIMD3<Float>] = [:]) {
            self.model = model
            self.at = at
            self.yaw = yaw
            self.scale = scale
            self.lift = lift
            self.flat = flat
            self.tint = tint
        }
    }

    public var pieces: [Piece] = []

    public init(pieces: [Piece] = []) { self.pieces = pieces }

    public static let limits = (bytes: 1 << 20, pieces: 2_000)

    /// A scene of just one model, standing at its middle (roadside.json's `"base:<name>"`).
    public init(model: String) { self.init(pieces: [Piece(model: model, at: .zero)]) }

    public static func read(_ data: Data) throws -> PropScene {
        guard data.count <= limits.bytes else { throw MapDecodeError(path: "", message: "a scene is at most \(limits.bytes) bytes") }
        let json: JSONValue
        do { json = try JSONValue.parse(data, limits: .init(depth: 8, values: 200_000, stringBytes: 256)) } catch let e as JSONParseError {
            throw MapDecodeError(path: "", message: e.description)
        }
        var top = try JSONFields(json, "")
        let list = try JSONValue.array(try top.need("pieces"), "pieces")
        if let extra = top.unknownKeys().first { throw MapDecodeError(path: extra, message: "isn't a field of a scene (pieces)") }
        guard (1...limits.pieces).contains(list.count) else { throw MapDecodeError(path: "pieces", message: "a scene has 1–\(limits.pieces) pieces") }
        var out = PropScene()
        for (i, v) in list.enumerated() {
            var f = try JSONFields(v, "pieces[\(i)]")
            let model = try f.string("model")
            guard MapProps.validRef(model) else { throw MapDecodeError(path: f.at("model"), message: "a model is its name in models/ or \"base:<name>\"") }
            let at = try f.point("at")
            guard abs(at.x) <= 2000, abs(at.y) <= 2000 else { throw MapDecodeError(path: f.at("at"), message: "a piece is within 2,000 m of the scene's middle") }
            var p = Piece(model: model, at: at)
            p.yaw = try f.number("yaw", default: 0)
            guard abs(p.yaw) <= 3600 else { throw MapDecodeError(path: f.at("yaw"), message: "yaw is degrees, -3600–3600") }
            p.scale = try f.number("scale", default: 1)
            guard (0.01...100).contains(p.scale) else { throw MapDecodeError(path: f.at("scale"), message: "scale is 0.01–100") }
            p.lift = try f.number("lift", default: 0)
            guard abs(p.lift) <= 500 else { throw MapDecodeError(path: f.at("lift"), message: "lift is within 500 m") }
            p.flat = try f.bool("flat", default: false)
            p.slope = try f.bool("slope", default: false)
            guard !(p.flat && p.slope) else { throw MapDecodeError(path: f.at("slope"), message: "a piece is flat or leans with the slope, not both") }
            if let t = f.value("tint") {
                guard case .object(let colours) = t else { throw MapDecodeError(path: f.at("tint"), message: "tint is { \"paint\": \"#rrggbb\" }") }
                for (name, c) in colours {
                    guard ModelMaterials.isTint(name) else { throw MapDecodeError(path: f.at("tint") + "." + name, message: "only tint materials (kit, accent, skin, hair, clothes, paint, and those with a -word)") }
                    guard case .string(let hex) = c, let lin = ModelMaterials.colour(hex) else { throw MapDecodeError(path: f.at("tint") + "." + name, message: "a colour is \"#rrggbb\"") }
                    p.tint[name] = lin
                }
            }
            if let v = f.value("from") {
                let levels: [String: GraphicsQuality] = ["balanced": .balanced, "spectacular": .spectacular, "ultra": .ultra]
                guard case .string(let name) = v, let level = levels[name] else { throw MapDecodeError(path: f.at("from"), message: "from is \"balanced\", \"spectacular\" or \"ultra\", the lowest graphics level that draws the piece") }
                p.from = level
            }
            if let extra = f.unknownKeys().first { throw MapDecodeError(path: f.at(extra), message: "isn't a field of a piece (model, at, yaw, scale, lift, flat, slope, tint, from)") }
            out.pieces.append(p)
        }
        return out
    }

    /// A scene checked against its map's models: every piece the map's own model or the base's.
    public static func check(_ data: Data, name: String, models: Set<String>) -> (scene: PropScene?, issues: [MapIssue]) {
        let path = "scenes/\(name).json"
        do {
            let s = try read(data)
            var out: [MapIssue] = [], missing = Set<String>()
            for (i, p) in s.pieces.enumerated() where !p.model.hasPrefix("base:") && !models.contains(p.model) && missing.insert(p.model).inserted {
                out.append(.error("\(path) pieces[\(i)].model", "“\(p.model)” isn't in models/ (or a base model, \"base:<name>\")"))
            }
            return (s, out)
        } catch let e as MapDecodeError {
            return (nil, [.error(e.path.isEmpty ? path : "\(path) \(e.path)", e.message)])
        } catch {
            return (nil, [.error(path, "\(error)")])
        }
    }
}

// MARK: - Working out the copies

/// A road the copies `along` it stand by: its length, and where it is, which way it runs and how high it is at a
/// distance along it (world metres; x east, z south).
public protocol PropRoad {
    var length: Double { get }
    func position(_ s: Double) -> SIMD2<Float>
    func direction(_ s: Double) -> SIMD2<Float>
    func height(_ s: Double) -> Float
}

/// One copy of a placed model or scene, worked out: where it stands in the world (x, z), its turn (radians, as the
/// world's `.place` turns: the front, −z, towards `-sin(yaw), -cos(yaw)`), size and colours, how far it's lifted and
/// what it keeps clear. A bent segment also has the stretch of road it follows.
public struct PropCopy: Sendable, Equatable {
    public struct Bend: Sendable, Equatable {
        public var route: String
        /// Where along the road the segment starts (metres), the side (+1 right, -1 left) and its distance from the
        /// centre line.
        public var s: Double
        public var side: Float
        public var offset: Float
    }

    public var thing: MapProps.Thing
    public var at: SIMD2<Float>
    public var yaw: Float
    public var scale: Float
    public var lift: Float
    public var clear: Float
    public var tints: [String: SIMD3<Float>] = [:]
    public var bend: Bend?
    /// Which placement it came from (its index in props.json).
    public var placement: Int
}

extension MapProps {
    /// Every copy the props make in a world. `world` turns the map's metres into world x, z; `routes` are the map's
    /// routes by id; `onRoad` says whether a spot is on a road (a scatter skips it); `segment` is a bent model's
    /// length along its z (nil if it isn't there). The same copies every time.
    public func copies(world: (SIMD2<Double>) -> SIMD2<Float>, routes: [String: any PropRoad], onRoad: (SIMD2<Float>) -> Bool,
                       segment: (String) -> Float?, limit: Int = Limits.standard.copies) -> [PropCopy] {
        var out: [PropCopy] = []
        // World metres per map metre (1 on a true-scale map).
        let o = world(.zero), ex = world(SIMD2(1000, 0))
        let k = max(simd_distance(o, ex) / 1000, 1e-6)
        for (i, p) in props.enumerated() {
            guard out.count < limit else { break }
            var rng = SeededRNG(seed: UInt64(i) &* 0x9E37_79B9 &+ 17)
            func copy(_ at: SIMD2<Float>, yaw: Float, scale: Float, tints: [String: SIMD3<Float>] = [:], bend: PropCopy.Bend? = nil) -> PropCopy {
                PropCopy(thing: p.thing, at: at, yaw: yaw, scale: scale, lift: Float(p.lift), clear: Float(p.clear) * k, tints: tints, bend: bend, placement: i)
            }
            let yaw = -Float(p.yaw * .pi / 180)
            switch p.place {
            case .at(let m):
                out.append(copy(world(m), yaw: yaw, scale: Float(p.scale)))
            case .scatter(let s):
                var srng = SeededRNG(seed: s.seed)
                let c = world(s.centre), r = Float(s.radius) * k
                var made = 0, tries = 0
                while made < s.count, tries < s.count * 8 {
                    tries += 1
                    let a = Float.random(in: 0..<(2 * .pi), using: &srng), d = r * sqrt(Float.random(in: 0...1, using: &srng))
                    let turn = Float.random(in: 0..<(2 * .pi), using: &srng)
                    var size = Float(p.scale) * (s.scale.map { Float.random(in: $0, using: &srng) } ?? 1)
                    var tints: [String: SIMD3<Float>] = [:]
                    if let v = p.vary { let d = v.draw(&srng); size *= d.scale; tints = d.tints }
                    let q = c + SIMD2(cos(a), sin(a)) * d
                    if onRoad(q) { continue }
                    out.append(copy(q, yaw: turn, scale: size, tints: tints))
                    made += 1
                }
            case .along(let a):
                guard let road = routes[a.route], road.length > 1 else { continue }
                let L = road.length
                var s0 = a.from * L, s1 = a.to * L
                if s1 <= s0 { s1 += L }
                if a.from == 0 && a.to == 1 { s0 = 0; s1 = L }
                let sides: [Float] = a.side == .both ? [1, -1] : (a.side == .right ? [1] : [-1])
                if a.bend {
                    guard case .model(let ref) = p.thing, let len = segment(ref), len > 0.1 else { continue }
                    let step = a.every ?? Double(len * Float(p.scale))
                    for side in sides {
                        var s = s0
                        while s + 0.01 < s1, out.count < limit {
                            let at = s.truncatingRemainder(dividingBy: L)
                            out.append(copy(road.position(at), yaw: yaw, scale: Float(p.scale),
                                            bend: PropCopy.Bend(route: a.route, s: s, side: side, offset: Float(a.offset) * k)))
                            s += max(step, 0.5)
                        }
                    }
                } else {
                    let step = max(a.every ?? 1, 1) * Double(k)
                    for side in sides {
                        var s = s0
                        while s <= s1 + 1e-6, out.count < limit {
                            let at = s.truncatingRemainder(dividingBy: L)
                            let d = road.direction(at), right = SIMD2(-d.y, d.x)
                            let q = road.position(at) + right * side * Float(a.offset) * k
                            // Front along the road; on the left, turned round so +x still points away from it.
                            var turn = yawFacing(side > 0 ? d : -d) + yaw
                            if turn > .pi { turn -= 2 * .pi }
                            var size = Float(p.scale)
                            var tints: [String: SIMD3<Float>] = [:]
                            if let v = p.vary { let d = v.draw(&rng); size *= d.scale; tints = d.tints }
                            out.append(copy(q, yaw: turn, scale: size, tints: tints))
                            s += step
                        }
                    }
                }
            }
        }
        return out
    }

    /// The turn that faces a model's front (−z) along `d` (x, z), as the world's `.place` turns it.
    public static func facing(_ d: SIMD2<Float>) -> Float { yawFacing(d) }
}

/// The turn (radians, about y) that points a model's front (−z) along `d` (world x, z): `.place`'s convention.
@inline(__always) private func yawFacing(_ d: SIMD2<Float>) -> Float { atan2(-d.x, -d.y) }

/// Where a bent segment's corner goes: a point of the model (x across, y up, z along, its front at `z.lowerBound`)
/// laid along `road` from `bend.s` and bent to the road's curve and its rise. On the right the front points the way
/// the riders go; on the left the segment is turned round (its +x still away from the road). Scaled by `scale`,
/// `lift` above the road.
public func bentPoint(_ v: SIMD3<Float>, road: any PropRoad, bend: PropCopy.Bend, z: ClosedRange<Float>, scale: Float, lift: Float) -> SIMD3<Float> {
    let along = Double((bend.side > 0 ? z.upperBound - v.z : v.z - z.lowerBound) * scale)
    let L = road.length
    var s = (bend.s + along).truncatingRemainder(dividingBy: L)
    if s < 0 { s += L }
    let d = road.direction(s), right = SIMD2(-d.y, d.x)
    let p = road.position(s) + right * (bend.side * (bend.offset + v.x * scale))
    return SIMD3(p.x, road.height(s) + v.y * scale + lift, p.y)
}
