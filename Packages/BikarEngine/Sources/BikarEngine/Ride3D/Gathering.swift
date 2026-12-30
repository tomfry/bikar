import Foundation
import simd
import BikarCore

/// A crowd that gathers round a map's set pieces (crowds.json's `gather`, `CrowdBook.Gather`), as people would round a
/// base in country nobody lives in (Jezero's on Mars): the race's crowds stand only within reach of one, a crowd watches
/// wherever a ridden road passes close, and out on a climb beyond, a group or two stand at its top beside the vehicles
/// they came in. `RouteDressing` builds it and `RaceZones` keeps its ground clear, both from here, so they agree.
enum Gathering {
    struct Rule: Sendable {
        var gather: CrowdBook.Gather
        /// Where its set pieces stand, in the world.
        var sites: [SIMD2<Float>]
        /// The parked vehicles' model references.
        var parked: [String]

        /// Within `within` of one of its set pieces: where the race's crowds may stand.
        func reaches(_ p: SIMD2<Float>) -> Bool { sites.contains { simd_distance($0, p) <= gather.within } }
        /// Within `watch` of one: where a crowd watches the road.
        func watches(_ p: SIMD2<Float>) -> Bool { sites.contains { simd_distance($0, p) <= gather.watch } }
    }

    private static let cache = LockedBox<(key: String, rules: [String: Rule])?>(nil)

    /// The world's rules by country (a biome's name, or "all"), from its map's own crowd: none on a map whose crowd
    /// doesn't gather.
    static func rules(_ w: WorldModel) -> [String: Rule] {
        if let hit = cache.withLock({ $0 }), hit.key == w.key { return hit.rules }
        var out: [String: Rule] = [:]
        let design = w.design
        if let (book, library) = RouteDressing.mapCrowdBook(w) {
            let sites = LandmarkModels.book(design.dataFile)?.book.sites ?? []
            let route = String(design.id.split(separator: "@").first ?? Substring(design.id))
            for (country, crowd) in book.crowds {
                guard let gather = crowd.gather else { continue }
                let at = sites.filter { gather.at.contains($0.kind) && ($0.routes.isEmpty || $0.routes.contains(route)) }
                    .map { w.route.world(design.unit(metres: $0.at)) }
                out[country] = Rule(gather: gather, sites: at, parked: gather.parked.map { $0.contains(":") ? $0 : library + ":" + $0 })
            }
        }
        cache.withLock { $0 = (w.key, out) }
        return out
    }

    /// The rule in a country, if its crowd gathers.
    static func rule(_ w: WorldModel, _ country: Biome) -> Rule? {
        let rules = rules(w)
        guard !rules.isEmpty else { return nil }
        return rules["\(country)"] ?? rules["all"]
    }

    /// The rule where road `road` is at `s` (its own distance).
    static func rule(_ w: WorldModel, _ road: RouteDressing.Road, _ s: Double) -> Rule? {
        rules(w).isEmpty ? nil : rule(w, w.dominant(w.biomeWeights(line: road.id, s: s)))
    }

    /// Whether the 50 m of ridden road `road` from `d` (a multiple of 50, its own distance) pass where a gathering
    /// watches: its middle within `watch` of one of its set pieces. The island's other roads aren't ridden, so nobody
    /// comes out to watch them.
    static func watches(_ w: WorldModel, _ road: RouteDressing.Road, _ d: Double) -> Bool {
        guard road.id < 1000, !rules(w).isEmpty else { return false }
        let mid = min(d + 25, road.line.length)
        return rule(w, road, mid)?.watches(road.line.position(mid)) ?? false
    }

    /// Where the groups stand out on a climb whose top is beyond its gathering's reach: along the road (its own
    /// distance) and which side, the first at the top on the left, the next back down the climb on the right, and so
    /// on (`groups` of them). None for a climb in reach, or in a country whose crowd doesn't gather. `top` is the
    /// climb's top on this road.
    static func groups(_ w: WorldModel, _ road: RouteDressing.Road, top: Double, length: Double) -> [(s: Double, side: Float)] {
        let len = road.line.length
        guard top >= 0, top <= len, let rule = rule(w, road, top), !rule.reaches(road.line.position(top)) else { return [] }
        let back = min(max(length * 0.3, 60), 220)
        let spots: [(Double, Float)] = [(top + 14, -1), (top - back, 1), (top - back * 2, -1), (top + 70, 1)]
        return spots.prefix(rule.gather.groups).filter { $0.0 > 8 && $0.0 < len - 8 }.map { (s: $0.0, side: $0.1) }
    }

    /// The vehicle a group came in, parked behind it: where it stands across the road from the centre line, how much
    /// it's turned from the road's way (its nose swung out, as it pulled off), which of the rule's it is, and its colours.
    static let parkedOut: Float = RouteMap.halfWidth + 9.5
    static let parkedTurn: Float = 0.5
    static func vehicle(_ rule: Rule, at s: Double) -> String? {
        rule.parked.isEmpty ? nil : rule.parked[Int(s / 7) % rule.parked.count]
    }

    /// Its colours (the rule's `tints`, one set for each by where it's parked; its own, without them).
    static func tints(_ rule: Rule, at s: Double) -> [String: SIMD3<Float>] {
        rule.gather.tints.isEmpty ? [:] : rule.gather.tints[Int(s / 7) % rule.gather.tints.count]
    }
}
