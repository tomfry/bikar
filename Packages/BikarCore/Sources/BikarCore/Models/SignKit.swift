import Foundation
#if canImport(simd)
import simd
#endif

/// A map's sign kit (`signs.json` beside its textures): how a sign of each style is drawn, its plate and the name
/// written on it, and the post it stands on. The city data's stations put up a sign of their kind's style (`tube`,
/// `rail`) with their name; a landmark can carry signs of its own (`LandmarkBook.Sign`).
///
/// ```json
/// { "post": { "color": "#3a3c42", "width": 0.12, "foot": [0.5, 0.16] },
///   "signs": {
///     "tube": { "plate": "sign-tube.png", "size": [512, 428], "post": 3.2, "above": 0.75, "board": [1.5, 1.25],
///               "text": { "x": 6, "y": 214, "width": 500, "fit": 478, "font": 72, "least": 26, "step": 4, "color": "#ffffff",
///                         "align": "center", "upper": true, "nudge": -1, "pad": 4 } } } }
/// ```
///
/// - `plate`: the sign's picture without its name, a texture in `textures/` (its `size` in pixels from the top left
///   of the texture, which is square, as every texture is).
/// - `text`: where the name goes: centred on `y`, from `x` across `width` (`align` `left`, `center` or `right`), in a
///   bold face of `font` pixels, `step` smaller until it's narrower than `fit` (but no smaller than `least`), in
///   `color`, in capitals with `upper`; `nudge` moves it down (up, negative), `pad` gives it room below.
/// - On a post: the post `post` metres high, the sign's middle `above` that, the sign `board` metres across and high.
/// - `street` (optional): the plate the ride shows the name of the street you're on with, its colours and corners:
///   `{ "plate": "#f7f5ef", "edge": "#151517", "ink": "#151517", "area": "#c8102e", "corners": "notched" }`; and
///   `areas` (optional), the area each street is in by its name, written after it on the plate in `area`'s colour:
///   `{ "Abbey Road": "NW8" }` (London's postcode districts, Content/tools/london/postcodes.py).
public struct SignKit: Sendable, Equatable {
    public struct Text: Sendable, Equatable {
        public var x: Double, y: Double, width: Double, fit: Double
        public var font: Double, least: Double, step: Double
        public var color: SIMD3<Float>
        public var hex: String
        public var align: String
        public var upper: Bool
        public var nudge: Double, pad: Double
    }

    public struct Style: Sendable, Equatable {
        public var plate: String
        public var size: SIMD2<Int>
        public var text: Text
        public var post: Double
        public var above: Double
        public var board: SIMD2<Double>
    }

    /// The plate the ride shows the street you're on with (`street`): its colours (the plate, its edge, the name, and the
    /// area after the name), and its corners, `notched` (a nameplate's ends cut in), `round` or `square`.
    public struct Street: Sendable, Equatable {
        public var plate: SIMD3<Float>, edge: SIMD3<Float>, ink: SIMD3<Float>, area: SIMD3<Float>
        public var corners: String
    }

    public var styles: [String: Style] = [:]
    public var postColor = SIMD3<Float>(0.5, 0.5, 0.5)
    public var postWidth: Double = 0.12
    public var foot = SIMD2<Double>(0.5, 0.16)
    public var street: Street?
    /// The area each street the map's courses ride is in, by its name, shown after the name on its plate (`areas`;
    /// London's are postcode districts, "Tooley Street" → "SE1").
    public var areas: [String: String] = [:]

    public init() {}

    public static func read(_ data: Data) throws -> SignKit {
        guard data.count <= 256 << 10 else { throw MapDecodeError(path: "", message: "signs.json is over 256 KB") }
        let json: JSONValue
        do { json = try JSONValue.parse(data, limits: .init(depth: 8, values: 10_000, stringBytes: 256)) } catch let e as JSONParseError {
            throw MapDecodeError(path: "", message: e.description)
        }
        var top = try JSONFields(json, "")
        var out = SignKit()
        func colour(_ s: String, _ path: String) throws -> SIMD3<Float> {
            guard let c = ModelMaterials.colour(s) else { throw MapDecodeError(path: path, message: "a colour is \"#rrggbb\"") }
            return c
        }
        func pair(_ v: JSONValue, _ path: String) throws -> SIMD2<Double> {
            let n = try JSONValue.list(v, path, JSONValue.number)
            guard n.count == 2, n.allSatisfy({ $0.isFinite && $0 >= 0 && $0 <= 4096 }) else { throw MapDecodeError(path: path, message: "two numbers, 0–4,096") }
            return SIMD2(n[0], n[1])
        }
        if let p = top.value("post") {
            var f = try JSONFields(p, "post")
            out.postColor = try colour(try f.string("color"), f.at("color"))
            out.postWidth = try f.number("width", default: 0.12)
            if let v = f.value("foot") { out.foot = try pair(v, f.at("foot")) }
            if let extra = f.unknownKeys().first { throw MapDecodeError(path: f.at(extra), message: "isn't a field of the post (color, width, foot)") }
        }
        guard case .object(let list) = try top.need("signs") else { throw MapDecodeError(path: "signs", message: "expected { \"style\": { … } }") }
        guard list.count <= 32 else { throw MapDecodeError(path: "signs", message: "up to 32 styles") }
        for (name, value) in list {
            let path = "signs." + name
            guard MapWad.isName(name) else { throw MapDecodeError(path: path, message: "a style's name is a name (a–z 0–9 - _)") }
            var f = try JSONFields(value, path)
            let plate = try f.string("plate")
            guard plate.hasSuffix(".png"), MapWad.isName(String(plate.dropLast(4))) else { throw MapDecodeError(path: f.at("plate"), message: "a texture in textures/: name.png") }
            let size = try pair(try f.need("size"), f.at("size"))
            guard size.x >= 16, size.y >= 16, size.x <= 1024, size.y <= 1024 else { throw MapDecodeError(path: f.at("size"), message: "16–1,024 pixels each way") }
            var t = try JSONFields(try f.need("text"), f.at("text"))
            let hex = try t.string("color")
            let text = Text(x: try t.number("x"), y: try t.number("y"), width: try t.number("width"), fit: try t.number("fit"),
                            font: try t.number("font"), least: try t.number("least"), step: try t.number("step", default: 4),
                            color: try colour(hex, t.at("color")), hex: hex, align: try t.optString("align") ?? "center",
                            upper: try t.bool("upper", default: false), nudge: try t.number("nudge", default: 0), pad: try t.number("pad", default: 0))
            guard ["left", "center", "right"].contains(text.align), text.font > 0, text.least > 0, text.step > 0 else {
                throw MapDecodeError(path: t.at("align"), message: "align is left, center or right; the font's sizes above 0")
            }
            if let extra = t.unknownKeys().first { throw MapDecodeError(path: t.at(extra), message: "isn't a field of a sign's text") }
            let style = Style(plate: plate, size: SIMD2(Int(size.x), Int(size.y)), text: text, post: try f.number("post", default: 3),
                              above: try f.number("above", default: 0.5), board: try pair(try f.need("board"), f.at("board")))
            if let extra = f.unknownKeys().first { throw MapDecodeError(path: f.at(extra), message: "isn't a field of a sign (plate, size, text, post, above, board)") }
            out.styles[name] = style
        }
        if let s = top.value("street") {
            var f = try JSONFields(s, "street")
            out.street = Street(plate: try colour(try f.string("plate"), f.at("plate")), edge: try colour(try f.string("edge"), f.at("edge")),
                                ink: try colour(try f.string("ink"), f.at("ink")), area: try colour(try f.string("area"), f.at("area")),
                                corners: try f.optString("corners") ?? "round")
            guard ["notched", "round", "square"].contains(out.street!.corners) else {
                throw MapDecodeError(path: f.at("corners"), message: "notched, round or square")
            }
            if let extra = f.unknownKeys().first { throw MapDecodeError(path: f.at(extra), message: "isn't a field of the street plate (plate, edge, ink, area, corners)") }
        }
        if let a = top.value("areas") {
            guard case .object(let list) = a else { throw MapDecodeError(path: "areas", message: "expected { \"street\": \"area\" }") }
            guard list.count <= 4096 else { throw MapDecodeError(path: "areas", message: "up to 4,096 streets") }
            for (name, value) in list {
                guard case .string(let area) = value else { throw MapDecodeError(path: "areas." + name, message: "an area is a string") }
                guard (1...64).contains(name.count), (1...8).contains(area.count),
                      area.allSatisfy({ ($0.isASCII && ($0.isUppercase || $0.isNumber)) || $0 == " " }) else {
                    throw MapDecodeError(path: "areas." + name, message: "a street's name (1–64 characters) and its area (1–8 capitals, digits or spaces)")
                }
                out.areas[name] = area
            }
        }
        if let extra = top.unknownKeys().first { throw MapDecodeError(path: extra, message: "isn't a field of signs.json (post, signs, street, areas)") }
        return out
    }
}

extension SignKit {
    /// signs.json checked against a map: read, then every plate is in its textures (`textures`: each one's side in
    /// pixels), and big enough for the picture the style says is on it.
    public static func check(_ data: Data, textures: [String: Int]) -> (kit: SignKit?, issues: [MapIssue]) {
        let path = "signs.json"
        let kit: SignKit
        do { kit = try read(data) } catch let e as MapDecodeError {
            return (nil, [.error(e.path.isEmpty ? path : "\(path) \(e.path)", e.message)])
        } catch {
            return (nil, [.error(path, "\(error)")])
        }
        var out: [MapIssue] = []
        for (name, style) in kit.styles.sorted(by: { $0.key < $1.key }) {
            guard let side = textures[style.plate] else {
                out.append(.error("\(path) signs.\(name).plate", "“\(style.plate)” isn't in textures/"))
                continue
            }
            if style.size.x > side || style.size.y > side {
                out.append(.error("\(path) signs.\(name).size", "\(style.size.x) × \(style.size.y) px doesn't fit in \(style.plate), which is \(side) px"))
            }
        }
        for street in kit.areas.keys.sorted() where MapText.isAbusive(street) { out.append(.warning("\(path) areas", MapText.abuse(street))) }
        return (kit, out)
    }
}
