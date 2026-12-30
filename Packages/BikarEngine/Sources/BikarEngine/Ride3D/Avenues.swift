import Foundation
import simd
import BikarCore
import BikarModelKit
import BikarWorld

/// The rows of trees along a map's roads (AGENTS.md, "structures.json", `avenues`): the palms of a coast road, a harbour's
/// front and a desert town. Which, where and how far apart is the map's data; they're planted after everything else beside
/// the road, so one stands only where there's room for it, and drawn as the street's furniture is (`furnish`): in full near
/// the camera, in the far version beyond. They throw none of the chunk's dice, so nothing else moves for them.
extension RouteDressing {
    /// The avenue the road has at `s`, if any: the first of the map's that suits the place.
    static func avenue(_ w: WorldModel, _ road: Road, _ s: Double, in book: [StructureBook.Avenue]) -> StructureBook.Avenue? {
        guard !book.isEmpty, road.site == nil else { return nil }
        let f = road.frame(s), p = SIMD2(f.p.x, f.p.z)
        let village = w.village(at: p)?.village.place.rawValue
        let biome = w.dominant(w.biomeWeights(line: road.id, s: s))
        guard biome != .grid, biome != .mars else { return nil }
        return book.first { a in
            guard village.map({ a.villages.contains($0) }) ?? a.countries.contains(biome) else { return false }
            if let above = a.above, f.p.y > (w.waterLevel ?? 0) + Float(above) { return false }
            if let shore = a.shore, w.shoreDistance(p, limit: Float(shore) + 1) > Float(shore) { return false }
            return a.share >= 1 || Double(Noise.hash(Int32(road.id), Int32(s / 300), w.seed &+ 0xA7E) & 0xFFFF) / 65536 < a.share
        }
    }

    /// Whether the map plants an avenue at `s`, for what would stand its own trees there.
    static func hasAvenue(_ w: WorldModel, _ road: Road, _ s: Double) -> Bool {
        avenue(w, road, s, in: structures(w.design)?.avenues ?? []) != nil
    }

    /// Plants the avenues of the stretch from `a` to `b`.
    static func avenues(_ ch: inout Chunk, _ w: WorldModel, _ road: Road, _ a: Double, _ b: Double) {
        guard let book = structures(w.design)?.avenues, !book.isEmpty, road.site == nil else { return }
        let zones = RaceZones.of(w), junctions = RoadJunctions.of(w).marks(road.id), galleries = Galleries(w, road, a, b)
        // One place to try every metre, so avenues of different spacing meet cleanly.
        for metre in Int(a.rounded(.up))..<max(Int(b.rounded(.up)), Int(a.rounded(.up))) {
            guard b - a > 8, book.contains(where: { metre % max(Int($0.every), 1) == 0 }) else { continue }
            // A few metres off the stretch's ends: what the next stretch has built there isn't known here.
            let s = min(max(Double(metre), a + 3), b - 3)
            guard s > 1, s < road.line.length - 1,
                  let row = avenue(w, road, s, in: book), metre % max(Int(row.every), 1) == 0 else { continue }
            let f = road.frame(s)
            guard tube(w, road, s) == nil, span(w, road, s) == nil, galleries.side(s) == nil, clear(w, road, s, f.p, 8) else { continue }
            let sides: [Float] = switch row.sides {
            case .both: [-1, 1]
            case .alternate: [metre / max(Int(row.every), 1) % 2 == 0 ? 1 : -1]
            case .sea: shoreSide(w, SIMD2(f.p.x, f.p.z), f.r).map { [$0] } ?? [-1, 1]
            }
            for side in sides { avenueTree(&ch, w, road, s, f, side: side, row, zones, junctions) }
        }
    }

    private static func avenueTree(_ ch: inout Chunk, _ w: WorldModel, _ road: Road, _ s: Double, _ f: (p: SIMD3<Float>, d: SIMD2<Float>, r: SIMD2<Float>),
                                   side: Float, _ row: StructureBook.Avenue, _ zones: RaceZones, _ junctions: RoadJunctions.Marks) {
        let o = RouteMap.halfWidth + Float(row.out)
        let at = off(f, side, o), p = SIMD2(at.x, at.z)
        guard junctions.kerbside(side, s - 1.5, s + 1.5), clear(w, road, s, at, 1.2), offTarmac(w, at, 1.5), !w.inTunnel(p, within: 8), !w.onDeck(p, within: 6),
              !zones.blocks(road: road.id, s0: s - 0.6, s1: s + 0.6, side: side, inner: o - 0.6),
              !RoadsideScenes.blocks(w, p, margin: 1.5), !RoadsideTrees.onSetPiece(w, p) else { return }
        // On dry, fairly level ground near the road's height.
        let y = groundY(w, at)
        guard abs(y - f.p.y) < 3, y > (w.waterLevel ?? -100_000) + 0.8, w.lakes.isEmpty || w.lakes.signedDistance(p, band: 6) > 2 else { return }
        let roll = TreeForms.roll(p), turn = TreeForms.again(roll), size = TreeForms.again(turn)
        let ref = LandmarkModels.ref(row.model, library: MapPlacements.library(w.design) ?? "base")
        let scale = Float(row.scale.lowerBound + (row.scale.upperBound - row.scale.lowerBound) * Double(size))
        place(&ch, w, zones) {
            // It leans out from the road, one more than the next, and a little along it.
            let tilt = Float(row.lean) * .pi / 180 * (0.25 + 0.75 * TreeForms.again(size)), away = f.r * side + f.d * (0.8 * (roll - 0.5))
            let axis = simd_normalize(SIMD3(away.y, 0, -away.x))
            var t = simd_float4x4(simd_quatf(angle: tilt, axis: axis)) * .place(.zero, yaw: turn * 2 * .pi, scale: scale)
            t.columns.3 = SIMD4(at.x, y - 0.1 - 0.3 * sin(tilt), at.z, 1)
            furnish(&$0, TreeForms.pick(TreeForms.ofRef(ref), roll), t, phase: roll * 7)
            $0.note(.round(.country, "palm", SIMD3(at.x, y - 0.1, at.z), radius: 0.3, height: 9))
        }
    }
}
