import Foundation

/// How much a map places (AGENTS.md, "Limits"): the triangles of the map's own models, each copy in full, that a ride on
/// its busiest route has to build. Each model and the number of copies have limits of their own, and between them they
/// still let a small file ask for billions of triangles; this is the total the check warns about. Bikar's own models
/// (`base:`) aren't counted: a map maker can't make them lighter, and the ride keeps them to a budget itself.
public enum MapPlacedTriangles {
    /// The books that place models, as the check has read them (nil: the map hasn't got the file, or it doesn't read).
    public struct Books: Sendable {
        public var props: MapProps?
        /// scenes/<name>.json, by name.
        public var scenes: [String: PropScene] = [:]
        public var life: LifeBook?
        public var landmarks: LandmarkBook?
        public init() {}
    }

    /// The most any of `routes` (each one's lap, metres, by its id) places. `triangles` are the map's models' in full, and
    /// `lengths` each one's along z in metres (how far apart a bent segment's copies stand, laid end to end).
    public static func most(_ books: Books, triangles: [String: Int], lengths: [String: Double], routes: [String: Double]) -> Int {
        let props = books.props?.props ?? []
        let each = props.map { p -> Int in
            switch p.thing {
            case .model(let m): triangles[m] ?? 0
            case .scene(let s): (books.scenes[s]?.pieces ?? []).reduce(0) { $0 + (triangles[$1.model] ?? 0) }
            case .billboard: 0
            }
        }
        func on(_ list: [String], _ route: String) -> Bool { list.isEmpty || list.contains(route) }
        return routes.map { route, lap in
            var total = 0, copies = 0
            for (p, n) in zip(props, each) {
                // As many as a ride lays, which stops at the limit on copies (`MapProps.copies`).
                let made = min(self.copies(p, on: route, lap: lap, lengths: lengths), MapProps.Limits.standard.copies - copies)
                copies += made
                total += made * n
            }
            for m in books.life?.movers ?? [] where on(m.routes, route) { total += m.count * (triangles[m.model] ?? 0) }
            for p in books.landmarks?.placed ?? [] where on(p.routes, route) { total += triangles[p.model] ?? 0 }
            for s in books.landmarks?.sites ?? [] where on(s.routes, route) {
                total += books.landmarks?.landmarks[s.kind]?.model.flatMap { triangles[$0] } ?? 0
            }
            return total
        }.max() ?? 0
    }

    /// How many copies a placement makes on a ride of `route`.
    static func copies(_ p: MapProps.Placement, on route: String, lap: Double, lengths: [String: Double]) -> Int {
        switch p.place {
        case .at: return 1
        case .scatter(let s): return s.count
        case .along(let a):
            guard a.route == route else { return 0 }
            let share = a.to > a.from ? a.to - a.from : a.to - a.from + 1
            var step = a.every ?? 1
            if a.bend, a.every == nil {
                guard case .model(let m) = p.thing, let length = lengths[m] else { return 0 }
                step = length * p.scale
            }
            return Int(clamped: (share * lap / max(step, a.bend ? 0.5 : 1)).rounded(.up)) * (a.side == .both ? 2 : 1)
        }
    }
}
