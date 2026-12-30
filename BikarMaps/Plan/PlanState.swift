import Foundation
import Observation
import simd
import BikarCore

/// What's selected in Plan: one thing on the map, by its place in its file.
enum PlanSelection: Hashable, Sendable {
    case route(Int)
    case routePoint(Int, Int)
    case fork(Int, Int)
    case forkPoint(Int, Int, Int)
    case region(Int)
    case hill(Int)
    case lake(Int)
    case lakePoint(Int, Int)
    case coast(Int)
    case coastPoint(Int, Int)
    case village(Int)
    case placement(Int)
    case zone(Int)

    /// The route it belongs to, if any.
    var routeIndex: Int? {
        switch self {
        case .route(let r), .routePoint(let r, _), .fork(let r, _), .forkPoint(let r, _, _): r
        default: nil
        }
    }
}

/// What a click on the map adds, once an "Add" is chosen.
enum PlanAdd: Hashable, Sendable {
    enum How: String, Hashable, Sendable, CaseIterable { case at, along, scatter }
    case region, hill, lake, village, zone, route
    case thing(ref: String, scene: Bool, how: How)

    var prompt: String {
        switch self {
        case .region: "Click on the map to put a region there."
        case .hill: "Click on the map to raise a hill there."
        case .lake: "Click on the map to put a lake there, away from the roads."
        case .village: "Click on the map to put a village there."
        case .zone: "Click on a route to start a zone there."
        case .route: "Click on the map to put a new loop round that spot."
        case .thing(let ref, _, let how):
            switch how {
            case .at: "Click on the map to place \(ref)."
            case .along: "Click on a route to line \(ref) along it."
            case .scatter: "Click on the map to scatter \(ref) round that spot."
            }
        }
    }
}

/// The layers the map can show or hide.
enum PlanLayer: String, CaseIterable, Hashable, Sendable {
    case regions, hills, water, villages, roads, placements, scenery, zones, otherRoutes, labels
    var title: String {
        switch self {
        case .regions: "Regions"
        case .hills: "Hills"
        case .water: "Lakes, Coasts and Rivers"
        case .villages: "Villages"
        case .roads: "Road Network"
        case .placements: "Placed Models"
        case .scenery: "Trees and OpenStreetMap Scenery"
        case .zones: "Zones"
        case .otherRoutes: "Other Routes"
        case .labels: "Names"
        }
    }
}

/// Plan's working state for one open map: the files it edits (as JSON), what it draws from them, the selection and
/// the tool. Every change goes back through the project as one undoable step; a drag changes only what's drawn until
/// the mouse comes up, then writes once.
@MainActor @Observable
final class PlanState {
    let project: MapProject

    private(set) var map: JSONValue = .object([:])
    private(set) var props: JSONValue?
    private(set) var theme: JSONValue?
    private(set) var chart: JSONValue?
    /// What's drawn: read from the files, or changed in place while something's dragged.
    var doc = PlanDoc()
    /// Each route's drawn road, by its index.
    private(set) var curves: [RouteCurve] = []
    /// Each fork's other road, by route and fork.
    private(set) var branches: [[[SIMD2<Double>]]] = []
    private(set) var loading = false

    var selection: PlanSelection? { didSet { if oldValue != selection { selectionChanged() } } }
    var hover: PlanSelection?
    /// Where the pointer is over the active route, for adding a point there (map metres).
    var ghost: SIMD2<Double>?
    var tool: PlanAdd?
    /// The route being worked on: its index in map.json's routes.
    var active: Int = 0 { didSet { if oldValue != active { activeChanged() } } }
    var layers: Set<PlanLayer> = Set(PlanLayer.allCases)
    /// The profile's selected leg (of the main road, or of the fork `profileFork`).
    var selectedLeg: Int?
    var profileFork: Int?
    /// Where the pointer is on the profile, as a fraction of the lap: marked on the map.
    var profileHover: Double?
    /// A message for the status bar (what a click will do, or what just happened).
    var note: String?
    /// A spot the right-click menu's "Model Here…" asked for: the model picker opens, and what's picked goes there.
    var pickModelAt: SIMD2<Double>?

    /// Asks the canvas to look at a spot (and how close: metres across, nil to keep the zoom).
    var lookAt: (point: SIMD2<Double>, span: Double?, serial: Int)?
    private var lookSerial = 0

    weak var studio: Studio?

    /// What's under the map: kept with the map, so switching modes doesn't load it again.
    let underlay = PlanUnderlay()
    /// Where the map was looking, kept across switching modes.
    @ObservationIgnored var savedCamera: (centre: SIMD2<Double>, scale: Double)?
    /// Bumped to ask the map to fit everything in view.
    var fitSerial = 0

    /// Plan's state for each open map, kept while it's open (the last few), so its camera, selection and underlay
    /// survive switching to another mode and back.
    private static var cache: [(id: UUID, state: PlanState)] = []
    static func cachedState(_ project: MapProject) -> PlanState? { cache.first(where: { $0.id == project.id })?.state }
    /// A zoom the menu asked for: a factor about the map's middle.
    var zoomRequest: (factor: Double, serial: Int)?

    static func `for`(_ project: MapProject) -> PlanState {
        if let hit = cache.first(where: { $0.id == project.id }) { return hit.state }
        let s = PlanState(project: project)
        cache.insert((project.id, s), at: 0)
        if cache.count > 3 { cache.removeLast() }
        return s
    }

    private var seen: [String: Data] = [:]
    private var reloadTask: Task<Void, Never>?

    init(project: MapProject) {
        self.project = project
        reload(force: true)
    }

    var editable: Bool { !project.isReadOnly }

    // MARK: Reading the files

    static let watched = ["map.json", "props.json", "theme.json", "chart.json"]

    /// Reads the files again if they changed since Plan last read or wrote them (an undo, another mode's edit).
    func reload(force: Bool = false) {
        let now = Dictionary(uniqueKeysWithValues: Self.watched.map { ($0, project.data($0) ?? Data()) })
        guard force || now != seen else { return }
        seen = now
        reloadTask?.cancel()
        loading = false
        let big = now.values.reduce(0) { $0 + $1.count } > 300_000
        if big {
            loading = true
            reloadTask = Task { [weak self] in
                let r = await Task.detached(priority: .userInitiated) { Self.parse(now) }.value
                guard !Task.isCancelled, let self else { return }
                self.adopt(r)
                self.loading = false
            }
        } else {
            adopt(Self.parse(now))
        }
    }

    private nonisolated static func parse(_ now: [String: Data]) -> (JSONValue, JSONValue?, JSONValue?, JSONValue?, PlanDoc) {
        func j(_ d: Data?) -> JSONValue? { d.flatMap { $0.isEmpty ? nil : try? JSONValue.parse($0) } }
        let m = j(now["map.json"]) ?? .object([:]), p = j(now["props.json"]), t = j(now["theme.json"]), c = j(now["chart.json"])
        return (m, p, t, c, PlanDoc.read(map: m, props: p, theme: t, chart: c))
    }

    /// Has the files as the project has them now, before a change is made from them: a big map still being read, or a
    /// change from another mode not yet taken in, is read here and now. A change made from an older copy would undo it.
    func settle() {
        reload()
        guard loading else { return }
        reloadTask?.cancel()
        loading = false
        adopt(Self.parse(seen))
    }

    private func adopt(_ r: (JSONValue, JSONValue?, JSONValue?, JSONValue?, PlanDoc)) {
        map = r.0
        props = r.1
        theme = r.2
        chart = r.3
        doc = r.4
        rebuildCurves()
        fixSelection()
        if active >= doc.routes.count { active = max(doc.routes.count - 1, 0) }
        // A big map read in the background: show all of it once it's in.
        if !adopted { fitSerial += 1 }
        let first = !adopted
        adopted = true
        // A map made from OpenStreetMap places thousands of trees and squares of town: they start hidden.
        if first, doc.placements.lazy.filter(\.isScenery).count > 300 { layers.remove(.scenery) }
        // What the studio asked for before the map was in (its route, a placement, a focus).
        if first, studio != nil { adoptStudio() }
    }
    @ObservationIgnored private var adopted = false

    func rebuildCurves() {
        curves = doc.routes.map { RouteCurve(points: $0.points, startAt: $0.startAt) }
        branches = zip(doc.routes, curves).map { r, c in r.forks.map { c.branch(start: $0.start, end: $0.end, points: $0.points) } }
    }

    func rebuildCurve(_ r: Int) {
        guard doc.routes.indices.contains(r) else { return }
        let route = doc.routes[r]
        let c = RouteCurve(points: route.points, startAt: route.startAt)
        if curves.indices.contains(r) { curves[r] = c } else { rebuildCurves(); return }
        if branches.indices.contains(r) { branches[r] = route.forks.map { c.branch(start: $0.start, end: $0.end, points: $0.points) } }
    }

    /// Drops a selection whose item has gone (after an undo, or another mode's change).
    private func fixSelection() {
        if let s = selection, !isValid(s) { selection = nil }
        if let l = selectedLeg, l >= legs.count { selectedLeg = nil }
        if let f = profileFork, !(activeRoute?.forks.indices.contains(f) ?? false) { profileFork = nil }
    }

    /// Whether a selection still names something in the map (it can go with an undo, or another mode's change).
    func isValid(_ s: PlanSelection) -> Bool {
        let d = doc
        let ok: Bool
        switch s {
        case .route(let r): ok = d.routes.indices.contains(r)
        case .routePoint(let r, let i): ok = d.routes.indices.contains(r) && d.routes[r].points.indices.contains(i)
        case .fork(let r, let f): ok = d.routes.indices.contains(r) && d.routes[r].forks.indices.contains(f)
        case .forkPoint(let r, let f, let i):
            ok = d.routes.indices.contains(r) && d.routes[r].forks.indices.contains(f) && d.routes[r].forks[f].points.indices.contains(i)
        case .region(let i): ok = d.regions.indices.contains(i)
        case .hill(let i): ok = d.hills.indices.contains(i)
        case .lake(let i): ok = d.lakes.indices.contains(i)
        case .lakePoint(let l, let i): ok = d.lakes.indices.contains(l) && d.lakes[l].points.indices.contains(i)
        case .coast(let i): ok = d.coasts.indices.contains(i)
        case .coastPoint(let c, let i): ok = d.coasts.indices.contains(c) && d.coasts[c].indices.contains(i)
        case .village(let i): ok = d.villages.indices.contains(i)
        case .placement(let i): ok = d.placements.indices.contains(i)
        case .zone(let i): ok = d.zones.indices.contains(i)
        }
        return ok
    }

    // MARK: The active route

    var activeRoute: PlanDoc.Route? { doc.routes.indices.contains(active) ? doc.routes[active] : nil }
    var activeCurve: RouteCurve? { curves.indices.contains(active) ? curves[active] : nil }

    /// The legs the profile shows: the active route's, or one of its forks'.
    var legs: [PlanLeg] {
        guard let r = activeRoute else { return [] }
        if let f = profileFork, r.forks.indices.contains(f) { return r.forks[f].legs }
        return r.legs
    }

    /// The length the profile's legs should add up to: the drawn lap, or the fork's other road.
    var legsTarget: Double {
        guard let r = activeRoute, let c = activeCurve else { return 0 }
        if let f = profileFork, r.forks.indices.contains(f), branches.indices.contains(active), branches[active].indices.contains(f) {
            let b = branches[active][f]
            return (zip(b, b.dropFirst()).reduce(0) { $0 + simd_distance($1.0, $1.1) } / 10).rounded() * 10
        }
        return c.lap
    }

    /// How much the main road climbs between a fork's junctions, as it's ridden: what the other road must climb too.
    func mainRise(fork f: Int) -> Double? {
        guard let r = activeRoute, let fork = r.forks[ifAny: f], let c = activeCurve else { return nil }
        let (lengths, grades) = LegsMath.ridden(r.legs, lap: c.lap)
        var rise = 0.0, s = 0.0
        for (l, g) in zip(lengths, grades) {
            let lo = max(s, fork.start * c.lap), hi = min(s + l, fork.end * c.lap)
            if hi > lo { rise += g / 100 * (hi - lo) }
            s += l
        }
        return rise
    }

    private func activeChanged() {
        selectedLeg = nil
        profileFork = nil
        if let id = activeRoute?.id, studio?.routeID != id { studio?.routeID = id }
    }

    private func selectionChanged() {
        if let r = selection?.routeIndex, r != active { active = r }
        if case .placement(let i) = selection {
            if studio?.selectedPlacement != i { studio?.selectedPlacement = i }
        } else if studio?.selectedPlacement != nil {
            studio?.selectedPlacement = nil
        }
        if case .fork(_, let f) = selection { profileFork = f }
        if case .forkPoint(_, let f, _) = selection { profileFork = f }
    }

    /// Takes up the studio's route, placement and focus (when Plan is shown, or they change elsewhere).
    func adoptStudio() {
        guard let studio else { return }
        if let id = studio.routeID, let i = doc.routeIndex(id), i != active { active = i }
        if studio.routeID == nil || doc.routeIndex(studio.routeID) == nil, let id = activeRoute?.id { studio.routeID = id }
        if let p = studio.selectedPlacement, doc.placements.indices.contains(p), selection != .placement(p) {
            selection = .placement(p)
        }
        if let f = studio.focus { show(f); studio.focus = nil }
        if let ref = studio.modelToPlace {
            tool = .thing(ref: ref, scene: false, how: .at)
            note = PlanAdd.thing(ref: ref, scene: false, how: .at).prompt + " Esc to stop."
        }
    }

    /// Moves to (and selects, where it can) what a focus names: Check's "Show" on an issue, Street View's "Show in Plan".
    func show(_ f: StudioFocus) {
        if let id = f.route, let i = doc.routeIndex(id) { active = i }
        if let path = f.path, let s = Self.selection(forIssuePath: path, doc: doc) { selection = s }
        if let p = f.point {
            look(at: p, span: 600)
        } else if let u = f.lap, let c = activeCurve {
            look(at: c.point(at: u), span: 800)
        } else if let s = selection, let p = spot(of: s) {
            look(at: p, span: nil)
        }
        if let path = f.path, path.contains(".legs["), let j = Self.index(after: "legs[", in: path) {
            if path.contains(".forks["), let k = Self.index(after: "forks[", in: path) { profileFork = k } else { profileFork = nil }
            selectedLeg = j
        }
    }

    func look(at p: SIMD2<Double>, span: Double?) {
        lookSerial += 1
        lookAt = (p, span, lookSerial)
    }

    /// The selection for one of the check's issue paths (`routes[0].points[3]`, `world.terrain.lakes[2]`, `props[4]`).
    static func selection(forIssuePath path: String, doc: PlanDoc) -> PlanSelection? {
        func idx(_ key: String) -> Int? { index(after: key + "[", in: path) }
        if path.hasPrefix("routes[") || path.hasPrefix("map.json routes[") {
            guard let r = idx("routes") else { return nil }
            if let f = idx("forks") {
                if let p = idx("points") { return .forkPoint(r, f, p) }
                return .fork(r, f)
            }
            if let p = idx("points") { return .routePoint(r, p) }
            return .route(r)
        }
        if path.contains("world.regions["), let i = idx("regions") { return .region(i) }
        if path.contains("terrain.hills["), let i = idx("hills") { return .hill(i) }
        if path.contains("terrain.lakes["), let i = idx("lakes") {
            if let p = idx("points") { return .lakePoint(i, p) }
            return .lake(i)
        }
        if path.contains("terrain.coasts["), let i = idx("coasts") { return .coast(i) }
        if path.contains("world.villages["), let i = idx("villages") { return .village(i) }
        if path.contains("props["), let i = idx("props") { return .placement(i) }
        if path.contains("zones["), let i = idx("zones") { return .zone(i) }
        return nil
    }

    static func index(after key: String, in path: String) -> Int? {
        guard let r = path.range(of: key) else { return nil }
        let digits = path[r.upperBound...].prefix { $0.isNumber }
        return Int(digits)
    }

    /// Where a selected thing is, for centring on it and for "Show in Street View".
    func spot(of s: PlanSelection) -> SIMD2<Double>? {
        let d = doc
        switch s {
        case .route(let r): return curves.indices.contains(r) ? curves[r].point(at: 0) : nil
        case .routePoint(let r, let i): return d.routes[ifAny: r]?.points[ifAny: i]
        case .fork(let r, let f): return d.routes[ifAny: r]?.forks[ifAny: f]?.points.first
        case .forkPoint(let r, let f, let i): return d.routes[ifAny: r]?.forks[ifAny: f]?.points[ifAny: i]
        case .region(let i): return d.regions[ifAny: i]?.centre
        case .hill(let i): return d.hills[ifAny: i]?.centre
        case .lake(let i): return d.lakes[ifAny: i].map { Self.centroid($0.points) }
        case .lakePoint(let l, let i): return d.lakes[ifAny: l]?.points[ifAny: i]
        case .coast(let i): return d.coasts[ifAny: i].map(Self.centroid)
        case .coastPoint(let c, let i): return d.coasts[ifAny: c]?[ifAny: i]
        case .village(let i): return d.villages[ifAny: i]?.centre
        case .placement(let i):
            guard let p = d.placements[ifAny: i] else { return nil }
            switch p.place {
            case .at(let at): return at
            case .scatter(let c, _, _): return c
            case .along(let route, let from, let to, _, _, _, _):
                guard let ri = d.routeIndex(route), curves.indices.contains(ri) else { return nil }
                return curves[ri].point(at: from + RouteCurve.wrap(to - from) / 2)
            case .unreadable: return nil
            }
        case .zone(let i):
            guard let z = d.zones[ifAny: i], let ri = d.routeIndex(z.route), curves.indices.contains(ri) else { return nil }
            return curves[ri].point(at: z.from + RouteCurve.wrap(z.to - z.from) / 2)
        }
    }

    static func centroid(_ ps: [SIMD2<Double>]) -> SIMD2<Double> {
        guard !ps.isEmpty else { return .zero }
        return ps.reduce(.zero, +) / Double(ps.count)
    }

    // MARK: Writing

    /// Changes map.json as one undoable step.
    func changeMap(_ action: String, _ change: (inout JSONValue) -> Void) {
        guard editable else { return }
        settle()
        var m = map
        change(&m)
        write(["map.json": m], action: action)
    }

    /// Changes props.json (made if the map hasn't one) as one undoable step.
    func changeProps(_ action: String, _ change: (inout JSONValue) -> Void) {
        guard editable else { return }
        settle()
        var p = props ?? .object(["props": .array([])])
        if p[plan: "props"] == nil { p[plan: "props"] = .array([]) }
        change(&p)
        write(["props.json": p], action: action)
    }

    /// Changes theme.json (made if the map hasn't one) as one undoable step.
    func changeTheme(_ action: String, _ change: (inout JSONValue) -> Void) {
        guard editable else { return }
        settle()
        var t = theme ?? .object([:])
        change(&t)
        write(["theme.json": t], action: action)
    }

    /// Writes several files as one step and reads them back at once (no waiting for a re-read). Call `settle()` before
    /// working the values out. Writes nothing if the project won't have them (a file that doesn't read).
    func write(_ values: [String: JSONValue], action: String) {
        guard editable else { return }
        let changes = values.mapValues { Optional($0.prettyData) }
        guard project.set(changes, action: action) else {
            // What a drag moved goes back.
            reload(force: true)
            return
        }
        for (path, v) in values {
            seen[path] = changes[path] ?? nil
            switch path {
            case "map.json": map = v
            case "props.json": props = v
            case "theme.json": theme = v
            default: break
            }
        }
        doc = PlanDoc.read(map: map, props: props, theme: theme, chart: chart)
        rebuildCurves()
        fixSelection()
    }

    // MARK: Small helpers for the editors

    func route(_ r: Int) -> PlanDoc.Route? { doc.routes[ifAny: r] }

    /// The legs of route `r` (or its fork `f`) as JSON, keeping any field Plan doesn't know on each leg that stays.
    func legsJSON(_ legs: [PlanLeg], replacing old: JSONValue?) -> JSONValue {
        let before = old?.planArray ?? []
        return .array(legs.enumerated().map { i, l in
            var o = before[ifAny: i]?.planObject ?? [:]
            o["length"] = .number(l.length.rounded())
            o["grade"] = JSONValue.planRounded(l.grade, 2)
            if let n = l.name, !n.isEmpty { o["name"] = .string(n) } else { o["name"] = nil }
            if l.isSprint { o["kind"] = .string("sprint") } else { o["kind"] = nil }
            return .object(o)
        })
    }

    /// Writes the profile's legs (the active route's, or its fork's).
    func setLegs(_ legs: [PlanLeg], action: String) {
        let r = active
        if let f = profileFork {
            changeMap(action) { m in m[plan: "routes", .index(r), "forks", .index(f), "legs"] = legsJSON(legs, replacing: m[plan: "routes", .index(r), "forks", .index(f), "legs"]) }
        } else {
            changeMap(action) { m in m[plan: "routes", .index(r), "legs"] = legsJSON(legs, replacing: m[plan: "routes", .index(r), "legs"]) }
        }
    }
}

extension Array {
    subscript(ifAny i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
