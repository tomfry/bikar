import Foundation
import simd
import BikarCore
import BikarModelKit

/// Numbered bends (AGENTS.md, "structures.json"). A climb known for its hairpins has a sign at each one, on the outside
/// of the bend as you come up to it: the bend's number, counting down to the summit (the last hairpin before the top is
/// 1), and the height you've reached. Where they are is the map's data: each climb's bends listed, foot to summit, so
/// the numbers are the same from every route and for every rider; or, if the map asks, the hairpins found on its
/// roads, each run of them up a climb numbered down to its top.
extension RouteDressing {
    /// A numbered bend: its apex on the map, its number, and how many there are on the climb.
    struct Hairpin: Sendable {
        var apex: SIMD2<Float>
        var number: Int
        var of: Int
    }

    private static let structureBooks = LockedBox<[String: StructureBook?]>([:])

    /// A design's structures.json (its folder's, or its built-in data's), read once; nil for a map without one.
    static func structures(_ design: RouteDesign) -> StructureBook? {
        let key = design.id + "|" + (design.dataFile ?? "")
        if let hit = structureBooks.withLock({ $0[key] }) { return hit }
        var book: StructureBook?
        if let url = MapLife.file(design, "structures.json"), let data = try? Data(contentsOf: url) {
            do { book = try StructureBook.read(data) } catch { print("[structures] \(design.id): structures.json doesn't read: \(error)") }
        }
        let read = book
        structureBooks.withLock { $0[key] = read }
        return read
    }

    private static let hairpinCache = LockedBox<(key: String, pins: [Hairpin])?>(nil)

    /// Every numbered bend of a world: its map's climbs as listed, or found on its roads if the map asks.
    static func hairpins(_ w: WorldModel) -> [Hairpin] {
        if let hit = hairpinCache.withLock({ $0 }), hit.key == w.key { return hit.pins }
        let design = w.design
        var out: [Hairpin] = []
        if let book = structures(design) {
            let route = MapLife.routeID(design)
            for climb in book.climbs where climb.routes.isEmpty || climb.routes.contains(route) {
                let n = climb.bends.count
                for (k, b) in climb.bends.enumerated() { out.append(Hairpin(apex: w.route.world(design.unit(metres: b)), number: n - k, of: n)) }
            }
            if book.climbs.isEmpty, book.findBends { out = found(w) }
        }
        hairpinCache.withLock { $0 = (w.key, out) }
        return out
    }

    /// Where a line of points turns back on itself within about 90 m: where the heading over the 20 m from 55 m before
    /// a point and over the 20 m from 35 m after it are nearly opposite, the line is in a hairpin; the middle point of
    /// each such stretch is its apex (indices into `p`).
    static func apexes(_ p: [SIMD2<Float>]) -> [Int] {
        guard p.count > 2 else { return [] }
        var cum: [Float] = [0]
        for i in 1..<p.count { cum.append(cum[i - 1] + simd_distance(p[i], p[i - 1])) }
        func heading(_ s: Float) -> SIMD2<Float>? {
            guard s >= 0, s + 20 <= cum[cum.count - 1] else { return nil }
            func at(_ d: Float) -> SIMD2<Float> {
                var lo = 0, hi = cum.count - 1
                while lo < hi - 1 { let mid = (lo + hi) / 2; if cum[mid] <= d { lo = mid } else { hi = mid } }
                return p[lo] + (p[hi] - p[lo]) * ((d - cum[lo]) / max(cum[hi] - cum[lo], 1e-4))
            }
            let d = at(s + 20) - at(s)
            return simd_length(d) > 1e-3 ? simd_normalize(d) : nil
        }
        var out: [Int] = []
        var run: [Int] = []
        func close() {
            if !run.isEmpty { out.append(run[run.count / 2]) }
            run = []
        }
        for i in p.indices {
            if let a = heading(cum[i] - 55), let b = heading(cum[i] + 35), simd_dot(a, b) < -0.8 { run.append(i) } else { close() }
        }
        close()
        return out
    }

    /// The hairpins of a world's ridden roads, found from their shape: each run of three or more, no more than 1.2 km
    /// apart along the road and each higher than the last, is a climb's, numbered down to its top.
    static func found(_ w: WorldModel) -> [Hairpin] {
        var out: [Hairpin] = []
        let lines = [w.route.main] + w.route.branches.keys.sorted().map { w.route.branches[$0]! }
        for line in lines where line.length > 200 {
            let step = 5.0
            let ss = Array(stride(from: 0.0, through: line.length, by: step))
            let pts = ss.map { line.position($0) }
            let found = apexes(pts)
            var run: [Int] = []
            func close() {
                if run.count >= 3 {
                    for (k, i) in run.enumerated() { out.append(Hairpin(apex: pts[i], number: run.count - k, of: run.count)) }
                }
                run = []
            }
            for i in found {
                if let last = run.last, ss[i] - ss[last] > 1200 || line.point(ss[i]).y < line.point(ss[last]).y + 8 { close() }
                run.append(i)
            }
            close()
        }
        return out
    }

    /// The board: 1.5 m wide and 1.9 tall, its foot 1.1 m up on two posts, so the number (about a metre high, `bendSign`)
    /// reads from the saddle well before the bend at climbing speed, as Alpe d'Huez's numbered panels do.
    static let bendBoard = (width: Float(1.5), height: Float(1.9), foot: Float(1.1))

    /// The signs of the numbered bends on one chunk of a road: a board on two posts on the outside of each bend, about
    /// 16 m before its apex, facing the rider coming up. The chunk that 16 m mark falls in builds it, where it has room
    /// (`place`): clear of what that chunk has built (a village's houses, a wall), behind the race furniture's band, and
    /// 2 m in from the chunk's ends, where the next chunk's things may stand. It tries a few places along before the
    /// bend, and behind or in front of a kerbside fence, nearest the 16 m mark first.
    static func hairpinSigns(_ ch: inout Chunk, _ w: WorldModel, _ road: Road, _ a: Double, _ b: Double) {
        let pins = hairpins(w)
        guard !pins.isEmpty else { return }
        // Only chunks near a numbered climb look for its bends.
        let mid = road.line.position((a + b) / 2)
        let reach = Float(b - a) / 2 + 60
        let near = pins.filter { simd_distance($0.apex, mid) < reach }
        guard !near.isEmpty else { return }
        let hw = RouteMap.halfWidth
        let zones = RaceZones.of(w)
        let board = bendBoard
        for h in near {
            // Where this road passes the apex (if it does: another road near the climb doesn't), a little either side of
            // this chunk: the sign can fall in this chunk with the apex in the next.
            var best: Float = 9, at = -1.0
            var s = max(a - 40, 0)
            let end = min(b + 40, road.line.length)
            while s < end {
                let d = simd_distance(road.line.position(s), h.apex)
                if d < best { best = d; at = s }
                s += 2.5
            }
            guard at >= 0 else { continue }
            let mark = max(at - 16, 0)
            guard mark >= a, mark < b else { continue }
            // The outside of the bend: away from the way the road is about to turn.
            let f0 = road.frame(mark)
            let ahead = road.line.direction(min(at + 14, road.line.length))
            let turn = f0.d.x * ahead.y - f0.d.y * ahead.x
            let side: Float = turn > 0 ? -1 : 1
            var built = false
            for back in [16.0, 19, 13, 22, 10, 25] {
                let sp = at - back
                guard sp >= 0, sp >= a + 2, sp <= b - 2 else { continue }
                // At hw + 2, else behind a kerbside fence or wall (hw + 2.4 to 2.75), else just in front of it.
                for out: Float in [0, 1.6, -0.35] {
                    let f = road.frame(sp)
                    let band = zones.reach(road: road.id, s0: sp - 1, s1: sp + 1, side: side)
                    let centre = max(hw + 2.0, band + board.width / 2 + 0.3) + out
                    built = place(&ch, w, zones) { c in
                        bendSign(&c, w, f, side: side, centre: centre, number: h.number, height: f.p.y)
                    }
                    if built { break }
                }
                if built { break }
            }
        }
    }

    /// One numbered bend's board on its two posts, `centre` out from the road on `side`, facing the rider coming up.
    private static func bendSign(_ ch: inout Chunk, _ w: WorldModel, _ f: (p: SIMD3<Float>, d: SIMD2<Float>, r: SIMD2<Float>),
                                 side: Float, centre: Float, number: Int, height: Float) {
        let board = bendBoard
        let yaw = yawFacing(f.d)
        let mid = off(f, side, centre)
        let y = groundY(w, mid)
        let grey = Atmosphere.lin(0x55575E)
        let top = board.foot + board.height + 0.1
        for o in [-board.width * 0.36, board.width * 0.36] {
            let p = off(f, side, centre + o)
            let py = groundY(w, p)
            ch.props.box(SIMD3(p.x, py - 0.25, p.z), SIMD3(0.1, y + top - py + 0.25, 0.1), yaw: yaw, grey)
        }
        // The board's back and edge, so it has a thickness and a plain grey back from the other way; the face stands a
        // few centimetres proud of it.
        let toRider = -SIMD3(f.d.x, 0, f.d.y)
        ch.props.box(SIMD3(mid.x, y + board.foot - 0.04, mid.z) + toRider * 0.03,
                     SIMD3(board.width + 0.08, board.height + 0.08, 0.06), yaw: yaw, grey)
        ch.banners.append(Banner(art: .bend(number, String(format: "%.0f M", height)),
                                 position: SIMD3(mid.x, y + board.foot + board.height / 2, mid.z) + toRider * 0.1,
                                 yaw: yaw, width: board.width, height: board.height))
        ch.note(.box(.street, "sign", SIMD3(mid.x, y - 0.25, mid.z), SIMD3(board.width + 0.1, top + 0.25, 0.25), yaw: yaw))
    }
}
