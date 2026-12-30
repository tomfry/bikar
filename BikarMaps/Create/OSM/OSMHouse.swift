import Foundation
import simd

/// How OpenStreetMap's buildings meet the ground, and what's on their walls: a floor clear of the hill behind, a stone
/// base down to the lowest ground, and on a house walls of brick, stone, render or boards with windows by the storey, a
/// front door towards the nearest road and a chimney (a block of flats, a shop or a works keeps the world's facade of
/// windows all over: `OSMBuildings.draw`).
extension OSMBuildings {
    /// How a building stands on its ground, in metres as the ride draws it (heights twice as tall as they are).
    struct Seat: Sendable, Equatable {
        /// How far its floor is over the ground at its middle (where its part stands).
        var raise = 0.0
        /// How far its base reaches under its floor: past the lowest ground along its walls.
        var skirt = 0.8
        /// How much of that shows, at the most.
        var shows = 0.0
    }

    /// The ground may stand this far over a floor, against the back of a house cut into its hill: under its windows' sills.
    static let cutIn = 0.8
    /// A floor's never raised more than this over the ground at the building's middle; and a building over more relief than
    /// `steepest` isn't drawn (a footprint across a cliff: a cable car's pylon, a mapping slip).
    static let highestRaise = 6.0, steepest = 14.0

    /// A building's seat on the ground along its walls (every 3 m of them); nil where it's too steep to stand one. By a
    /// route the ride banks the ground to its road, which isn't known here: the base goes down 2 m further.
    static func seat(_ ring: [P2], centre: P2, distance: Double, ground: (P2) -> Double?) -> Seat? {
        guard let hc = ground(centre) else { return Seat() }
        var low = hc, high = hc
        for p in Geo2.densify(ring + ring.prefix(1), step: 3) {
            guard let h = ground(p) else { continue }
            low = min(low, h)
            high = max(high, h)
        }
        guard 2 * (high - low) <= steepest else { return nil }
        var s = Seat()
        s.raise = min(max(2 * (high - hc) - cutIn, 0), highestRaise)
        s.shows = s.raise + 2 * (hc - low)
        s.skirt = s.shows + (distance < 40 ? 3 : 1)
        return s
    }

    /// What's on a building's walls.
    enum Front: Sendable {
        /// The world's facade, windows all over.
        case facade
        /// A house: windows by the storey, a door and a chimney.
        case house
        /// A shed, a garage or a barn: a door.
        case shed
    }

    static func front(kind: String, landuse: OSMWorld.AreaKind?, area: Double, wall: Double, glass: Bool) -> Front {
        if glass || wall >= 9.5 || landuse == .industrial || landuse == .commercial { return .facade }
        if farmKinds.contains(kind) { return .shed }
        if smallKinds.contains(kind) || area < 25 { return .shed }
        guard area < 260, houseKinds.contains(kind) || kind == "yes" else { return .facade }
        return .house
    }

    /// A house's walls' material, by its tags or its colour: brick where it's red, render where it's pale, boards on a
    /// timber building, and stone.
    static func wallMaterial(_ c: SIMD3<Double>, tags: [String: String], kind: String, feel: Feel) -> String {
        switch tags["building:material"] ?? "" {
        case "brick": return "osm-wall-brick"
        case "stone", "sandstone", "limestone", "granite": return "osm-wall-stone"
        case "wood", "timber_framing": return "osm-wall-boards"
        case "plaster", "render", "stucco", "concrete": return "osm-wall-render"
        default: break
        }
        if farmKinds.contains(kind) { return "osm-wall-boards" }
        if feel == .mediterranean || feel == .alpine { return "osm-wall-render" }
        if c.x - c.z > 0.22, c.x - c.y > 0.16 { return "osm-wall-brick" }
        return (c.x + c.y + c.z) / 3 > 0.83 ? "osm-wall-render" : "osm-wall-stone"
    }

    /// A hole in a wall: on which wall, how far along it its middle is, its sill over the floor, and its size.
    struct Opening: Sendable {
        var wall: Int
        var along: Double
        var sill: Double
        var size: P2
        var door = false
    }

    /// A house's or a shed's openings. `street`: the nearest point of the nearest road, which its door faces.
    static func openings(_ s: Shape) -> [Opening] {
        guard s.front != .facade else { return [] }
        let n = s.ring.count
        func edge(_ i: Int) -> (a: P2, b: P2, length: Double) {
            let a = s.ring[i], b = s.ring[(i + 1) % n]
            return (a, b, simd_distance(a, b))
        }
        // The door's wall: one that looks towards the road, a long one before a short.
        let to = s.street.map { simd_normalize($0 - s.centre + P2(1e-6, 0)) } ?? P2(0, 1)
        let longest = (0..<n).map { edge($0).length }.max() ?? 1
        let front = (0..<n).filter { edge($0).length > 1.8 }.max { i, j in
            func worth(_ k: Int) -> Double {
                let e = edge(k), d = (e.b - e.a) / e.length
                return simd_dot(P2(-d.y, d.x), to) + (e.length > 0.8 * longest ? 0.45 : 0)
            }
            return worth(i) < worth(j)
        }
        var out: [Opening] = []
        if s.front == .shed {
            if let f = front {
                let wide = min(edge(f).length * 0.6, s.area > 60 ? 3.4 : 1.1)
                out.append(Opening(wall: f, along: edge(f).length / 2, sill: 0, size: P2(wide, min(s.area > 60 ? 3.2 : 2, s.wall * 0.85)), door: true))
                // A hut's window in the walls either side.
                if s.hut {
                    for i in [(f + 1) % n, (f + n - 1) % n] where edge(i).length > 1.6 {
                        out.append(Opening(wall: i, along: edge(i).length / 2, sill: 1.05, size: P2(min(0.9, edge(i).length * 0.4), 0.8)))
                    }
                }
            }
            return out
        }
        let storeys = max(1, Int((s.wall / 2.8).rounded()))
        let storey = s.wall / Double(storeys)
        let tall = min(1.2, storey - 1.4)
        for i in 0..<n {
            let length = edge(i).length
            // A house's short ends are blind (a gable's odd ones), unless they're long enough to be a front.
            if s.roof == .gabled, i % 2 == 1, length < 7, i != front { continue }
            guard length > 2.4 else { continue }
            let bays = max(1, Int((length - 0.6) / 3.2))
            let door = i == front ? bays / 2 : -1
            for level in 0..<storeys {
                for k in 0..<bays {
                    let along = length * (Double(k) + 0.5) / Double(bays)
                    if level == 0, k == door {
                        out.append(Opening(wall: i, along: along, sill: 0, size: P2(0.95, 2.05), door: true))
                    } else if tall > 0.5 {
                        out.append(Opening(wall: i, along: along, sill: Double(level) * storey + 0.95, size: P2(1, tall)))
                    }
                }
            }
        }
        return out
    }

    /// A door's colours.
    static let doors: [UInt32] = [0x2E4A3C, 0x5A2A26, 0x26364E, 0x6A4A32, 0x3A3C40, 0xE4E0D4, 0x7A8A86]

    /// Draws a building's openings, a few centimetres proud of its walls: its windows each a cell of the world's facade
    /// (16 × 16 of them in the picture), its door a panel. `pts`: its footprint in the part's own frame.
    static func drawOpenings(_ s: Shape, _ pts: [P2], floor: Double, into obj: inout OBJText) {
        let holes = openings(s)
        guard !holes.isEmpty else { return }
        var windows = (p: [SIMD3<Double>](), uv: [SIMD2<Double>](), t: [Int]())
        var door = windows
        var rng = OSMRandom(seed: UInt64(bitPattern: s.id))
        for h in holes {
            let a = pts[h.wall], b = pts[(h.wall + 1) % pts.count]
            let d = simd_normalize(b - a), out = P2(-d.y, d.x) * 0.03
            let l = a + d * (h.along - h.size.x / 2) + out, r = a + d * (h.along + h.size.x / 2) + out
            let y0 = floor + h.sill, y1 = y0 + h.size.y
            let corners = [SIMD3(l.x, y0, l.y), SIMD3(r.x, y0, r.y), SIMD3(r.x, y1, r.y), SIMD3(l.x, y1, l.y)]
            func quad(_ m: inout (p: [SIMD3<Double>], uv: [SIMD2<Double>], t: [Int])) {
                let k = m.p.count
                m.p += corners
                m.t += [k, k + 1, k + 2, k, k + 2, k + 3]
            }
            if h.door {
                quad(&door)
            } else {
                // One window of the facade, frame and all (its picture's v runs down).
                let u = Double(rng.next() % 16), v = Double(rng.next() % 16)
                let u0 = (u + 0.11) / 16, u1 = (u + 0.89) / 16, v0 = (v + 0.89) / 16, v1 = (v + 0.14) / 16
                quad(&windows)
                windows.uv += [SIMD2(u0, v0), SIMD2(u1, v0), SIMD2(u1, v1), SIMD2(u0, v1)]
            }
        }
        obj.mesh("windows", positions: windows.p, colours: [], uvs: windows.uv, triangles: windows.t)
        let paint = OSMColour.rgb(doors[Int(rng.next() % UInt64(doors.count))])
        obj.mesh("osm-door", positions: door.p, colours: Array(repeating: paint, count: door.p.count), uvs: [], triangles: door.t)
    }

    /// Whether a house has a chimney: one under a pitched roof, not a bungalow's outbuilding.
    static func hasChimney(_ s: Shape) -> Bool { s.front == .house && s.roof != .flat && (s.ring.count == 4 || s.roof == .winged) && s.area > 45 }

    /// Its chimney: a stack astride the ridge near one end, out of the roof by 0.9 m.
    static func drawChimney(_ s: Shape, _ pts: [P2], top: Double, into obj: inout OBJText) {
        let pts = s.wings.first?.corners(about: s.centre) ?? pts
        guard hasChimney(s), pts.count == 4 else { return }
        let middle = (pts[0] + pts[1] + pts[2] + pts[3]) / 4
        let long = pts[1] - pts[0], half = simd_length(long) / 2, d = long / max(2 * half, 1e-6), across = P2(-d.y, d.x)
        // Under a gable's ridge near its end; on a hip, where its ridge ends; on a point, beside it.
        let inset = simd_distance(pts[1], pts[2]) / 2
        let at = middle + d * (s.roof == .gabled || s.roof == .winged ? half - 0.7 : max(half - inset, 0.4))
        let y0 = top + s.rise * 0.45, y1 = top + s.rise + 0.9
        let c = [at - d * 0.45 - across * 0.3, at + d * 0.45 - across * 0.3, at + d * 0.45 + across * 0.3, at - d * 0.45 + across * 0.3]
        var p: [SIMD3<Double>] = [], t: [Int] = []
        for i in 0..<4 {
            let a = c[i], b = c[(i + 1) % 4], k = p.count
            p += [SIMD3(a.x, y0, a.y), SIMD3(b.x, y0, b.y), SIMD3(b.x, y1, b.y), SIMD3(a.x, y1, a.y)]
            // (These corners run the other way round from a footprint's, so each face is turned to look out.)
            t += [k, k + 2, k + 1, k, k + 3, k + 2]
        }
        let k = p.count
        p += c.map { SIMD3($0.x, y1, $0.y) }
        t += [k, k + 2, k + 1, k, k + 3, k + 2]
        let brick = s.wallMaterial == "osm-wall-brick" ? s.wallColour * 0.92 : OSMColour.rgb(0x8C4A38)
        obj.mesh("osm-wall-brick", positions: p, colours: Array(repeating: brick, count: p.count), uvs: [], triangles: t)
    }

    /// The stone base under a building's floor, down to `foot`.
    static func drawBase(_ s: Shape, _ pts: [P2], from foot: Double, to floor: Double, into obj: inout OBJText) {
        var p: [SIMD3<Double>] = [], t: [Int] = []
        for i in pts.indices {
            let a = pts[i], b = pts[(i + 1) % pts.count], k = p.count
            guard simd_distance(a, b) > 0.05 else { continue }
            p += [SIMD3(a.x, foot, a.y), SIMD3(b.x, foot, b.y), SIMD3(b.x, floor, b.y), SIMD3(a.x, floor, a.y)]
            t += [k, k + 1, k + 2, k, k + 2, k + 3]
        }
        obj.mesh("osm-wall-stone", positions: p, colours: Array(repeating: baseColour(s), count: p.count), uvs: [], triangles: t)
    }

    /// Whether its door may stand well over the ground outside it: its floor's raised or its hill falls away.
    static func hasLanding(_ s: Shape) -> Bool { s.front != .facade && s.shows > 0.6 }

    /// A stone landing in front of a door over a slope, down to the base's foot, so the door never hangs in the wall.
    static func drawLanding(_ s: Shape, _ pts: [P2], from foot: Double, to floor: Double, into obj: inout OBJText) {
        guard hasLanding(s), let door = openings(s).first(where: \.door) else { return }
        let a = pts[door.wall], b = pts[(door.wall + 1) % pts.count]
        let d = simd_normalize(b - a), out = P2(-d.y, d.x) * 1.2, half = d * (door.size.x / 2 + 0.3), middle = a + d * door.along
        let l = middle - half, r = middle + half
        // Round its three open sides, the way the walls run, and its top.
        let c = [l, l + out, r + out, r]
        var p: [SIMD3<Double>] = [], t: [Int] = []
        for i in 0..<3 {
            let k = p.count
            p += [SIMD3(c[i].x, foot, c[i].y), SIMD3(c[i + 1].x, foot, c[i + 1].y), SIMD3(c[i + 1].x, floor, c[i + 1].y), SIMD3(c[i].x, floor, c[i].y)]
            t += [k, k + 1, k + 2, k, k + 2, k + 3]
        }
        let k = p.count
        p += c.map { SIMD3($0.x, floor, $0.y) }
        t += [k, k + 1, k + 2, k, k + 2, k + 3]
        obj.mesh("osm-wall-stone", positions: p, colours: Array(repeating: baseColour(s), count: p.count), uvs: [], triangles: t)
    }

    /// Its base's stone: its walls', a little darker, or a grey.
    static func baseColour(_ s: Shape) -> SIMD3<Double> { s.wallMaterial == "osm-wall-stone" ? s.wallColour * 0.8 : OSMColour.rgb(0x9C9484) }

    /// Triangles its base, openings, landing and chimney come to.
    static func dressing(_ s: Shape) -> Int {
        s.ring.count * 2 + openings(s).count * 2 + (hasLanding(s) && openings(s).contains(where: \.door) ? 8 : 0) + (hasChimney(s) ? 10 : 0)
    }

    /// The walls' materials, for materials.json: each a building material of the world's, in the walls' own colours.
    static let wallMaterials: [(name: String, build: String, seed: Float)] = [
        ("osm-wall-brick", "brick", 0.29), ("osm-wall-stone", "rubble", 0.44), ("osm-wall-render", "render", 0.12), ("osm-wall-boards", "weatherboard", 0.71),
    ]
}
