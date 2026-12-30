import Foundation
#if canImport(simd)
import simd
#endif

/// Where a model meets the ground (AGENTS.md, "Models"): its origin is the point that stands on the ground wherever
/// it's placed, so its lowest point belongs at y 0. The check (`MapValidation.check(wad:)`) warns about a model whose
/// lowest point is well under its origin, so that it stands sunk into the ground (a creature buried to its knees), or
/// over it, so that it floats, wherever the map stands it on the ground: props.json's `at`, `along` (not a bent
/// segment) and `scatter`, the pieces of the scenes the map sets down, its crowd and its viewpoints, each without a
/// `lift` (a lift is the maker's own height for it) and not `flat` (a piece that sits on another).
///
/// What it measures, and what it leaves be, as the ride draws a model:
/// - the faces that stand where it's placed, each part where its pivot puts it (an arm modelled round its shoulder,
///   below its own origin, hangs from the shoulder), but not `drape` faces (they lie on the ground wherever it's
///   placed), nor `light`, `lamplight` and `halo` (light, not things);
/// - not a model with a `stand` or `footing` part: each of its things stands on ground of its own;
/// - not a model wholly under the ground: it's out of sight on purpose (a marker whose placement keeps the roadside
///   clear);
/// - sunk: only by more than 0.25 m and more than a quarter of its largest side. A building's footings, a rock's
///   buried half, a jetty's piles and a broad plot let into a slope are what the ground is for;
/// - floating: by more than 5 cm, but not a panel (thin and upright: a sign, a banner, a crack in a wall, hung on
///   something placed with it) nor something hung higher than it's tall (a lamp under an arch).
///
/// Not judged: what moves through the air or on the water (life.json's movers), theme.json's plants (the ride sinks
/// them a quarter of a metre itself), a skin's armour (worn), a landmark (landmarks.json gives its height and
/// footings), a village's houses (built down to their footings) and a city's parts.
public enum ModelGround {
    /// A sunk model's lowest point is more than this many metres under its origin…
    public static let sunkTolerance: Float = 0.25
    /// …and more than this share of its largest side.
    public static let sunkShare: Float = 0.25
    /// A floating model's lowest point is more than this many metres over its origin.
    public static let floatTolerance: Float = 0.05
    /// A panel: its thinnest side under this share of its width and of its height.
    public static let panelShare: Float = 0.25

    /// Whether faces in this material stand where the model is placed: every look but `drape` (on the ground, wherever
    /// it's placed), `light`, `lamplight` and `halo` (light, not things).
    public static func stands(material: String) -> Bool {
        switch ModelMaterials.look(material) {
        case .drape, .light, .lamplight, .halo: false
        default: true
        }
    }

    /// Whether a part stands on ground of its own (`stand`, `footing`, or either with a hyphen and a word).
    public static func ownGround(part name: String?) -> Bool {
        guard let name else { return false }
        return name == "stand" || name.hasPrefix("stand-") || name == "footing" || name.hasPrefix("footing-")
    }

    /// What of a model stands where it's placed: the extent of its standing faces in its own frame (parts at their
    /// pivots), and whether some of it stands on ground of its own.
    public struct Shape: Sendable, Equatable {
        public var lo: SIMD3<Float>
        public var hi: SIMD3<Float>
        public var ownGround: Bool

        public init(lo: SIMD3<Float>, hi: SIMD3<Float>, ownGround: Bool = false) {
            self.lo = lo
            self.hi = hi
            self.ownGround = ownGround
        }

        public var size: SIMD3<Float> { hi - lo }
    }

    /// A model's shape as it stands; nil if none of its faces stand (all drape or light).
    public static func shape(_ obj: OBJModel) -> Shape? {
        var lo = SIMD3<Float>(repeating: .greatestFiniteMagnitude), hi = -lo
        var own = false
        for part in obj.parts {
            if ownGround(part: part.name) { own = true }
            for mesh in part.meshes where stands(material: mesh.material) {
                for v in mesh.positions {
                    lo = simd_min(lo, v + part.pivot)
                    hi = simd_max(hi, v + part.pivot)
                }
            }
        }
        return lo.x > hi.x ? nil : Shape(lo: lo, hi: hi, ownGround: own)
    }

    /// How a model's lowest point is off the ground under its origin.
    public enum Footing: Equatable, Sendable {
        /// This many metres under it.
        case sunk(Float)
        /// This many metres over it.
        case floats(Float)

        /// Its lowest point, in metres above its origin (negative: under it).
        public var lowest: Float {
            switch self {
            case .sunk(let d): -d
            case .floats(let d): d
            }
        }
    }

    /// The check's verdict on a model's shape: nil when it stands as it should, or the check leaves it be (above).
    public static func footing(_ s: Shape) -> Footing? {
        guard !s.ownGround, s.hi.y > 0 else { return nil }
        let size = s.size, largest = max(size.x, size.y, size.z)
        if s.lo.y < 0 {
            let d = -s.lo.y
            return d > sunkTolerance && d > sunkShare * largest ? .sunk(d) : nil
        }
        let gap = s.lo.y
        guard gap > floatTolerance else { return nil }
        let thin = min(size.x, size.z), wide = max(size.x, size.z)
        if thin < panelShare * wide && thin < panelShare * size.y { return nil }
        if gap > size.y { return nil }
        return .floats(gap)
    }

    // MARK: Where a map stands its models

    /// The books that say where a map stands its own models on the ground, as the check has read them (nil: the map
    /// hasn't got the file, or it doesn't read).
    public struct Books: Sendable {
        public var props: MapProps?
        /// scenes/<name>.json, by name.
        public var scenes: [String: PropScene] = [:]
        public var roadside: RoadsideBook?
        public var villages: VillageBook?
        public var crowds: CrowdBook?
        public var viewpoints: RoadsideBoards?

        public init(props: MapProps? = nil, scenes: [String: PropScene] = [:], roadside: RoadsideBook? = nil, villages: VillageBook? = nil,
                    crowds: CrowdBook? = nil, viewpoints: RoadsideBoards? = nil) {
            self.props = props
            self.scenes = scenes
            self.roadside = roadside
            self.villages = villages
            self.crowds = crowds
            self.viewpoints = viewpoints
        }
    }

    /// Where each of the map's own models (a bare name: not `base:` or another library's) stands on the ground, in
    /// the order the files give them: `props.json props[3]`, `scenes/yard.json pieces[2]`, `crowds.json crowds.mars`,
    /// `viewpoints.json viewpoints.coast`. A scene's pieces count wherever the map sets the scene on the ground (or
    /// nowhere yet), not where it's only lifted or built over the water (roadside.json's `water`).
    public static func places(_ books: Books) -> [String: [String]] {
        var out: [String: [String]] = [:]
        func add(_ ref: String, _ place: String) {
            guard !ref.contains(":") else { return }
            out[ref, default: []].append(place)
        }
        var grounded = Set<String>(), raised = Set<String>()
        for (i, p) in (books.props?.props ?? []).enumerated() {
            let bent: Bool
            if case .along(let a) = p.place { bent = a.bend } else { bent = false }
            switch p.thing {
            case .model(let m) where p.lift == 0 && !bent: add(m, "props.json props[\(i)]")
            case .scene(let s): if p.lift == 0 && !bent { grounded.insert(s) } else { raised.insert(s) }
            default: break
            }
        }
        if let r = books.roadside {
            for kind in r.scenes.values {
                for v in kind.variants { for s in v.scenes { if kind.water == nil { grounded.insert(s) } else { raised.insert(s) } } }
            }
        }
        if let v = books.villages {
            for k in v.kinds.values { if let s = k.square { grounded.insert(s) } }
            grounded.formUnion(v.squares.values)
        }
        for (name, scene) in books.scenes.sorted(by: { $0.key < $1.key }) where grounded.contains(name) || !raised.contains(name) {
            for (j, piece) in scene.pieces.enumerated() where piece.lift == 0 && !piece.flat {
                add(piece.model, "scenes/\(name).json pieces[\(j)]")
            }
        }
        for (country, crowd) in (books.crowds?.crowds ?? [:]).sorted(by: { $0.key < $1.key }) {
            for m in crowd.models { add(m, "crowds.json crowds.\(country)") }
        }
        if let b = books.viewpoints {
            for (biome, board) in b.viewpoints.sorted(by: { $0.key.fileName < $1.key.fileName }) { add(board.model, "viewpoints.json viewpoints.\(biome.fileName)") }
            for (biome, board) in b.picnics.sorted(by: { $0.key.fileName < $1.key.fileName }) { add(board.model, "viewpoints.json picnics.\(biome.fileName)") }
        }
        return out
    }

    /// How the warning starts: `model(of:)` knows it by this.
    static let opening = "its lowest point is "

    /// The warnings, one for each model the map stands on the ground off it (`footing`), at `models/<name>.obj`: by
    /// how much, where it's placed, and what to do. `offGround`: each such model's lowest point (metres above its
    /// origin; negative under it).
    public static func issues(shapes: [String: Shape], places: [String: [String]]) -> (issues: [MapIssue], offGround: [String: Float]) {
        var issues: [MapIssue] = [], off: [String: Float] = [:]
        for (name, where_) in places.sorted(by: { $0.key < $1.key }) {
            guard !where_.isEmpty, let shape = shapes[name], let f = footing(shape) else { continue }
            off[name] = f.lowest
            let at = placesText(where_)
            switch f {
            case .sunk(let d):
                let m = metres(d)
                issues.append(.warning("models/\(name).obj", "\(opening)\(m) m under its origin, so it stands \(m) m into the ground wherever it's placed (\(at)): put its feet at y 0"))
            case .floats(let d):
                let m = metres(d)
                issues.append(.warning("models/\(name).obj", "\(opening)\(m) m above its origin, so it floats \(m) m over the ground wherever it's placed (\(at)): "
                                       + "put its feet at y 0 (and give those placements a lift if it stands on something)"))
            }
        }
        return (issues, off)
    }

    /// The model a warning of `issues` is about, or nil for any other issue.
    public static func model(of issue: MapIssue) -> String? {
        guard !issue.isError, issue.message.hasPrefix(opening), issue.path.hasPrefix("models/"), issue.path.hasSuffix(".obj") else { return nil }
        let name = String(issue.path.dropFirst("models/".count).dropLast(".obj".count))
        return MapWad.isName(name) ? name : nil
    }

    /// Metres to two places, the same in every language (a point, never a comma).
    static func metres(_ x: Float) -> String { String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), x) }

    /// "props.json props[3], props[5]; scenes/yard.json pieces[2]", the first few of each file, and how many more.
    static func placesText(_ places: [String], most: Int = 4) -> String {
        var files: [(String, [String])] = []
        for p in places.prefix(most) {
            let (file, inner) = p.firstIndex(of: " ").map { (String(p[..<$0]), String(p[p.index(after: $0)...])) } ?? (p, "")
            if let k = files.firstIndex(where: { $0.0 == file }) { files[k].1.append(inner) } else { files.append((file, [inner])) }
        }
        var text = files.map { "\($0.0) \($0.1.joined(separator: ", "))" }.joined(separator: "; ")
        if places.count > most { text += " and \(places.count - most) more" }
        return text
    }
}
