import Foundation
import simd
import BikarCore
import BikarModelKit

/// A city from footprints, from a map's city data and its building kit (`city-kit.json`, `CityLook`): every building
/// raised from its footprint as its kind and style say (a plain block with the window atlas on its walls, a terrace of
/// houses, a period terrace or mansion block, a church, a shop parade's extension), with the kit's parts on it (chimney
/// stacks and pots, dormers, a tall block's mast), and the street trees, the streets, the walled grounds and the lakes.
extension Landmarks {
    enum CityBuild {
        static func col(_ hex: UInt32, _ k: Float = 1) -> SIMD3<Float> { Atmosphere.lin(hex, k) }
        static func hash(_ p: SIMD2<Float>) -> UInt32 { Noise.hash(Int32(p.x.rounded()), Int32(p.y.rounded()), 4099) }

        // MARK: Flat geometry

        static func signedArea(_ ring: [SIMD2<Float>]) -> Float {
            var a: Float = 0
            for i in ring.indices {
                let p = ring[i], q = ring[(i + 1) % ring.count]
                a += p.x * q.y - q.x * p.y
            }
            return a / 2
        }

        static func centroid(_ ring: [SIMD2<Float>]) -> SIMD2<Float> {
            let a = signedArea(ring)
            if abs(a) < 1e-3 { return ring.reduce(SIMD2<Float>.zero, +) / Float(max(ring.count, 1)) }
            var c = SIMD2<Float>.zero
            for i in ring.indices {
                let p = ring[i], q = ring[(i + 1) % ring.count]
                let f = p.x * q.y - q.x * p.y
                c += (p + q) * f
            }
            return c / (6 * a)
        }

        /// Oriented box along the longest edge: centre, half extents (along, across) and the yaw that turns
        /// local +x along it (for `box`/`hipRoof`).
        static func obb(_ ring: [SIMD2<Float>]) -> (centre: SIMD2<Float>, half: SIMD2<Float>, yaw: Float, axis: SIMD2<Float>) {
            var best: (Float, SIMD2<Float>) = (-1, SIMD2(1, 0))
            for i in ring.indices {
                let d = ring[(i + 1) % ring.count] - ring[i]
                let l = simd_length(d)
                if l > best.0 { best = (l, d / l) }
            }
            var u = best.1
            var v = SIMD2(-u.y, u.x)
            var ulo = Float.greatestFiniteMagnitude, uhi = -ulo, vlo = ulo, vhi = -ulo
            for p in ring {
                let a = simd_dot(p, u), b = simd_dot(p, v)
                ulo = min(ulo, a); uhi = max(uhi, a); vlo = min(vlo, b); vhi = max(vhi, b)
            }
            var hu = (uhi - ulo) / 2, hv = (vhi - vlo) / 2
            let centre = u * (ulo + uhi) / 2 + v * (vlo + vhi) / 2
            if hu < hv { swap(&u, &v); swap(&hu, &hv); v = SIMD2(-u.y, u.x) }
            return (centre, SIMD2(hu, hv), atan2(-u.y, u.x), u)
        }

        // MARK: The ground under a building

        /// How far a building's walls run on down below the lowest ground along them, so no gap shows under them where the
        /// terrain's further levels of detail cut a corner.
        static let footing: Float = 0.6

        /// The ground as the terrain draws it close to (`TileBuilder`'s nearest level: the ground's height every
        /// `spacing[0]` metres, each square cut into two triangles one way or the other), so a building stands on what's
        /// drawn and not only on the ground at its corners: between the terrain's points, over a bank or the river's
        /// embankment, the two differ by metres. The heights at the terrain's points are kept, as neighbouring buildings
        /// share them. One builder's, on one thread.
        final class DrawnGround {
            let w: WorldModel
            private let sp = TileBuilder.spacing[0]
            private var heights: [SIMD2<Int32>: Float] = [:]
            /// On a map with a height grid, the ground with its finer cells beside the roads.
            private let fine: FineGround.Drawn?

            init(_ w: WorldModel) {
                self.w = w
                fine = FineGround.Drawn(w)
            }

            private func vertex(_ i: Int32, _ j: Int32) -> Float {
                let k = SIMD2(i, j)
                if let h = heights[k] { return h }
                let h = w.ground(Float(i) * sp, Float(j) * sp).h
                heights[k] = h
                return h
            }

            /// The drawn ground's height at `p`. (On a map built of blocks, the block's: the terrain draws each one level.)
            func at(_ p: SIMD2<Float>) -> Float {
                guard w.blocks == nil else { return w.ground(p.x, p.y).h }
                if let fine { return fine.at(p) }
                let fx = p.x / sp, fz = p.y / sp
                let fi = fx.rounded(.down), fj = fz.rounded(.down)
                let u = fx - fi, v = fz - fj
                let i = Int32(fi), j = Int32(fj)
                let a = vertex(i, j), b = vertex(i + 1, j), c = vertex(i, j + 1), d = vertex(i + 1, j + 1)
                // TileBuilder's triangles: (a, c, b) and (b, c, d) where i + j is even, (a, c, d) and (a, d, b) where odd.
                // (Tiles start on whole squares, an even number of them apart, so the parity is the world's.)
                if (Int(i) + Int(j)) & 1 == 0 {
                    return u + v <= 1 ? a + (b - a) * u + (c - a) * v : d + (c - d) * (1 - u) + (b - d) * (1 - v)
                }
                return v >= u ? a + (d - c) * u + (c - a) * v : a + (b - a) * u + (d - b) * v
            }

            /// The lowest and highest ground along a wall from `a` to `b`, drawn or true: the drawn ground is straight
            /// between where the wall crosses the terrain's lines and diagonals, so it's measured at its ends and at
            /// each of those crossings (exactly), and the true ground at its ends.
            func along(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> (low: Float, high: Float) {
                var low = Float.greatestFiniteMagnitude, high = -low
                var ts: [Float] = [0, 1]
                if w.blocks == nil {
                    // x, z, and the two diagonals' directions, in squares of the terrain (its finer ones, where it has them).
                    let sp = fine == nil ? self.sp : self.sp / Float(FineGround.parts)
                    for (f0, f1) in [(a.x, b.x), (a.y, b.y), (a.x + a.y, b.x + b.y), (a.x - a.y, b.x - b.y)] {
                        let g0 = f0 / sp, g1 = f1 / sp
                        guard abs(g1 - g0) > 1e-6 else { continue }
                        var k = min(g0, g1).rounded(.up)
                        while k <= max(g0, g1) {
                            ts.append((k - g0) / (g1 - g0))
                            k += 1
                        }
                    }
                } else {
                    let n = max(1, Int((simd_distance(a, b) / 1.5).rounded(.up)))
                    for k in 1..<n { ts.append(Float(k) / Float(n)) }
                }
                for t in ts {
                    let h = at(a + (b - a) * min(max(t, 0), 1))
                    low = min(low, h); high = max(high, h)
                }
                for p in [a, b] {
                    let h = w.ground(p.x, p.y).h
                    low = min(low, h); high = max(high, h)
                }
                return (low, high)
            }

            /// The same round a whole ring of walls.
            func along(_ ring: [SIMD2<Float>]) -> (low: Float, high: Float) {
                var low = Float.greatestFiniteMagnitude, high = -low
                for i in ring.indices {
                    let g = along(ring[i], ring[(i + 1) % ring.count])
                    low = min(low, g.low); high = max(high, g.high)
                }
                return (low, high)
            }
        }

        /// The storey that fits a whole number of rows of windows between a building's top and the highest ground along
        /// its walls, near `storey` (so its ground floor's windows start at the ground, never under it).
        static func fit(_ storey: Float, from top: Float, down ground: Float) -> Float {
            let h = top - ground
            guard h > storey * 0.5 else { return storey }
            return h / max(1, (h / storey).rounded())
        }

        // MARK: Buildings

        /// A building's walls' colour: one of its style's colours (the kit's `styles`, chosen by the building's hash), a
        /// shade lighter or darker by the hash (`shade.from` plus up to `shade.steps` steps of 1/`shade.per`).
        static func tint(_ style: Int, _ h: UInt32, _ look: CityLook) -> SIMD3<Float> {
            let k = look.n("shade.from", 1) + Float(h % UInt32(max(look.n("shade.steps", 1), 1))) / look.n("shade.per", 100)
            guard let s = look.style(style) else { return look.c("wall") * k }
            return s.colors[Int((h >> 5) % UInt32(s.colors.count))] * k
        }

        static func blocks(_ w: WorldModel, _ site: Site, _ city: CityWorld, clip: (lo: SIMD2<Float>, hi: SIMD2<Float>)? = nil,
                           occlude: ((_ s: Standing, _ cell: SIMD2<Int32>, _ top: Float) -> Void)? = nil, _ add: (Kit, Kit, SIMD2<Float>) -> Void) {
            var cells: [SIMD2<Int32>: (kit: Kit, far: Kit, centre: SIMD2<Float>)] = [:]
            var count = 0, inLandmark = 0, inRect = 0, grounded = 0
            let look = site.look
            let drawn = DrawnGround(w)
            // (On the map's table nothing's near enough to tell a shop front from a window.)
            let floors = clip == nil ? GroundFloors(w, city, look) : nil
            for s in standing(w, site, city, clip: clip, drawn: drawn, inLandmark: &inLandmark, inRect: &inRect, grounded: &grounded) {
                let b = s.building, ring = s.ring, centre = s.centre
                let gmin = s.low - (footing - 0.4), gmax = s.high
                // (A part on another takes the shade of what it stands on: a stepped tower is one building.)
                let h = hash(s.on ?? centre)
                let key = SIMD2(Int32((centre.x / 175).rounded(.down)), Int32((centre.y / 175).rounded(.down)))
                // Taken out while it's added to, then put back: a second reference to its meshes would copy them whole.
                var cell = cells.removeValue(forKey: key) ?? (Kit(), Kit(), SIMD2(Float(key.x) * 175 + 87.5, Float(key.y) * 175 + 87.5))
                // What it hides (CityVisibility): solid from the ground to a metre under its eaves or parapet.
                occlude?(s, key, gmin + b.height - 1)
                // Its windows start at or above the highest ground along each wall (plain wall below), so no row of them
                // runs into the ground.
                let sill: (SIMD2<Float>, SIMD2<Float>) -> Float = { drawn.along($0, $1).high }
                // From far off (the `far` kit): the same walls and roofs, without the chimney stacks and garden walls.
                switch b.kind {
                case 1:
                    let front = frontSide(w, city, ring)
                    house(&cell.kit, b, ring: ring, gmin: gmin, gmax: gmax, hash: h, front: front, sill: sill, look: look)
                    frontGarden(&cell.kit, w, city, b, ring, front: front, hash: h, look: look)
                    house(&cell.far, b, ring: ring, gmin: gmin, gmax: gmax, hash: h, front: front, lite: true, sill: sill, look: look)
                case 2:
                    church(&cell.kit, w, city, ring, gmin: gmin, gmax: gmax, hash: h, look: look)
                    church(&cell.far, w, city, ring, gmin: gmin, gmax: gmax, hash: h, look: look)
                case 3:
                    // A shop parade's extension over a front garden (CityTerraces.swift).
                    shopExtension(&cell.kit, w, b, ring: ring, gmin: gmin, gmax: gmax, hash: h, look: look)
                    shopExtension(&cell.far, w, b, ring: ring, gmin: gmin, gmax: gmax, hash: h, lite: true, look: look)
                default:
                    // A terrace or mansion block (CityTerraces.swift), or the plain block.
                    if b.period {
                        terrace(&cell.kit, b, ring: ring, gmin: gmin, gmax: gmax, hash: h, high: sill, look: look)
                        terrace(&cell.far, b, ring: ring, gmin: gmin, gmax: gmax, hash: h, lite: true, high: sill, look: look)
                    } else {
                        let floor = floors?.of(b, ring), fronts = clip == nil ? Fronts(w, look, b, centre: s.on ?? centre, hash: h, carries: s.carries) : nil
                        building(&cell.kit, b, ring: ring, gmin: gmin, gmax: gmax, base: s.base, hash: h, sill: sill, floor: floor, fronts: fronts, look: look)
                        awnings(&cell.kit, w, city, look: look)
                        building(&cell.far, b, ring: ring, gmin: gmin, gmax: gmax, base: s.base, hash: h, sill: sill, floor: floor, fronts: fronts, lite: true, look: look)
                        cell.far.fronts = []
                        battlements(&cell.kit, b, ring, y: gmax + b.height, hash: h, look: look)
                        if clip == nil { plant(&cell.kit, &cell.far, w, s, hash: h, look: look) }
                    }
                }
                cells[key] = cell
                count += 1
            }
            for (_, cell) in cells { add(cell.kit, cell.far, cell.centre) }
            if LaunchFlags.perf {
                print("[city] \(count) buildings in \(cells.count) cells; \(inLandmark) inside landmark footprints, \(inRect) inside landmark rects; \(grounded) raised parts with nothing under them brought down to the ground")
                for poly in city.footprints.polys { print(String(format: "[city] footprint %@: %d pts, %.0f…%.0f × %.0f…%.0f", poly.name, poly.pts.count, poly.lo.x, poly.hi.x, poly.lo.y, poly.hi.y)) }
            }
        }

        /// A footprint the city raises (`standing`): its building (a raised part with nothing under it brought down to the
        /// ground), its ring anticlockwise, its middle, the lowest and highest ground along its walls as the terrain
        /// draws it, and, for a raised part, where its walls start (nil: at its own `minHeight` over the ground).
        struct Standing {
            var building: CityWorld.Building
            var ring: [SIMD2<Float>]
            var centre: SIMD2<Float>
            var low: Float
            var high: Float
            var base: Float?
            /// For a raised part on another: the middle of the part on the ground it stands on.
            var on: SIMD2<Float>? = nil
            /// Another part stands on its roof.
            var carries = false
        }

        /// The footprints the city raises, in the data's order: not inside a hand-built landmark, on the carriageway, in
        /// the river or down a cliff. A part that starts above the ground (`minHeight`: the tower over a podium, the roof
        /// storey over a house) stands on the part under it, its walls reaching down to that part's roof; one with nothing
        /// under it (the map has the tower but not its podium, the roof but not its house) stands on the ground rather
        /// than in the air, unless it bridges a street, a road, the railway or the river.
        static func standing(_ w: WorldModel, _ site: Site, _ city: CityWorld, clip: (lo: SIMD2<Float>, hi: SIMD2<Float>)?, drawn: DrawnGround,
                             inLandmark: inout Int, inRect: inout Int, grounded: inout Int) -> [Standing] {
            var out: [Standing] = []
            for b in city.buildings where b.ring.count >= 3 {
                var ring = b.ring
                let area = signedArea(ring)
                if abs(area) < 6 { continue }
                if area < 0 { ring.reverse() }
                let centre = centroid(ring)
                // On the setup screen's table nothing stands beyond its edge.
                if let clip, centre.x < clip.lo.x || centre.x > clip.hi.x || centre.y < clip.lo.y || centre.y > clip.hi.y { continue }
                // Hand-built landmarks keep their ground: nothing from the map stands inside their footprints (or
                // mostly inside: a part that pokes out still belongs to them).
                var inside = city.inLandmark(centre)
                if !inside {
                    var hits = 0
                    for p in ring where city.inLandmark(p) { hits += 1 }
                    inside = hits * 2 >= ring.count
                }
                if inside { inLandmark += 1; continue }
                if site.placed.contains(where: { $0.replaces(centre) }) { inRect += 1; continue }
                var gmin = Float.greatestFiniteMagnitude, gmax = -Float.greatestFiniteMagnitude
                for p in ring {
                    let g = w.ground(p.x, p.y).h
                    gmin = min(gmin, g); gmax = max(gmax, g)
                }
                // (A wharf's walls go down into the river: its corners on land say whether the ground's sound.)
                if gmax - gmin > 12 {
                    let land = ring.filter { !city.inRiver($0) }
                    if land.count >= 2, land.count < ring.count {
                        gmin = .greatestFiniteMagnitude; gmax = -gmin
                        for p in land {
                            let g = w.ground(p.x, p.y).h
                            gmin = min(gmin, g); gmax = max(gmax, g)
                        }
                    }
                }
                if gmax - gmin > 12 || w.riverDist(centre) < w.route.riverHalfWidth { continue }
                // Nothing stands on the carriageway: a footprint that reaches the tarmac (the map's road centrelines
                // run through a few arcades and forecourts) is left out rather than ridden through.
                // A terrace that reaches the kerb stays (the map's road centrelines run a little off true, and the
                // houses on Queenstown Road really do stand close); only a footprint whose middle is over the
                // tarmac, or that straddles it, goes.
                var onRoad = false
                if let hit = w.index.nearest(centre, within: RouteMap.halfWidth + 1), hit.dist < RouteMap.halfWidth - 0.5 {
                    onRoad = true
                } else {
                    var left = 0, right = 0
                    // Every 2 m along each wall (a long wall can cross the road between its corners). A wall more than
                    // 1.5 m into the carriageway is in the riding lanes, whichever side it comes from; one that only
                    // reaches the outer edge (the kerb, as the map's centrelines run) stays.
                    for i in ring.indices where !onRoad {
                        let a = ring[i], b = ring[(i + 1) % ring.count]
                        let steps = max(1, Int((simd_distance(a, b) / 2).rounded(.up)))
                        for k in 0..<steps {
                            let q = a + (b - a) * (Float(k) / Float(steps))
                            if let hit = w.index.nearest(q, within: RouteMap.halfWidth + 0.5), hit.dist < RouteMap.halfWidth - 1 {
                                if hit.side < 0 { left += 1 } else { right += 1 }
                                if hit.dist < RouteMap.halfWidth - 1.5 { onRoad = true; break }
                            }
                        }
                    }
                    onRoad = onRoad || (left > 0 && right > 0)
                }
                if onRoad { continue }
                // The ground along its walls as it's drawn (between the corners too), not only at its corners.
                let g = drawn.along(ring)
                out.append(Standing(building: b, ring: ring, centre: centre, low: min(g.low, gmin), high: max(g.high, gmax)))
            }
            // What each raised part stands on: the parts that start lower and are under it (its middle, and its corners
            // drawn a quarter of the way in).
            let index = PolygonIndex(out.map { GroundPolygon($0.ring) }, cell: 80)
            for k in out.indices where out[k].building.minHeight > 0 {
                let s = out[k]
                let probes = [s.centre] + s.ring.map { $0 + (s.centre - $0) * 0.25 }
                var held = 0
                var roof = -Float.greatestFiniteMagnitude
                var hosts: [Int] = [], ground: Int?
                for (n, p) in probes.enumerated() {
                    var under = false
                    index.forEachCandidate(p) { j in
                        let o = out[Int(j)]
                        guard Int(j) != k, o.building.minHeight < s.building.minHeight, index.polys[Int(j)].contains(p) else { return }
                        under = true
                        roof = max(roof, o.high + o.building.height)
                        if !hosts.contains(Int(j)) { hosts.append(Int(j)) }
                        if n == 0, o.building.minHeight < 0.5, Int(j) < ground ?? .max { ground = Int(j) }
                    }
                    if under { held += 1 }
                }
                let nominal = s.high + s.building.minHeight
                if held * 2 >= probes.count {
                    // On its podium: down to the podium's roof where the two don't meet.
                    if roof < nominal - 0.3 { out[k].base = roof - 0.2 }
                    out[k].on = ground.map { out[$0].centre }
                    for j in hosts { out[j].carries = true }
                    continue
                }
                // Nothing under it: unless it bridges something, it stands on the ground.
                let bridges = probes.contains { p in
                    if let r = w.index.nearest(p, within: RouteMap.halfWidth + 2), r.dist < RouteMap.halfWidth + 1 { return true }
                    if let st = city.streets.nearest(p, within: 12), st.dist < st.halfWidth + 1 { return true }
                    if w.riverDist(p) < w.route.riverHalfWidth + 2 { return true }
                    return city.rails.contains { r in r.line.indices.dropLast().contains { i in Self.segmentDistance(p, r.line[i], r.line[i + 1]) < 4 } }
                }
                guard !bridges else { continue }
                out[k].building.minHeight = 0
                grounded += 1
            }
            return out
        }

        /// The distance from `p` to the segment `a`–`b`.
        static func segmentDistance(_ p: SIMD2<Float>, _ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float {
            let ab = b - a
            let t = min(max(simd_dot(p - a, ab) / max(simd_dot(ab, ab), 1e-6), 0), 1)
            return simd_distance(p, a + ab * t)
        }

        /// The plain block: walls with the window atlas from the ground (or, a raised part, from `base` or its own
        /// `minHeight` over the ground) to its height over the highest ground along them, and a flat or hipped roof.
        /// `sill`: the highest ground along a wall, under which it has no windows.
        static func building(_ kit: inout Kit, _ b: CityWorld.Building, ring: [SIMD2<Float>], gmin: Float, gmax: Float, base raised: Float? = nil,
                             hash h: UInt32, sill: ((SIMD2<Float>, SIMD2<Float>) -> Float)? = nil, floor: GroundFloor? = nil,
                             fronts: Fronts? = nil, lite: Bool = false, look: CityLook) {
            let base = b.minHeight > 0 ? (raised ?? gmax + b.minHeight) : gmin - 0.4
            let top = gmax + b.height
            guard top > base + 1.5 else { return }
            let tint = tint(b.style, h, look)
            let style = look.style(b.style)
            let windows = style?.windows ?? true
            let ring = windows ? straightened(ring) : ring
            // Its storeys as its style draws them (one of the kit's facades, or the windows every other block has).
            let facade = windows ? look.facade(style?.facade) : nil
            let high = facade?.storey ?? look.n("windows.storey", 3)
            // Whole storeys from the top down to the highest ground (or the ground floor's head there), so the lowest row of
            // windows stands on it.
            let storey = rowHeight(b, high, top: top, ground: gmax, floor: floor)
            // (A part up in the air keeps its windows down to its foot.)
            let laid = walls(&kit, ring, y0: base, y1: top, windows: windows, tint: tint, hash: h, bay: facade?.bay ?? look.n("windows.bay", 2.2), storey: storey,
                  sill: base > gmax + 0.5 ? nil : sill, facade: facade, floor: b.minHeight > 0 ? nil : floor, fronts: windows ? fronts : nil) { rowHeight(b, $0, top: top, ground: gmax, floor: floor) }
            let box = obb(ring)
            let fill = abs(signedArea(ring)) / max(4 * box.half.x * box.half.y, 1)
            let hipped = b.hipped && fill > 0.7 && min(box.half.x, box.half.y) > 2 && hips(box, look)
            let plain = lite || RoadsideScenes.level == .smooth
            if let fronts, !plain, !laid.isEmpty { fronts.dress(&kit, laid, ring, top: top, flat: !hipped) }
            if hipped {
                let slate = style?.slate ?? look.c("slate")
                kit.props.cap(ring, y: top - 0.02, slate * 0.9)
                Landmarks.hipRoof(&kit.props, SIMD3(box.centre.x, top, box.centre.y), w: 2 * box.half.x + 0.5, d: 2 * box.half.y + 0.5,
                                  rise: hipRise(box, look), yaw: box.yaw, slate)
            } else {
                let roof = style?.roof ?? flatRoof(h, look)
                kit.props.cap(ring, y: top, roof)
                if b.hipped, b.height < 12, fill > 0.85 { ridges(&kit, ring, box, y: top, slate: style?.slate ?? look.c("slate"), wall: tint, look) }
                if b.height > look.n("cornice.above", 7) {
                    band(&kit, ring, y0: top - 0.5, y1: top + 0.45, out: 0.18, tint * look.n("cornice.shade", 1), but: plain ? [] : Set(laid.filter(\.divided).map(\.edge)))
                }
                // A tall block's mast (the kit's part), with its light.
                if b.height > look.n("mast.above", 90) {
                    look.put("mast", &kit, .place(SIMD3(box.centre.x, top, box.centre.y)))
                }
            }
        }

        /// Walls round a ring from `y0` to `y1`: the window atlas at one window a `bay` wide and a `storey` high, the rows
        /// hanging from the top, or plain. With `sill` (the highest ground along a wall), a wall's rows of windows stop at
        /// the last whole storey above its ground, and below that it's plain wall, a shade darker, down to `y0`: no row of
        /// windows runs into the ground, and down a slope they follow it (`rows`). `facade` draws the storeys in one of the
        /// kit's facades instead of the atlas, and `floor` gives the walls it's for a ground floor of another.
        /// `fronts` divides the long ones along the streets, each front's storeys as high as `high` makes its facade's.
        @discardableResult static func walls(_ kit: inout Kit, _ ring: [SIMD2<Float>], y0: Float, y1: Float, windows: Bool, tint: SIMD3<Float>, hash h: UInt32,
                          bay: Float = 2.2, storey: Float = 3.0, sill: ((SIMD2<Float>, SIMD2<Float>) -> Float)? = nil,
                          skip: ((SIMD2<Float>, SIMD2<Float>) -> Bool)? = nil, facade: CityFacades.Look? = nil, floor: GroundFloor? = nil,
                          fronts: Fronts? = nil, high: ((Float) -> Float)? = nil,
                          divide: ((SIMD2<Float>, SIMD2<Float>) -> [Section])? = nil) -> [Laid] {
            let n = ring.count
            var along: Float = 0
            var laid: [Laid] = []
            let on = ring.indices.map { i -> Bool in
                let from = ring[i], to = ring[(i + 1) % n]
                return simd_distance(from, to) > 0.05 && skip?(from, to) != true && floor?.on(from, to) == true
            }
            let divided = ring.indices.map { i in
                fronts?.sections(ring[i], ring[(i + 1) % n]) ?? divide?(ring[i], ring[(i + 1) % n]) ?? [Section(ring[i], ring[(i + 1) % n], hash: h)]
            }
            func tall(_ s: Section) -> Float { (s.front == nil ? nil : high?(s.storey ?? s.facade?.storey ?? storey)) ?? storey }
            let shops = !windows || !on.contains(true) ? nil : floor.map { shopLine(ring, on: on, sections: divided, floor: $0, hash: h, y0: y0, y1: y1, storey: tall, sill: sill) }
            let curve = windows && RoadsideScenes.level != .smooth ? curves(ring, bay: facade?.bay ?? bay) : []
            var bend: Section?, before: Float = 0
            for i in 0..<n {
                let from = ring[i], to = ring[(i + 1) % n]
                guard simd_distance(from, to) > 0.05 else { continue }
                if let skip, skip(from, to) { continue }
                var sections = divided[i]
                // A curve is one front all the way round, its windows running on from edge to edge.
                if curve.contains(i), var one = bend ?? sections.first {
                    if bend == nil { before = along }
                    (one.a, one.b) = (from, to)
                    bend = one
                    sections = [one]
                } else if bend != nil {
                    (bend, along) = (nil, before)
                }
                for (k, s) in sections.enumerated() {
                    if var l = wall(&kit, s, y0: y0, y1: y1, windows: windows, tint: s.tint ?? tint, bay: s.facade?.bay ?? bay, storey: tall(s), sill: sill,
                                    facade: s.facade ?? facade, floor: on[i] ? floor : nil, along: &along, shops: shops, edge: i, part: k, curved: curve.contains(i)) {
                        l.edge = i
                        laid.append(l)
                    }
                }
            }
            return laid
        }

        /// A ring without the ins and outs of its pilasters and buttresses: a run of edges under 2.2 m that turns to and fro but
        /// keeps within 0.6 m of a straight line is that line, a wall with room for windows. A curve or a corner stays.
        static func straightened(_ ring: [SIMD2<Float>]) -> [SIMD2<Float>] {
            let n = ring.count
            guard n > 9 else { return ring }
            func short(_ i: Int) -> Bool { simd_distance(ring[i % n], ring[(i + 1) % n]) < 2.2 }
            guard let first = (0..<n).first(where: { !short($0 + n - 1) }) else { return ring }
            func jogs(_ i: Int, _ j: Int) -> Bool {
                let a = ring[i % n], c = ring[j % n] - a, l = simd_length(c)
                guard j - i >= 6, l > 3 else { return false }
                var turns: Float = 0
                for k in i + 1..<j {
                    let p = ring[k % n], u = simd_normalize(p - ring[(k - 1) % n]), v = simd_normalize(ring[(k + 1) % n] - p), q = p - a
                    guard abs(c.x * q.y - c.y * q.x) / l <= 0.6, simd_dot(q, c) > -0.1 * l, simd_dot(q, c) < l * (l + 0.1) else { return false }
                    turns += acos(min(max(simd_dot(u, v), -1), 1))
                }
                return turns > .pi
            }
            var out: [SIMD2<Float>] = [], i = first
            while i < first + n {
                out.append(ring[i % n])
                var end = i
                while end < first + n, short(end) { end += 1 }
                i = end - i >= 6 ? stride(from: end, to: i + 5, by: -1).first { jogs(i, $0) } ?? i + 1 : i + 1
            }
            return out.count >= 3 ? out : ring
        }

        /// The short edges that are really one curved wall (a rounded corner): three or more in a row, each turning a little
        /// from the last, together a few bays long. They keep their windows; a lone return or a reveal has none.
        static func curves(_ ring: [SIMD2<Float>], bay: Float) -> Set<Int> {
            let n = ring.count
            guard n > 4 else { return [] }
            let edges = (0..<n).map { ring[($0 + 1) % n] - ring[$0] }, lengths = edges.map(simd_length)
            func short(_ i: Int) -> Bool { lengths[i] > 0.05 && lengths[i] < bay * 0.55 }
            func follows(_ i: Int, _ j: Int) -> Bool { short(i) && short(j) && simd_dot(edges[i], edges[j]) > 0.85 * lengths[i] * lengths[j] }
            // (From where a run starts: a wall that's one curve all the way round starts anywhere.)
            let first = (0..<n).first { !follows(($0 + n - 1) % n, $0) } ?? 0
            var out: Set<Int> = [], run: [Int] = []
            func close() {
                if run.count >= 3, run.reduce(Float(0), { $0 + lengths[$1] }) >= bay * 1.5 { out.formUnion(run) }
                run = []
            }
            for k in 0..<n {
                let i = (first + k) % n
                if let last = run.last, !follows(last, i) { close() }
                if short(i) { run.append(i) }
            }
            close()
            return out
        }

        /// One stretch of `walls`: a whole wall, or one of the fronts it's divided into. `along` is how many bays of windows the
        /// walls before it had, `shops` whose its ground floor's bays are: it's part `part` of the wall `edge`.
        private static func wall(_ kit: inout Kit, _ s: Section, y0: Float, y1: Float, windows: Bool, tint: SIMD3<Float>, bay: Float, storey: Float,
                                 sill: ((SIMD2<Float>, SIMD2<Float>) -> Float)?, facade: CityFacades.Look?, floor: GroundFloor?, along: inout Float, shops: ShopLine?, edge: Int, part: Int, curved: Bool = false) -> Laid? {
            let a = s.a, b = s.b, h = s.hash, l = simd_distance(a, b)
            let cells = facade?.cells ?? Float(RetroTextures.windowCells), built = facade?.plain ?? .zero
            let u = (Float(h % 16) + along) / cells, v0 = Float((h >> 4) % 16) / cells
            let d = (b - a) / l
            func point(_ t: Float) -> SIMD2<Float> { t <= 0 ? a : (t >= 1 ? b : a + (b - a) * t) }
            func plain(_ t0: Float, _ t1: Float, _ lo: Float, _ hi: Float, _ shade: Float) {
                guard hi > lo + 0.01 else { return }
                let p = point(t0), q = point(t1)
                kit.props.panel(SIMD3(p.x, lo, p.y), SIMD3(q.x, lo, q.y), SIMD3(p.x, hi, p.y), SIMD3(q.x, hi, q.y), tint * shade,
                                uv: (built, built, built, built))
            }
            // Small returns, reveals and narrow party walls remain masonry.
            // (A corner's shop goes on round it, across the short walls that cut the corner off.)
            let cut = shops?.cuts[edge]
            func turned() -> (ground: Float, head: Float)? {
                guard let shops, let cut, let ground = shops.bays[cut.bay].ground, let head = shops.bays[cut.bay].head,
                      let look = shops.parts[SIMD2(shops.bays[cut.bay].edge, shops.bays[cut.bay].part)]?.look, head - ground > look.storey * 0.6 else { return nil }
                turn(&kit, look, cell: trade(shops.bays[cut.bay].unit, on: look), cut, a, b, ground, head, look.own ? .one : tint)
                return (ground, head)
            }
            guard windows, l >= bay * 0.55 || curved else {
                let shade = 0.86 + 0.14 * abs(d.x)
                guard let shop = turned() else { plain(0, 1, y0, y1, shade); return nil }
                plain(0, 1, y0, shop.ground, 0.74 + 0.12 * abs(d.x))
                plain(0, 1, shop.head, y1, shade)
                return nil
            }
            // Where the windows stop: whole storeys down from the top, the lowest at or above the ground, or above the
            // ground floor, whose bays the windows over it line up with.
            let front = cut == nil && floor != nil ? shops?.parts[SIMD2(edge, part)]?.look : nil, fronts = shops?.bays(edge, part) ?? []
            let units = front == nil ? 0 : Float(fronts.count), shop = turned()
            func shopBay(_ k: Int) -> ShopLine.Bay { fronts[fronts.startIndex + k] }
            // (On a curve, the part of a bay each short edge is, so the windows run on round it.)
            let bays = curved ? l / bay : columns(l, bay: bay, units: units)
            var out = Laid(section: s, foot: y0, pavement: y0, storey: storey, storeys: 0, bays: Int(bays), floored: false)
            for r in rows(a, b, y0: y0, y1: y1, bays: bays, storey: storey, floor: front == nil ? 0 : floor?.height ?? 0, units: units,
                          sill: shop.map { s in { _, _ in s.head } } ?? sill, level: { front == nil ? nil : shopBay($0).ground }) {
                var foot = r.y
                if foot < y1 - 0.05 {
                    let count = Landmarks.facadeBays(y1 - foot, spacing: storey), high = (y1 - foot) / count
                    let shade = facade?.own == true ? .one : tint
                    if let facade, !facade.kinds.isEmpty {
                        // A kind of storey at a time, each from another bay along the sheet, so no window is over its like.
                        for part in s.runs(Int(bays), r.t0, r.t1) { for q in s.storeys(Int(count), facade, floored: floor != nil, between: part.between) {
                            let shift = Float((Int(h >> 3 & 15) + q.from * 3) % 16) + along, x0 = shift - bays * part.t0, x1 = shift - bays * part.t1
                            let at = SIMD2(Float(256), 0), foot0 = foot + Float(q.from) * high
                            pane(&kit, facade, point(part.t0), point(part.t1), foot0, q.from + q.count == Int(count) ? y1 : foot0 + Float(q.count) * high, shade,
                                 (SIMD2(x0, Float(q.row + q.count)) + at) / cells, (SIMD2(x1, Float(q.row)) + at) / cells)
                        } }
                    } else {
                        // (A picture's bays run from the left, the wall from the right.)
                        let across = facade?.pictured == true ? -bays / cells : bays / cells
                        pane(&kit, facade, point(r.t0), point(r.t1), foot, y1, shade, SIMD2(u + across * r.t0, v0 + count / cells), SIMD2(u + across * r.t1, v0))
                    }
                    if out.storeys == 0 || foot > out.foot { (out.foot, out.pavement, out.storey, out.storeys) = (foot, r.ground, high, Int(count)) }
                } else {
                    foot = y1
                }
                // Plain wall: all of it, or the plinth under the windows (a shade darker) down to the footings.
                let shade: Float = foot < y1 ? 0.74 + 0.12 * abs(d.x) : 0.86 + 0.14 * abs(d.x)
                // The ground floor from the pavement up, a little taller where the storeys over it start higher, and plain
                // wall between it and them where that leaves a gap.
                if let shop {
                    plain(r.t0, r.t1, y0, shop.ground, shade)
                    plain(r.t0, r.t1, shop.head, foot, shade)
                    continue
                }
                guard let floor, let front, foot - r.ground > floor.height * 0.6 else {
                    plain(r.t0, r.t1, y0, foot, shade)
                    continue
                }
                out.floored = true
                let head = floor.head(r.ground, under: foot)
                let n = front.cells, from = Float((h >> 7) % 16), row = Float((h >> 11) % 16), own = front.own ? .one : tint
                if !front.byBay {
                    pane(&kit, front, point(r.t0), point(r.t1), r.ground, head, own,
                         SIMD2((from + units * r.t0) / n, (row + 1) / n), SIMD2((from + units * r.t1) / n, row / n))
                } else {
                    // A sheet of a few bays, one at a time through all of them, so a long block doesn't repeat one row.
                    for k in Int((units * r.t0).rounded())..<max(Int((units * r.t1).rounded()), Int((units * r.t0).rounded())) {
                        let one = shopBay(k), c = trade(one.unit, on: front), uv = front.uvs(c)
                        let p = point(Float(k) / units), q = point(Float(k + 1) / units), top = min(one.head ?? head, head)
                        pane(&kit, front, p, q, r.ground, top, own, uv.foot, uv.head)
                        plain(Float(k) / units, Float(k + 1) / units, top, head, 0.86 + 0.14 * abs(d.x))
                        if c < front.shops.count { kit.fronts.append(.init(a: p, b: q, ground: r.ground, head: top, shop: front.shops[c], bay: c, sheet: front.key, unit: shops?.bays[one.shop].a ?? p)) }
                    }
                }
                plain(r.t0, r.t1, y0, r.ground, shade)
                plain(r.t0, r.t1, head, foot, 0.86 + 0.14 * abs(d.x))
            }
            if out.storeys > 0 { along += curved && (facade?.pictured == true || facade?.kinds.isEmpty == false) ? -bays : bays }
            // (Nothing's hung on a curve's edges: each is less than a bay.)
            return curved ? nil : out
        }

        /// An upright stretch of storeys from `p` to `q`, between `lo` and `hi`: in the world's windows, or in one of the
        /// kit's facades. `uv0` at the foot of `p`, `uv1` at the head of `q`.
        static func pane(_ kit: inout Kit, _ facade: CityFacades.Look?, _ p: SIMD2<Float>, _ q: SIMD2<Float>, _ lo: Float, _ hi: Float,
                                 _ tint: SIMD3<Float>, _ uv0: SIMD2<Float>, _ uv1: SIMD2<Float>) {
            func add(_ m: inout MeshData) {
                let i0 = m.vertex(SIMD3(p.x, lo, p.y), tint, uv: uv0), i1 = m.vertex(SIMD3(q.x, lo, q.y), tint, uv: SIMD2(uv1.x, uv0.y))
                let i2 = m.vertex(SIMD3(p.x, hi, p.y), tint, uv: SIMD2(uv0.x, uv1.y)), i3 = m.vertex(SIMD3(q.x, hi, q.y), tint, uv: uv1)
                m.quad(i0, i1, i2, i3)
            }
            if let facade { add(&kit.textured[facade.key, default: MeshData()]) } else { add(&kit.windows) }
        }

        /// A cornice or parapet: a strip round the ring, a little proud of the walls (`but` the walls that have their own).
        static func band(_ kit: inout Kit, _ ring: [SIMD2<Float>], y0: Float, y1: Float, out: Float, _ color: SIMD3<Float>, but: Set<Int> = []) {
            let n = ring.count
            for i in 0..<n where !but.contains(i) {
                let a = ring[i], b = ring[(i + 1) % n]
                let l = simd_distance(a, b)
                guard l > 0.3 else { continue }
                let d = (b - a) / l
                let nrm = SIMD2(d.y, -d.x) * out
                let a2 = a + nrm, b2 = b + nrm
                kit.props.panel(SIMD3(a2.x, y0, a2.y), SIMD3(b2.x, y0, b2.y), SIMD3(a2.x, y1, a2.y), SIMD3(b2.x, y1, b2.y), color)
                kit.props.panel(SIMD3(a2.x, y1, a2.y), SIMD3(b2.x, y1, b2.y), SIMD3(a.x, y1, a.y), SIMD3(b.x, y1, b.y), color * 0.95)
            }
        }

        /// A castle wall's battlements (a style's `battlements`): the kit's `merlon` along each wall's top, facing out, in
        /// the walls' colour.
        static func battlements(_ kit: inout Kit, _ b: CityWorld.Building, _ ring: [SIMD2<Float>], y: Float, hash h: UInt32, look: CityLook) {
            guard let every = look.style(b.style)?.battlements.map(Float.init) else { return }
            let tint = tint(b.style, h, look)
            for i in ring.indices {
                let a = ring[i], e = ring[(i + 1) % ring.count], l = simd_distance(a, e), n = Int((l / every).rounded())
                guard n > 0 else { continue }
                let yaw = yawFacing(SIMD2(e.y - a.y, a.x - e.x) / l)
                for k in 0..<n {
                    let p = a + (e - a) * ((Float(k) + 0.5) / Float(n))
                    look.put("merlon", &kit, .place(SIMD3(p.x, y, p.y), yaw: yaw), tints: ["paint": tint])
                }
            }
        }

        // MARK: Houses, terraces and churches

        /// Which long side of a footprint faces its street: +1 the side towards `across` (the box's axis turned a
        /// quarter left), −1 the other.
        static func frontSide(_ w: WorldModel, _ city: CityWorld, _ ring: [SIMD2<Float>]) -> Float {
            let box = obb(ring)
            let across = SIMD2(-box.axis.y, box.axis.x)
            func gap(_ p: SIMD2<Float>) -> Float {
                var g: Float = 99
                if let s = city.streets.nearest(p, within: 40) { g = s.dist - s.halfWidth }
                if let r = w.index.nearest(p, within: 40) { g = min(g, r.dist - RouteMap.halfWidth) }
                return g
            }
            return gap(box.centre + across * box.half.y) <= gap(box.centre - across * box.half.y) ? 1 : -1
        }

        /// The part of a ring on one side of a line (Sutherland–Hodgman against one half-plane): points with
        /// `dot(p - o, n) >= 0`.
        static func clip(_ ring: [SIMD2<Float>], _ o: SIMD2<Float>, _ n: SIMD2<Float>) -> [SIMD2<Float>] {
            var out: [SIMD2<Float>] = []
            for i in ring.indices {
                let a = ring[i], b = ring[(i + 1) % ring.count]
                let da = simd_dot(a - o, n), db = simd_dot(b - o, n)
                if da >= 0 { out.append(a) }
                if (da >= 0) != (db >= 0) { out.append(a + (b - a) * (da / (da - db))) }
            }
            return out
        }

        /// A London house or a terrace of them: the main range (about ten metres deep from the street) with its walls
        /// to the eaves and a pitched slate roof with chimney stacks along the ridge; behind it, the back additions a
        /// storey lower with flat roofs.
        static func house(_ kit: inout Kit, _ b: CityWorld.Building, ring: [SIMD2<Float>], gmin: Float, gmax: Float, hash h: UInt32, front: Float, lite: Bool = false,
                          sill: ((SIMD2<Float>, SIMD2<Float>) -> Float)? = nil, look: CityLook) {
            let base = gmin - 0.4
            let eaves = gmax + b.height
            guard eaves > base + 3 else { return }
            let tint = tint(b.style, h, look)
            let slate = look.c("house.slate") * (look.n("shade.from", 1) + Float(h % UInt32(max(look.n("house.slate.steps", 1), 1))) / look.n("shade.per", 100))
            // Whole storeys from the eaves down to the highest ground, so the ground floor's windows stand on it.
            let sash = look.facade(look.style(b.style)?.house)
            let bay = sash?.bay ?? look.n("windows.bay", 2.2), storey = fit(sash?.storey ?? look.n("windows.storey", 3), from: eaves, down: gmax)
            let box = obb(ring)
            let across = SIMD2(-box.axis.y, box.axis.x)
            let depth = 2 * box.half.y
            let main = min(depth, look.n("house.depth", 10.5))
            // Its doors, on the street's side (the kit's `front`).
            let floor = doorstep(b, across: across, front: front, storey: storey, look)
            // The main range's rectangle: along the whole box, `main` deep from the front.
            let mainCentre = box.centre + across * (front * (box.half.y - main / 2))
            // How well the main range fills its rectangle: a pitched roof only over a footprint that's really a row
            // of houses (a terrace bending round a corner, or an L, gets a flat roof rather than one hanging in the air).
            var mainRing = ring
            if depth > 12.5 {
                let cutO = box.centre + across * (front * (box.half.y - main))
                mainRing = clip(ring, cutO, across * front)
            }
            let fill = abs(signedArea(mainRing)) / max(2 * box.half.x * main, 1)
            let pitched = fill > 0.8 && box.half.x > 2
            if depth > 12.5 {
                // Cut the footprint where the main range ends; the walls along the cut are inside and aren't drawn.
                let cutO = box.centre + across * (front * (box.half.y - main))
                let n = across * front
                let frontPart = clip(ring, cutO, n), back = clip(ring, cutO, -n)
                func onCut(_ a: SIMD2<Float>, _ c: SIMD2<Float>) -> Bool { abs(simd_dot(a - cutO, n)) < 0.05 && abs(simd_dot(c - cutO, n)) < 0.05 }
                if frontPart.count >= 3 { walls(&kit, frontPart, y0: base, y1: eaves, windows: true, tint: tint, hash: h, bay: bay, storey: storey, sill: sill, skip: onCut, facade: sash, floor: floor) }
                if back.count >= 3 {
                    // The back additions a storey lower (the same storeys, so their windows line up with the house's).
                    let backTop = max(eaves - storey, base + 3)
                    walls(&kit, back, y0: base, y1: backTop, windows: true, tint: tint * 0.97, hash: h &+ 7, bay: bay, storey: storey, sill: sill, skip: onCut, facade: sash)
                    kit.props.cap(back, y: backTop, look.c("house.back-roof"))
                }
            } else {
                walls(&kit, ring, y0: base, y1: eaves, windows: true, tint: tint, hash: h, bay: bay, storey: storey, sill: sill, facade: sash, floor: floor)
            }
            guard pitched else {
                if mainRing.count >= 3 { kit.props.cap(mainRing, y: eaves, look.c("roof")) }
                band(&kit, mainRing, y0: eaves - 0.5, y1: eaves + 0.45, out: 0.18, tint * look.n("cornice.shade", 1))
                return
            }
            // The roof: two slopes from the eaves (a little overhang) to the ridge, gable ends in the walls' brick.
            let L = box.half.x + 0.2, D = main / 2 + 0.25
            let rise = main / 2 * 0.62
            func p(_ u: Float, _ v: Float, _ y: Float) -> SIMD3<Float> {
                let q = mainCentre + box.axis * u + across * v
                return SIMD3(q.x, y, q.y)
            }
            kit.props.panel(p(-L, -D, eaves - 0.1), p(L, -D, eaves - 0.1), p(-L, 0, eaves + rise), p(L, 0, eaves + rise), slate)
            kit.props.panel(p(-L, D, eaves - 0.1), p(L, D, eaves - 0.1), p(-L, 0, eaves + rise), p(L, 0, eaves + rise), slate * 0.86)
            for u in [-box.half.x, box.half.x] {
                kit.props.panel(p(u, -main / 2, eaves), p(u, main / 2, eaves), p(u, 0, eaves + rise), p(u, 0, eaves + rise), tint * 0.9)
            }
            if lite { return }
            // A soffit board under the overhang, so the eaves line reads from the street.
            kit.props.panel(p(-L, -D, eaves - 0.1), p(L, -D, eaves - 0.1), p(-L, -main / 2, eaves - 0.1), p(L, -main / 2, eaves - 0.1), look.c("house.soffit"))
            kit.props.panel(p(-L, D, eaves - 0.1), p(L, D, eaves - 0.1), p(-L, main / 2, eaves - 0.1), p(L, main / 2, eaves - 0.1), look.c("house.soffit"))
            // Chimney stacks on the party walls, about every two houses, each with its pots (the kit's `house-stack`, its
            // stack in the walls' colour).
            let stacks = max(1, Int((2 * box.half.x / look.n("house.stacks", 10.5)).rounded()))
            for k in 0...stacks {
                let u = -box.half.x + 2 * box.half.x * Float(k) / Float(stacks)
                let at = p(u * 0.96, 0, eaves + rise - 0.3)
                look.put("house-stack", &kit, .place(at, yaw: box.yaw), tints: ["paint": tint * 0.92])
            }
        }

        /// A church: a nave under a steep roof with tall windows down its sides, and a tower with a spire at the
        /// end nearest a street.
        static func church(_ kit: inout Kit, _ w: WorldModel, _ city: CityWorld, _ ring: [SIMD2<Float>], gmin: Float, gmax: Float, hash h: UInt32,
                           look: CityLook) {
            let box = obb(ring)
            let stone = tint(Int(look.n("church.style", 5)), h, look), slate = look.c("church.slate"), dark = look.c("church.dark")
            let across = SIMD2(-box.axis.y, box.axis.x)
            let base = gmin - 0.4
            let eaves = gmax + min(11, 5 + box.half.y * 0.6)
            for i in ring.indices {
                let a = ring[i], b = ring[(i + 1) % ring.count]
                let l = simd_distance(a, b)
                guard l > 0.05 else { continue }
                let d = (b - a) / l
                kit.props.panel(SIMD3(a.x, base, a.y), SIMD3(b.x, base, b.y), SIMD3(a.x, eaves, a.y), SIMD3(b.x, eaves, b.y), stone * (0.88 + 0.12 * abs(d.x)))
                // Lancet windows, a little proud of the wall.
                let out = SIMD2(d.y, -d.x) * 0.06
                var u: Float = 2.2
                while u < l - 1.5 {
                    let c = a + d * u + out
                    let w0 = c - d * 0.45, w1 = c + d * 0.45
                    kit.props.panel(SIMD3(w0.x, gmax + 2.2, w0.y), SIMD3(w1.x, gmax + 2.2, w1.y), SIMD3(w0.x, eaves - 1.6, w0.y), SIMD3(w1.x, eaves - 1.6, w1.y), dark)
                    kit.props.panel(SIMD3(w0.x, eaves - 1.6, w0.y), SIMD3(w1.x, eaves - 1.6, w1.y), SIMD3(c.x, eaves - 0.9, c.y), SIMD3(c.x, eaves - 0.9, c.y), dark)
                    u += 3.6
                }
            }
            let rise = box.half.y * 1.05
            // The roof's two slopes, each cut to the walls (few churches fill their box, and a square roof would hang
            // out over the street), and the walls carried up to meet it.
            func roof(_ q: SIMD2<Float>) -> Float { eaves + rise * (1 - min(abs(simd_dot(q - box.centre, across)) / box.half.y, 1)) }
            for (side, shade) in [(Float(-1), Float(1)), (1, 0.86)] {
                let from = kit.props.positions.count
                kit.props.cap(clip(ring, box.centre, across * side), y: 0, slate * shade)
                for i in from..<kit.props.positions.count {
                    kit.props.positions[i].y = roof(SIMD2(kit.props.positions[i].x, kit.props.positions[i].z))
                }
            }
            for i in ring.indices {
                let a = ring[i], b = ring[(i + 1) % ring.count]
                let va = simd_dot(a - box.centre, across), vb = simd_dot(b - box.centre, across)
                let stops = va * vb < 0 ? [a, a + (b - a) * (va / (va - vb)), b] : [a, b]
                for (q, r) in zip(stops, stops.dropFirst()) where max(roof(q), roof(r)) > eaves + 0.05 {
                    kit.props.panel(SIMD3(q.x, eaves, q.y), SIMD3(r.x, eaves, r.y), SIMD3(q.x, roof(q), q.y), SIMD3(r.x, roof(r), r.y), stone * 0.94)
                }
            }
            // The tower at the end nearer a street.
            func gap(_ q: SIMD2<Float>) -> Float { (city.streets.nearest(q, within: 60).map { $0.dist - $0.halfWidth }) ?? 60 }
            let endA = box.centre + box.axis * box.half.x, endB = box.centre - box.axis * box.half.x
            let towardsA: Float = gap(endA) <= gap(endB) ? 1 : -1
            let side = min(max(box.half.y * 1.1, 4.5), 7.5)
            let tc = box.centre + box.axis * (towardsA * (box.half.x - side * 0.45))
            let towerTop = eaves + rise + 9
            kit.props.box(SIMD3(tc.x, base, tc.y), SIMD3(side, towerTop - base, side), yaw: box.yaw, stone * 0.97)
            // Belfry openings, a parapet, and the spire.
            for k in 0..<4 {
                let a = box.yaw + Float(k) * .pi / 2
                let dir = SIMD2(cos(a), -sin(a))
                let f = tc + dir * (side / 2 + 0.05)
                let t = SIMD2(-dir.y, dir.x)
                for o: Float in [-0.9, 0.9] {
                    let c = f + t * o
                    kit.props.panel(SIMD3(c.x - t.x * 0.35, towerTop - 4.2, c.y - t.y * 0.35), SIMD3(c.x + t.x * 0.35, towerTop - 4.2, c.y + t.y * 0.35),
                                    SIMD3(c.x - t.x * 0.35, towerTop - 1.4, c.y - t.y * 0.35), SIMD3(c.x + t.x * 0.35, towerTop - 1.4, c.y + t.y * 0.35), dark)
                }
            }
            kit.props.box(SIMD3(tc.x, towerTop, tc.y), SIMD3(side + 0.4, 0.6, side + 0.4), yaw: box.yaw, stone * 1.05)
            kit.props.prism(SIMD3(tc.x, towerTop + 0.6, tc.y), r0: side * 0.5, r1: 0.05, height: side * 2.4, sides: 8, slate * 0.95)
        }

        /// In front of a house beside the road: a low brick wall at the back of the pavement and a hedge behind it,
        /// so there's a front garden between the pavement and the house, as there is on Queenstown Road.
        private static func frontGarden(_ kit: inout Kit, _ w: WorldModel, _ city: CityWorld, _ b: CityWorld.Building, _ ring: [SIMD2<Float>], front: Float, hash h: UInt32,
                                        look: CityLook) {
            let box = obb(ring)
            let across = SIMD2(-box.axis.y, box.axis.x) * front
            let facade = box.centre + across * box.half.y
            // Only along the roads you ride, where the gap to the road's edge leaves room for a garden.
            guard let r = w.index.nearest(facade, within: 26) else { return }
            let gap = r.dist - RouteMap.halfWidth
            let pavement: Float = 2.1
            guard gap > pavement + 0.8 else { return }
            let setback = min(gap - pavement, 5)
            let brick = look.c("garden.wall"), cap = look.c("garden.coping"), hedge = look.c("garden.hedge")
            // In lengths of up to 4.8 m, each on the ground at its middle, end to end: one wall (stepping down a slope),
            // broken only by a gate in front of each door.
            let gates = gardenGates(b, half: box.half.x, front: front, look)
            var u: Float = -box.half.x + 0.3
            while u < box.half.x - 0.3 {
                if let gate = gates.first(where: { abs($0 - u) < Self.gate / 2 + 0.005 }) { u = gate + Self.gate / 2 + 0.01; continue }
                let ahead = gates.filter { $0 > u }.min().map { $0 - Self.gate / 2 - u } ?? .greatestFiniteMagnitude
                let len = min(4.8, box.half.x - 0.3 - u, ahead)
                let a = facade + box.axis * u + across * setback, b = a + box.axis * len
                let m = (a + b) / 2
                // Keep side streets and the pavement clear.
                let side = city.streets.nearest(m, within: 12)
                if (side == nil || side!.dist > side!.halfWidth + 1.5), (w.index.nearest(m, within: RouteMap.halfWidth + 2)?.dist ?? 99) > RouteMap.halfWidth + 1.5 {
                    let y = w.ground(m.x, m.y).h
                    kit.props.box(SIMD3(m.x, y - 0.2, m.y), SIMD3(len, 1.0, 0.3), yaw: box.yaw, brick, uv: look.build("garden.wall"))
                    kit.props.box(SIMD3(m.x, y + 0.8, m.y), SIMD3(len, 0.08, 0.38), yaw: box.yaw, cap)
                    if (h &+ UInt32(bitPattern: Int32(u))) % 3 != 0 {
                        let hc = m - across * 0.6
                        kit.props.box(SIMD3(hc.x, y - 0.1, hc.y), SIMD3(len, 1.35, 0.8), yaw: box.yaw, hedge * (0.9 + Float(h % 7) / 30))
                    }
                }
                u += len
            }
        }

        /// How wide a front garden's gate is.
        private static let gate: Float = 1.1

        /// Where a house's doors are along its box (0 its middle), by the facade its front wears (`CityKit.Facade.door`): the
        /// front wall runs along the box, one way or the other by which side it's on (right to left as you face it, as its
        /// facade is laid), a door in each of its bays.
        private static func gardenGates(_ b: CityWorld.Building, half: Float, front: Float, _ look: CityLook) -> [Float] {
            guard let name = look.style(b.style)?.front, let f = look.kit.facades[name], let door = f.door else { return [] }
            let bays = Landmarks.facadeBays(2 * half, spacing: Float(f.bay)), way: Float = front < 0 ? 1 : -1
            let at = 1 - Float(door)
            return (0..<Int(bays)).map { k -> Float in
                let along = (Float(k) + at) / bays
                return way * (2 * along - 1) * half
            }
        }

        // MARK: Trees, lakes

        /// `note` hears where each tree stands near a road (the clash check, and `StreetDetail.occupancy`); with
        /// `positionsOnly` that's all it does, and no tree is built.
        static func trees(_ w: WorldModel, _ site: Site, _ city: CityWorld, clip: (lo: SIMD2<Float>, hi: SIMD2<Float>)? = nil, keep: Float = 1,
                          positionsOnly: Bool = false, note: ((Footprint) -> Void)? = nil, _ add: (Kit, Kit, SIMD2<Float>) -> Void) {
            var cells: [SIMD2<Int32>: (kit: Kit, far: Kit, centre: SIMD2<Float>)] = [:]
            let hw = RouteMap.halfWidth
            // Race furniture wins (RaceZones): no tree stands in its band.
            let zones = RaceZones.of(w)
            // Nor in the mapped street furniture, walls, fences and railings (StreetDetail): those come first. (A
            // hedge can have a tree in it.)
            let lines = RaceZones.enabled ? StreetDetail.Occupancy(StreetDetail.placed(w, site, city).filter { $0.kind != "hedge" }) : StreetDetail.Occupancy()
            var n = 0
            // The sights: landmarks the rider should see from the road (the book's `sight`). Trees that would stand
            // between the road and one of them are thinned to a third, and round a landmark the book keeps clear of trees
            // (`clearTrees`) there are none, so what's behind it shows.
            func place(_ t: CityWorld.Tree) {
                let p = t.at
                let h = hash(p)
                // Full detail only for the trees you pass close by; the rest (whole woods, in the parks) the simple tree.
                let reach = CityTrees.reach(t.height, keep: keep)
                let roadDist = w.index.nearest(p, within: reach)?.dist ?? reach
                let near = roadDist < 28
                // Beyond the middle distance a plane tree is its height, spread and colour: the lightest model.
                let detail = CityTrees.detail(roadDist, height: t.height, keep: keep, table: clip != nil, site.look)
                // On the lighter graphics levels, fewer of the trees away from the road.
                if !near && keep < 1 && Float(h % 1000) / 1000 >= keep { return }
                let scale = 1.6 + Float(h % 100) / 100 * 1.3
                let key = SIMD2(Int32((p.x / 175).rounded(.down)), Int32((p.y / 175).rounded(.down)))
                // Its cell's meshes are added to where they are (`default:`): taken out and put back, they'd be copied whole.
                let fresh = (kit: Kit(), far: Kit(), centre: SIMD2<Float>(Float(key.x) * 175 + 87.5, Float(key.y) * 175 + 87.5))
                let at = SIMD3(p.x, w.ground(p.x, p.y).h - 0.2, p.y)
                let phase = Float(h % 97) / 97
                let trunk = Footprint.round(.trees, "tree", at, radius: t.height > 0 ? min(max(t.height * 0.022, 0.22), 0.5) : 0.4, height: max(t.height, 8))
                if roadDist < hw + 16, lines.blocks(trunk) { return }
                if let note, roadDist < hw + 16 { note(trunk) }
                if positionsOnly { return }
                if t.height > 0 {
                    // Its real height and spread, as surveyed. By size as well as distance: away from the road a small
                    // tree (under 7 m) is hidden behind the first big one or the first house, so beyond 60 m only one
                    // in three of them is drawn; and from far off (the far kit, 400 m and more) only the big trees
                    // show at all, with one small one in six to keep a street's line of them.
                    let small = t.height < 7
                    if small && roadDist > 60 && h % 3 != 0 { return }
                    Landmarks.cityTree(&cells[key, default: fresh].kit.animated, at, kind: t.kind, height: t.height, spread: t.spread, detail: detail, phase: phase, look: site.look)
                    if !small || h % 6 == 0 {
                        Landmarks.cityTree(&cells[key, default: fresh].far.animated, at, kind: t.kind, height: t.height, spread: t.spread, detail: .distant, phase: phase, look: site.look)
                    }
                } else {
                    Landmarks.planeTree(&cells[key, default: fresh].kit.animated, at, scale: scale, detail: detail, phase: phase)
                    Landmarks.planeTree(&cells[key, default: fresh].far.animated, at, scale: scale, detail: .distant, phase: phase)
                }
                n += 1
            }
            let sights = site.placed.filter { $0.kind != Landmarks.islandKind && site.book.landmarks[$0.kind]?.sight != false }.map(\.at)
            let clearings = site.placed.compactMap { pl in site.book.landmarks[pl.kind].flatMap { $0.clearTrees > 0 ? (pl.at, Float($0.clearTrees)) : nil } }
            for var t in city.trees {
                var p = t.at
                if let clip, p.x < clip.lo.x || p.x > clip.hi.x || p.y < clip.lo.y || p.y > clip.hi.y { continue }
                guard let road = w.index.nearest(p, within: 60) else {
                    if city.inRiver(p) || city.inLandmark(p, margin: 1) || city.buildingsIndex.contains(p) { continue }
                    // Every mapped tree near the course; further off (out of reach of the ride, or a corner of the map
                    // you'll only see from above) two in five, which still reads as the same woods.
                    if w.index.nearest(p, within: 450) == nil && hash(p) % 5 >= 2 { continue }
                    place(t)
                    continue
                }
                if road.dist < hw + 2.4 {
                    // The ridden road is one width everywhere, and the real street is often narrower: a surveyed tree
                    // that would stand in the carriageway or the kerb is a kerbside tree, and stands on the pavement
                    // on its own side. (Unsurveyed ones, which may be a wood's filling, are left out.)
                    guard t.height > 0 else { continue }
                    let right = SIMD2(-road.direction.y, road.direction.x)
                    p += right * (road.side < 0 ? -1 : 1) * (hw + 2.6 - road.dist)
                    t.at = p
                }
                if city.inRiver(p) || city.inLandmark(p, margin: 1) || city.buildingsIndex.contains(p) { continue }
                if site.placed.contains(where: { pl in pl.rects.contains { $0.contains(p, margin: 1) } }) { continue }
                if clearings.contains(where: { simd_distance(p, $0.0) < $0.1 }) { continue }
                if road.dist < zones.maxReach + 3, zones.blocks(w, p, radius: 0.5) { continue }
                if road.dist < 16 {
                    let right = SIMD2(-road.direction.y, road.direction.x)
                    let foot = p - right * road.side
                    let toTree = simd_normalize(p - foot)
                    var inTheWay = false
                    for s in sights {
                        let d = simd_distance(s, foot)
                        guard d < 700 else { continue }
                        let toSight = (s - foot) / d
                        if simd_dot(toSight, toTree) > 0.5 { inTheWay = true; break }
                    }
                    if inTheWay && hash(p) % 3 != 0 { continue }
                }
                place(t)
            }
            for (_, cell) in cells { add(cell.kit, cell.far, cell.centre) }
            if LaunchFlags.perf { print("[city] \(n) trees") }
        }

        static func lakes(_ w: WorldModel, _ city: CityWorld, _ water: inout MeshData) {
            for (i, lake) in city.lakes.polys.enumerated() where i < w.lakeLevels.count {
                water.cap(lake.pts, y: w.lakeLevels[i], .one)
            }
        }

        // MARK: Streets and walls

        /// Every street within sight of the road, as a ribbon of tarmac laid on the ground with a pale kerb each
        /// side (in open parkland a worn verge), so the city's roads are roads (the terrain's own colouring is too coarse to carry a 7 m street).
        /// Where a street meets the ridden road it runs on to the road's edge (under its pavement); over the river it
        /// isn't drawn.
        ///
        /// The ribbon lies on the ground as the terrain draws it (`DrawnGround`), across it as well as along it: its kerbs,
        /// its edges and its middle each at the drawn ground's height, a few centimetres up, and its pieces shorter where
        /// the ground bends, so the terrain never rises through it. (Laid flat across at the height of its middle,
        /// every 8 m, a street across a slope or over a rise would sink under the ground in patches, and seem to stop
        /// dead.)
        static func streets(_ w: WorldModel, _ city: CityWorld, _ look: CityLook, clip: (lo: SIMD2<Float>, hi: SIMD2<Float>)? = nil, _ add: (Kit, SIMD2<Float>) -> Void) {
            let tarmac = look.c("street"), tarmacL = look.c("street.light"), kerb = look.c("street.kerb"), verge = look.c("street.verge")
            let hw = RouteMap.halfWidth
            let drawn = DrawnGround(w)
            let lift: Float = 0.07
            var cells: [SIMD2<Int32>: (kit: Kit, centre: SIMD2<Float>, n: Int)] = [:]
            var segments = 0
            // Where a street isn't drawn: on the ridden road (its tarmac runs on just under the road's edge, where the road
            // and its pavement cover it) and over the water.
            func stopped(_ p: SIMD2<Float>) -> Bool {
                if let hit = w.index.nearest(p, within: hw + 0.5), hit.dist < hw - 0.3 { return true }
                return city.inRiver(p) || (!city.lakes.isEmpty && city.lakes.contains(p))
            }
            for st in city.nearStreets where st.line.count >= 2 {
                let hwS = st.halfWidth
                // Across the street: the kerbs' outer edges, the tarmac's edges and its middle.
                let across: [Float] = [-(hwS + 0.5), -hwS, 0, hwS, hwS + 0.5]
                for i in 0..<(st.line.count - 1) {
                    let a = st.line[i], b = st.line[i + 1]
                    let l = simd_distance(a, b)
                    guard l > 0.3 else { continue }
                    // On the setup screen's table nothing runs off its edge.
                    if let clip, any(simd_min(a, b) .< clip.lo) || any(simd_max(a, b) .> clip.hi) { continue }
                    let d = (b - a) / l
                    let n = SIMD2(-d.y, d.x)
                    // A park road has no kerb: a worn verge, running into the tarmac's edge, no higher than the road. Asked at
                    // the stretch's two ends, and along it only where the park's edge crosses it.
                    let park0 = city.inParkland(a), park1 = city.inParkland(b)
                    func park(_ p: SIMD2<Float>) -> Bool { park0 == park1 ? park0 : city.inParkland(p) }
                    // A cross-section at `t`: each of `across` at the drawn ground's height, `lift` over it (the kerbs' outer
                    // edges 2 cm more), and both ends of a stretch raised where the ground between them (every metre and a
                    // half) would come through it.
                    func section(_ t: Float) -> [SIMD3<Float>] {
                        let p = a + d * t
                        let kerbUp: Float = park(p) ? 0 : 0.02
                        var y = across.enumerated().map { k, o in drawn.at(p + n * o) + lift + (k == 0 || k == 4 ? kerbUp : 0) }
                        for k in 0..<(across.count - 1) {
                            let o0 = across[k], o1 = across[k + 1]
                            let m = Int(((o1 - o0) / 1.5).rounded(.up))
                            guard m > 1 else { continue }
                            let between = (1..<m).map { drawn.at(p + n * (o0 + (o1 - o0) * Float($0) / Float(m))) + lift }
                            (y[k], y[k + 1]) = StreetSection.over(y[k], y[k + 1], between: between)
                        }
                        return across.indices.map { k in
                            let q = p + n * across[k]
                            return SIMD3(q.x, y[k], q.y)
                        }
                    }
                    // Whether the ground rises to within a couple of centimetres of the straight stretch from t0 to t1.
                    func sags(_ s0: [SIMD3<Float>], _ s1: [SIMD3<Float>], _ t0: Float, _ t1: Float) -> Bool {
                        for f: Float in [0.25, 0.5, 0.75] {
                            let p = a + d * (t0 + (t1 - t0) * f)
                            for (k, o) in across.enumerated() where drawn.at(p + n * o) + 0.02 > s0[k].y + (s1[k].y - s0[k].y) * f {
                                return true
                            }
                        }
                        return false
                    }
                    // The ribbon is a strip: each cross-section's seven vertices (the kerbs' outer and inner edges, the
                    // tarmac's edges and its middle) shared by the stretches either side of it, in the cell its stretch is in.
                    var last: (key: SIMD2<Int32>, t: Float, idx: [UInt32])?
                    var sections = 0
                    func vertices(_ key: SIMD2<Int32>, _ sec: [SIMD3<Float>]) -> [UInt32] {
                        let shade = ((segments + sections / 3) % 2 == 0) ? tarmac : tarmacL
                        sections += 1
                        let inPark = park(SIMD2(sec[2].x, sec[2].z))
                        let outer = inPark ? verge : kerb, inner = inPark ? shade : kerb
                        let at: [(Int, SIMD3<Float>)] = [(0, outer), (1, inner), (1, shade), (2, shade), (3, shade), (3, inner), (4, outer)]
                        return at.map { k, colour in cells[key]!.kit.props.vertex(sec[k], colour) }
                    }
                    func lay(_ t0: Float, _ s0: [SIMD3<Float>], _ t1: Float, _ s1: [SIMD3<Float>]) {
                        let m = (SIMD2(s0[2].x, s0[2].z) + SIMD2(s1[2].x, s1[2].z)) / 2
                        let key = SIMD2(Int32((m.x / 700).rounded(.down)), Int32((m.y / 700).rounded(.down)))
                        if cells.index(forKey: key) == nil { cells[key] = (Kit(), SIMD2(Float(key.x) * 700 + 350, Float(key.y) * 700 + 350), 0) }
                        let i0 = last.flatMap { $0.key == key && abs($0.t - t0) < 1e-4 ? $0.idx : nil } ?? vertices(key, s0)
                        let i1 = vertices(key, s1)
                        // The two kerbs, and the tarmac either side of its middle (in place in the cell's mesh). Where another
                        // street meets this one, a kerb would run across its tarmac: there's none.
                        func across(_ k: Int) -> Bool {
                            let m = (s0[k] + s0[k + 1] + s1[k] + s1[k + 1]) / 4
                            return city.streets.segments(near: SIMD2(m.x, m.z), within: 14)
                                .contains { $0.dist < $0.halfWidth - 0.1 && abs(simd_dot($0.dir, d)) < 0.94 }
                        }
                        let kerbs = (left: !across(0), right: !across(3))
                        for (k, j) in [(0, 1), (2, 3), (3, 4), (5, 6)] where (k != 0 || kerbs.left) && (k != 5 || kerbs.right) {
                            cells[key]!.kit.props.quad(i0[k], i0[j], i1[k], i1[j])
                        }
                        cells[key]!.n += 1
                        last = (key, t1, i1)
                    }
                    // Lays the street from t0 to t1, halving the stretches (to a metre) where the ground bends under them.
                    func run(_ t0: Float, _ s0: [SIMD3<Float>], _ t1: Float, _ s1: [SIMD3<Float>]) {
                        if t1 - t0 > 1.1, sags(s0, s1, t0, t1) {
                            let tm = (t0 + t1) / 2, sm = section(tm)
                            run(t0, s0, tm, sm)
                            run(tm, sm, t1, s1)
                        } else {
                            lay(t0, s0, t1, s1)
                        }
                    }
                    // Along it in steps of up to 8 m, and exactly to where it meets the road or the water (found to 12 cm).
                    var t: Float = 0
                    var was = stopped(a)
                    var prev: (t: Float, s: [SIMD3<Float>])? = was ? nil : (0, section(0))
                    while t < l - 0.01 {
                        let t1 = min(t + 8, l)
                        let now = stopped(a + d * t1)
                        if now != was {
                            var lo = t, hi = t1
                            for _ in 0..<6 {
                                let m = (lo + hi) / 2
                                if stopped(a + d * m) == was { lo = m } else { hi = m }
                            }
                            if was {
                                prev = (hi, section(hi))
                            } else if let p = prev {
                                run(p.t, p.s, lo, section(lo))
                                prev = nil
                            }
                        }
                        if !now {
                            let s1 = section(t1)
                            if let p = prev, t1 - p.t > 0.05 { run(p.t, p.s, t1, s1) }
                            prev = (t1, s1)
                        } else {
                            prev = nil
                        }
                        was = now
                        t = t1
                    }
                    segments += 1
                }
            }
            for (_, c) in cells { add(c.kit, c.centre) }
            if LaunchFlags.perf { print("[city] \(segments) street pieces in \(cells.count) cells") }
        }

        /// One length of the wall round a walled ground: its ends, its foot and its top under the coping.
        struct WallPiece {
            var a: SIMD2<Float>
            var b: SIMD2<Float>
            var base: Float
            var top: Float
        }

        /// The wall round one walled ground in lengths of up to 3 m, as `walls` builds it and `StreetDetail` keeps things out
        /// of it: broken where the road passes (the gates), nothing standing on the carriageway.
        static func wallPieces(_ w: WorldModel, _ ring: [SIMD2<Float>]) -> [WallPiece] {
            let hw = RouteMap.halfWidth
            var out: [WallPiece] = []
            for i in 0..<ring.count {
                let a = ring[i], b = ring[(i + 1) % ring.count]
                let len = simd_distance(a, b)
                guard len > 0.5 else { continue }
                let dir = (b - a) / len
                var s: Float = 0
                while s < len - 0.01 {
                    let piece = min(3.0, len - s)
                    let p0 = a + dir * s, p1 = a + dir * (s + piece)
                    s += piece
                    if let hit = w.index.nearest((p0 + p1) / 2, within: hw + 4), hit.dist < hw + 3.5 { continue }
                    let y0 = w.ground(p0.x, p0.y).h, y1 = w.ground(p1.x, p1.y).h
                    out.append(WallPiece(a: p0, b: p1, base: min(y0, y1) - 0.3, top: max(y0, y1) + 3.4))
                }
            }
            return out
        }

        /// The walls round the walled grounds (the Palace garden): London stock brick with a stone coping, broken
        /// where the road passes (the gates).
        static func walls(_ w: WorldModel, _ city: CityWorld, _ look: CityLook, _ add: (Kit, SIMD2<Float>) -> Void) {
            let brick = look.c("grounds.wall"), coping = look.c("grounds.coping")
            let built = look.build("grounds.wall"), capped = look.build("grounds.coping")
            for ring in city.walls where ring.count >= 3 {
                var kit = Kit()
                var centre = SIMD2<Float>.zero
                var pieces = 0
                for p in wallPieces(w, ring) {
                    let mid = (p.a + p.b) / 2, piece = simd_distance(p.a, p.b)
                    // `box` takes the bottom centre.
                    let yaw = yawFacing((p.b - p.a) / piece)
                    kit.props.box(SIMD3(mid.x, p.base, mid.y), SIMD3(0.5, p.top - p.base, piece + 0.06), yaw: yaw, brick, uv: built)
                    kit.props.box(SIMD3(mid.x, p.top, mid.y), SIMD3(0.7, 0.24, piece + 0.06), yaw: yaw, coping, uv: capped)
                    centre += mid
                    pieces += 1
                }
                if pieces > 0 { add(kit, centre / Float(pieces)) }
                if LaunchFlags.perf, let first = ring.first { print("[city] wall: \(pieces) pieces of \(ring.count) points; first point \(first), ground \(w.ground(first.x, first.y).h)") }
            }
            if LaunchFlags.perf, city.walls.isEmpty { print("[city] no walled grounds in the data") }
        }
    }
}
