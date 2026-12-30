import Foundation

/// A map's viewpoints and picnic spots (`viewpoints.json` beside its models, AGENTS.md): for a country (a biome) where
/// the roadside sets them down, the model it stands and the two places its board's arms point to. A map without the
/// file, or without a country in it, has none there.
///
/// ```json
/// { "viewpoints": { "coast":  { "model": "viewpoint", "names": ["The Point", "Old Harbour"] } },
///   "picnics":    { "forest": { "model": "picnic-spot", "names": ["Lake Trail", "The Mill"] } } }
/// ```
///
/// Read strictly (unknown fields, countries that aren't biomes, names that break the label rules are errors, each with
/// where it is), since a map comes from anyone.
public struct RoadsideBoards: Sendable, Equatable {
    public struct Board: Sendable, Equatable {
        /// The model: its name in the map's models/, or `library:name`.
        public var model: String
        /// The board's two arms' words: the first on its right-hand arm, the second on its left.
        public var names: [String]

        public init(model: String, names: [String]) {
            self.model = model
            self.names = names
        }
    }

    public var viewpoints: [Biome: Board] = [:]
    public var picnics: [Biome: Board] = [:]

    public init(viewpoints: [Biome: Board] = [:], picnics: [Biome: Board] = [:]) {
        self.viewpoints = viewpoints
        self.picnics = picnics
    }

    /// A biome by the name a map gives it (`coast`, `forest`…).
    public static func biome(_ name: String) -> Biome? { Biome.allCases.first { "\($0)" == name } }

    public static func read(_ data: Data) throws -> RoadsideBoards {
        guard data.count <= 64 * 1024 else { throw MapDecodeError(path: "", message: "viewpoints.json is over 64 KB") }
        let json: JSONValue
        do { json = try JSONValue.parse(data, limits: .init(depth: 6, values: 2_000, stringBytes: 256)) } catch let e as JSONParseError {
            throw MapDecodeError(path: "", message: e.description)
        }
        var top = try JSONFields(json, "")
        var out = RoadsideBoards()
        func boards(_ key: String) throws -> [Biome: Board] {
            guard let v = top.value(key) else { return [:] }
            guard case .object(let list) = v else { throw MapDecodeError(path: key, message: "expected { \"coast\": { … } }, by country") }
            var got: [Biome: Board] = [:]
            for (name, b) in list {
                let path = key + "." + name
                guard let biome = biome(name) else {
                    throw MapDecodeError(path: path, message: "a country is one of \(Biome.allCases.map { "\($0)" }.joined(separator: ", "))")
                }
                var f = try JSONFields(b, path)
                let model = try f.string("model")
                guard MapProps.validRef(model) else { throw MapDecodeError(path: f.at("model"), message: "a model is its name in models/ or \"library:name\"") }
                let names = try f.strings("names")
                guard names.count == 2 else { throw MapDecodeError(path: f.at("names"), message: "two names: the board's right-hand arm, then its left") }
                for (i, n) in names.enumerated() {
                    if let problem = MapText.problem(n, .label) { throw MapDecodeError(path: f.at("names") + "[\(i)]", message: problem) }
                }
                if let extra = f.unknownKeys().first { throw MapDecodeError(path: f.at(extra), message: "isn't a field of a board (model, names)") }
                got[biome] = Board(model: model, names: names)
            }
            return got
        }
        out.viewpoints = try boards("viewpoints")
        out.picnics = try boards("picnics")
        if let extra = top.unknownKeys().first { throw MapDecodeError(path: extra, message: "isn't a field of viewpoints.json (viewpoints, picnics)") }
        return out
    }
}

extension RoadsideBoards {
    /// viewpoints.json checked against a map: read, then every model it names is in `models` (or a library's,
    /// `library:name`).
    public static func check(_ data: Data, models: Set<String>) -> (boards: RoadsideBoards?, issues: [MapIssue]) {
        let path = "viewpoints.json"
        let boards: RoadsideBoards
        do { boards = try read(data) } catch let e as MapDecodeError {
            return (nil, [.error(e.path.isEmpty ? path : "\(path) \(e.path)", e.message)])
        } catch {
            return (nil, [.error(path, "\(error)")])
        }
        var out: [MapIssue] = []
        for (key, list) in [("viewpoints", boards.viewpoints), ("picnics", boards.picnics)] {
            for (biome, b) in list.sorted(by: { "\($0.key)" < "\($1.key)" }) where !b.model.contains(":") && !models.contains(b.model) {
                out.append(.error("\(path) \(key).\(biome).model", "“\(b.model)” isn't in models/ (or a library's, \"library:name\")"))
            }
        }
        return (boards, out)
    }
}
