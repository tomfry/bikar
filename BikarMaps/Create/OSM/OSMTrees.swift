import Foundation
import simd

/// Bikar's own trees (`base:`) where OpenStreetMap has them near the routes: single trees and tree rows where they're
/// mapped, woods filled (thick by the road, thinner further off, as scattered clumps where there's room and one by one
/// along their edges and round what's in them), parks and churchyards dotted, orchards in rows, scrub as bushes. The
/// kind of tree from the tags (`leaf_type`, `genus`) or the country's feel, each at a real one's height (a wood's are
/// Bikar's forest trees), and trees in the gardens of a town that has none mapped. Kept off the ride's road, the side
/// roads and the buildings, crowns and all, and within a budget of copies so the map stays smooth on a phone.
enum OSMTrees {
    enum Item: Sendable {
        case at(model: String, p: P2, yaw: Double, scale: Double)
        case scatter(model: String, centre: P2, radius: Double, count: Int, seed: Int, scale: ClosedRange<Double>)

        var copies: Int {
            switch self {
            case .at: 1
            case .scatter(_, _, _, let n, _, _): n
            }
        }

        var json: JSONLike {
            switch self {
            case let .at(model, p, yaw, scale):
                return ["model": .s("base:" + model), "at": .pt(p), "yaw": .n((yaw).rounded()), "scale": .n((scale * 100).rounded() / 100)]
            case let .scatter(model, c, r, n, seed, s):
                return ["model": .s("base:" + model),
                        "scatter": ["centre": .pt(c), "radius": .n((r * 10).rounded() / 10), "count": .n(Double(n)), "seed": .n(Double(seed))],
                        "vary": ["scale": .a([.n(s.lowerBound), .n(s.upperBound)])]]
            }
        }
    }

    /// What a tree may not stand on: the side roads (their ribbons) and the buildings.
    struct Blockers {
        var roads: SegmentIndex
        var buildings: RingIndex

        /// `crown`: how far its own crown reaches, kept off the buildings' walls (over a lane it may hang).
        func blocked(_ p: P2, margin: Double, crown: Double = 0) -> Bool {
            roads.distance(p, within: margin + 6) < margin + 4.5 || buildings.near(p, margin: max(margin, crown) + 1.5)
        }
    }

    /// The most garden trees a map is given.
    static let gardens = 800

    /// What a species is planted as: a model of Bikar's at a real tree's height for where it stands (a wood's trees are tall
    /// and close, a lane's broad and lower), how far its crown reaches at its own size, and how far apart a wood's stand.
    struct Tree: Sendable {
        var model: String
        var scale: ClosedRange<Double>
        var reach: Double
        var apart: Double

        /// The same for a clump whose nearest trunk is `d` metres from the road's middle: its crowns out over the road's edge
        /// at the most, or, where a tall tree hasn't the room, small ones in its place.
        func within(_ d: Double) -> Tree {
            let most = (d - 4.5) / reach
            if most >= scale.upperBound { return self }
            if most < scale.lowerBound * 0.7 { return Tree(model: "broadleaf-tree", scale: 0.8...1.2, reach: 2.4, apart: apart) }
            var t = self
            t.scale = min(scale.lowerBound, most * 0.85)...most
            return t
        }
    }

    /// Where trees stand: a wood; a park, a row or alone; a garden; an orchard; or scrub.
    enum Setting: Sendable { case wood, open, garden, orchard, scrub }

    static func tree(_ species: String, _ setting: Setting, feel: OSMBuildings.Feel, _ rng: inout OSMRandom) -> Tree {
        /// A model `height` metres tall and `reach` from trunk to crown's edge at its own size, sized to stand `metres` tall.
        func tall(_ model: String, _ height: Double, _ reach: Double, _ metres: ClosedRange<Double>) -> Tree {
            Tree(model: model, scale: metres.lowerBound / height...metres.upperBound / height, reach: reach, apart: max(reach * metres.upperBound / height * 1.5, 5))
        }
        let dry = feel == .mediterranean
        switch (species, setting) {
        case ("bush", _): return Tree(model: "bush", scale: 0.9...1.8, reach: 1, apart: 5)
        case ("broadleaf-tree", .wood):
            return rng.unit() < 0.55 && !dry ? tall("forest-beech", 24.2, 8.5, 15...20) : tall("forest-oak", 20.2, 9.5, dry ? 8...13 : 13...18)
        case ("broadleaf-tree", .open): return tall("forest-oak", 20.2, 9.5, dry ? 7...10 : 9...14)
        case ("broadleaf-tree", .orchard): return tall("broadleaf-tree", 6.2, 2.4, 3.2...4.4)
        case ("broadleaf-tree", .scrub): return tall("broadleaf-tree", 6.2, 2.4, 3.4...6)
        case ("broadleaf-tree", .garden): return tall("broadleaf-tree", 6.2, 2.4, 5...8)
        case ("birch", .wood): return tall("birch", 7.6, 2.1, 11...15)
        case ("birch", _): return tall("birch", 7.6, 2.1, 7...11)
        case ("pine", .wood): return tall("forest-pine", 26.2, 4.8, dry ? 9...14 : 14...20)
        case ("pine", _): return tall("pine", 7.7, 2.6, 8...12)
        case ("fir", .wood): return tall("forest-spruce", 30.2, 4.3, 14...22)
        case ("fir", _): return tall("fir", 12, 2.7, 10...14)
        case ("poplar", _): return tall("poplar", 14.1, 2, 14...19)
        case ("willow", _): return tall("willow", 6.3, 3.4, 6...9)
        default: return Tree(model: species, scale: setting == .orchard ? 0.6...0.85 : 0.8...1.25, reach: 2.5, apart: 5.5)
        }
    }

    static func species(_ tags: [String: String], feel: OSMBuildings.Feel, latitude: Double, _ rng: inout OSMRandom) -> String {
        let genus = (tags["genus"] ?? tags["genus:en"] ?? tags["species"] ?? "").lowercased()
        if genus.hasPrefix("pinus") { return "pine" }
        if genus.hasPrefix("abies") || genus.hasPrefix("picea") || genus.hasPrefix("larix") || genus.hasPrefix("pseudotsuga") { return "fir" }
        if genus.hasPrefix("betula") { return "birch" }
        if genus.hasPrefix("populus") { return "poplar" }
        if genus.hasPrefix("salix") { return "willow" }
        if genus.hasPrefix("olea") { return "olive" }
        if genus.hasPrefix("cupressus") || genus.hasPrefix("juniperus") || genus.hasPrefix("taxus") { return "cypress" }
        if genus.hasPrefix("phoenix") || genus.hasPrefix("washingtonia") || genus.hasPrefix("cocos") || genus.hasPrefix("trachycarpus") { return "palm" }
        if !genus.isEmpty { return "broadleaf-tree" }
        let r = rng.unit()
        switch tags["leaf_type"] {
        case "needleleaved": return feel == .alpine || latitude > 55 ? (r < 0.6 ? "fir" : "pine") : (r < 0.7 ? "pine" : "fir")
        case "broadleaved": return feel == .mediterranean ? (r < 0.5 ? "olive" : "broadleaf-tree") : (r < 0.82 ? "broadleaf-tree" : "birch")
        case "mixed": return r < 0.5 ? (feel == .alpine ? "fir" : "pine") : (r < 0.88 ? "broadleaf-tree" : "birch")
        default: break
        }
        if abs(latitude) < 24 { return r < 0.45 ? "palm" : "broadleaf-tree" }
        switch feel {
        case .temperate: return r < 0.72 ? "broadleaf-tree" : (r < 0.86 ? "birch" : (r < 0.94 ? "pine" : "poplar"))
        case .mediterranean: return r < 0.35 ? "pine" : (r < 0.6 ? "olive" : (r < 0.75 ? "cypress" : "broadleaf-tree"))
        case .alpine: return r < 0.5 ? "fir" : (r < 0.8 ? "pine" : "broadleaf-tree")
        case .other: return r < 0.6 ? "broadleaf-tree" : "pine"
        }
    }

    /// The trees, within `maxCopies` (the nearest the road kept first). `houses`: the footprints a town's gardens lie round.
    static func items(_ w: OSMWorld, route: SegmentIndex, corridor: (lo: P2, hi: P2), blockers: Blockers, reach: Double, feel: OSMBuildings.Feel,
                      houses: [OSMBuildings.Shape] = [],
                      latitude: Double, maxCopies: Int, maxPlacements: Int) -> [Item] {
        var rng = OSMRandom(seed: 7_001)
        var out: [(d: Double, item: Item)] = []
        let roadGap = 7.0
        func ok(_ p: P2, _ d: Double) -> Bool { d >= roadGap && d <= reach && !blockers.blocked(p, margin: 0) }
        /// One tree at `p`, `d` metres from the ride's road: its crown out over the road's edge at the most and off the
        /// walls, or, where a tall one hasn't the room, a small one in its place.
        func plant(_ species: String, _ setting: Setting, _ p: P2, _ d: Double) {
            guard ok(p, d) else { return }
            var t = tree(species, setting, feel: feel, &rng)
            var size = min(rng.range(t.scale), (d - 4.5) / t.reach)
            if size < t.scale.lowerBound * 0.7 || blockers.blocked(p, margin: 0, crown: t.reach * size * 0.8) {
                t = tree(setting == .scrub ? "bush" : "broadleaf-tree", .garden, feel: feel, &rng)
                size = t.scale.lowerBound
                guard d - 4.5 >= t.reach * size * 0.7, !blockers.blocked(p, margin: 0, crown: t.reach * size * 0.8) else { return }
            }
            out.append((d, .at(model: t.model, p: p, yaw: rng.range(0...359), scale: size)))
        }

        // Single trees and rows, as mapped.
        for t in w.trees {
            plant(species(t.tags, feel: feel, latitude: latitude, &rng), .open, t.at, route.distance(t.at, within: reach + 1))
        }
        for row in w.treeRows {
            let kind = species(row.tags, feel: feel, latitude: latitude, &rng)
            for p in Geo2.densify(row.pts, step: 9) {
                let q = p + P2(rng.range(-0.8...0.8), rng.range(-0.8...0.8))
                plant(kind, .open, q, route.distance(q, within: reach + 1))
            }
        }

        // Areas: woods, parks, orchards, scrub.
        let cell = 30.0
        for a in w.areas {
            let spacing: (Double) -> Double
            var model: (inout OSMRandom) -> String = { species(a.tags, feel: feel, latitude: latitude, &$0) }
            var setting = Setting.open
            var keep = 1.0
            var clumps = true
            switch a.kind {
            // (A wood's trees stand as far apart as their crowns are wide, too: `Tree.apart`.)
            case .wood: spacing = { $0 < 60 ? 7 : ($0 < 140 ? 10 : 13) }; setting = .wood
            case .park, .cemetery: spacing = { _ in 17 }; keep = 0.4; clumps = false
            case .orchard:
                spacing = { _ in 7.5 }; keep = 0.9; clumps = false; setting = .orchard
                model = { _ in feel == .mediterranean ? "olive" : "broadleaf-tree" }
            case .vineyard: continue
            case .scrub, .heath:
                spacing = { $0 < 80 ? 9 : 16 }; keep = a.kind == .heath ? 0.25 : 0.7; clumps = false
                model = { $0.unit() < 0.75 ? "bush" : "broadleaf-tree" }
                setting = .scrub
            default: continue
            }
            for ring in a.outers {
                // Only the part of it near the routes.
                let (rlo, rhi) = Geo2.bounds(ring)
                let lo = simd_max(rlo, corridor.lo), hi = simd_min(rhi, corridor.hi)
                guard lo.x < hi.x, lo.y < hi.y else { continue }
                let mid = (lo + hi) / 2
                let half = simd_length(hi - lo) / 2
                if route.distance(mid, within: reach + half + 1) > reach + half { continue }
                var y = (lo.y / cell).rounded(.down) * cell
                while y < hi.y {
                    var x = (lo.x / cell).rounded(.down) * cell
                    while x < hi.x {
                        defer { x += cell }
                        let c = P2(x + cell / 2, y + cell / 2)
                        let d = route.distance(c, within: reach + cell)
                        if d > reach + cell / 2 { continue }
                        // One kind to a cell of a wood, spaced for its crown.
                        let kind = model(&rng)
                        let kin = tree(kind, setting, feel: feel, &rng)
                        let s = clumps ? max(spacing(d), kin.apart) : spacing(d)
                        let n = max(1, Int((cell * cell / (s * s) * keep).rounded()))
                        let r = cell * 0.56
                        // A clump where the whole cell is in the wood, clear of the roads and buildings.
                        if clumps, d > r + roadGap + 2, a.contains(c), Geo2.edgeDistance(ring, c) > r * 0.6,
                           !blockers.blocked(c, margin: r) {
                            let t = kin.within(d - r)
                            out.append((d, .scatter(model: t.model, centre: c, radius: r, count: n, seed: Int(rng.next() >> 40), scale: t.scale)))
                            continue
                        }
                        // Otherwise a small clump in each quarter of the cell that has room for one, and one by one in the
                        // quarters that haven't.
                        var loose = 0
                        let q = cell / 2, rq = q * 0.56
                        let nq = max(1, Int((Double(n) / 4).rounded()))
                        var open: [P2] = []
                        for (i, j) in [(0, 0), (1, 0), (0, 1), (1, 1)] {
                            let cq = P2(x + q * (Double(i) + 0.5), y + q * (Double(j) + 0.5))
                            let dq = route.distance(cq, within: reach + q)
                            if clumps, nq >= 2, dq > rq + roadGap + 2, dq <= reach, a.contains(cq), Geo2.edgeDistance(ring, cq) > rq * 0.6,
                               !blockers.blocked(cq, margin: rq) {
                                let t = kin.within(dq - rq)
                                out.append((dq, .scatter(model: t.model, centre: cq, radius: rq, count: nq, seed: Int(rng.next() >> 40), scale: t.scale)))
                            } else {
                                loose += nq
                                open.append(P2(x + q * Double(i), y + q * Double(j)))
                            }
                        }
                        // One by one, each where it may stand.
                        for k in 0..<(clumps ? loose : n) {
                            let corner = clumps ? open[k % max(open.count, 1)] : P2(x, y)
                            let side = clumps ? q : cell
                            guard !clumps || !open.isEmpty else { break }
                            let p = corner + P2(rng.unit() * side, rng.unit() * side)
                            guard a.contains(p) else { continue }
                            plant(clumps ? kind : model(&rng), setting, p, route.distance(p, within: reach + 1))
                        }
                    }
                    y += cell
                }
            }
        }

        // Gardens: a town whose trees aren't mapped isn't bare. One tree to every other house, a few metres from its walls,
        // the nearest the road first and `gardens` of them at the most.
        var planted = 0
        for h in houses.sorted(by: { $0.distance < $1.distance }) where h.front == .house && planted < gardens {
            guard rng.unit() < 0.5 else { continue }
            for _ in 0..<4 {
                let a = rng.range(0...2 * .pi), r = simd_length(h.box.half) + rng.range(3...6.5)
                let p = h.centre + P2(cos(a), sin(a)) * r
                let before = out.count
                plant(feel == .mediterranean && rng.unit() < 0.4 ? "olive" : rng.unit() < 0.75 ? "broadleaf-tree" : "birch", .garden, p, route.distance(p, within: reach + 1))
                if out.count > before { planted += 1; break }
            }
        }

        // The nearest kept, within the budgets.
        out.sort { $0.d < $1.d }
        var kept: [Item] = []
        var copies = 0
        for (_, item) in out {
            if kept.count >= maxPlacements { break }
            if copies + item.copies > maxCopies { continue }
            copies += item.copies
            kept.append(item)
        }
        return kept
    }
}

/// Footprints bucketed for "is this point in or near a building?".
struct RingIndex: Sendable {
    let cell: Double
    private var rings: [[P2]] = []
    private var bounds: [(P2, P2)] = []
    private var buckets: [SIMD2<Int32>: [Int32]] = [:]

    init(_ rings: [[P2]], cell: Double = 40) {
        self.cell = cell
        for r in rings where r.count >= 3 {
            let k = Int32(self.rings.count)
            let b = Geo2.bounds(r)
            self.rings.append(r)
            bounds.append(b)
            for i in Int32((b.lo.x / cell).rounded(.down))...Int32((b.hi.x / cell).rounded(.down)) {
                for j in Int32((b.lo.y / cell).rounded(.down))...Int32((b.hi.y / cell).rounded(.down)) {
                    buckets[SIMD2(i, j), default: []].append(k)
                }
            }
        }
    }

    /// Whether `p` is inside a footprint or within `margin` of one.
    func near(_ p: P2, margin: Double) -> Bool {
        let r = Int32((margin / cell).rounded(.up))
        let ci = Int32((p.x / cell).rounded(.down)), cj = Int32((p.y / cell).rounded(.down))
        for i in (ci - r)...(ci + r) {
            for j in (cj - r)...(cj + r) {
                for k in buckets[SIMD2(i, j)] ?? [] {
                    let (lo, hi) = bounds[Int(k)]
                    if p.x < lo.x - margin || p.x > hi.x + margin || p.y < lo.y - margin || p.y > hi.y + margin { continue }
                    let ring = rings[Int(k)]
                    if Geo2.contains(ring, p) || Geo2.edgeDistance(ring, p) < margin { return true }
                }
            }
        }
        return false
    }
}

/// A small JSON tree that writes itself as props.json writes placements: one placement a line.
indirect enum JSONLike: Sendable, ExpressibleByDictionaryLiteral {
    case s(String)
    case n(Double)
    case b(Bool)
    case a([JSONLike])
    case o([(String, JSONLike)])

    init(dictionaryLiteral elements: (String, JSONLike)...) { self = .o(elements) }

    static func pt(_ p: P2) -> JSONLike { .a([.n((p.x * 10).rounded() / 10), .n((p.y * 10).rounded() / 10)]) }

    var text: String {
        switch self {
        case .s(let s):
            var out = "\""
            for u in s.unicodeScalars {
                switch u {
                case "\"": out += "\\\""
                case "\\": out += "\\\\"
                case "\n": out += "\\n"
                default:
                    if u.value < 0x20 { out += String(format: "\\u%04x", u.value) } else { out.unicodeScalars.append(u) }
                }
            }
            return out + "\""
        case .n(let d):
            if d == d.rounded(), abs(d) < 1e15 { return String(Int(d)) }
            return OBJText.n(d, 4)
        case .b(let b): return b ? "true" : "false"
        case .a(let a): return "[" + a.map(\.text).joined(separator: ", ") + "]"
        case .o(let o): return "{ " + o.map { "\"\($0.0)\": \($0.1.text)" }.joined(separator: ", ") + " }"
        }
    }
}
