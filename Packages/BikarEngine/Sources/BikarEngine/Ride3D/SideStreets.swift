import Foundation
import simd
import BikarCore
import BikarModelKit

/// Cars and cabs parked along a real city's side streets. The road you ride is closed for the race and stays empty; the
/// streets off it aren't, and an empty street is the first thing that says nobody lives here. They stand along one kerb of
/// each street within sight of the course, behind the barriers and clear of every junction, building and piece of street
/// furniture, where the city's kit has a car or a cab to park (`traffic`: `car`, in the paints of the palette
/// `traffic.car`, and `cab`); its numbers say how thickly (`parked.*`).
///
/// Drawn near the camera only, in full where the course passes close by and the lighter version behind, `parked.most` to a
/// 175 m square (half that with little memory). About 700 on London's longest course: 200,000 triangles, 25 MB.
extension Landmarks {
    enum SideStreets {
        /// One parked vehicle: which of the kit's `traffic`, its colour, where it stands and how it's pitched to its street.
        struct Parked: Sendable {
            var kind: String
            var paint: Int
            var at: SIMD3<Float>
            /// The way it faces.
            var facing: SIMD3<Float>
            var roadDist: Float
            var footprint: Footprint
        }

        static func build(_ w: WorldModel, _ site: Site, _ city: CityWorld, keep: Float, _ add: (Kit, Kit, SIMD2<Float>) -> Void) {
            let look = site.look
            guard let library = look.library else { return }
            let paints = look.palette("traffic.car").compactMap(\.first).map { look.colour($0) }
            var cells: [SIMD2<Int32>: Kit] = [:]
            let list = parked(w, site, city, keep: keep)
            for p in list {
                guard let ref = look.kit.traffic[p.kind].map({ LandmarkModels.ref($0, library: library) }) else { continue }
                let full = p.roadDist < 24 && !MapMemory.tight
                guard let model = (full ? nil : ModelLibrary.model(ref, exactly: .far)) ?? ModelLibrary.model(ref, exactly: .near) else { continue }
                // Its own axes: forward −z, up with the street's slope.
                let x = simd_normalize(simd_cross(p.facing, SIMD3(0, 1, 0))), y = simd_cross(x, p.facing)
                let t = simd_float4x4(columns: (SIMD4(x, 0), SIMD4(y, 0), SIMD4(-p.facing, 0), SIMD4(p.at, 1)))
                var sink = ModelLibrary.Sink()
                model.add(to: &sink, t, tints: paints.isEmpty ? [:] : ["paint": paints[p.paint % paints.count]])
                var kit = Kit()
                kit.props = sink.props
                kit.textured = LandmarkModels.projected(sink)
                // Nothing of a parked car is lit: its lamps and glass in their colours.
                for var m in [sink.windows, sink.glow] {
                    m.uvs = Array(repeating: .zero, count: m.positions.count)
                    kit.props.append(m)
                }
                kit.foldTextured()
                cells[key(p.at), default: Kit()].append(kit, matrix_identity_float4x4)
            }
            for (k, kit) in cells { add(kit, Kit(), (SIMD2(Float(k.x), Float(k.y)) + SIMD2(repeating: 0.5)) * Built.fineSize) }
            if LaunchFlags.perf { print("[city] \(list.count) parked in the side streets") }
        }

        private static func key(_ p: SIMD3<Float>) -> SIMD2<Int32> {
            SIMD2(Int32((p.x / Built.fineSize).rounded(.down)), Int32((p.z / Built.fineSize).rounded(.down)))
        }

        /// Where they stand: worked out from the streets alone, so every phone parks the same ones.
        static func parked(_ w: WorldModel, _ site: Site, _ city: CityWorld, keep: Float = 1) -> [Parked] {
            let look = site.look
            let kinds = ["car", "cab"].filter { look.kit.traffic[$0] != nil }
            let slot = look.n("parked.slot", 6.5), share = look.n("parked.share", 0) * min(max(keep, 0), 1)
            guard !kinds.isEmpty, slot > 3, share > 0 else { return [] }
            let reach = look.n("parked.reach", 60), hw = RouteMap.halfWidth
            let most = max(Int(look.n("parked.most", 8)) / (MapMemory.tight ? 2 : 1), 1)
            let taken = StreetDetail.occupancy(w, site, city), drawn = CityBuild.DrawnGround(w)
            var out: [Parked] = []
            var counts: [SIMD2<Int32>: Int] = [:]
            // (A street mapped twice, or two that run into each other, share their bays.)
            var parked = StreetDetail.Occupancy()
            for st in city.nearStreets where st.line.count >= 2 && st.halfWidth >= look.n("parked.street", 3.5) {
                let seed = CityBuild.hash(st.line[0] + st.line[st.line.count - 1])
                // One side of the street has the bays.
                let side: Float = seed % 2 == 0 ? 1 : -1
                for i in 0..<(st.line.count - 1) {
                    let a = st.line[i], b = st.line[i + 1]
                    let l = simd_distance(a, b)
                    guard l > slot, w.index.nearest((a + b) / 2, within: reach + l / 2) != nil else { continue }
                    let d = (b - a) / l, across = SIMD2(-d.y, d.x) * side
                    for n in 0..<Int(l / slot) {
                        let c = a + d * ((Float(n) + 0.5) * slot), p = c + across * (st.halfWidth - 1.1)
                        let h = CityBuild.hash(p * 3)
                        guard Float(h % 1000) / 1000 < share, let hit = w.index.nearest(p, within: reach), hit.dist > hw + 12 else { continue }
                        let k = key(SIMD3(p.x, 0, p.y))
                        guard counts[k, default: 0] < most else { continue }
                        let kind = kinds.count > 1 && (h >> 10) % 9 == 0 ? "cab" : kinds[0]
                        // Facing the way its side of the street drives (on the left).
                        let along = d * -side
                        let y0 = drawn.at(p - along * 1.4), y1 = drawn.at(p + along * 1.4)
                        let at = SIMD3(p.x, (y0 + y1) / 2 + 0.07, p.y), size = SIMD3<Float>(1.9, 1.9, 4.7)
                        let f = Footprint.oblong(.kerbside, kind, at, size, yaw: yawFacing(along))
                        guard room(f, c, d, site, city, taken), !parked.blocks(f) else { continue }
                        parked.add(f)
                        counts[k, default: 0] += 1
                        out.append(Parked(kind: kind, paint: Int(h >> 14), at: at, facing: simd_normalize(SIMD3(along.x * 2.8, y1 - y0, along.y * 2.8)),
                                          roadDist: hit.dist, footprint: f))
                    }
                }
            }
            return out
        }

        /// Whether something parked with footprint `f`, beside the middle `c` of a street running along `d`, stands on that
        /// street and nothing else: no junction or other carriageway, no building, landmark, water or park, and none of the
        /// street's furniture.
        private static func room(_ f: Footprint, _ c: SIMD2<Float>, _ d: SIMD2<Float>, _ site: Site, _ city: CityWorld,
                                 _ taken: StreetDetail.Occupancy) -> Bool {
            let own = simd_distance(f.centre, c)
            for s in city.streets.segments(near: f.centre, within: 16) {
                let same = abs(simd_dot(s.dir, d)) > 0.94
                // A street that crosses or meets this one: clear of its mouth. One alongside: not in its lanes.
                if !same, s.dist < s.halfWidth + 6 { return false }
                if same, abs(s.dist - own) > 0.6, s.dist < s.halfWidth + 0.5 { return false }
            }
            for p in f.corners + [f.centre] {
                if city.buildingsIndex.contains(p) || city.inRiver(p) || city.inParkland(p) || city.inLandmark(p, margin: 1) { return false }
                if !city.lakes.isEmpty, city.lakes.contains(p) { return false }
                if site.placed.contains(where: { pl in pl.rects.contains { $0.contains(p, margin: 1) } }) { return false }
            }
            return !taken.blocks(f)
        }
    }
}
