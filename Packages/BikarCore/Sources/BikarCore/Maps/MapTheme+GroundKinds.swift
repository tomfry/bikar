import Foundation

/// The ground in photographs by what it is (theme.json's `ground.kinds`): grass, forest floor, bare soil, a road's
/// shoulder, sand, snow, paving and rock, each one to three pictures, laid flat over the smooth ground wherever the
/// country is that kind (and rock wherever it's steep). Bikar's own worlds take theirs from Base/theme.json; a map's
/// theme gives any kind of its own in place of Base's, or `"kinds": "none"` for the plain ground.
///
/// A kind is the country's own colours (its fields, its turf, its snow) with the pictures' detail over them, unless it's
/// `own`: then it's partly or wholly the pictures' own colour. The detail is each picture over its average colour, so
/// far off, where it's averaged away, the ground keeps its colours. A kind's pictures come in patches (`patches` metres
/// across) by their `share`, and within them the ground is cut into irregular pieces, each showing its picture at an
/// offset and turn of its own, so a field or a verge never shows one picture repeating end to end. `tint` shades broad
/// patches of the kind toward a colour (dry grass among the green, darker litter under the trees).
public struct GroundKinds: Hashable, Sendable {
    /// The kinds, in the order the engine keeps them.
    public enum Kind: String, CaseIterable, Hashable, Sendable {
        case grass, forest, soil, shoulder, sand, snow, paving, rock
    }

    /// One of a kind's pictures.
    public struct Picture: Hashable, Sendable {
        public var texture: String
        /// Its normal map (DirectX's: green down).
        public var normal: String?
        /// Metres a copy covers.
        public var tile: Double = 2
        /// How much of the kind's ground it covers, against its other pictures' shares.
        public var share: Double = 1

        public init(texture: String, normal: String? = nil, tile: Double = 2, share: Double = 1) {
            self.texture = texture; self.normal = normal; self.tile = tile; self.share = share
        }
    }

    public struct Clumps: Hashable, Sendable {
        public var thin: [Double]
        public var thick: [Double]
        public init(thin: [Double], thick: [Double]) { self.thin = thin; self.thick = thick }
    }

    /// A country road's verge, drawn by its distance from the road's edge (metres): gravel and dirt out to `from`, gone by
    /// `to`, its line wandering by `ragged` either way, in the pictures' own colours by `own`; then the longer grass beyond
    /// it, `reach` metres deep, its colour times `grass` (as `Clumps`' are).
    public struct Verge: Hashable, Sendable {
        public var from = 0.3, to = 1.4, ragged = 0.6, own = 0.8, reach = 2.5
        public var grass: [Double] = [1, 1, 1]
        public init() {}
    }

    /// The dunes open sand is drawn in: `wind`, the way it blows (degrees clockwise from north), a dune's `length` along it and
    /// its `ripples`' (metres), how `steep` they look and how much their `shade` shows. Their light only: the ground is as it is.
    public struct Dunes: Hashable, Sendable {
        public var wind = 60.0, length = 16.0, ripples = 0.6, steep = 0.2, shade = 1.0
        public init() {}
    }

    /// Grass's sheep tracks: narrow lines trodden level across a steep pasture, one every `every` metres of its height, on ground
    /// from `steep` (degrees, as drawn: from, to), in the colour of its thick clumps by `amount` (0–1).
    public struct Tracks: Hashable, Sendable {
        public var every = 1.4, amount = 0.5, from = 14.0, to = 40.0
        public init() {}
    }

    /// A kind's look.
    public struct Look: Hashable, Sendable {
        public var pictures: [Picture]
        /// How strongly the pictures' detail shows, 0 (none) to 3; 1 as photographed.
        public var contrast: Double = 1
        /// Grass's, a wood's floor's and soil's: how much of that contrast is left on a bank (from about 12 degrees, as drawn, all of it by 28), 0–1: a slope
        /// faces you, so its every speck shows.
        public var banks: Double = 1
        /// How much of the pictures' own colour it takes over the country's, 0–1.
        public var own: Double = 0
        /// How deep the normal maps' bumps are, 0–3.
        public var bump: Double = 1
        /// Metres across the patches its pictures (and its tint) come in.
        public var patches: Double = 30
        /// The finest detail its broad copies keep, as a share of a picture, 0–0.25: 0 all of it; 1/24 only blotches, for
        /// a picture of leaves, which six times as big would be a giant's.
        public var soften: Double = 0
        /// A colour (a multiplier: white leaves it) broad patches of the kind are shaded toward, and how far, 0–1.
        public var tint: UInt32?
        public var tintAmount: Double = 0
        /// Rock's: the steepness (degrees, as the world draws the ground: twice as tall as it is) from which it takes
        /// over, blending in over `blend` degrees either side.
        public var from: Double = 44
        public var blend: Double = 8
        /// Rock's: the picture a sheer face is drawn with in place of the others, its beds kept level, for its light and dark
        /// and its bumps alone (the colour stays the kind's), and how steep a face is sheer (degrees). Loose stones don't lie
        /// on a wall. A map's rock without one is given Base's.
        public var sheer: Picture?
        public var sheerFrom: Double = 60

        /// Clumps a few metres across: the kind's colours in the thin ground between them and in the thick of them (multipliers,
        /// linear red, green and blue, 0–4; ones leave it).
        public var clumps: Clumps?
        /// The shoulder's: how a country road's verge is drawn close to.
        public var verge: Verge?
        /// Sand's: the dunes it lies in.
        public var dunes: Dunes?
        /// Grass's: the tracks its sheep have trodden.
        public var tracks: Tracks?

        public init(pictures: [Picture]) { self.pictures = pictures }

        var textures: [String] { (pictures + (sheer.map { [$0] } ?? [])).flatMap { [$0.texture, $0.normal].compactMap { $0 } } }
    }

    /// Each kind's look; a kind left out is drawn plain (the country's colours).
    public var looks: [Kind: Look] = [:]
    /// Mars's own looks for some of the kinds (`"mars": { "rock": …, "soil": … }`), where the ground is Mars's; a kind left
    /// out is as everywhere else.
    public var mars: [Kind: Look] = [:]
    /// The kinds Mars can have looks of its own for.
    public static let marsKinds: [Kind] = [.rock, .soil]
    /// `"kinds": "none"`: no photographs at all, the plain ground.
    public var none = false

    public init(looks: [Kind: Look] = [:], mars: [Kind: Look] = [:], none: Bool = false) { self.looks = looks; self.mars = mars; self.none = none }

    /// At most this many pictures a kind, and in all.
    public static let mostPictures = 3
    public static let mostInAll = 24

    /// Every texture named.
    public var textures: [String] { (Kind.allCases.compactMap { looks[$0] } + Self.marsKinds.compactMap { mars[$0] }).flatMap(\.textures) }

    /// These kinds over `base` (Bikar's own): a kind given here replaces base's; `none` turns them all off.
    public func over(_ base: GroundKinds?) -> GroundKinds {
        if none { return self }
        var out = base ?? GroundKinds()
        for (k, l) in looks { out.looks[k] = l }
        for (k, l) in mars { out.mars[k] = l }
        out.none = false
        return out
    }
}

extension MapTheme {
    /// `ground.kinds`: `"none"`, or an object of kinds, each its pictures (`pictures`, a list of 1–3, or one picture's
    /// fields directly) and how they're drawn. nil without the field.
    static func readGroundKinds(_ f: inout JSONFields, textures: Set<String>, issues: inout [MapIssue]) throws -> GroundKinds? {
        guard let v = f.value("kinds") else { return nil }
        let path = f.at("kinds")
        if case .string(let s) = v {
            guard s == "none" else { throw MapDecodeError(path: path, message: "“\(s)” isn't \"none\" or an object of kinds") }
            return GroundKinds(none: true)
        }
        guard case .object(let pairs) = v else { throw MapDecodeError(path: path, message: "must be \"none\" or an object of kinds") }
        var out = GroundKinds()
        var count = 0
        /// A kind's look, from its object.
        func look(_ kind: GroundKinds.Kind, _ value: JSONValue, _ at: String) throws -> GroundKinds.Look {
            var g = try JSONFields(value, at)
            func texture(_ f: inout JSONFields, _ key: String) throws -> String? {
                guard let tex = try f.optString(key) else { return nil }
                guard textures.contains(tex) else { throw MapDecodeError(path: f.at(key), message: "“\(tex)” isn't in textures/") }
                return tex
            }
            func picture(_ p: inout JSONFields, listed: Bool) throws -> GroundKinds.Picture {
                guard let tex = try texture(&p, "texture") else { throw MapDecodeError(path: p.at("texture"), message: "is needed: the picture") }
                var pic = GroundKinds.Picture(texture: tex, normal: try texture(&p, "normal"))
                pic.tile = try p.ranged("tile", 0.25, 100) ?? pic.tile
                if listed { pic.share = try p.ranged("share", 0, 1) ?? pic.share }
                return pic
            }
            var pictures: [GroundKinds.Picture] = []
            if let list = g.value("pictures") {
                let items = try JSONValue.array(list, g.at("pictures"))
                guard (1...GroundKinds.mostPictures).contains(items.count) else {
                    throw MapDecodeError(path: g.at("pictures"), message: "has \(items.count) pictures; 1 to \(GroundKinds.mostPictures)")
                }
                for (i, item) in items.enumerated() {
                    var p = try JSONFields(item, "\(g.at("pictures"))[\(i)]")
                    pictures.append(try picture(&p, listed: true))
                    for k in p.unknownKeys() { issues.append(.warning("theme.json \(p.at(k))", "isn't a field of a ground picture; it's ignored")) }
                }
                guard pictures.contains(where: { $0.share > 0 }) else {
                    throw MapDecodeError(path: g.at("pictures"), message: "every picture's share is 0: give at least one a share")
                }
            } else {
                pictures = [try picture(&g, listed: false)]
            }
            var look = GroundKinds.Look(pictures: pictures)
            look.contrast = try g.ranged("contrast", 0, 3) ?? look.contrast
            if kind == .grass || kind == .forest || kind == .soil { look.banks = try g.ranged("banks", 0, 1) ?? look.banks }
            look.own = try g.ranged("own", 0, 1) ?? look.own
            look.bump = try g.ranged("bump", 0, 3) ?? look.bump
            look.patches = try g.ranged("patches", 2, 2000) ?? look.patches
            look.soften = try g.ranged("soften", 0, 0.25) ?? look.soften
            try g.object("tint", &issues) { t in
                guard let c = try t.colour("color") else { throw MapDecodeError(path: t.at("color"), message: "is needed: the colour its patches are shaded toward") }
                look.tint = c
                look.tintAmount = try t.ranged("amount", 0, 1) ?? 0.3
            }
            func numbers(_ f: inout JSONFields, _ key: String) throws -> [Double]? {
                guard let v = f.value(key) else { return nil }
                let list = try JSONValue.array(v, f.at(key)).compactMap { n -> Double? in if case .number(let d) = n, (0...4).contains(d) { d } else { nil } }
                guard list.count == 3 else { throw MapDecodeError(path: f.at(key), message: "must be three numbers from 0 to 4: red, green, blue") }
                return list
            }
            try g.object("clumps", &issues) { c in
                look.clumps = GroundKinds.Clumps(thin: try numbers(&c, "thin") ?? [1, 1, 1], thick: try numbers(&c, "thick") ?? [1, 1, 1])
            }
            if kind == .shoulder {
                try g.object("verge", &issues) { v in
                    var verge = GroundKinds.Verge()
                    verge.from = try v.ranged("from", 0, 5) ?? verge.from
                    verge.to = try v.ranged("to", 0, 8) ?? max(verge.to, verge.from + 0.1)
                    guard verge.to > verge.from else { throw MapDecodeError(path: v.at("to"), message: "must be more than from (\(verge.from))") }
                    verge.ragged = try v.ranged("ragged", 0, 3) ?? verge.ragged
                    verge.own = try v.ranged("own", 0, 1) ?? verge.own
                    verge.reach = try v.ranged("reach", 0, 6) ?? verge.reach
                    verge.grass = try numbers(&v, "grass") ?? verge.grass
                    look.verge = verge
                }
            }
            if kind == .grass {
                try g.object("tracks", &issues) { v in
                    var t = GroundKinds.Tracks()
                    t.every = try v.ranged("every", 0.5, 20) ?? t.every
                    t.amount = try v.ranged("amount", 0, 1) ?? t.amount
                    t.from = try v.ranged("from", 0, 80) ?? t.from
                    t.to = try v.ranged("to", 1, 89) ?? max(t.to, t.from + 1)
                    guard t.to > t.from else { throw MapDecodeError(path: v.at("to"), message: "must be more than from (\(t.from))") }
                    look.tracks = t
                }
            }
            if kind == .sand {
                try g.object("dunes", &issues) { v in
                    var d = GroundKinds.Dunes()
                    d.wind = try v.ranged("wind", 0, 360) ?? d.wind
                    d.length = try v.ranged("length", 4, 200) ?? d.length
                    d.ripples = try v.ranged("ripples", 0.2, 10) ?? d.ripples
                    d.steep = try v.ranged("steep", 0, 1) ?? d.steep
                    d.shade = try v.ranged("shade", 0, 2) ?? d.shade
                    look.dunes = d
                }
            }
            if kind == .rock {
                look.from = try g.ranged("from", 1, 89) ?? look.from
                look.blend = try g.ranged("blend", 0.5, 30) ?? look.blend
                try g.object("sheer", &issues) { s in
                    look.sheer = try picture(&s, listed: false)
                    look.sheerFrom = try s.ranged("from", 1, 89) ?? look.sheerFrom
                    count += 1
                }
            }
            for k in g.unknownKeys() { issues.append(.warning("theme.json \(g.at(k))", "isn't a field of a kind of ground; it's ignored")) }
            count += pictures.count
            return look
        }
        /// The kinds in `pairs` this version knows, of those `allowed`.
        func looks(_ pairs: [String: JSONValue], _ path: String, _ allowed: [GroundKinds.Kind]) throws -> [GroundKinds.Kind: GroundKinds.Look] {
            var out: [GroundKinds.Kind: GroundKinds.Look] = [:]
            for (name, value) in pairs.sorted(by: { $0.key < $1.key }) {
                guard let kind = GroundKinds.Kind(rawValue: name), allowed.contains(kind) else {
                    issues.append(.warning("theme.json \(path).\(name)", "isn't a kind of ground (\(allowed.map(\.rawValue).joined(separator: ", "))); it's ignored"))
                    continue
                }
                out[kind] = try look(kind, value, "\(path).\(name)")
            }
            return out
        }
        out.looks = try looks(pairs.filter { $0.key != "mars" }, path, GroundKinds.Kind.allCases)
        if let m = pairs["mars"] {
            guard case .object(let own) = m else { throw MapDecodeError(path: "\(path).mars", message: "must be an object of kinds") }
            out.mars = try looks(own, "\(path).mars", GroundKinds.marsKinds)
        }
        guard count <= GroundKinds.mostInAll else {
            throw MapDecodeError(path: path, message: "names \(count) pictures; at most \(GroundKinds.mostInAll) in all")
        }
        return out
    }
}
