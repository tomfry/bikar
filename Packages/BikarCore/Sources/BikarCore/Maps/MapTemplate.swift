import Foundation
#if canImport(simd)
import simd
#endif

/// `bikar map new`: a working map to start from (AGENTS.md, "Make one, step by step"). One loop through the
/// countryside, about 2.8 km, with a named climb and a sprint; its legs add up to the drawn loop and climb as much as
/// they descend, so it checks out as it is. Every number in it is the maker's to change.
public enum MapTemplate {
    public static func make(id: String) throws -> MapWad {
        guard MapText.isIdentifier(id) else { throw MapWadError("“\(id)” isn't a map id: 2–40 of a–z, 0–9 and hyphens") }
        var name = id.split(separator: "-").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
        if MapText.problem(name, .title) != nil { name = "My Map" }

        // An oval, 1.04 km by 0.68 km, taken all the way round (x east, y south, metres).
        let points: [SIMD2<Double>] = (0..<12).map { k in
            let a = Double(k) / 12 * 2 * .pi
            return SIMD2((520 * cos(a)).rounded(), (340 * sin(a)).rounded())
        }
        let box = MapFile.Box(origin: SIMD2(-1000, -1000), size: 2000)
        var route = MapFile.Route(id: "loop", name: name, points: points, legs: [MapFile.Leg(length: 1000, grade: 0)])
        let probe = MapFile(format: MapWad.format, id: id, name: name, author: MapFile.Author(name: "Your Name"),
                            world: MapFile.World(box: box), routes: [route])
        let drawn = RouteDesign(file: probe, route: route).polyline().cum.last ?? 0
        let lap = (drawn * box.size / 10).rounded() * 10
        let climb = 500.0, crest = 200.0, sprint = 250.0, start = 600.0
        route.legs = [
            MapFile.Leg(length: start, grade: 0),
            MapFile.Leg(length: climb, grade: 5, name: "The Climb"),
            MapFile.Leg(length: crest, grade: 0),
            MapFile.Leg(length: climb, grade: -5),
            MapFile.Leg(length: sprint, grade: 0, name: "The Sprint", kind: "sprint"),
            MapFile.Leg(length: lap - start - 2 * climb - crest - sprint, grade: 0),
        ]
        var file = probe
        file.routes = [route]
        file.blurb = "A loop through the countryside with a climb and a sprint. Make it yours: change anything."
        file.license = "CC-BY-4.0"
        file.world.regions = [MapFile.Region(name: "Countryside", biome: "village", centre: .zero, radius: 1500)]
        let theme = JSONValue.object(["time": .string("any"), "weather": .string("any"), "music": .string("driving")])
        return MapWad(files: [MapWad.mapEntry: file.json.prettyData, "theme.json": theme.prettyData])
    }
}
