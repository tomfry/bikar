import Foundation
import simd
import BikarCore
import BikarModelKit

/// Every road and street near where the map is looking, drawn as flat ribbons laid on the ground exactly as the map
/// draws it, so a road keeps a clean edge however far you zoom instead of turning into the ground texture's pixels.
/// Open country gets tarmac with its verge; a city's streets are pale, as on the drawn map, until the ground is
/// painted close in, and then tarmac with a kerb and a pavement either side. Built with the finer ground patch, off
/// the main thread, in table units; each layer is its own mesh so the view can lift it clear of the ground.
enum MapRoads {
    /// One road's centreline in world metres, its own height where it has one (the island's roads, which cross the
    /// sea and each other on bridges), its half width and its bounds.
    struct Line: Sendable {
        var pts: [SIMD2<Float>]
        var h: [Float]
        var halfWidth: Float
        var lo: SIMD2<Float>
        var hi: SIMD2<Float>
        /// A path through a park: gravel, no kerbs.
        var path = false

        init(_ pts: [SIMD2<Float>], h: [Float] = [], halfWidth: Float, path: Bool = false) {
            self.pts = pts
            self.h = h
            self.halfWidth = halfWidth
            self.path = path
            var lo = pts.first ?? .zero, hi = lo
            for p in pts { lo = simd_min(lo, p); hi = simd_max(hi, p) }
            self.lo = lo
            self.hi = hi
        }
    }

    /// How the roads look: a city's streets as the drawn map shows them (pale), a city's streets on painted ground
    /// (tarmac, kerbs, pavements), country roads (tarmac and verge), or the island's roads as its drawn map draws
    /// them (`MapChart`: cream in a dark casing, back roads paler, bridges and tunnels in their own colours), so
    /// the ribbons take over from the map's own roads without a change but their sharpness.
    enum Look: Sendable { case mapStreets, cityStreets, country, chart }

    /// The roads a world's map draws: a real city's every street, or every road of the course's map.
    static func lines(_ w: WorldModel) -> [Line] {
        let design = w.design
        if let city = w.city {
            guard let data = CityData.load(design) else { return [] }
            let k = Float(w.route.scale / design.dataSize)
            return data.streets.compactMap { s in
                guard s.line.count >= 2 else { return nil }
                let pts = s.line.map { w.route.world(design.unit(metres: $0)) }
                let hw = Float(s.halfWidth) * k
                let mid = pts[pts.count / 2]
                return Line(pts, halfWidth: hw, path: hw < 3 && city.greens.contains(mid))
            }
        }
        return w.route.lines.map { Line($0.line.xz, h: $0.line.h, halfWidth: RouteMap.halfWidth) }
    }

    /// The ground as the map draws it, for laying the ribbons on: its height (world metres) and normal at a point.
    struct Ground {
        let height: (SIMD2<Float>) -> Float
        let normal: (SIMD2<Float>) -> SIMD3<Float>
    }

    /// The ribbons for every line that crosses `box` (world metres): one mesh per layer, lowest first. `spacing` is
    /// the longest step along a road (so the ribbon follows the ground's folds); `minHalf` the narrowest half width
    /// drawn, so far out a road is still a line on screen; `light` turns the ground's normal into the brightness the
    /// ground under it is drawn with, and `tone` finishes a colour as the ground's is (the island's drawn map deepens
    /// its colours).
    static func build(_ lines: [Line], look: Look, world w: WorldModel, d: MapData, box: (lo: SIMD2<Float>, hi: SIMD2<Float>),
                      spacing: Float, minHalf: Float, ground: Ground, light: (SIMD3<Float>) -> Float,
                      tone: (SIMD3<Float>) -> SIMD3<Float> = { $0 }) -> [MeshData] {
        let layerCount = look == .cityStreets ? 3 : (look == .country || look == .chart ? 2 : 1)
        var layers = [MeshData](repeating: MeshData(), count: layerCount)
        let lift = SIMD3<Float>(0, 0.002, 0)   // the fine ground's own lift above its samples
        let vlen = Float(RoutePolyline.step)
        for line in lines {
            let hw0 = line.halfWidth
            // A footpath that would have to be drawn several times its width to show is left to the drawn map.
            if hw0 < 3, minHalf > hw0 * 2 { continue }
            let hw = max(hw0, minHalf)
            let margin = hw + 8
            guard line.hi.x >= box.lo.x - margin, line.lo.x <= box.hi.x + margin,
                  line.hi.y >= box.lo.y - margin, line.lo.y <= box.hi.y + margin else { continue }
            // The layers: (half width, colour at a point), lowest first.
            var specs: [(half: Float, col: (SIMD2<Float>) -> SIMD3<Float>)] = []
            switch look {
            case .mapStreets:
                let fill = Atmosphere.lin(line.path ? 0xE4DFD0 : (hw0 >= 6 ? 0xF6ECCC : 0xECE9E0)) * d.fabricIntensity
                specs = [(hw, { _ in fill })]
            case .cityStreets:
                if line.path {
                    let gravel = Atmosphere.lin(0xBDB296)
                    specs = [(0, { _ in .zero }), (0, { _ in .zero }), (hw, { _ in gravel })]
                } else {
                    let pave = Atmosphere.lin(0xB2AEA4), kerb = Atmosphere.lin(0xD6D2C8), tar = Atmosphere.lin(0x46484E)
                    let walk: Float = hw0 >= 3.5 ? 2.4 : 1.3
                    specs = [(hw + walk, { _ in pave }), (hw + 0.3, { _ in kerb }), (hw, { _ in tar })]
                }
            case .country:
                let verge: (SIMD2<Float>) -> SIMD3<Float> = { p in
                    let b = w.dominant(w.fields.sample(p).weights)
                    return WorldModel.vergeColor(b, aboveSnowline: false)
                }
                let tar: (SIMD2<Float>) -> SIMD3<Float> = { p in
                    if w.inTunnel(p) { return Atmosphere.lin(0x120C22) }
                    // Gravel, setts, planks and concrete show as their own colour (the ground under them matches).
                    return WorldModel.roadColor(w.roadSurface(at: p, height: w.index.nearest(p, within: 6)?.height),
                                                w.dominant(w.fields.sample(p).weights))
                }
                specs = [(hw + max(1.8, hw * 0.3), verge), (hw, tar)]
            case .chart:
                // As `MapChart.drawVectors` strokes them.
                func kind(_ p: SIMD2<Float>) -> Int {
                    if w.inTunnel(p) { return 5 }
                    switch w.roadSurface(at: p) {
                    case .tarmac: return 0
                    case .gravel: return 1
                    case .cobbles: return 2
                    case .boardwalk: return 3
                    case .concrete: return 4
                    }
                }
                let casings: [UInt32] = [0x4E4239, 0x9A825E, 0x4E4239, 0x2E2C34, 0x2E2C34, 0x12082A]
                let fills: [UInt32] = [0xFFF6DC, 0xEAD7AE, 0xF2E4C8, 0xC69A68, 0xE8E6E0, 0xC04BFF]
                let fillHalf = max(hw0, minHalf)
                specs = [(fillHalf + max(1.6, minHalf * 0.45), { p in Atmosphere.lin(casings[kind(p)]) }),
                         (fillHalf, { p in Atmosphere.lin(fills[kind(p)]) })]
            }
            // The points inside the box, in runs (a road leaving the box and coming back is two runs), every
            // `spacing` metres or closer: an island road's 5 m samples thinned, a street's nodes filled in.
            let n = line.pts.count
            guard n >= 2 else { continue }
            let own = !line.h.isEmpty
            let every = own ? max(1, Int((spacing / vlen).rounded(.down))) : 1
            var runs: [[(p: SIMD2<Float>, h: Float?)]] = []
            var run: [(p: SIMD2<Float>, h: Float?)] = []
            var startsAtEnd = true
            var ends: [(first: Bool, last: Bool)] = []
            func inside(_ p: SIMD2<Float>) -> Bool {
                p.x >= box.lo.x && p.x <= box.hi.x && p.y >= box.lo.y && p.y <= box.hi.y
            }
            func close(_ atEnd: Bool) {
                if run.count >= 2 { runs.append(run); ends.append((startsAtEnd, atEnd)) }
                run = []
            }
            var i = 0
            var prev: SIMD2<Float>?
            while i < n {
                let p = line.pts[i]
                if inside(p) {
                    if run.isEmpty { startsAtEnd = i == 0 }
                    // Long street segments are cut so the ribbon follows the ground.
                    if !own, let q = prev, let last = run.last, last.p == q {
                        let len = simd_distance(q, p)
                        if len > spacing {
                            let steps = Int(ceil(len / spacing))
                            for k in 1..<steps { run.append((q + (p - q) * (Float(k) / Float(steps)), nil)) }
                        }
                    }
                    run.append((p, own ? line.h[i] : nil))
                } else if !run.isEmpty {
                    close(false)
                }
                prev = p
                if i == n - 1 { break }
                i = min(i + every, n - 1)
            }
            close(true)
            for (r, e) in zip(runs, ends) {
                for (li, spec) in specs.enumerated() where spec.half > 0 {
                    ribbon(r, half: spec.half, capStart: e.first, capEnd: e.last, capSteps: look == .mapStreets ? 2 : 4,
                           into: &layers[li], d: d, ground: ground, lift: lift, light: light, tone: tone, colour: spec.col)
                }
            }
        }
        return layers
    }

    /// One run of a road as a strip of quads, mitred at its bends, with a rounded end where the road really ends
    /// (so two streets meeting at a corner join without a notch). Either winding: the material is double-sided.
    private static func ribbon(_ run: [(p: SIMD2<Float>, h: Float?)], half: Float, capStart: Bool, capEnd: Bool, capSteps: Int,
                               into m: inout MeshData,
                               d: MapData, ground: Ground, lift: SIMD3<Float>, light: (SIMD3<Float>) -> Float,
                               tone: (SIMD3<Float>) -> SIMD3<Float>,
                               colour: (SIMD2<Float>) -> SIMD3<Float>) {
        let n = run.count
        func perp(_ v: SIMD2<Float>) -> SIMD2<Float> { SIMD2(-v.y, v.x) }
        func dir(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> SIMD2<Float> {
            let v = b - a
            let l = simd_length(v)
            return l > 1e-4 ? v / l : SIMD2(1, 0)
        }
        func vertex(_ q: SIMD2<Float>, own: Float?, col: SIMD3<Float>) -> UInt32 {
            var y = ground.height(q)
            if let own { y = max(y, own) }
            let c = tone(simd_clamp(col * light(ground.normal(q)), .zero, SIMD3(repeating: 1)))
            return m.vertex(d.map(q.x, y, q.y) + lift, c)
        }
        var prev: (UInt32, UInt32)?
        for i in 0..<n {
            let p = run[i].p
            let din = i > 0 ? dir(run[i - 1].p, p) : dir(p, run[1].p)
            let dout = i < n - 1 ? dir(p, run[i + 1].p) : din
            var mdir = perp(din + dout)
            if simd_length(mdir) < 1e-3 { mdir = perp(din) }
            mdir = simd_normalize(mdir)
            let stretch = 1 / max(simd_dot(mdir, perp(din)), 0.55)
            let off = mdir * half * stretch
            let col = colour(p)
            let l = vertex(p + off, own: run[i].h, col: col), r = vertex(p - off, own: run[i].h, col: col)
            if let (pl, pr) = prev { m.quad(pl, pr, l, r) }
            prev = (l, r)
        }
        // Rounded ends: a fan round the end, outward (two steps far out, where a street is a few pixels wide).
        func cap(_ i: Int, outward: SIMD2<Float>) {
            let p = run[i].p
            let side = perp(outward)
            let col = colour(p)
            let c = vertex(p, own: run[i].h, col: col)
            var last = vertex(p + side * half, own: run[i].h, col: col)
            for k in 1...capSteps {
                let a = Float(k) / Float(capSteps) * .pi
                let q = p + (side * cos(a) + outward * sin(a)) * half
                let v = vertex(q, own: run[i].h, col: col)
                m.tri(c, last, v)
                last = v
            }
        }
        if capStart { cap(0, outward: dir(run[1].p, run[0].p)) }
        if capEnd { cap(n - 1, outward: dir(run[n - 2].p, run[n - 1].p)) }
    }
}
