import Foundation
import simd

/// The small buildings: a hut, a shed, a kiosk or a garage, under 40 m² or so. Low walls in boards or brick, a door towards
/// the road and a small window either side of it, under a low roof with eaves: pitched, or falling one way.
extension OSMBuildings {
    /// The biggest footprint drawn as a hut (m²), its eaves' height, how far its roof reaches past its walls and how thick it is.
    static let hutArea = 40.0, hutEaves = 2.3, hutOverhang = 0.3, hutRoof = 0.12

    /// Whether a building's drawn as a hut: small, of one storey, and nothing its tags say otherwise. `fill`: how much of its
    /// box its footprint covers.
    static func isHut(kind: String, tags: [String: String], landuse: OSMWorld.AreaKind?, area: Double, fill: Double, glass: Bool) -> Bool {
        guard area < hutArea, fill >= 0.5, !glass, tags["man_made"] == nil, tags["historic"] == nil else { return false }
        guard smallKinds.contains(kind) || kind == "yes" && landuse != .industrial && landuse != .commercial else { return false }
        if let h = metres(tags["height"]), h > 4.5 { return false }
        if let l = Double(tags["building:levels"] ?? ""), l > 1 { return false }
        return !["flat", "hipped", "pyramidal", "dome", "onion", "cone", "conical"].contains(tags["roof:shape"] ?? "")
    }

    /// Makes a shape a hut: its walls' height, material and colour, and its roof. Drawn from its own id, so it doesn't
    /// change the looks of a map's other buildings.
    static func makeHut(_ s: inout Shape, tags: [String: String], feel: Feel) {
        var rng = OSMRandom(seed: UInt64(bitPattern: s.id) ^ 0x4875_74)
        // A footprint drawn by hand with a corner off: a rectangle as big as it is.
        let fill = s.area / max(s.box.area, 1e-6)
        if fill < 0.78 { s.box.half *= fill.squareRoot() }
        s.ring = s.box.corners
        s.front = .shed
        let shape = tags["roof:shape"] ?? "", narrow = s.box.half.y
        let oneWay = rng.unit() < 0.3
        s.roof = ["skillion", "lean_to"].contains(shape) || shape.isEmpty && (oneWay || narrow < 0.9) ? .mono : .gabled
        s.rise = s.roof == .mono ? min(2 * narrow * 0.16, 0.7) : min(narrow * 0.42, 1.3)
        // Its height, where it's tagged, is its roof's.
        s.wall = metres(tags["height"]).map { max($0 - s.rise, 1.9) } ?? hutEaves
        if tags["building:material"] == nil {
            let boards = feel == .alpine || s.area < 20 || rng.unit() < 0.4
            s.wallMaterial = boards ? "osm-wall-boards" : feel == .temperate ? "osm-wall-brick" : "osm-wall-render"
            if tags["building:colour"] == nil, tags["colour"] == nil {
                let colours: [UInt32] = boards ? [0x7E5F42, 0x8C6C4C, 0x6A5140, 0x5F6B50]
                    : feel == .temperate ? [0xA65A46, 0x9A5444, 0xB06A52] : [0xEDE4D2, 0xE6D6B8, 0xD8C4A4]
                s.wallColour = OSMColour.rgb(colours.randomElement(using: &rng)!)
            }
        }
        // Felt on a roof that falls one way.
        if s.roof == .mono {
            s.roofMaterial = "osm-roof-flat"
            if tags["roof:colour"] == nil { s.roofColour = OSMColour.rgb(0x5C5E60) }
        }
    }

    /// How far its walls rise over the eaves at each corner under a roof that falls one way: the high side is the long one
    /// nearer the road.
    static func monoRise(_ s: Shape) -> [Double] {
        guard s.roof == .mono, s.ring.count == 4 else { return Array(repeating: 0, count: s.ring.count) }
        let first = (s.ring[0] + s.ring[1]) / 2, second = (s.ring[2] + s.ring[3]) / 2
        let road = s.street ?? first
        return simd_distance(first, road) <= simd_distance(second, road) ? [s.rise, s.rise, 0, 0] : [0, 0, s.rise, s.rise]
    }

    /// Triangles a hut's roof comes to.
    static func hutRoofTriangles(_ roof: Roof) -> Int { roof == .mono ? 12 : 20 }

    /// A hut's roof: one slab, or two meeting at a ridge, over its walls and past them all round. `top`: the eaves' height.
    static func drawHutRoof(_ s: Shape, _ pts: [P2], top: Double, into obj: inout OBJText) {
        guard pts.count == 4 else { return }
        var p: [SIMD3<Double>] = [], t: [Int] = []
        /// A quad facing `out`.
        func quad(_ q: [SIMD3<Double>], facing out: SIMD3<Double>) {
            let k = p.count, n = simd_cross(q[1] - q[0], q[2] - q[0])
            p += simd_dot(n, out) >= 0 ? q : q.reversed()
            t += [k, k + 1, k + 2, k, k + 2, k + 3]
        }
        /// A slab over four corners (in turn round it, the edge from the last to the first left open for a ridge).
        func slab(_ under: [SIMD3<Double>], open: Bool) {
            let over = under.map { $0 + SIMD3(0, hutRoof, 0) }, middle = under.reduce(.zero, +) / 4
            quad(over, facing: SIMD3(0, 1, 0))
            quad(under, facing: SIMD3(0, -1, 0))
            for i in 0..<(open ? 3 : 4) {
                let j = (i + 1) % 4
                quad([under[i], under[j], over[j], over[i]], facing: (under[i] + under[j]) / 2 - middle)
            }
        }
        let middle = pts.reduce(.zero, +) / 4
        let along = simd_normalize(pts[1] - pts[0]), across = simd_normalize(pts[2] - pts[1])
        let half = P2(simd_distance(pts[0], pts[1]), simd_distance(pts[1], pts[2])) / 2, reach = half + P2(hutOverhang, hutOverhang)
        func at(_ u: Double, _ v: Double, _ y: Double) -> SIMD3<Double> {
            let q = middle + along * u + across * v
            return SIMD3(q.x, y, q.y)
        }
        if s.roof == .mono {
            let r = monoRise(s), low = r[0], high = r[2]
            func y(_ v: Double) -> Double { top + low + (high - low) * (v + half.y) / (2 * half.y) }
            let a = y(-reach.y), b = y(reach.y)
            slab([at(-reach.x, -reach.y, a), at(reach.x, -reach.y, a), at(reach.x, reach.y, b), at(-reach.x, reach.y, b)], open: false)
        } else {
            let eaves = top - s.rise * hutOverhang / half.y, ridge = top + s.rise
            for side in [-1.0, 1] {
                slab([at(-reach.x, 0, ridge), at(-reach.x, side * reach.y, eaves), at(reach.x, side * reach.y, eaves), at(reach.x, 0, ridge)], open: true)
            }
        }
        obj.mesh(s.roofMaterial, positions: p, colours: Array(repeating: s.roofColour, count: p.count), uvs: [], triangles: t)
    }
}
