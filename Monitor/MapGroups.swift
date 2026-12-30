import Foundation
import BikarCore

/// A map and the courses on it. A map is a world: one of Bikar's own packs (Velora, London, Richmond Park) or a map
/// file a rider added. A course is a route on a map: what a rider's state, a race and a lap record name by its
/// network number or id (the code's `RouteDesign`, `MapLibrary`'s entries). Bikar Server shows every course under
/// its map.
struct MapGroup: Identifiable, Sendable {
    enum Kind: Sendable {
        /// One of Bikar's own maps (a pack in Content/Maps).
        case builtIn
        /// A map file a rider added. The server hasn't got it: it knows only the network number its riders share.
        case file
        /// Courses the server doesn't know that aren't on a map file (a map downloaded from bikar.app, say).
        case other
    }

    /// The pack's folder name (`velora`, `london`, `richmond`), `file-<n>` or `other`.
    var id: String
    var name: String
    var kind: Kind
    /// Its courses open for riding with others, in its map.json's order. Empty for a map the server hasn't got.
    var courses: [RouteDesign] = []
    /// The network numbers its riders go by: its courses' own, or the one a map file's riders share.
    var indexes: [Int]

    func riders(_ all: [RiderRow]) -> [RiderRow] { all.filter { indexes.contains($0.mapIndex) } }
}

enum MapGroups {
    /// Bikar's own maps, in maps.json's order, each with its courses (`BuiltInPacks.pack(of:)` says which map a
    /// course is on).
    static let builtIn: [MapGroup] = {
        var out: [MapGroup] = []
        for d in MapLibrary.multiplayer {
            let pack = BuiltInPacks.pack(of: d)
            let id = pack?.name ?? "course-\(d.id)"
            if let i = out.firstIndex(where: { $0.id == id }) {
                out[i].courses.append(d)
                out[i].indexes.append(d.index)
            } else {
                out.append(MapGroup(id: id, name: pack?.file.name ?? d.name, kind: .builtIn, courses: [d], indexes: [d.index]))
            }
        }
        return out
    }()

    /// Each course's place in the order maps and courses are shown: map by map, each map's courses in order.
    private static let rank: [Int: Int] = {
        var r: [Int: Int] = [:]
        for (i, d) in builtIn.flatMap(\.courses).enumerated() { r[d.index] = i }
        return r
    }()

    private static func builtInGroup(_ index: Int) -> MapGroup? { builtIn.first { $0.indexes.contains(index) } }

    /// The map a course is on, by the course's network number: one of Bikar's own, a map file by the number its riders
    /// share, or the courses the server doesn't know.
    static func group(ofCourse index: Int) -> MapGroup {
        if let g = builtInGroup(index) { return g }
        if CustomMapNet.channels.contains(index) {
            return MapGroup(id: "file-\(index)", name: "Map file \(index)", kind: .file, indexes: [index])
        }
        return MapGroup(id: "other", name: "Other maps", kind: .other, indexes: [index])
    }

    /// Bikar's own maps, then any map riders are on that the server hasn't got.
    static func all(riders: [RiderRow]) -> [MapGroup] {
        var out = builtIn
        for i in Set(riders.map(\.mapIndex)).sorted() where builtInGroup(i) == nil {
            let g = group(ofCourse: i)
            if let k = out.firstIndex(where: { $0.id == g.id }) { out[k].indexes.append(i) } else { out.append(g) }
        }
        return out
    }

    /// The name of the map a course is on.
    static func mapName(ofCourse index: Int) -> String { group(ofCourse: index).name }
    static func mapName(of design: RouteDesign) -> String {
        BuiltInPacks.pack(of: design)?.file.name ?? builtInGroup(design.index)?.name ?? design.name
    }

    /// A course's name, by its network number ("Not known here" on a map the server hasn't got).
    static func courseName(_ index: Int) -> String {
        if let d = MapLibrary.find(index: index) { return d.name }
        return CustomMapNet.channels.contains(index) ? "Not known here" : "Course \(index)"
    }

    /// "Velora › Lakeside Loop": a course and the map it's on.
    static func place(_ design: RouteDesign) -> String { "\(mapName(of: design)) › \(design.name)" }

    /// The same by network number: "Map file 87" alone where the server hasn't got the map (it can't tell which of
    /// the file's courses it is).
    static func place(index: Int) -> String {
        if let d = MapLibrary.find(index: index) { return place(d) }
        let g = group(ofCourse: index)
        return g.kind == .file ? g.name : "\(g.name) › \(courseName(index))"
    }

    /// A line that starts with a course's name ("Lakeside Loop · 3 laps", an event's subtitle) with its map before it:
    /// "Velora › Lakeside Loop · 3 laps".
    static func onMap(_ line: String, _ design: RouteDesign?) -> String {
        guard let design, line.hasPrefix(design.name) else { return line }
        return "\(mapName(of: design)) › \(line)"
    }

    /// The course a race is on: its event's, or (a private race) the one its riders are on.
    static func course(of race: RaceView) -> RouteDesign? {
        race.event?.design ?? race.riders.first.flatMap { MapLibrary.find(index: $0.mapIndex) }
    }

    /// Courses by id, grouped under their maps in the maps' order (ids the server doesn't know are left out).
    static func grouped(ids: [String]) -> [(map: MapGroup, courses: [RouteDesign])] {
        let wanted = Set(ids)
        return builtIn.compactMap { m in
            let cs = m.courses.filter { wanted.contains($0.id) }
            return cs.isEmpty ? nil : (m, cs)
        }
    }

    /// "London: London Loop · Velora: Lakeside Loop, Figure of Eight": courses by id, under their maps.
    static func summary(ids: [String]) -> String {
        grouped(ids: ids).map { "\($0.map.name): " + $0.courses.map(\.name).joined(separator: ", ") }.joined(separator: " · ")
    }

    /// Riders map by map, each map's courses in order, the furthest round first on each course.
    static func sorted(_ rows: [RiderRow]) -> [RiderRow] {
        rows.sorted { a, b in
            let ra = rank[a.mapIndex] ?? 10_000 + a.mapIndex, rb = rank[b.mapIndex] ?? 10_000 + b.mapIndex
            return ra != rb ? ra < rb : a.progressKm > b.progressKm
        }
    }
}

extension MonitorModel {
    /// The maps with riders on now (a course's riders count for its map).
    var mapsInUse: Int { Set(riders.map { MapGroups.group(ofCourse: $0.mapIndex).id }).count }
}

/// "1 course", "19 courses".
func courseCount(_ n: Int) -> String { "\(n) course\(n == 1 ? "" : "s")" }
