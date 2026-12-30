import Foundation
import simd
import BikarCore

/// What a road is made of. Looks only: every surface rolls the same, so a lap is the same lap whatever it's paved with.
/// The raw value is what the road mesh carries to the shader (`WorldShaders.road` draws each kind's pattern).
public enum RoadSurface: Int, Sendable {
    /// Most roads: tarmac with its centre line.
    case tarmac
    /// Back roads through the farms and the forest, a desert track, a crater floor: pale, unpainted, two wheel tracks.
    case gravel
    /// A village's heart: setts.
    case cobbles
    /// A low bridge's timber deck: planks across the road.
    case boardwalk
    /// The big bridges, the flyovers and the avalanche galleries.
    case concrete

    /// Whether the road has its painted centre line.
    var painted: Bool { self == .tarmac || self == .concrete }

    /// A surface by its name in a map's data (a network road's `surface`).
    init?(name: String) {
        switch name {
        case "tarmac": self = .tarmac
        case "gravel": self = .gravel
        case "cobbles": self = .cobbles
        case "boardwalk": self = .boardwalk
        case "concrete": self = .concrete
        default: return nil
        }
    }
}

/// Where a map's roads aren't tarmac, from its data: each network road's own `surface` (a bridge's deck is concrete
/// unless it says otherwise), and the cobbled squares of its villages (`square`), so it's the same from every route and
/// for every rider.
public struct RoadSurfaces: Sendable {
    private struct Track: Sendable {
        var pts: [SIMD2<Float>]
        var lo: SIMD2<Float>
        var hi: SIMD2<Float>
        var kind: RoadSurface
        /// A bridge's concrete deck (whether or not the map says so: it's what a bridge is made of), not planks or setts
        /// that run on over the land.
        var deck = false

        init(_ pts: [SIMD2<Float>], _ kind: RoadSurface, deck: Bool = false) {
            self.pts = pts
            self.kind = kind
            self.deck = deck
            var lo = pts.first ?? .zero, hi = lo
            for p in pts { lo = simd_min(lo, p); hi = simd_max(hi, p) }
            self.lo = lo
            self.hi = hi
        }
    }

    private let tracks: [Track]
    private let squares: [(centre: SIMD2<Float>, radius: Float)]
    /// How near a road's centre line must be to a track's to take its surface.
    private let reach: Float

    init(_ v: TerrainWorld) {
        var tracks: [Track] = []
        for r in v.roads {
            let pts = r.pts.map { SIMD2($0.x, $0.z) }
            guard pts.count >= 2 else { continue }
            if r.kind == "bridge" {
                // Its deck's surface stops short of an end where it leaves a junction (two or more other roads meet
                // there), so the road it leaves keeps its own.
                func meets(_ node: String) -> Bool { v.roads.filter { ($0.a != r.a || $0.b != r.b) && ($0.a == node || $0.b == node) }.count >= 2 }
                let deck = Self.trimmed(pts, start: meets(r.a) ? 14 * v.k : 0, end: meets(r.b) ? 14 * v.k : 0)
                tracks.append(Track(deck, r.surface == .tarmac ? .concrete : r.surface, deck: r.surface == .tarmac || r.surface == .concrete))
            } else if r.surface != .tarmac {
                // Its own surface stops a few dozen metres short of each junction, so the road it meets keeps its own
                // (but not where it just carries on under the same name and surface).
                func carriesOn(_ node: String) -> Bool {
                    v.roads.contains { $0.name == r.name && $0.surface == r.surface && ($0.a != r.a || $0.b != r.b) && ($0.a == node || $0.b == node) }
                }
                let trim = min(3, (pts.count - 2) / 2)
                tracks.append(Track(Array(pts[(carriesOn(r.a) ? 0 : trim)..<(pts.count - (carriesOn(r.b) ? 0 : trim))]), r.surface))
            }
        }
        self.tracks = tracks
        squares = v.villages.compactMap { village in village.square.map { (village.centre, $0) } }
        reach = 7 * v.k
    }

    /// A line less `start` metres at its start and `end` at its end; whole where that would leave under half of it.
    static func trimmed(_ pts: [SIMD2<Float>], start: Float, end: Float) -> [SIMD2<Float>] {
        let length = zip(pts, pts.dropFirst()).reduce(Float(0)) { $0 + simd_distance($1.0, $1.1) }
        guard start + end > 0, start + end < length / 2 else { return pts }
        func cut(_ line: [SIMD2<Float>], _ by: Float) -> [SIMD2<Float>] {
            var left = by
            for i in 0..<(line.count - 1) {
                let l = simd_distance(line[i], line[i + 1])
                if left < l { return [line[i] + (line[i + 1] - line[i]) * (left / l)] + line[(i + 1)...] }
                left -= l
            }
            return line
        }
        return Array(cut(Array(cut(pts, start).reversed()), end).reversed())
    }

    /// The surface at a point. `approach` says whether a bridge road there runs on level ground, with no deck to be made of
    /// anything (`WorldModel.onApproach`); it's only asked on a bridge.
    public func kind(at p: SIMD2<Float>, approach: () -> Bool = { false }) -> RoadSurface {
        var found: RoadSurface?
        let r2 = reach * reach
        for t in tracks {
            guard p.x >= t.lo.x - reach, p.x <= t.hi.x + reach, p.y >= t.lo.y - reach, p.y <= t.hi.y + reach else { continue }
            for j in 0..<(t.pts.count - 1) {
                let a = t.pts[j], ab = t.pts[j + 1] - a
                let u = min(max(simd_dot(p - a, ab) / max(simd_dot(ab, ab), 1e-6), 0), 1)
                if simd_distance_squared(p, a + ab * u) < r2 {
                    // A deck (or any made surface) wins over anything else that reaches it; a gravel track gives way
                    // to a village's square.
                    if t.deck, approach() { break }
                    if t.kind != .gravel { return t.kind }
                    found = .gravel
                    break
                }
            }
        }
        for s in squares where simd_distance_squared(p, s.centre) < s.radius * s.radius { return .cobbles }
        return found ?? .tarmac
    }
}

extension WorldModel {
    /// The surface of the road at a point of it. `height` is the road's own height there, which tells a flyover's
    /// deck from the road passing under it.
    public func roadSurface(at p: SIMD2<Float>, height: Float? = nil) -> RoadSurface {
        guard let land, let surfaces else { return .tarmac }
        // The tunnels keep their own dark floor.
        if land.inTunnel(p) { return .tarmac }
        for x in route.crossings where x.isBridge && simd_distance(p, x.point) < x.deckHalf {
            if (height ?? x.highHeight) > x.lowHeight + 2.5 { return .concrete }
        }
        return surfaces.kind(at: p) { onApproach(p) }
    }

    /// The road's colour (linear albedo) for a surface in a country; the shader draws the pattern over it. The ground
    /// under the road is painted the same, so a road still far off is already the right colour.
    public static func roadColor(_ kind: RoadSurface, _ b: Biome) -> SIMD3<Float> {
        switch kind {
        case .tarmac: return asphalt(b)
        case .gravel:
            switch b {
            case .desert: return Atmosphere.lin(0xC4A074)
            case .mars: return Atmosphere.lin(0x8E4E32)
            case .forest: return Atmosphere.lin(0xA69678)
            case .alpine, .snow: return Atmosphere.lin(0xA8A49A)
            case .coast: return Atmosphere.lin(0xCDBF9C)
            default: return Atmosphere.lin(0xC9BEA2)
            }
        case .cobbles:
            // The colours of the villages' squares' paving (Base's square-paving models, the grey one in the mountains),
            // so a road's setts run into its square with no step in colour.
            switch b {
            case .alpine, .snow: return Atmosphere.lin(0x9A9890)
            default: return Atmosphere.lin(0xCFC4AE)
            }
        case .boardwalk: return Atmosphere.lin(0x8C735A)
        case .concrete: return Atmosphere.lin(0x93918A)
        }
    }
}
