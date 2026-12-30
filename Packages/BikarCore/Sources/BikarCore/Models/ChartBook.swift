import Foundation

/// A map's `chart.json` (AGENTS.md, "chart.json: the drawn map"): how the map is drawn on the setup screen's map table
/// and the home screen's card. Its picture (`chart.png` or `chart.jpg` beside it, covering the map's box, north up), or
/// the world painted by Bikar's chart painter (`painted`: the ground by its country, the roads by their surface, the
/// villages' houses and squares, the landmarks as small marks); how bright and how colourful the picture is drawn, on
/// the full map and on the card; the name over the map; and the names on it: the regions, the villages and the
/// landmarks, each landmark with its badge's colour and symbol and the mark the painter draws for it. Read strictly, as
/// every map file is.
///
/// ```json
/// { "title": "EMBER ISLES", "subtitle": "THE ISLES · {route}", "picture": "chart.png", "painted": true,
///   "card": { "saturation": 1.2 },
///   "labels": { "regions": "#e8e2f0", "villages": "#1e2a3a", "hide": ["The Shelf"] },
///   "landmarks": { "beacon": { "name": "Ash Light", "color": "#e84a3c", "badge": ["light.beacon.max.fill", "lightbulb.fill"],
///                              "mark": "lighthouse" } } }
/// ```
public struct ChartBook: Sendable, Equatable {
    /// How the picture is drawn: its brightness and colour (1: as drawn), and whether the ground's slopes shade it.
    public struct Tone: Sendable, Equatable {
        public var brightness: Double = 1
        public var saturation: Double = 1
        /// Shade the picture for the slopes under it (for a flat picture without hill shading of its own).
        public var shade = false
        public init(brightness: Double = 1, saturation: Double = 1, shade: Bool = false) {
            self.brightness = brightness
            self.saturation = saturation
            self.shade = shade
        }
    }

    /// A kind of landmark (landmarks.json's `sites` kinds) as the map names and draws it.
    public struct Landmark: Sendable, Equatable {
        /// The name beside its badge; none: no badge.
        public var name: String?
        /// The badge's ring.
        public var color: UInt32 = 0xFFFFFF
        /// The symbol in the badge: SF Symbols' names, the first one the system has.
        public var badge: [String] = []
        /// What the painter draws where it stands (`ChartBook.marks`): a plain dot if not said.
        public var mark = "dot"
        /// One of its sites' paths (a cable car's `up`), drawn as a rope with a pylon at each end; its badge goes halfway
        /// along it.
        public var rope: String?
        /// Its turning parts (by part name, as landmarks.json's `turn` names them), each drawn as this mark at its hub.
        public var turning: [String: String] = [:]

        public init(name: String? = nil, color: UInt32 = 0xFFFFFF, badge: [String] = [], mark: String = "dot", rope: String? = nil,
                    turning: [String: String] = [:]) {
            self.name = name
            self.color = color
            self.badge = badge
            self.mark = mark
            self.rope = rope
            self.turning = turning
        }
    }

    /// The name over the map (the full map's corner): 1–24 characters.
    public var title: String
    /// The line under it, `{route}` standing for the route's name in capitals.
    public var subtitle: String?
    /// The picture, beside chart.json: `chart.png` or `chart.jpg`.
    public var picture: String?
    /// Painted by Bikar's chart painter from the world (a map with a road network); the picture, if there's one, is
    /// used when it can't be.
    public var painted = false
    /// The full map's picture, and the home screen's card's.
    public var tone = Tone()
    public var card = Tone()
    /// The colours the regions' and the villages' names are drawn in; none: not named.
    public var regions: UInt32?
    public var villages: UInt32?
    /// Regions and villages not named.
    public var hide: [String] = []
    /// The kinds of village (villages.json's `kinds`) whose squares the painter draws; nil: every kind with a square.
    public var squares: [String]?
    /// The landmarks, by kind.
    public var landmarks: [String: Landmark] = [:]

    public init(title: String) { self.title = title }

    /// The file and its pictures.
    public static let entry = "chart.json"
    public static let pictures = ["chart.png", "chart.jpg"]
    public static let maxBytes = 256 * 1024
    /// The marks the painter draws, seen from above: a lighthouse (a white disc in a red ring), a castle (a curtain
    /// wall with towers and a keep), a chapel, a windmill (its sails across), an observatory (two domes), a waterfall (a
    /// streak and a pool, the way it faces), a quay (a long mole with stacks of containers), dishes (a big dish and two
    /// small), an arch, a tower (a dark disc in a neon ring), domes (domes and rows of solar panels), a wind turbine (its
    /// rotor across the wind), a plain dot, or none.
    public static let marks: Set<String> = ["dot", "none", "lighthouse", "castle", "chapel", "windmill", "observatory", "waterfall",
                                            "quay", "dishes", "arch", "tower", "domes", "turbine"]
    /// A picture's sides, in pixels: square, 256–4096.
    public static let pictureSides = 256...4096

    /// The subtitle for a route: `{route}` is its name in capitals.
    public func subtitle(route: String) -> String? { subtitle?.replacingOccurrences(of: "{route}", with: route.uppercased()) }

    /// Reads chart.json strictly: the first thing wrong throws, with where it is.
    public static func read(_ data: Data) throws -> ChartBook {
        guard data.count <= maxBytes else { throw MapDecodeError(path: "", message: "chart.json is \(data.count) bytes; it may be \(maxBytes)") }
        let json: JSONValue
        do { json = try JSONValue.parse(data, limits: .init(depth: 8, values: 20_000, stringBytes: 256)) } catch let e as JSONParseError {
            throw MapDecodeError(path: "", message: e.description)
        }
        var top = try JSONFields(json, "")
        let title = try top.string("title")
        if let p = MapText.problem(title, .label) { throw MapDecodeError(path: "title", message: p) }
        guard title.count <= 24 else { throw MapDecodeError(path: "title", message: "24 characters at most (this is \(title.count))") }
        var out = ChartBook(title: title)
        if let s = try top.optString("subtitle") {
            // `{route}` and the middle dot are the subtitle's own; the rest is a label's text.
            let plain = s.replacingOccurrences(of: "{route}", with: "Route").replacingOccurrences(of: " · ", with: " - ")
            if let p = MapText.problem(plain, .label) { throw MapDecodeError(path: "subtitle", message: p) }
            out.subtitle = s
        }
        if let p = try top.optString("picture") {
            guard pictures.contains(p) else { throw MapDecodeError(path: "picture", message: "is chart.png or chart.jpg, beside chart.json") }
            out.picture = p
        }
        out.painted = try top.bool("painted", default: false)
        guard out.picture != nil || out.painted else {
            throw MapDecodeError(path: "picture", message: "a chart has a picture (chart.png or chart.jpg), or is painted (\"painted\": true), or both")
        }
        out.tone = try tone(&top, base: Tone())
        out.card = out.tone
        if let c = top.value("card") {
            var f = try JSONFields(c, "card")
            out.card = try tone(&f, base: out.tone)
            if let extra = f.unknownKeys().first { throw MapDecodeError(path: f.at(extra), message: "isn't a field of card (brightness, saturation, shade)") }
        }
        if let l = top.value("labels") {
            var f = try JSONFields(l, "labels")
            out.regions = try f.colour("regions")
            out.villages = try f.colour("villages")
            out.hide = try f.strings("hide")
            guard out.hide.count <= 256 else { throw MapDecodeError(path: f.at("hide"), message: "at most 256 names") }
            for h in out.hide { if let p = MapText.problem(h, .label) { throw MapDecodeError(path: f.at("hide"), message: "“\(h)”: \(p)") } }
            if let extra = f.unknownKeys().first { throw MapDecodeError(path: f.at(extra), message: "isn't a field of labels (regions, villages, hide)") }
        }
        if top.value("squares") != nil {
            let kinds = try top.strings("squares")
            for k in kinds where !MapWad.isName(k) { throw MapDecodeError(path: "squares", message: "“\(k)” isn't a kind of village's name") }
            guard kinds.count <= 64 else { throw MapDecodeError(path: "squares", message: "at most 64 kinds") }
            out.squares = kinds
        }
        if let v = top.value("landmarks") {
            guard case .object(let kinds) = v else { throw MapDecodeError(path: "landmarks", message: "expected an object of landmarks by kind") }
            guard kinds.count <= 256 else { throw MapDecodeError(path: "landmarks", message: "at most 256 kinds") }
            for (kind, entry) in kinds.sorted(by: { $0.key < $1.key }) {
                let p = "landmarks.\(kind)"
                guard MapWad.isName(kind) else { throw MapDecodeError(path: p, message: "“\(kind)” isn't a landmark's kind (a–z, 0–9, - and _)") }
                out.landmarks[kind] = try landmark(entry, p)
            }
        }
        if let extra = top.unknownKeys().first {
            throw MapDecodeError(path: extra, message: "isn't a field of chart.json (title, subtitle, picture, painted, brightness, saturation, shade, card, labels, squares, landmarks)")
        }
        return out
    }

    private static func tone(_ f: inout JSONFields, base: Tone) throws -> Tone {
        var t = base
        if let b = try f.ranged("brightness", 0.25, 2) { t.brightness = b }
        if let s = try f.ranged("saturation", 0, 3) { t.saturation = s }
        t.shade = try f.bool("shade", default: base.shade)
        return t
    }

    private static func landmark(_ v: JSONValue, _ path: String) throws -> Landmark {
        var f = try JSONFields(v, path)
        var out = Landmark()
        out.name = try f.optString("name")
        if let n = out.name, let p = MapText.problem(n, .label) { throw MapDecodeError(path: f.at("name"), message: p) }
        out.color = try f.colour("color") ?? 0xFFFFFF
        out.badge = try f.strings("badge")
        guard out.badge.count <= 4 else { throw MapDecodeError(path: f.at("badge"), message: "1–4 symbols' names, the first the system has") }
        for s in out.badge where !isSymbol(s) {
            throw MapDecodeError(path: f.at("badge"), message: "“\(s)” isn't a symbol's name (a–z, 0–9 and dots, as SF Symbols names them)")
        }
        if let m = try f.optString("mark") {
            guard marks.contains(m) else { throw MapDecodeError(path: f.at("mark"), message: "“\(m)” isn't a mark: \(marks.sorted().joined(separator: ", "))") }
            out.mark = m
        }
        if let r = try f.optString("rope") {
            guard MapWad.isName(r) else { throw MapDecodeError(path: f.at("rope"), message: "“\(r)” isn't a path's name (a–z, 0–9, - and _)") }
            out.rope = r
        }
        if let t = f.value("turning") {
            guard case .object(let parts) = t else { throw MapDecodeError(path: f.at("turning"), message: "expected an object: a mark for each turning part, by name") }
            for (part, m) in parts {
                let mark = try JSONValue.string(m, f.at("turning") + ".\(part)")
                guard ModelNames.isValid(part) else { throw MapDecodeError(path: f.at("turning"), message: "“\(part)” isn't a part's name") }
                guard marks.contains(mark) else { throw MapDecodeError(path: f.at("turning") + ".\(part)", message: "“\(mark)” isn't a mark") }
                out.turning[part] = mark
            }
        }
        if let extra = f.unknownKeys().first { throw MapDecodeError(path: f.at(extra), message: "isn't a field of a landmark (name, color, badge, mark, rope, turning)") }
        return out
    }

    /// An SF Symbol's name: 1–64 of a–z, 0–9 and dots, starting with a letter or digit.
    static func isSymbol(_ s: String) -> Bool {
        let b = Array(s.utf8)
        guard (1...64).contains(b.count), b[0] != UInt8(ascii: ".") else { return false }
        return b.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == UInt8(ascii: ".") }
    }

    /// chart.json checked against the rest of the map: read, then its picture is beside it (a PNG or a JPEG, square,
    /// 256–4096 px), a painted chart has a road network to paint, and the landmarks and kinds of village it names are
    /// the map's own (warnings: they're only drawn if they're there).
    public static func check(_ data: Data, files: [String: Data], network: Bool, landmarkKinds: Set<String>?, villageKinds: Set<String>?)
        -> (book: ChartBook?, issues: [MapIssue]) {
        let book: ChartBook
        do { book = try read(data) } catch let e as MapDecodeError {
            return (nil, [.error(e.path.isEmpty ? entry : "\(entry) \(e.path)", e.message)])
        } catch {
            return (nil, [.error(entry, "\(error)")])
        }
        var issues: [MapIssue] = []
        if let p = book.picture {
            if let d = files[p] {
                if let problem = pictureProblem(d, name: p) { issues.append(.error(p, problem)) }
            } else {
                issues.append(.error("\(entry) picture", "\(p) isn't in the map"))
            }
        }
        for p in pictures where files[p] != nil && book.picture != p {
            issues.append(.warning(p, "isn't used: chart.json's picture doesn't name it"))
        }
        if book.painted, !network {
            issues.append(.warning("\(entry) painted", book.picture == nil
                ? "the painter needs a road network (world.network), which this map hasn't got: the map has no drawn map"
                : "the painter needs a road network (world.network), which this map hasn't got: the picture is drawn instead"))
        }
        if let kinds = landmarkKinds {
            for k in book.landmarks.keys.sorted() where !kinds.contains(k) {
                issues.append(.warning("\(entry) landmarks.\(k)", "isn't a kind of landmark in landmarks.json: it's never drawn"))
            }
        } else if !book.landmarks.isEmpty {
            issues.append(.warning("\(entry) landmarks", "the map has no landmarks.json, so these are never drawn"))
        }
        if let squares = book.squares {
            for k in squares where !(villageKinds?.contains(k) ?? false) {
                issues.append(.warning("\(entry) squares", "“\(k)” isn't a kind of village in villages.json"))
            }
        }
        return (book, issues)
    }

    /// Why a chart's picture won't do, or nil: a PNG for chart.png, a JPEG for chart.jpg, square, 256–4096 px.
    public static func pictureProblem(_ d: Data, name: String) -> String? {
        let size = name.hasSuffix(".png") ? PNGHeader.size(d) : JPEGHeader.size(d)
        guard let (w, h) = size else { return name.hasSuffix(".png") ? "isn't a PNG" : "isn't a JPEG (or is a progressive one)" }
        guard w == h, pictureSides.contains(w) else { return "is \(w)×\(h) px: a chart's picture is square, \(pictureSides.lowerBound)–\(pictureSides.upperBound) px a side" }
        return nil
    }
}

/// The size a baseline JPEG says it is (its frame header), without decoding it.
public enum JPEGHeader {
    public static func size(_ d: Data) -> (width: Int, height: Int)? {
        let b = [UInt8](d.prefix(1 << 20))
        guard b.count > 4, b[0] == 0xFF, b[1] == 0xD8 else { return nil }
        var i = 2
        while i + 4 <= b.count {
            guard b[i] == 0xFF else { return nil }
            let marker = b[i + 1]
            if marker == 0xFF { i += 1; continue }
            // Markers without a length.
            if marker == 0x01 || (0xD0...0xD7).contains(marker) { i += 2; continue }
            if marker == 0xD9 || marker == 0xDA { return nil }
            let len = Int(b[i + 2]) << 8 | Int(b[i + 3])
            guard len >= 2 else { return nil }
            // A frame header (baseline or extended sequential; progressive and the rest are refused).
            if marker == 0xC0 || marker == 0xC1 {
                guard i + 9 <= b.count else { return nil }
                let h = Int(b[i + 5]) << 8 | Int(b[i + 6]), w = Int(b[i + 7]) << 8 | Int(b[i + 8])
                return w > 0 && h > 0 ? (w, h) : nil
            }
            i += 2 + len
        }
        return nil
    }
}
