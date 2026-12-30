import Foundation
import simd
import BikarCore
import BikarModelKit

/// The ground floors of a city's plain blocks along its streets (city-kit.json: a style's `ground`): shop fronts where the
/// data has shops round about, a plainer front elsewhere, each one of the kit's facades (`CityFacades`) in place of the
/// lowest windows. On a slope each few metres of front stands on its own pavement, as a street of shops steps down a hill.
extension Landmarks.CityBuild {
    /// One building's ground floor, for `walls`: its facade, how high it is, and which of its walls have it.
    struct GroundFloor {
        var look: CityFacades.Look
        var height: Float
        var on: (SIMD2<Float>, SIMD2<Float>) -> Bool
        /// Which facade one of a long wall's fronts (`Fronts`) has, by its hash; the same for all of them without it.
        var each: ((UInt32) -> CityFacades.Look)? = nil

        func one(_ h: UInt32) -> CityFacades.Look { each?(h) ?? look }
    }

    /// The rules, for a whole city (the kit's `ground.*` numbers, in metres): a block at least `ground.least` tall within
    /// `ground.reach` of the road you ride, on its walls that face that road from within `ground.road` of its edge, or a
    /// street from within `ground.street` of its; above Smooth, also those that face the road from as far as `ground.far`, plainer. A low block with a tower on it is as tall as the tower. Where at least
    /// `ground.shops` of the data's shops are within `ground.near` it has one of the style's facades but the last, by where
    /// it stands (the first, whose board the shop's own sign covers, if one of them is on it); elsewhere, the last. A long wall
    /// divided into fronts picks for each of them, and where there are few shops `ground.some` of its fronts still have one.
    struct GroundFloors {
        let w: WorldModel
        let city: CityWorld
        let look: CityLook
        init(_ w: WorldModel, _ city: CityWorld, _ look: CityLook) {
            self.w = w
            self.city = city
            self.look = look
        }

        func of(_ b: CityWorld.Building, _ ring: [SIMD2<Float>]) -> GroundFloor? {
            guard b.kind == 0, !b.period, b.minHeight < 0.5, let names = look.style(b.style)?.ground,
                  let first = names.first, let last = names.last, ring.count >= 3 else { return nil }
            let c = centroid(ring)
            let across = ring.reduce(Float(0)) { max($0, simd_distance($1, c)) }
            guard w.index.nearest(c, within: across + look.n("ground.reach", 150)) != nil else { return nil }
            guard max(b.height, b.carries) >= look.n("ground.least", 9) else { return nil }
            var name = last, shopping = false, named = false, kinds: [Int] = []
            if first != last, let shops = city.detail?.shops {
                let near = look.n("ground.near", 60) + across, enough = Int(look.n("ground.shops", 3))
                let poly = GroundPolygon(ring)
                var n = 0, own = false
                for s in shops {
                    let d = simd_distance_squared(s.at, c)
                    guard d < near * near else { continue }
                    n += 1
                    if d < (across + 1) * (across + 1), poly.contains(s.at - s.out * 0.7) {
                        own = true
                        kinds.append(s.kind)
                    }
                }
                (shopping, named) = (n >= enough, own)
                // (Set back from the road, `ground.far`, it's the plainer front: no shop's goods are made out from there.)
                if !own, w.index.nearest(c, within: across + look.n("ground.road", 20) + RouteMap.halfWidth) == nil { shopping = false }
                if shopping || own { name = own ? first : names[Int((hash(c) >> 9) % UInt32(max(names.count - 1, 1)))] }
            }
            // (Or its zone's shops, by what there is round about.)
            let zone = first == last ? nil : TownPlan.zone(city, c, across: across, in: look, over: kinds)
            if name != last, let zone { name = zone.ground }
            // (A block lower than its ground floor keeps to plain windows.)
            func shops(_ name: String) -> CityFacades.Look? {
                guard var f = look.facade(name) else { return nil }
                if let zone, zone.ground == name { TownPlan.open(&f, zone, city, look) }
                return f
            }
            guard let f = shops(name), b.height >= f.storey * 0.8 else { return nil }
            var out = GroundFloor(look: f, height: f.storey, on: faces)
            let near = w.index.nearest(c, within: across + look.n("ground.road", 20) + RouteMap.halfWidth) != nil
            let some = near ? look.n("ground.some") : 0, fronts = (zone.map { [$0.ground] } ?? Array(names.dropLast())).compactMap(shops).filter { $0.storey == f.storey }
            if !named, !fronts.isEmpty, shopping || some > 0 {
                out.each = { h in shopping || Float((h >> 6) % 100) < some * 100 ? fronts[Int((h >> 13) % UInt32(fronts.count))] : f }
            }
            return out
        }

        /// Whether the wall from `a` to `b` (its building to the left) looks onto a street or the ridden road close by, with
        /// nothing built against it.
        private func faces(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Bool {
            let l = simd_distance(a, b)
            guard l > 3 else { return false }
            let d = (b - a) / l, out = SIMD2(d.y, -d.x), m = (a + b) / 2
            func towards(_ p: SIMD2<Float>, _ dist: Float) -> Bool { simd_dot(p - m, out) > 0.5 * dist }
            var open = false
            let road = max(look.n("ground.road", 20), RoadsideScenes.level == .smooth ? 0 : look.n("ground.far")) + RouteMap.halfWidth
            if let hit = w.index.nearest(m, within: road), towards(hit.foot, hit.dist) { open = true }
            if !open {
                let reach = look.n("ground.street", 10)
                open = city.streets.segments(near: m, within: reach + 10).contains { $0.dist < $0.halfWidth + reach && towards($0.point, $0.dist) }
            }
            return open && !city.buildingsIndex.contains(m + out * 0.7)
        }
    }

    /// Awnings (the kit's part `shop.awning`) over the pictured shop fronts just laid in `kit`, along the road you ride: not
    /// on a shop of the data's own, whose front has its own, nor out over the road, another wall or the street's furniture.
    static func awnings(_ kit: inout Landmarks.Kit, _ w: WorldModel, _ city: CityWorld, look: CityLook) {
        guard !kit.fronts.isEmpty else { return }
        let fronts = kit.fronts
        kit.fronts = []
        guard look.parts["shop.awning"] != nil, RoadsideScenes.level != .smooth else { return }
        let reach = look.n("shop.awning.reach", 1.2)
        let open = CityFacades.Front.whole(fronts) { f in
            let edge = f.middle + f.out * (reach + 0.2)
            guard let road = w.index.nearest(f.middle, within: 40), w.index.nearest(edge, within: RouteMap.halfWidth + 2) == nil, abs(road.height - f.ground) < 4,
                  ![f.a, f.b, f.middle].contains(where: { city.buildingsIndex.contains($0 + f.out * reach) }),
                  !(city.detail?.shops.contains { simd_distance_squared($0.at, f.middle) < 36 } ?? false) else { return false }
            return true
        }
        for f in open where f.shop.awning.count == 2 {
            look.put("shop.awning", &kit, f.awning, tints: ["paint": look.colour(f.shop.awning[0]), "accent": look.colour(f.shop.awning[1])])
        }
    }

    /// A house's ground floor on the side facing its street (the style's `front`): its lowest row of windows, `storey` high,
    /// in that facade. `front` as `frontSide` says it, of the footprint's box.
    static func doorstep(_ b: CityWorld.Building, across: SIMD2<Float>, front: Float, storey: Float, _ look: CityLook) -> GroundFloor? {
        guard let f = look.facade(look.style(b.style)?.front) else { return nil }
        let street = across * front
        return GroundFloor(look: f, height: storey) { a, b in
            let l = simd_distance(a, b)
            guard l > 3 else { return false }
            let d = (b - a) / l
            return simd_dot(SIMD2(d.y, -d.x), street) > 0.9
        }
    }

    // MARK: A wall's rows

    /// A stretch of a wall (`t0` to `t1` of the way along it) with one line of windows: their foot (`y`, whole storeys down
    /// from the top), and the ground its ground floor stands on.
    struct Stretch {
        var t0: Float
        var t1: Float
        var y: Float
        var ground: Float
    }

    /// Where the windows of the wall from `a` to `b` stop: whole storeys down from its top (`y1`), the lowest at or above
    /// the ground (`sill`), and above the ground floor (`floor` high, in `units` bays) if it has one. A long wall is worked
    /// out a few bays at a time, so down a slope the rows follow the ground instead of all stopping at its highest point,
    /// with metres of blank wall under them at the low end; stretches that come out alike are one. `level` is the ground of a
    /// ground floor's bay that has its own (a corner shop's).
    static func rows(_ a: SIMD2<Float>, _ b: SIMD2<Float>, y0: Float, y1: Float, bays: Float, storey: Float, floor: Float = 0, units: Float = 0,
                     sill: ((SIMD2<Float>, SIMD2<Float>) -> Float)?, level: (Int) -> Float? = { _ in nil }) -> [Stretch] {
        guard let sill else { return [Stretch(t0: 0, t1: 1, y: y0, ground: y0)] }
        let pieces = units > 0 ? Int(units) : (bays >= 6 ? Int(bays / 4) : 1)
        let step = units > 0 ? 1 / units : 4 / bays
        func at(_ k: Int) -> Float { k >= pieces ? 1 : Float(k) * step }
        func point(_ t: Float) -> SIMD2<Float> { t <= 0 ? a : (t >= 1 ? b : a + (b - a) * t) }
        var out: [Stretch] = [], levelled = false
        for k in 0..<pieces {
            let t0 = at(k), t1 = at(k + 1)
            let own = units > 0 ? level(k) : nil, ground = own ?? max(sill(point(t0), point(t1)), y0)
            let y = foot(y1, over: ground, y0: y0, storey: storey, floor: floor)
            if let last = out.last, abs(last.y - y) < 0.001, units == 0 || (own != nil || levelled ? last.ground == ground : abs(last.ground - ground) < 0.03) {
                out[out.count - 1].t1 = t1
            } else {
                out.append(Stretch(t0: t0, t1: t1, y: y, ground: ground))
            }
            levelled = own != nil
        }
        return out
    }
}
