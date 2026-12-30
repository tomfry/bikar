import Foundation
import simd
import BikarCore

/// Where a map's roads are on the Earth, for the GPS track a ride takes to Strava (`FIT`), so Strava draws the map and
/// counts the climbing as it does for other virtual worlds.
///
/// A map puts itself on the Earth with its world's `geo` (map.json's `world.geo.origin`, `RouteDesign.geoOrigin`): a real
/// place's map at the real latitude and longitude its data's metres are measured from, so its rides land on the real
/// roads; a made-up map at a spot of its own choosing, usually out at sea (the way other virtual worlds put theirs), so
/// every route on it shares one set of coordinates and the same road is in the same place on every ride. A map that
/// gives none sits in open sea to the south-west.
struct MapGeo: Sendable, Equatable {
    /// Latitude and longitude of the point the map's coordinates are measured from (metres east and south of it).
    let origin: SIMD2<Double>
    /// World → map data metres: data = dataLo + (world + centre) / scale × dataSize (`RouteMap.world` inverted).
    let scale: Double
    let centre: SIMD2<Double>
    let dataLo: SIMD2<Double>
    let dataSize: Double

    /// Where a map without a `geo` of its own sits: in open sea.
    static let elsewhere = SIMD2(32.0, -47.0)

    init(design: RouteDesign, route: RouteMap) {
        scale = max(route.scale, 1e-9)
        centre = route.centre
        if design.dataFile != nil {
            dataLo = design.dataLo
            dataSize = design.dataSize
        } else {
            // No map data: the world's own metres, centred on the course.
            dataLo = .zero
            dataSize = scale
        }
        origin = design.geoOrigin ?? Self.elsewhere
    }

    /// Metres east and south of the origin for a point in the ride's world.
    func metres(_ world: SIMD2<Float>) -> SIMD2<Double> {
        dataLo + (SIMD2(Double(world.x), Double(world.y)) + centre) / scale * dataSize
    }

    /// Latitude and longitude (degrees) of a point in the ride's world, to about 10 cm.
    func coordinate(_ world: SIMD2<Float>) -> SIMD2<Double> {
        Self.coordinate(metres: metres(world), origin: origin)
    }

    /// The flat-earth step the London tools (Content/tools/london) use: 110,574 m a degree of latitude, 111,320 × cos(latitude) of longitude.
    static func coordinate(metres m: SIMD2<Double>, origin: SIMD2<Double>) -> SIMD2<Double> {
        let lat = origin.x - m.y / 110_574
        let lon = origin.y + m.x / (111_320 * cos(origin.x * .pi / 180))
        return SIMD2((lat * 1e6).rounded() / 1e6, (lon * 1e6).rounded() / 1e6)
    }
}

/// The ride's place on the Earth as it goes: the course's roads laid out in the background (the same `RouteMap` the 3D
/// view draws), then each second where you are on them as a latitude and longitude. Until the roads are ready (a
/// second or two) there's no position, as with a GPS that hasn't found the sky yet.
@MainActor
public final class RideTrack {
    private var map: (route: RouteMap, geo: MapGeo)?

    /// Whether the road runs on without a sharp bend (tighter than about 80 m) for `length` metres from `distance`; false until
    /// the roads are ready.
    public func isStraight(from distance: Double, for length: Double, in course: Course) -> Bool {
        map.map { Self.isStraight($0.route, from: distance, for: length, in: course) } ?? false
    }

    nonisolated static func isStraight(_ route: RouteMap, from distance: Double, for length: Double, in course: Course) -> Bool {
        let step = 20.0
        var was: SIMD3<Float>?
        for d in stride(from: distance, through: distance + length, by: step) {
            let f = route.frame(min(d, course.totalLength), in: course).forward
            if let was, simd_dot(simd_normalize(was), simd_normalize(f)) < cos(Float(step / 80)) { return false }
            was = f
        }
        return true
    }

    public init(base: Course, design: RouteDesign) {
        Task { [weak self] in
            let built = await Task.detached(priority: .utility) { () -> (RouteMap, MapGeo) in
                let route = RouteMap.build(base: base, design: design)
                return (route, MapGeo(design: design, route: route))
            }.value
            self?.map = built
        }
    }

    /// Solo: a course distance, with the forks as chosen so far.
    public func coordinate(distance d: Double, in course: Course) -> SIMD2<Double>? {
        guard let map else { return nil }
        let p = map.route.point(d, in: course)
        return map.geo.coordinate(SIMD2(p.x, p.z))
    }

    /// A set lap (riding with others): a road (-1 the main one) and how far along it.
    public func coordinate(line: Int, s: Double) -> SIMD2<Double>? {
        guard let map else { return nil }
        let p = map.route.frame(line: line, s: s).pos
        return map.geo.coordinate(SIMD2(p.x, p.z))
    }
}
