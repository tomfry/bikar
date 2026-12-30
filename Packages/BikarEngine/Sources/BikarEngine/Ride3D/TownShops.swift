import Foundation
import simd
import BikarCore
import BikarModelKit

/// The trade and the people of a made-up town's street: awnings over its shops, tables, flowers and crates outside them, and
/// people out in twos on the pavement. What each shop has is its building kit's (`shopfront`'s `shops`), and the
/// models its `parts`. It keeps to where there's room, picks by where it stands, and is left out on Smooth.
enum TownShops {
    static func dress(_ ch: inout RouteDressing.Chunk, _ w: WorldModel, _ road: RouteDressing.Road, _ a: Double, _ b: Double, kit: CityLook,
                      ground: Landmarks.CityBuild.DrawnGround, zones: RaceZones) {
        guard RoadsideScenes.level != .smooth, let library = kit.library else { return }
        let period: Float? = simd_distance(road.line.xz[0], road.line.xz[road.line.count - 1]) < 25 ? Float(road.line.length) : nil
        // Along the pavement alone, and clear of blocks this stretch knows nothing of: another street's near a corner,
        // the next stretch's at either end. (Another street's block reaches 35 m from it.)
        let clear = CityFacades.Front.whole(ch.fronts) { f in
            guard let hit = w.index.nearest(f.middle, within: RouteMap.halfWidth + 9), hit.line == road.id, Double(hit.s) > a + 7, Double(hit.s) < b - 7 else { return false }
            return w.index.otherRoad(f.middle, within: 37, line: road.id, s: hit.s, period: period) == nil
        }
        for f in clear {
            // Its wall, a little back from what stands against it.
            let wall = f.middle + f.out * 0.04
            if let ref = kit.parts["shop.awning"], f.shop.awning.count == 2 {
                let reach = kit.n("shop.awning.reach", 1.2), wide = simd_distance(f.a, f.b) * 0.86, k = (f.head - f.ground) / 4.2
                let p = wall + f.out * (reach / 2)
                let tints = ["paint": kit.colour(f.shop.awning[0]), "accent": kit.colour(f.shop.awning[1])]
                RouteDressing.place(&ch, w, zones) {
                    $0.village.put(LandmarkModels.ref(ref, library: library), f.awning, tints: tints)
                    $0.note(.oblong(.street, "awning", SIMD3(p.x, f.ground + 2.05 * k, p.y), SIMD3(wide, 0.65 * k, reach - 0.08), yaw: f.yaw))
                }
            }
            guard let part = f.shop.outside, let ref = kit.parts[part].map({ LandmarkModels.ref($0, library: library) }),
                  let m = ModelLibrary.model(ref) else { continue }
            // By its window, whichever side of the door that is.
            let share: Float = f.shop.door > 0.6 ? 0.38 : f.shop.door < 0.4 ? 0.62 : 0.8
            let deep = m.bounds.hi.z - m.bounds.lo.z, p = f.b + (f.a - f.b) * share + f.out * (0.12 + deep / 2)
            guard let y = level(w, road, p, wall: f.ground, ground: ground) else { continue }
            RouteDressing.place(&ch, w, zones) {
                RouteDressing.putModel(&$0, ref, at: SIMD3(p.x, y, p.y), yaw: f.yaw, note: (.street, "shop"))
            }
        }
    }

    /// The paving's height at `p` by a shop whose foot is at `wall`: the pavement's, or the ground's behind it; nil where the
    /// shop's step is too high for anything to stand at its window.
    private static func level(_ w: WorldModel, _ road: RouteDressing.Road, _ p: SIMD2<Float>, wall: Float, ground: Landmarks.CityBuild.DrawnGround) -> Float? {
        guard let hit = w.index.nearest(p, within: 30), hit.line == road.id else { return nil }
        let y = hit.dist < RouteDressing.pavement.upperBound - 0.3 ? road.frame(Double(hit.s)).p.y + RouteDressing.pavementHeight : ground.at(p)
        return abs(y - wall) < 0.35 ? y : nil
    }

    /// People out on the pavement in twos: at a shop's window, or stopped to talk. They're the crowd's, drawn as it is.
    static func people(_ ch: inout RouteDressing.Chunk, _ w: WorldModel, _ road: RouteDressing.Road, _ a: Double, _ b: Double, kit: CityLook, zones: RaceZones) {
        let share = kit.n("town.people")
        guard share > 0, RoadsideScenes.level != .smooth else { return }
        let ease: [CrowdRig.Action] = [.watch, .pockets, .watch, .folded, .hips]
        let keep = KeepOut.of(w), weather = RouteDressing.crowdWeather(w, .city, height: road.line.point(max(a, 0)).y)
        for i in stride(from: Int((a / 9).rounded(.up)) * 9, to: Int(b.rounded(.up)), by: 9) where Double(i) > a + 2 && Double(i) < b - 2 {
            for side: Float in [-1, 1] {
                let h = RouteDressing.townHash(road, i, side > 0 ? 11 : 12), at = road.line.point(min(Double(i), road.line.length))
                let share = TownPlan.zone(w, SIMD2(at.x, at.z), in: kit.kit)?.people.map { Float($0) } ?? share
                guard Float(h & 0xFF) / 256 < share, let (f, _) = RouteDressing.inTown(w, road, Double(i)) else { continue }
                var rng = SeededRNG(seed: UInt64(h))
                let hw = RouteMap.halfWidth, talk = (h >> 8) % 3 == 0
                // Talking, face to face along the pavement; or side by side, on their way or at a window.
                let o = hw + (talk ? Float.random(in: 1.9...2.6, using: &rng) : Float.random(in: 2.6...3.3, using: &rng)), gap: Float = talk ? 0.46 : 0.34
                let front = ch.fronts.contains { simd_distance($0.middle, SIMD2(f.p.x, f.p.z) + f.r * side * (hw + 5)) < 4 }
                let along: Float = (h >> 10) & 1 == 0 ? 1 : -1
                var pair: [(p: SIMD3<Float>, to: SIMD2<Float>)] = []
                for k: Float in [-1, 1] {
                    let p: SIMD3<Float>, to: SIMD2<Float>
                    if talk || front {
                        p = RouteDressing.off(f, side, o + Float.random(in: -0.08...0.08, using: &rng), along: k * gap)
                        to = talk ? f.d * -k + f.r * side * 0.25 : f.r * side + f.d * (k * -0.2)
                    } else {
                        p = RouteDressing.off(f, side, o - 0.4 + k * gap, along: Float.random(in: -0.1...0.1, using: &rng))
                        to = f.d * along + f.r * (side * -0.12 * k)
                    }
                    pair.append((p + SIMD3(0, RouteDressing.pavementHeight, 0), to))
                }
                let bodies = pair.map { Footprint.round(.locals, "spectator", $0.p, radius: 0.3, height: 1.9) }
                guard zip(pair, bodies).allSatisfy({ q, me in
                    let at = SIMD2(q.p.x, q.p.z)
                    return RouteDressing.clear(w, road, Double(i), q.p, 0.35) && RouteDressing.offTarmac(w, q.p, 0.4) && !keep.blocks(KeepOut.body(me)) && ch.room(for: at, child: false)
                }), RouteDressing.roomFor(bodies, in: ch, w, zones) else { continue }
                for (q, me) in zip(pair, bodies) {
                    let to = SIMD3(q.to.x, 0, q.to.y)
                    guard RouteDressing.crowdPerson(&ch, q.p, toRoad: to, along: SIMD3(f.d.x, 0, f.d.y), rng: &rng, dog: false, child: false, weather: weather) != nil else { continue }
                    // (They aren't here for the race: nobody cheers a shop's window.)
                    let k = ch.people.count - 1
                    if ch.people[k].action != .umbrella { ch.people[k].action = ease[Int.random(in: 0..<ease.count, using: &rng)] }
                    ch.people[k].flag = nil
                    ch.people[k].face = 0
                    ch.stand(SIMD2(q.p.x, q.p.z))
                    ch.note(me)
                }
            }
        }
    }
}
