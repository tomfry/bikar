import Foundation
import simd
import BikarCore

/// Plan's changes to the map, each one undoable step. A drag first moves what's drawn (`preview…`), then writes once
/// when the mouse comes up (`commit…`), so the undo menu says "Move Point" once, not a hundred times.
extension PlanState {
    /// Selects what was just added, if it's there (the change may have been refused).
    private func select(_ s: PlanSelection) { selection = isValid(s) ? s : nil }

    // MARK: Routes' points

    func previewRoutePoint(_ r: Int, _ i: Int, to p: SIMD2<Double>) {
        guard doc.routes.indices.contains(r), doc.routes[r].points.indices.contains(i) else { return }
        doc.routes[r].points[i] = p
        rebuildCurve(r)
    }

    func commitRoutePoints(_ r: Int, action: String) {
        guard let route = doc.routes[ifAny: r] else { return }
        changeMap(action) { $0[plan: "routes", .index(r), "points"] = .planMetresList(route.points) }
    }

    /// Adds a point on route `r`'s road after control point `after`, and selects it.
    func insertRoutePoint(_ r: Int, after: Int, at p: SIMD2<Double>) {
        guard var route = doc.routes[ifAny: r] else { return }
        let i = min(after + 1, route.points.count)
        route.points.insert(p, at: i)
        changeMap("Add Point") { $0[plan: "routes", .index(r), "points"] = .planMetresList(route.points) }
        selection = .routePoint(r, i)
    }

    func deleteRoutePoint(_ r: Int, _ i: Int) {
        guard var route = doc.routes[ifAny: r], route.points.indices.contains(i) else { return }
        guard route.points.count > 4 else { note = "A route needs at least 4 points."; return }
        route.points.remove(at: i)
        changeMap("Delete Point") { $0[plan: "routes", .index(r), "points"] = .planMetresList(route.points) }
        selection = .routePoint(r, max(i - 1, 0))
    }

    // MARK: Forks' points

    func previewForkPoint(_ r: Int, _ f: Int, _ i: Int, to p: SIMD2<Double>) {
        guard doc.routes.indices.contains(r), doc.routes[r].forks.indices.contains(f),
              doc.routes[r].forks[f].points.indices.contains(i) else { return }
        doc.routes[r].forks[f].points[i] = p
        rebuildCurve(r)
    }

    func commitForkPoints(_ r: Int, _ f: Int, action: String) {
        guard let fork = doc.routes[ifAny: r]?.forks[ifAny: f] else { return }
        changeMap(action) { $0[plan: "routes", .index(r), "forks", .index(f), "points"] = .planMetresList(fork.points) }
    }

    func insertForkPoint(_ r: Int, _ f: Int, after: Int, at p: SIMD2<Double>) {
        guard var fork = doc.routes[ifAny: r]?.forks[ifAny: f] else { return }
        let i = min(max(after + 1, 0), fork.points.count)
        fork.points.insert(p, at: i)
        changeMap("Add Point") { $0[plan: "routes", .index(r), "forks", .index(f), "points"] = .planMetresList(fork.points) }
        selection = .forkPoint(r, f, i)
    }

    func deleteForkPoint(_ r: Int, _ f: Int, _ i: Int) {
        guard var fork = doc.routes[ifAny: r]?.forks[ifAny: f], fork.points.indices.contains(i) else { return }
        fork.points.remove(at: i)
        changeMap("Delete Point") { $0[plan: "routes", .index(r), "forks", .index(f), "points"] = .planMetresList(fork.points) }
        selection = fork.points.isEmpty ? .fork(r, f) : .forkPoint(r, f, max(i - 1, 0))
    }

    // MARK: Routes

    /// A new loop round `centre`: eight points, a flat lap whose one leg is the drawn length (it checks out as it is).
    func addRoute(at centre: SIMD2<Double>) {
        let radius = min(max(doc.box.size * 0.08, 450), 4000)
        let points = (0..<8).map { k -> SIMD2<Double> in
            let a = Double(k) / 8 * 2 * .pi
            return centre + SIMD2(cos(a), sin(a)) * radius
        }.map { SIMD2($0.x.rounded(), $0.y.rounded()) }
        let lap = RouteCurve(points: points, startAt: 0).lap
        var n = doc.routes.count + 1
        while doc.routes.contains(where: { $0.id == "route-\(n)" }) { n += 1 }
        let route: JSONValue = .object([
            "id": .string("route-\(n)"), "name": .string("New Route \(n)"),
            "points": .planMetresList(points),
            "legs": .array([.object(["length": .number(lap), "grade": .number(0)])]),
        ])
        changeMap("Add Route") { m in
            var list = m[plan: "routes"]?.planArray ?? []
            list.append(route)
            m[plan: "routes"] = .array(list)
        }
        active = max(doc.routes.count - 1, 0)
        select(.route(active))
    }

    /// Removes route `r`, and what's placed along it and its zones (one undo brings them all back).
    func deleteRoute(_ r: Int) {
        settle()
        guard let route = doc.routes[ifAny: r] else { return }
        guard doc.routes.count > 1 else { note = "A map needs at least one route."; return }
        var m = map
        var list = m[plan: "routes"]?.planArray ?? []
        list.remove(at: r)
        m[plan: "routes"] = .array(list)
        var files: [String: JSONValue] = ["map.json": m]
        if var p = props, let ps = p[plan: "props"]?.planArray {
            let kept = ps.filter { $0[plan: "along", "route"]?.planString != route.id }
            if kept.count != ps.count { p[plan: "props"] = .array(kept); files["props.json"] = p }
        }
        if var t = theme, let zs = t[plan: "zones"]?.planArray {
            let kept = zs.filter { $0[plan: "route"]?.planString != route.id }
            if kept.count != zs.count { t[plan: "zones"] = kept.isEmpty ? nil : .array(kept); files["theme.json"] = t }
        }
        selection = nil
        write(files, action: "Delete Route")
        active = min(r, doc.routes.count - 1)
    }

    func duplicateRoute(_ r: Int) {
        settle()
        guard var copy = map[plan: "routes", .index(r)], let id = doc.routes[ifAny: r]?.id else { return }
        var n = 2
        while doc.routes.contains(where: { $0.id == "\(id)-\(n)" }) { n += 1 }
        copy[plan: "id"] = .string("\(id)-\(n)")
        copy[plan: "name"] = .string((doc.routes[r].name.isEmpty ? id : doc.routes[r].name) + " \(n)")
        copy[plan: "index"] = nil
        changeMap("Duplicate Route") { m in
            var list = m[plan: "routes"]?.planArray ?? []
            list.insert(copy, at: r + 1)
            m[plan: "routes"] = .array(list)
        }
        active = min(r + 1, max(doc.routes.count - 1, 0))
        select(.route(r + 1))
    }

    /// Gives route `r` a new id, and the placements along it and its zones with it.
    func renameRoute(_ r: Int, to newID: String) {
        settle()
        guard let old = doc.routes[ifAny: r]?.id, old != newID else { return }
        guard MapText.isIdentifier(newID) else { note = "A route's id is 2–40 of a–z, 0–9 and hyphens."; return }
        guard !doc.routes.contains(where: { $0.id == newID }) else { note = "Another route already has the id \(newID)."; return }
        var m = map
        m[plan: "routes", .index(r), "id"] = .string(newID)
        var files: [String: JSONValue] = ["map.json": m]
        if var p = props, let ps = p[plan: "props"]?.planArray {
            p[plan: "props"] = .array(ps.map { v in
                var v = v
                if v[plan: "along", "route"]?.planString == old { v[plan: "along", "route"] = .string(newID) }
                return v
            })
            files["props.json"] = p
        }
        if var t = theme, let zs = t[plan: "zones"]?.planArray {
            t[plan: "zones"] = .array(zs.map { v in
                var v = v
                if v[plan: "route"]?.planString == old { v[plan: "route"] = .string(newID) }
                return v
            })
            files["theme.json"] = t
        }
        write(files, action: "Rename Route")
        studio?.routeID = newID
    }

    /// Reverses the way round route `r`: its points, its legs (each the other way, so the profile's mirrored) and its
    /// forks; the start line stays where it is.
    func reverseRoute(_ r: Int) {
        guard let route = doc.routes[ifAny: r], route.forks.isEmpty else {
            note = "Take the forks off first: a route with forks can't be reversed here."
            return
        }
        let pts = Array(route.points.reversed())
        let legs = route.legs.reversed().map { l -> PlanLeg in var l = l; l.grade = l.grade == 0 ? 0 : -l.grade; return l }
        changeMap("Reverse Route") { m in
            m[plan: "routes", .index(r), "points"] = .planMetresList(pts)
            if route.startAt > 0 { m[plan: "routes", .index(r), "startAt"] = JSONValue.planRounded(RouteCurve.wrap(1 - route.startAt), 4) }
            m[plan: "routes", .index(r), "legs"] = legsJSON(Array(legs), replacing: nil)
        }
    }

    // MARK: Regions, hills, lakes, villages, coasts

    static func uniqueName(_ base: String, among names: [String]) -> String {
        var n = names.count + 1
        while names.contains("\(base) \(n)") { n += 1 }
        return "\(base) \(n)"
    }

    func addRegion(at p: SIMD2<Double>) {
        let nearest = doc.regions.min { simd_distance($0.centre, p) < simd_distance($1.centre, p) }
        let radius = (min(max(doc.box.size * 0.12, 200), 20_000) / 10).rounded() * 10
        let region: JSONValue = .object([
            "name": .string(Self.uniqueName("Region", among: doc.regions.map(\.name))),
            "biome": .string(nearest?.biome ?? "village"),
            "centre": .planMetres(p.planCentimetres()), "radius": .number(radius),
        ])
        changeMap("Add Region") { $0.planAppend(region, at: ["world", "regions"]) }
        select(.region(doc.regions.count - 1))
    }

    func addHill(at p: SIMD2<Double>) {
        let s = (min(max(doc.box.size * 0.03, 80), 3000) / 10).rounded() * 10
        let hill: JSONValue = .object(["centre": .planMetres(p.planCentimetres()), "sigma": .array([.number(s), .number(s)]), "height": .number(60)])
        changeMap("Add Hill") { $0.planAppend(hill, at: ["world", "terrain", "hills"]) }
        select(.hill(doc.hills.count - 1))
    }

    func addLake(at p: SIMD2<Double>) {
        let r = min(max(doc.box.size * 0.015, 40), 1000)
        let pts = (0..<8).map { k -> SIMD2<Double> in
            let a = Double(k) / 8 * 2 * .pi
            return (p + SIMD2(cos(a), sin(a) * 0.7) * r).planCentimetres()
        }
        let lake: JSONValue = .object([
            "name": .string(Self.uniqueName("Lake", among: doc.lakes.compactMap(\.name))),
            "points": .planMetresList(pts), "level": .number(-2),
        ])
        changeMap("Add Lake") { $0.planAppend(lake, at: ["world", "terrain", "lakes"]) }
        select(.lake(doc.lakes.count - 1))
    }

    func addVillage(at p: SIMD2<Double>) {
        let v: JSONValue = .object([
            "name": .string(Self.uniqueName("Village", among: doc.villages.map(\.name))), "kind": .string("market"),
            "centre": .planMetres(p.planCentimetres()), "radius": .number(220), "square": .number(30),
        ])
        changeMap("Add Village") { $0.planAppend(v, at: ["world", "villages"]) }
        select(.village(doc.villages.count - 1))
    }

    /// The JSON path of a world item (`world.regions[2]`) for the generic editors.
    func path(of s: PlanSelection) -> [PlanStep]? {
        switch s {
        case .region(let i): ["world", "regions", .index(i)]
        case .hill(let i): ["world", "terrain", "hills", .index(i)]
        case .lake(let i), .lakePoint(let i, _): ["world", "terrain", "lakes", .index(i)]
        case .coast(let i), .coastPoint(let i, _): ["world", "terrain", "coasts", .index(i)]
        case .village(let i): ["world", "villages", .index(i)]
        case .route(let r), .routePoint(let r, _): ["routes", .index(r)]
        case .fork(let r, let f), .forkPoint(let r, let f, _): ["routes", .index(r), "forks", .index(f)]
        case .placement(let i): ["props", .index(i)]
        case .zone(let i): ["zones", .index(i)]
        }
    }

    /// Sets one field of a selected item in map.json (nil removes it).
    func setField(_ s: PlanSelection, _ key: [PlanStep], _ value: JSONValue?, action: String) {
        guard let base = path(of: s) else { return }
        switch s {
        case .placement: changeProps(action) { $0[planPath: base + key] = value }
        case .zone: changeTheme(action) { $0[planPath: base + key] = value }
        default: changeMap(action) { $0[planPath: base + key] = value }
        }
    }

    /// Removes the selected item from its list.
    func delete(_ s: PlanSelection) {
        switch s {
        case .routePoint(let r, let i): deleteRoutePoint(r, i)
        case .forkPoint(let r, let f, let i): deleteForkPoint(r, f, i)
        case .route(let r): deleteRoute(r)
        case .lakePoint(let l, let i):
            guard var lake = doc.lakes[ifAny: l], lake.points.count > 3 else { note = "A lake needs at least 3 points."; return }
            lake.points.remove(at: i)
            changeMap("Delete Point") { $0[plan: "world", "terrain", "lakes", .index(l), "points"] = .planMetresList(lake.points) }
            selection = .lake(l)
        case .coastPoint(let c, let i):
            guard var coast = doc.coasts[ifAny: c], coast.count > 3 else { note = "A coast needs at least 3 points."; return }
            coast.remove(at: i)
            changeMap("Delete Point") { $0[plan: "world", "terrain", "coasts", .index(c)] = .planMetresList(coast) }
            selection = .coast(c)
        case .fork(let r, let f):
            changeMap("Delete Fork") { $0.planRemove(at: ["routes", .index(r), "forks", .index(f)], dropEmpty: true) }
            selection = .route(r)
        case .placement(let i):
            changeProps("Delete \(doc.placements[ifAny: i]?.title.planCapitalised ?? "Placement")") { $0.planRemove(at: ["props", .index(i)]) }
            selection = nil
        case .zone(let i):
            changeTheme("Delete Zone") { $0.planRemove(at: ["zones", .index(i)], dropEmpty: true) }
            selection = nil
        case .region, .hill, .lake, .coast, .village:
            guard let p = path(of: s) else { return }
            let what: String = switch s {
            case .region: "Region"
            case .hill: "Hill"
            case .lake: "Lake"
            case .coast: "Coast"
            default: "Village"
            }
            changeMap("Delete \(what)") { $0.planRemove(at: p, dropEmpty: true) }
            selection = nil
        }
    }

    // MARK: Dragging world items

    func previewMove(_ s: PlanSelection, to p: SIMD2<Double>, from start: PlanDoc) {
        switch s {
        case .region(let i): doc.regions[i].centre = p
        case .hill(let i): doc.hills[i].centre = p
        case .village(let i): doc.villages[i].centre = p
        case .lake(let i):
            let c = Self.centroid(start.lakes[i].points)
            doc.lakes[i].points = start.lakes[i].points.map { $0 + (p - c) }
        case .lakePoint(let l, let i): doc.lakes[l].points[i] = p
        case .coastPoint(let c, let i): doc.coasts[c][i] = p
        case .placement(let i):
            switch doc.placements[i].place {
            case .at: doc.placements[i].place = .at(p)
            case .scatter(_, let r, let n): doc.placements[i].place = .scatter(centre: p, radius: r, count: n)
            default: break
            }
        default: break
        }
    }

    func commitMove(_ s: PlanSelection) {
        let d = doc
        switch s {
        case .region(let i): setField(s, ["centre"], .planMetres(d.regions[i].centre), action: "Move Region")
        case .hill(let i): setField(s, ["centre"], .planMetres(d.hills[i].centre), action: "Move Hill")
        case .village(let i): setField(s, ["centre"], .planMetres(d.villages[i].centre), action: "Move Village")
        case .lake(let i): setField(s, ["points"], .planMetresList(d.lakes[i].points), action: "Move Lake")
        case .lakePoint(let l, _): setField(.lake(l), ["points"], .planMetresList(d.lakes[l].points), action: "Move Point")
        case .coastPoint(let c, _): changeMap("Move Point") { $0[plan: "world", "terrain", "coasts", .index(c)] = .planMetresList(d.coasts[c]) }
        case .placement(let i):
            switch d.placements[i].place {
            case .at(let p): setField(s, ["at"], .planMetres(p), action: "Move \(d.placements[i].title.planCapitalised)")
            case .scatter(let c, _, _): setField(s, ["scatter", "centre"], .planMetres(c), action: "Move \(d.placements[i].title.planCapitalised)")
            default: break
            }
        default: break
        }
    }

    func insertPolygonPoint(_ s: PlanSelection, after: Int, at p: SIMD2<Double>) {
        switch s {
        case .lake(let l), .lakePoint(let l, _):
            guard var lake = doc.lakes[ifAny: l] else { return }
            lake.points.insert(p, at: after + 1)
            changeMap("Add Point") { $0[plan: "world", "terrain", "lakes", .index(l), "points"] = .planMetresList(lake.points) }
            selection = .lakePoint(l, after + 1)
        case .coast(let c), .coastPoint(let c, _):
            guard var coast = doc.coasts[ifAny: c] else { return }
            coast.insert(p, at: after + 1)
            changeMap("Add Point") { $0[plan: "world", "terrain", "coasts", .index(c)] = .planMetresList(coast) }
            selection = .coastPoint(c, after + 1)
        default: break
        }
    }

    // MARK: Placements

    /// A new placement of `ref` (a model's name, `base:<name>`, or a scene's), at a spot, along a route or scattered.
    func addPlacement(ref: String, scene: Bool, how: PlanAdd.How, at p: SIMD2<Double>) {
        var o: [String: JSONValue] = [scene ? "scene" : "model": .string(ref)]
        switch how {
        case .at:
            o["at"] = .planMetres(p)
        case .along:
            guard let (r, u) = nearestRoute(to: p, within: .infinity), let c = curves[ifAny: r] else { return }
            let span = min(0.08, 400 / max(c.length, 1))
            o["along"] = .object([
                "route": .string(doc.routes[r].id), "from": JSONValue.planRounded(u, 4),
                "to": JSONValue.planRounded(RouteCurve.wrap(u + span), 4),
                "every": .number(40), "side": .string("both"), "offset": .number(8),
            ])
        case .scatter:
            o["scatter"] = .object([
                "centre": .planMetres(p), "radius": .number(150), "count": .number(30),
                "seed": .number(Double(Int.random(in: 1...9999))), "scale": .array([.number(0.8), .number(1.2)]),
            ])
        }
        let name = ref.split(separator: ":").last.map(String.init) ?? ref
        changeProps("Add \(name.planCapitalised)") { $0.planAppend(.object(o), at: ["props"]) }
        select(.placement(doc.placements.count - 1))
    }

    func duplicatePlacement(_ i: Int) {
        settle()
        guard var v = props?[plan: "props", .index(i)] else { return }
        if let p = v[plan: "at"]?.planPoint { v[plan: "at"] = .planMetres(p + SIMD2(6, 6)) }
        if let c = v[plan: "scatter", "centre"]?.planPoint { v[plan: "scatter", "centre"] = .planMetres(c + SIMD2(40, 40)) }
        changeProps("Duplicate \(doc.placements[ifAny: i]?.title.planCapitalised ?? "Placement")") { p in
            var list = p[plan: "props"]?.planArray ?? []
            list.insert(v, at: min(i + 1, list.count))
            p[plan: "props"] = .array(list)
        }
        select(.placement(i + 1))
    }

    func previewYaw(_ i: Int, _ yaw: Double) { doc.placements[i].yaw = yaw }

    func commitYaw(_ i: Int) {
        let y = doc.placements[i].yaw
        setField(.placement(i), ["yaw"], JSONValue.planRounded(Self.normalYaw(y), 1), action: "Turn \(doc.placements[i].title.planCapitalised)")
    }

    static func normalYaw(_ y: Double) -> Double {
        var a = y.truncatingRemainder(dividingBy: 360)
        if a < 0 { a += 360 }
        return a
    }

    // MARK: Stretches along a route (along-placements and zones)

    /// Moves one end of a placement's `along` stretch, or a zone's.
    func previewStretch(_ s: PlanSelection, end: StretchEnd, to u: Double) {
        let u = (u * 10_000).rounded() / 10_000
        switch s {
        case .placement(let i):
            guard case .along(let r, var from, var to, let every, let side, let offset, let bend) = doc.placements[i].place else { return }
            if end == .from { from = u } else { to = u }
            doc.placements[i].place = .along(route: r, from: from, to: to, every: every, side: side, offset: offset, bend: bend)
        case .zone(let i):
            if end == .from { doc.zones[i].from = u } else { doc.zones[i].to = u }
        default: break
        }
    }

    func commitStretch(_ s: PlanSelection) {
        switch s {
        case .placement(let i):
            guard case .along(_, let from, let to, _, _, _, _) = doc.placements[i].place else { return }
            changeProps("Change Stretch") { p in
                p[plan: "props", .index(i), "along", "from"] = JSONValue.planRounded(from, 4)
                p[plan: "props", .index(i), "along", "to"] = JSONValue.planRounded(to, 4)
            }
        case .zone(let i):
            let z = doc.zones[i]
            changeTheme("Change Zone") { t in
                t[plan: "zones", .index(i), "from"] = JSONValue.planRounded(z.from, 4)
                t[plan: "zones", .index(i), "to"] = JSONValue.planRounded(z.to, 4)
            }
        default: break
        }
    }

    // MARK: Zones

    /// A zone on route `r` round `u`: a stretch with a hazy look of its own to start from (Look changes it).
    func addZone(route r: Int, at u: Double) {
        guard let route = doc.routes[ifAny: r], let c = curves[ifAny: r] else { return }
        let half = min(0.05, 600 / max(c.length, 1))
        let zone: JSONValue = .object([
            "route": .string(route.id),
            "from": JSONValue.planRounded(RouteCurve.wrap(u - half), 4), "to": JSONValue.planRounded(RouteCurve.wrap(u + half), 4),
            "blend": .number(40),
            "fog": .object(["color": .string("#b8a48a"), "near": .number(80), "far": .number(900)]),
            "sky": .object(["horizon": .string("#d8c4a0")]),
        ])
        changeTheme("Add Zone") { $0.planAppend(zone, at: ["zones"]) }
        select(.zone(doc.zones.count - 1))
    }

    // MARK: Finding things

    /// The route nearest `p` (within `within` metres), and where on its lap.
    func nearestRoute(to p: SIMD2<Double>, within: Double) -> (Int, Double)? {
        var best: (Int, Double, Double)?
        for (r, c) in curves.enumerated() {
            guard let n = c.nearest(to: p), n.distance <= within else { continue }
            if best == nil || n.distance < best!.2 { best = (r, n.u, n.distance) }
        }
        return best.map { ($0.0, $0.1) }
    }
}

enum StretchEnd: Hashable, Sendable { case from, to }

extension JSONValue {
    /// Adds `v` to the end of the list at `path` (made if it isn't there).
    mutating func planAppend(_ v: JSONValue, at path: [PlanStep]) {
        var list = self[planPath: path]?.planArray ?? []
        list.append(v)
        self[planPath: path] = .array(list)
    }

    /// Removes the element at `path`; with `dropEmpty`, a list (and the object holding it) left empty goes too.
    mutating func planRemove(at path: [PlanStep], dropEmpty: Bool = false) {
        self[planPath: path] = nil
        guard dropEmpty, path.count >= 2 else { return }
        let parent = Array(path.dropLast())
        if let a = self[planPath: parent]?.planArray, a.isEmpty {
            self[planPath: parent] = nil
            let grand = Array(parent.dropLast())
            if !grand.isEmpty, let o = self[planPath: grand]?.planObject, o.isEmpty { self[planPath: grand] = nil }
        }
    }
}

extension SIMD2 where Scalar == Double {
    /// To the centimetre.
    func planCentimetres() -> SIMD2<Double> { SIMD2((x * 100).rounded() / 100, (y * 100).rounded() / 100) }
}

extension String {
    var planCapitalised: String { prefix(1).uppercased() + dropFirst() }
}

extension PlanState {
    /// What the pointer is over, in words, with what dragging it does (for the status bar).
    func describe(_ s: PlanSelection) -> String? {
        let d = doc
        let edit = editable
        switch s {
        case .route(let r):
            guard let route = d.routes[ifAny: r] else { return nil }
            let name = route.name.isEmpty ? route.id : route.name
            return selection?.routeIndex == r ? "\(name): click the road to add a point" : "\(name): click to work on this route"
        case .routePoint(let r, let i):
            return "Point \(i + 1) of \(d.routes[ifAny: r]?.points.count ?? 0)" + (edit ? ": drag to move, Delete to remove" : "")
        case .fork(_, let f): return "Fork \(f + 1)" + (edit ? ": select it, then click its road to add a point" : "")
        case .forkPoint(_, _, let i): return "Fork point \(i + 1)" + (edit ? ": drag to move" : "")
        case .region(let i):
            guard let r = d.regions[ifAny: i] else { return nil }
            return "\(r.name.isEmpty ? "Region" : r.name) · \(PlanOverlayView.biomeTitle(r.biome))" + (edit ? ": drag the middle to move it, the edge to resize it" : "")
        case .hill(let i):
            guard let h = d.hills[ifAny: i] else { return nil }
            return String(format: "%@ %.0f m", h.height >= 0 ? "Hill +" : "Hollow", h.height) + (edit ? ": drag its top to move it" : "")
        case .lake(let i), .lakePoint(let i, _):
            return (d.lakes[ifAny: i]?.name ?? "Lake") + (edit ? ": select it to reshape its shore" : "")
        case .coast, .coastPoint: return "Coast" + (edit ? ": select it to reshape it" : "")
        case .village(let i):
            guard let v = d.villages[ifAny: i] else { return nil }
            return "\(v.name) · \(v.kind) village" + (edit ? ": drag the middle to move it, the edge to resize it" : "")
        case .placement(let i):
            guard let p = d.placements[ifAny: i] else { return nil }
            let what = PlanOverlayView.shortName(p)
            switch p.place {
            case .at: return what + (edit ? ": drag to move, ⌥-drag to turn" : "")
            case .along(let r, _, _, _, _, _, _): return "\(what) along \(r)" + (edit ? ": select it to drag its ends" : "")
            case .scatter(_, _, let n): return "\(what) ×\(n)" + (edit ? ": drag the middle to move, the edge to resize" : "")
            case .unreadable: return what
            }
        case .zone(let i):
            guard let z = d.zones[ifAny: i] else { return nil }
            return "Zone \(i + 1)" + (z.changes.isEmpty ? "" : ": " + z.changes.joined(separator: ", ")) + (edit ? " · select it to drag its ends" : "")
        }
    }
}
