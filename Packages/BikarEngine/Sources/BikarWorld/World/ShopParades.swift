import Foundation
import BikarCore
import simd

/// London's shop parades. Along the Victorian high streets the houses stand back behind what were their front gardens,
/// and the shops are single-storey extensions built out over those gardens to the back of the pavement: a flat roof
/// behind a parapet, a deep fascia with the shop's name, big windows, sometimes an awning, and the old terrace rising
/// behind with its upper floors (Queenstown Road, Clapham Common South Side, Lavender Hill). The map has the houses
/// but not the extensions, so a shop that the data puts on the wall of a house set well back from the road would hang
/// its sign over an empty forecourt.
///
/// From the data the city already has: wherever shops stand on the street wall of a terrace (a style its kit marks
/// `parades`, as tall as its `parade.terrace` heights, unnamed, not in a park) with room in front of it, the wall's run of
/// shops is built out towards the road to the back of the pavement (never onto the carriageway, a side street or
/// another building), one unit to a shop and plain fronts to fill the run; each shop's front moves forward onto its
/// unit. What a parade is like here (its styles and measures) is the city's kit's (`city-kit.json`, `Kit`): a city
/// whose kit doesn't ask for parades has none.
/// The units are buildings like any other (`kind` 3), so the trees, the street furniture and the roadside keep
/// out of them; `CityBuild` draws them and `StreetDetail` hangs the shop fronts on them.
extension CityWorld {
    enum ShopParades {
        /// How this city's parades are built, from its kit (`CityKit.paradeNumbers`). Nil where the kit marks no style
        /// `parades` (or there's no kit): no parades.
        struct Kit: Sendable {
            /// The city data's building styles whose terraces get parades.
            var styles: Set<Int>
            /// The terraces' heights that get one (two to four storeys, on London's high streets).
            var terrace: ClosedRange<Float>
            /// A unit's height: shop front, fascia and cornice, and a parapet hiding the flat roof.
            var height: Float
            /// From the back of the pavement to the ridden road's edge.
            var pavement: Float
            /// How far a unit comes forward, at least and at most.
            var depth: ClosedRange<Float>
            /// A plain unit's width, where the data has no shop.
            var unit: Float
            /// The widest gap between shops that one run of units spans.
            var join: Float
            /// How far a run carries on past its first and last shops.
            var run: Float

            init?(_ kit: CityKit?) {
                guard let kit else { return nil }
                let styles = Set(kit.styles.indices.filter { kit.styles[$0].parades })
                let n = kit.numbers
                guard !styles.isEmpty, let low = n["parade.terrace.low"], let high = n["parade.terrace.high"], let height = n["parade.height"],
                      let pavement = n["parade.pavement"], let shallow = n["parade.depth.min"], let deep = n["parade.depth.max"],
                      let unit = n["parade.unit"], let join = n["parade.join"], let run = n["parade.run"],
                      low <= high, shallow <= deep, unit > 0 else { return nil }
                self.styles = styles
                terrace = low...high
                self.height = height
                self.pavement = pavement
                depth = shallow...deep
                self.unit = unit
                self.join = join
                self.run = run
            }
        }

        struct Result {
            var buildings: [Building] = []
            var shops: [CityDetail.World.Shop]
            var units = 0
        }

        /// The extensions for the shops in `shops` that stand on a set-back terrace beside this course's roads, and the
        /// shops again with those fronts moved onto them (and plain fronts added for the units without a name).
        static func build(kit: Kit, buildings: [Building], index: PolygonIndex, shops: [CityDetail.World.Shop], map: RouteMap,
                          streets: StreetIndex, greens: PolygonIndex, landmarks: PolygonIndex) -> Result {
            var out = Result(shops: shops)
            guard !shops.isEmpty, !buildings.isEmpty else { return out }
            let road = RoadIndex(route: map, margin: 60)
            let hw = RouteMap.halfWidth

            // The shops by the wall they're on: (building, edge).
            struct Wall: Hashable { var b: Int; var e: Int }
            var walls: [Wall: [Int]] = [:]
            for (si, shop) in shops.enumerated() {
                let c = shop.at, n = shop.out
                guard road.nearest(c, within: 40) != nil, !greens.contains(c) else { continue }
                guard let bi = index.first(containing: c - n * 0.7), !index.contains(c + n * 0.9) else { continue }
                let b = buildings[bi]
                // A terrace of houses (the shops are in what were their front rooms): not a named building (a pub, a
                // station, a hotel, a garage), not a shop shed, not a mansion block or a West End store.
                guard b.kind <= 1, b.name == nil, b.minHeight < 0.5, kit.styles.contains(b.style), kit.terrace.contains(b.height) else { continue }
                let ring = b.ring
                var best: (d: Float, e: Int)?
                for k in ring.indices {
                    let a = ring[k], q = ring[(k + 1) % ring.count]
                    let l = simd_distance(a, q)
                    guard l > 2.2 else { continue }
                    let u = (q - a) / l
                    guard abs(simd_dot(u, n)) < 0.25 else { continue }
                    let t = min(max(simd_dot(c - a, u), 0), l)
                    let d = simd_distance(a + u * t, c)
                    if d < 0.8, best == nil || d < best!.d { best = (d, k) }
                }
                guard let best else { continue }
                walls[Wall(b: bi, e: best.e), default: []].append(si)
            }

            var moved = shops
            var extra: [CityDetail.World.Shop] = []
            var built: [GroundPolygon] = []
            for (wall, list) in walls.sorted(by: { ($0.key.b, $0.key.e) < ($1.key.b, $1.key.e) }) {
                // A pub on its own isn't a parade.
                guard list.contains(where: { shops[$0].kind != 1 }) else { continue }
                let ring = buildings[wall.b].ring
                let a = ring[wall.e], q = ring[(wall.e + 1) % ring.count]
                let L = simd_distance(a, q)
                let u = (q - a) / L
                var n = SIMD2(u.y, -u.x)
                if simd_dot(n, shops[list[0]].out) < 0 { n = -n }
                // The shops along the wall, and the run they make: a unit's width either side of them, to the wall's
                // ends where that's nearly there.
                let spans = list.map { si -> (lo: Float, hi: Float, si: Int) in
                    let s = simd_dot(shops[si].at - a, u), w = shops[si].width
                    return (max(s - w / 2, 0), min(s + w / 2, L), si)
                }.sorted { $0.lo < $1.lo }
                var lo = max(spans[0].lo - kit.run, 0), hi = min(spans[spans.count - 1].hi + kit.run, L)
                if lo < 3.5 { lo = 0 }
                if L - hi < 3.5 { hi = L }
                // Each shop's unit reaches halfway to its neighbour, or the run's end, across a gap no wider than the
                // kit's `join`; a wider gap is filled with units of about its `unit` that the data has no shop for.
                var units: [(lo: Float, hi: Float, si: Int?)] = []
                func fill(_ from: Float, _ to: Float) {
                    let gap = to - from
                    guard gap > 0.05 else { return }
                    let k = max(1, Int((gap / kit.unit).rounded()))
                    for i in 0..<k { units.append((from + gap * Float(i) / Float(k), from + gap * Float(i + 1) / Float(k), nil)) }
                }
                var cursor = lo
                for (k, sp) in spans.enumerated() {
                    var s0 = max(sp.lo, cursor)
                    if s0 - cursor > kit.join { fill(cursor, s0) } else { s0 = cursor }
                    let next = k + 1 < spans.count ? spans[k + 1].lo : hi
                    var s1 = min(max(sp.hi, s0 + 1.8), hi)
                    if next - s1 <= kit.join { s1 = k + 1 < spans.count ? max((s1 + next) / 2, s1) : hi }
                    guard s1 - s0 > 1.5 else { continue }
                    units.append((s0, s1, sp.si))
                    cursor = s1
                }
                if hi - cursor > 0.05 { fill(cursor, hi) }

                // How far each unit can come forward: to the back of the pavement, short of any side street (and its
                // pavement), other building, landmark or park, sampled across its front. A house further from the road
                // than the deepest extension isn't on a parade (nothing would reach the pavement): none.
                func allowed(_ s: Float) -> Float {
                    let p0 = a + u * s
                    var t: Float = 0.6
                    while t <= kit.depth.upperBound + 0.01 {
                        let p = p0 + n * t
                        if let r = road.nearest(p, within: hw + kit.pavement + 1), r.dist < hw + kit.pavement { return t - 0.4 }
                        if let st = streets.nearest(p, within: 14), st.dist < st.halfWidth + 2.2 { return t - 0.4 }
                        if let other = index.first(containing: p), other != wall.b { return t - 0.4 }
                        if landmarks.first(containing: p) != nil || greens.contains(p) { return t - 0.4 }
                        if built.contains(where: { $0.contains(p) }) { return t - 0.4 }
                        t += 0.4
                    }
                    return 0
                }
                var depths = units.map { un -> Float in
                    let w = un.hi - un.lo
                    return [un.lo + min(0.3, w / 4), (un.lo + un.hi) / 2, un.hi - min(0.3, w / 4)].map(allowed).min() ?? 0
                }
                // A parade keeps one front line where the road lets it.
                let usable = depths.filter { $0 >= kit.depth.lowerBound }
                if let shallow = usable.min(), let deep = usable.max(), deep - shallow < 2.0 {
                    depths = depths.map { $0 >= kit.depth.lowerBound ? shallow : $0 }
                }
                // Units with the same depth side by side are one building (no party walls standing through the roof).
                var k = 0
                while k < units.count {
                    let d = depths[k]
                    var j = k
                    while j + 1 < units.count, abs(depths[j + 1] - d) < 0.01 { j += 1 }
                    defer { k = j + 1 }
                    guard d >= kit.depth.lowerBound else { continue }
                    let s0 = units[k].lo, s1 = units[j].hi
                    guard s1 - s0 > 2 else { continue }
                    let back0 = a + u * s0 + n * 0.04, back1 = a + u * s1 + n * 0.04
                    let b = buildings[wall.b]
                    let ring = [back0, back1, back1 + n * d, back0 + n * d]
                    out.buildings.append(Building(ring: ring, height: kit.height, minHeight: 0, style: b.style, hipped: false, name: nil, kind: 3))
                    built.append(GroundPolygon(ring))
                    for i in k...j {
                        out.units += 1
                        let mid = a + u * ((units[i].lo + units[i].hi) / 2) + n * (d + 0.04)
                        let width = max(units[i].hi - units[i].lo - 0.35, 1.8)
                        if let si = units[i].si {
                            moved[si].at = mid
                            moved[si].out = n
                            moved[si].width = min(max(shops[si].width, width - 0.6), width)
                        } else {
                            // A unit the data has no shop for: a plain front, its fascia without a name.
                            extra.append(CityDetail.World.Shop(at: mid, out: n, width: width, kind: 0, name: ""))
                        }
                    }
                }
            }
            out.shops = moved + extra
            return out
        }
    }
}
