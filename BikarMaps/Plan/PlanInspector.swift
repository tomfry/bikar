import SwiftUI
import simd
import BikarCore

/// Plan's right-hand panel: the fields of whatever is selected, or the map's world and routes when nothing is.
struct PlanInspector: View {
    let state: PlanState
    @Environment(Studio.self) private var studio

    var body: some View {
        Form {
            switch state.selection {
            case nil: worldPanel
            case .route(let r), .routePoint(let r, _): routePanel(r)
            case .fork(let r, let f), .forkPoint(let r, let f, _): forkPanel(r, f)
            case .region(let i): regionPanel(i)
            case .hill(let i): hillPanel(i)
            case .lake(let i), .lakePoint(let i, _): lakePanel(i)
            case .coast(let i), .coastPoint(let i, _): coastPanel(i)
            case .village(let i): villagePanel(i)
            case .placement(let i): PlacementPanel(state: state, index: i)
            case .zone(let i): zonePanel(i)
            }
        }
        .formStyle(.grouped)
        .disabled(false)
    }

    private var edit: Bool { state.editable }
    private var d: PlanDoc { state.doc }

    private func header(_ title: String, _ symbol: String, _ subtitle: String? = nil) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.title2).foregroundStyle(.tint).frame(width: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.headline)
                if let subtitle { Text(subtitle).font(.caption).foregroundStyle(.secondary) }
            }
        }
    }

    private func point(_ title: String, _ p: SIMD2<Double>, _ set: @escaping (SIMD2<Double>) -> Void) -> some View {
        Group {
            PlanNumberField(title: "\(title) east", value: p.x, unit: "m", digits: 2, disabled: !edit) { set(SIMD2($0, p.y)) }
            PlanNumberField(title: "\(title) south", value: p.y, unit: "m", digits: 2, disabled: !edit) { set(SIMD2(p.x, $0)) }
        }
    }

    // MARK: The map

    @ViewBuilder private var worldPanel: some View {
        Section {
            header("The Map", "map", state.project.name)
            Text("Click anything on the map to change it: a route, its points, a region, a hill, a lake, a village, a placed model or a zone. Right-click for more, and Add to put something new on the map.")
                .font(.callout).foregroundStyle(.secondary)
        }
        Section("Routes") {
            ForEach(Array(d.routes.enumerated()), id: \.offset) { r, route in
                Button {
                    state.active = r
                    state.selection = .route(r)
                } label: {
                    HStack {
                        Circle().fill(Color(uiColor: PlanOverlayView.routeColour(r))).frame(width: 10, height: 10)
                        Text(route.name.isEmpty ? route.id : route.name)
                        Spacer()
                        Text(Self.km(state.curves[ifAny: r]?.lap ?? 0)).foregroundStyle(.secondary).monospacedDigit()
                    }
                }
                .buttonStyle(.plain)
            }
            if edit {
                Button("Add a Route…", systemImage: "plus") {
                    state.tool = .route
                    state.note = PlanAdd.route.prompt
                }
            }
        }
        Section("The World") {
            point("Box corner", d.box.origin) { p in state.changeMap("Move Box") { $0[plan: "world", "box", "origin"] = .planMetres(p) } }
            PlanNumberField(title: "Box size", value: d.box.size, unit: "m", digits: 0, range: 200...200_000,
                            help: "The square that holds the whole map, from its north-west corner.", disabled: !edit) { v in
                state.changeMap("Resize Box") { $0[plan: "world", "box", "size"] = .number(v) }
            }
            if edit {
                Button("Fit the Box Round Everything", systemImage: "arrow.up.left.and.down.right.and.arrow.up.right.and.down.left") { fitBox() }
                    .help("Makes the box a square round every route, region, lake and placed thing, with room to spare.")
            }
            Toggle("Country follows the regions", isOn: Binding(
                get: { state.map[plan: "world", "followRegions"]?.planBool ?? false },
                set: { v in state.changeMap(v ? "Follow Regions" : "Don't Follow Regions") { $0[plan: "world", "followRegions"] = v ? .bool(true) : nil } }))
                .disabled(!edit)
                .help("Each stretch of a route takes the biome of the region it's in, rather than sharing the lap out evenly.")
            Toggle("One road, both ways", isOn: Binding(
                get: { state.map[plan: "world", "oneRoadBothWays"]?.planBool ?? false },
                set: { v in state.changeMap("One Road Both Ways") { $0[plan: "world", "oneRoadBothWays"] = v ? .bool(true) : nil } }))
                .disabled(!edit)
                .help("Where a route rides the same road twice (there and back), both passes are drawn at one height.")
            PlanNumberField(title: "Tightest bend", value: state.map[plan: "world", "tightestBend"]?.planNumber ?? 16, unit: "m", digits: 0,
                            range: 5...100, help: "The tightest corner the road is drawn round (its radius). Only the drawing changes: the lap rides the same.",
                            disabled: !edit) { v in
                state.changeMap("Tightest Bend") { $0[plan: "world", "tightestBend"] = .number(v) }
            }
        }
        Section("On the Earth") {
            if let g = d.geo {
                PlanNumberField(title: "Latitude", value: g.x, unit: "°", digits: 5, range: -85...85, disabled: !edit) { v in
                    state.changeMap("Move on the Earth") { $0[plan: "world", "geo", "origin"] = .array([.number(v), .number(g.y)]) }
                }
                PlanNumberField(title: "Longitude", value: g.y, unit: "°", digits: 5, range: -180...180, disabled: !edit) { v in
                    state.changeMap("Move on the Earth") { $0[plan: "world", "geo", "origin"] = .array([.number(g.x), .number(v)]) }
                }
                Text("Where the map's metres are measured from: a ride's GPS track for Strava lands here.").font(.caption).foregroundStyle(.secondary)
            } else {
                Text("This map isn't placed on the Earth, so its rides' GPS tracks sit in open sea.").font(.callout).foregroundStyle(.secondary)
                if edit {
                    Button("Place It in Open Sea", systemImage: "globe") {
                        state.changeMap("Place on the Earth") { $0[plan: "world", "geo", "origin"] = .array([.number(36), .number(-42)]) }
                    }
                }
            }
        }
        Section("What's on It") {
            LabeledContent("Regions", value: "\(d.regions.count)")
            LabeledContent("Hills", value: "\(d.hills.count)")
            LabeledContent("Lakes", value: "\(d.lakes.count)")
            LabeledContent("Villages", value: "\(d.villages.count)")
            LabeledContent("Placed models", value: "\(d.placements.count)")
            LabeledContent("Zones", value: "\(d.zones.count)")
        }
        PlanIssues(issues: state.project.planIssues("world"))
    }

    private func fitBox() {
        var all = d.routes.flatMap(\.points) + d.regions.flatMap { [$0.centre - SIMD2($0.radius, $0.radius), $0.centre + SIMD2($0.radius, $0.radius)] }
        all += d.lakes.flatMap(\.points) + d.placements.compactMap(\.at)
        guard let first = all.first else { return }
        var lo = first, hi = first
        for p in all { lo = simd_min(lo, p); hi = simd_max(hi, p) }
        let size = ((max(hi.x - lo.x, hi.y - lo.y) * 1.15 + 200) / 100).rounded(.up) * 100
        let mid = (lo + hi) / 2
        let origin = SIMD2(((mid.x - size / 2) / 10).rounded() * 10, ((mid.y - size / 2) / 10).rounded() * 10)
        state.changeMap("Fit the Box") { m in
            m[plan: "world", "box", "origin"] = .planMetres(origin)
            m[plan: "world", "box", "size"] = .number(min(max(size, 200), 200_000))
        }
    }

    // MARK: A route

    @ViewBuilder private func routePanel(_ r: Int) -> some View {
        if let route = d.routes[ifAny: r], let c = state.curves[ifAny: r] {
            Section {
                header(route.name.isEmpty ? route.id : route.name, "point.topleft.down.to.point.bottomright.curvepath", "Route \(r + 1) of \(d.routes.count)")
                lapSummary(route, c)
            }
            if case .routePoint(_, let i) = state.selection, let p = route.points[ifAny: i] {
                Section("Point \(i + 1) of \(route.points.count)") {
                    point("Metres", p) { v in
                        state.previewRoutePoint(r, i, to: v)
                        state.commitRoutePoints(r, action: "Move Point")
                    }
                    HStack {
                        Button("Show in Street View", systemImage: "binoculars") { state.showInStreetView(.routePoint(r, i)) }
                        Spacer()
                        Button("Delete", systemImage: "trash", role: .destructive) { state.deleteRoutePoint(r, i) }
                            .disabled(!edit || route.points.count <= 4)
                    }
                    Text("Drag points on the map. Click the road to add one; Delete removes the selected point; the arrow keys nudge it a metre (with ⇧, ten).")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("Route") {
                PlanTextField(title: "Name", value: route.name, disabled: !edit) { v in
                    state.setField(.route(r), ["name"], .string(v), action: "Rename Route")
                }
                PlanTextField(title: "ID", value: route.id, disabled: !edit) { v in state.renameRoute(r, to: v) }
                PlanTextField(title: "About", value: state.map[plan: "routes", .index(r), "blurb"]?.planString ?? "", prompt: "What it's like to ride",
                              axis: .vertical, disabled: !edit) { v in
                    state.setField(.route(r), ["blurb"], v.isEmpty ? nil : .string(v), action: "Describe Route")
                }
                PlanNumberField(title: "Start line", value: route.startAt * 100, unit: "%", digits: 2, range: 0...99.99,
                                help: "Where the start line is, as a share of the way round the drawn loop. Moving it moves where the legs start, the forks, the zones and what's placed along the road.",
                                disabled: !edit) { v in
                    state.setField(.route(r), ["startAt"], v == 0 ? nil : JSONValue.planRounded(v / 100, 4), action: "Move Start Line")
                }
                PlanNumberField(title: "Start height", value: route.startHeight, unit: "m", digits: 1, range: -500...9000,
                                help: "The start line's height above the sea (for maps whose heights are real).", disabled: !edit) { v in
                    state.setField(.route(r), ["startHeight"], v == 0 ? nil : .number(v), action: "Start Height")
                }
                Toggle("Name landmarks and riders on its small maps", isOn: Binding(
                    get: { state.map[plan: "routes", .index(r), "labels"]?.planBool ?? false },
                    set: { v in state.setField(.route(r), ["labels"], v ? .bool(true) : nil, action: "Labels") }))
                    .disabled(!edit)
                sceneryMenu(r)
            }
            Section("Forks") {
                if route.forks.isEmpty {
                    Text("A fork is a choice of road: riders take one way or the other and meet again.").font(.callout).foregroundStyle(.secondary)
                }
                ForEach(Array(route.forks.enumerated()), id: \.offset) { f, fork in
                    Button {
                        state.selection = .fork(r, f)
                    } label: {
                        LabeledContent(fork.name ?? "Fork \(f + 1)", value: String(format: "%.0f–%.0f%%", fork.start * 100, fork.end * 100))
                    }
                    .buttonStyle(.plain)
                }
                if edit {
                    Button("Add a Fork", systemImage: "arrow.triangle.branch") { addFork(r) }
                        .disabled(route.forks.count >= 16)
                        .help("A second road beside part of the lap, from the selected point (or a quarter of the way round). Drag its points into place.")
                }
            }
            Section {
                Button("Show in Street View", systemImage: "binoculars") { state.showInStreetView(route: r, lap: 0) }
                if edit {
                    Button("Duplicate Route", systemImage: "plus.square.on.square") { state.duplicateRoute(r) }
                    Button("Ride It the Other Way", systemImage: "arrow.uturn.backward") { state.reverseRoute(r) }
                        .help("Reverses its points and its profile.")
                    Button("Delete Route", systemImage: "trash", role: .destructive) { state.deleteRoute(r) }
                        .disabled(d.routes.count <= 1)
                }
            }
            PlanIssues(issues: state.project.planIssues("routes[\(r)]"))
        }
    }

    @ViewBuilder private func lapSummary(_ route: PlanDoc.Route, _ c: RouteCurve) -> some View {
        let legs = LegsMath.total(route.legs)
        let off = c.lap > 0 ? legs / c.lap - 1 : 0
        LabeledContent("Drawn lap", value: Self.km(c.lap))
        LabeledContent("Legs add up to") {
            Text("\(Self.km(legs)) (\(String(format: "%+.1f", off * 100))%)")
                .foregroundStyle(abs(off) <= LegsMath.lengthTolerance ? Color.secondary : .orange)
        }
        LabeledContent("Climbs", value: "\(Int(clamped: LegsMath.ascent(route.legs).rounded())) m")
        LabeledContent("Points", value: "\(route.points.count)")
        if abs(off) > LegsMath.lengthTolerance, edit {
            Button("Fit Legs to the Drawn Length", systemImage: "arrow.left.and.right") {
                state.active = state.doc.routeIndex(route.id) ?? state.active
                state.profileFork = nil
                state.setLegs(LegsMath.fit(route.legs, to: c.lap), action: "Fit Legs")
            }
        }
    }

    private func sceneryMenu(_ r: Int) -> some View {
        let chosen = (state.map[plan: "routes", .index(r), "scenery"]?.planArray ?? []).compactMap(\.planString)
        return LabeledContent {
            Menu(chosen.isEmpty ? "From the regions" : chosen.map(PlanOverlayView.biomeTitle).joined(separator: ", ")) {
                Button("From the Regions") { state.setField(.route(r), ["scenery"], nil, action: "Scenery") }
                Divider()
                ForEach(Biome.allCases, id: \.self) { b in
                    let name = b.fileName
                    Toggle(b.name, isOn: Binding(get: { chosen.contains(name) }, set: { on in
                        var list = chosen.filter { $0 != name }
                        if on { list.append(name) }
                        state.setField(.route(r), ["scenery"], list.isEmpty ? nil : .array(list.map { .string($0) }), action: "Scenery")
                    }))
                }
            }
            .disabled(!edit)
            .frame(maxWidth: 180, alignment: .trailing)
            .help("The country the route insists on, in order; left to the regions, it runs through the biomes round its road.")
        } label: {
            Text("Scenery").fixedSize()
        }
    }

    static let biomes = ["coast", "village", "forest", "desert", "alpine", "snow", "city", "grid", "mars"]

    private func addFork(_ r: Int) {
        guard let c = state.curves[ifAny: r], let route = d.routes[ifAny: r] else { return }
        var u0 = 0.25
        if case .routePoint(r, let i) = state.selection, let p = route.points[ifAny: i], let n = c.nearest(to: p) { u0 = n.u }
        let span = min(0.12, 1500 / max(c.length, 1))
        u0 = min(max(u0, 0.03), 0.95 - span)
        // Keep clear of the forks it already has.
        if route.forks.contains(where: { u0 < $0.end && u0 + span > $0.start }) {
            note("There's already a fork there: pick a point elsewhere on the route first.")
            return
        }
        let u1 = u0 + span
        let a = c.point(at: u0), b = c.point(at: u1), mid = c.point(at: (u0 + u1) / 2)
        let t = c.tangent(at: (u0 + u1) / 2)
        let side = SIMD2(-t.y, t.x) * min(max(simd_distance(a, b) * 0.35, 80), 600)
        let alt = [a + (mid - a) * 0.5 + side, mid + side * 1.15, b + (mid - b) * 0.5 + side].map { $0.planCentimetres() }
        let length = { () -> Double in
            let line = c.branch(start: u0, end: u1, points: alt)
            return (zip(line, line.dropFirst()).reduce(0) { $0 + simd_distance($1.0, $1.1) } / 10).rounded() * 10
        }()
        // The other road climbs as much as the main road does between the junctions.
        let (lengths, grades) = LegsMath.ridden(route.legs, lap: c.lap)
        var rise = 0.0, s = 0.0
        for (l, g) in zip(lengths, grades) {
            let lo = max(s, u0 * c.lap), hi = min(s + l, u1 * c.lap)
            if hi > lo { rise += g / 100 * (hi - lo) }
            s += l
        }
        let fork: JSONValue = .object([
            "start": JSONValue.planRounded(u0, 4), "end": JSONValue.planRounded(u1, 4),
            "points": .planMetresList(alt),
            "legs": .array([.object(["length": .number(max(length, 100)), "grade": JSONValue.planRounded(rise / max(length, 100) * 100, 2)])]),
        ])
        var forks = state.map[plan: "routes", .index(r), "forks"]?.planArray ?? []
        let at = forks.firstIndex { ($0[plan: "start"]?.planNumber ?? 0) > u0 } ?? forks.count
        forks.insert(fork, at: at)
        state.changeMap("Add Fork") { $0[plan: "routes", .index(r), "forks"] = .array(forks) }
        state.selection = .fork(r, at)
    }

    private func note(_ s: String) { state.note = s }

    // MARK: A fork

    @ViewBuilder private func forkPanel(_ r: Int, _ f: Int) -> some View {
        if let route = d.routes[ifAny: r], let fork = route.forks[ifAny: f] {
            Section {
                header(fork.name ?? "Fork \(f + 1)", "arrow.triangle.branch", "On \(route.name.isEmpty ? route.id : route.name)")
                Text("Riders choose this road or the main one between the junctions. Drag its points; click its road (dashed) to add one. Its legs are in the profile below.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Section("Fork") {
                PlanTextField(title: "Name", value: fork.name ?? "", prompt: "The other road's name", disabled: !edit) { v in
                    state.setField(.fork(r, f), ["name"], v.isEmpty ? nil : .string(v), action: "Name Fork")
                }
                PlanNumberField(title: "Leaves at", value: fork.start * 100, unit: "%", digits: 2, range: 0...99, disabled: !edit) { v in
                    state.setField(.fork(r, f), ["start"], JSONValue.planRounded(v / 100, 4), action: "Move Junction")
                }
                PlanNumberField(title: "Rejoins at", value: fork.end * 100, unit: "%", digits: 2, range: 1...99.9, disabled: !edit) { v in
                    state.setField(.fork(r, f), ["end"], JSONValue.planRounded(v / 100, 4), action: "Move Junction")
                }
                LabeledContent("Points", value: "\(fork.points.count)")
                LabeledContent("Legs add up to", value: Self.km(LegsMath.total(fork.legs)))
            }
            if case .forkPoint(_, _, let i) = state.selection, let p = fork.points[ifAny: i] {
                Section("Point \(i + 1)") {
                    point("Metres", p) { v in
                        state.previewForkPoint(r, f, i, to: v)
                        state.commitForkPoints(r, f, action: "Move Point")
                    }
                    Button("Delete Point", systemImage: "trash", role: .destructive) { state.deleteForkPoint(r, f, i) }.disabled(!edit)
                }
            }
            Section {
                Button("Back to the Route", systemImage: "chevron.backward") { state.selection = .route(r) }
                if edit { Button("Delete Fork", systemImage: "trash", role: .destructive) { state.delete(.fork(r, f)) } }
            }
            PlanIssues(issues: state.project.planIssues("routes[\(r)].forks[\(f)]"))
        }
    }

    // MARK: Regions, hills, lakes, coasts, villages

    @ViewBuilder private func regionPanel(_ i: Int) -> some View {
        if let reg = d.regions[ifAny: i] {
            let s = PlanSelection.region(i)
            Section {
                header(reg.name.isEmpty ? "Region" : reg.name, "circle.dashed", "\(PlanOverlayView.biomeTitle(reg.biome)) country")
                Text("A region sets the country round the roads within its reach: its biome's ground, trees, houses and crowd. Drag its middle to move it and its edge to resize it.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Section("Region") {
                PlanTextField(title: "Name", value: reg.name, disabled: !edit) { v in state.setField(s, ["name"], .string(v), action: "Rename Region") }
                Picker("Biome", selection: Binding(get: { reg.biome }, set: { v in state.setField(s, ["biome"], .string(v), action: "Change Biome") })) {
                    ForEach(Self.biomes, id: \.self) { b in
                        Label { Text(PlanOverlayView.biomeTitle(b)) } icon: { Image(systemName: "circle.fill").foregroundStyle(Color(uiColor: PlanOverlayView.biomeColour(b))) }
                            .tag(b)
                    }
                }
                .disabled(!edit)
                Picker("Feel", selection: Binding(get: { reg.flavour ?? "" }, set: { v in
                    state.setField(s, ["flavour"], v.isEmpty ? nil : .string(v), action: "Change Feel")
                })) {
                    Text("Mediterranean (the default)").tag("")
                    Text("Mediterranean").tag("mediterranean")
                    Text("Alpine").tag("alpine")
                    Text("Temperate").tag("temperate")
                    Text("Other (no farms' trees)").tag("other")
                }
                .disabled(!edit)
                .help("What grows and how it's built: cypresses and olives, firs and timber, oaks and wheat.")
                point("Middle", reg.centre) { p in state.setField(s, ["centre"], .planMetres(p), action: "Move Region") }
                PlanNumberField(title: "Reach", value: reg.radius, unit: "m", digits: 0, range: 10...100_000, disabled: !edit) { v in
                    state.setField(s, ["radius"], .number(v), action: "Resize Region")
                }
            }
            deleteSection(s, "Delete Region")
            PlanIssues(issues: state.project.planIssues("world.regions[\(i)]"))
        }
    }

    @ViewBuilder private func hillPanel(_ i: Int) -> some View {
        if let h = d.hills[ifAny: i] {
            let s = PlanSelection.hill(i)
            Section {
                header(h.height >= 0 ? "Hill" : "Hollow", "mountain.2", String(format: "%@%.0f m", h.height >= 0 ? "+" : "", h.height))
                Text("A hill rises from the ground away from the roads (the ground beside a road follows the road). The solid ring is one spread from its top, the dashed two. A negative height makes a hollow.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Section("Hill") {
                PlanNumberField(title: "Height", value: h.height, unit: "m", digits: 1, range: -2000...5000, disabled: !edit) { v in
                    state.setField(s, ["height"], .number(v), action: "Hill Height")
                }
                PlanNumberField(title: "Spread east–west", value: h.sigma.x, unit: "m", digits: 0, range: 5...50_000, disabled: !edit) { v in
                    state.setField(s, ["sigma"], .array([.number(v), .number(h.sigma.y)]), action: "Resize Hill")
                }
                PlanNumberField(title: "Spread north–south", value: h.sigma.y, unit: "m", digits: 0, range: 5...50_000, disabled: !edit) { v in
                    state.setField(s, ["sigma"], .array([.number(h.sigma.x), .number(v)]), action: "Resize Hill")
                }
                PlanNumberField(title: "Turned", value: h.rotation, unit: "°", digits: 0, range: -360...360, disabled: !edit) { v in
                    state.setField(s, ["rotation"], v == 0 ? nil : .number(v), action: "Turn Hill")
                }
                point("Top", h.centre) { p in state.setField(s, ["centre"], .planMetres(p), action: "Move Hill") }
            }
            deleteSection(s, "Delete Hill")
            PlanIssues(issues: state.project.planIssues("world.terrain.hills[\(i)]"))
        }
    }

    @ViewBuilder private func lakePanel(_ i: Int) -> some View {
        if let l = d.lakes[ifAny: i] {
            let s = PlanSelection.lake(i)
            let raw = state.map[plan: "world", "terrain", "lakes", .index(i)]
            Section {
                header(l.name ?? "Lake", "drop", "\(l.points.count) points round its shore")
                Text("Drag its shore's points; click its edge to add one. Keep a lake 15 m or more from any road, its level 1.4 to 4 m under the ground at its shore.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Section("Lake") {
                PlanTextField(title: "Name", value: l.name ?? "", disabled: !edit) { v in state.setField(s, ["name"], v.isEmpty ? nil : .string(v), action: "Rename Lake") }
                PlanNumberField(title: "Water level", value: l.level, unit: "m", digits: 1, range: -500...9000, disabled: !edit) { v in
                    state.setField(s, ["level"], .number(v), action: "Lake Level")
                }
                PlanNumberField(title: "Bank", value: raw?[plan: "bank"]?.planNumber ?? 8, unit: "m", digits: 1, range: 0.5...200,
                                help: "How far from the shore the ground falls into the water.", disabled: !edit) { v in
                    state.setField(s, ["bank"], v == 8 ? nil : .number(v), action: "Lake Bank")
                }
                PlanNumberField(title: "Depth", value: raw?[plan: "depth"]?.planNumber ?? 1.2, unit: "m", digits: 1, range: 0.1...200,
                                help: "How far under its level its bed lies.", disabled: !edit) { v in
                    state.setField(s, ["depth"], v == 1.2 ? nil : .number(v), action: "Lake Depth")
                }
                ColorPicker("Shore", selection: Binding(
                    get: { Color(hex: raw?[plan: "shore"]?.planString.flatMap(MapColour.parse) ?? 0xB8A88A) },
                    set: { c in state.setField(s, ["shore"], .string(Self.hex(c)), action: "Shore Colour") }), supportsOpacity: false)
                    .disabled(!edit)
                if raw?[plan: "shore"] != nil, edit {
                    Button("No Shore Band") { state.setField(s, ["shore"], nil, action: "Shore Colour") }
                }
            }
            if case .lakePoint(_, let p) = state.selection, let at = l.points[ifAny: p] {
                Section("Point \(p + 1)") {
                    point("Metres", at) { v in
                        state.previewMove(.lakePoint(i, p), to: v, from: state.doc)
                        state.commitMove(.lakePoint(i, p))
                    }
                    Button("Delete Point", systemImage: "trash", role: .destructive) { state.delete(.lakePoint(i, p)) }
                        .disabled(!edit || l.points.count <= 3)
                }
            }
            deleteSection(s, "Delete Lake")
            PlanIssues(issues: state.project.planIssues("world.terrain.lakes[\(i)]"))
        }
    }

    @ViewBuilder private func coastPanel(_ i: Int) -> some View {
        if let c = d.coasts[ifAny: i] {
            Section {
                header("Coast", "water.waves", "\(c.count) points round the land")
                Text("A coast is the edge of the land: outside every coast the ground falls to the sea bed. Drag its points; click its edge to add one.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            if case .coastPoint(_, let p) = state.selection, let at = c[ifAny: p] {
                Section("Point \(p + 1)") {
                    point("Metres", at) { v in
                        state.previewMove(.coastPoint(i, p), to: v, from: state.doc)
                        state.commitMove(.coastPoint(i, p))
                    }
                    Button("Delete Point", systemImage: "trash", role: .destructive) { state.delete(.coastPoint(i, p)) }
                        .disabled(!edit || c.count <= 3)
                }
            }
            deleteSection(.coast(i), "Delete Coast")
            PlanIssues(issues: state.project.planIssues("world.terrain.coasts[\(i)]"))
        }
    }

    static let villageKinds = ["harbour", "hill", "market", "alpine", "lakeside", "fishing", "desert"]

    @ViewBuilder private func villagePanel(_ i: Int) -> some View {
        if let v = d.villages[ifAny: i] {
            let s = PlanSelection.village(i)
            Section {
                header(v.name.isEmpty ? "Village" : v.name, "house", "\(v.kind.planCapitalised) village")
                Text("Houses round a square, raised where the roads reach them. Drag its middle to move it, the round handle to change its reach and the square one its square. (A map file's villages are checked but not built yet.)")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Section("Village") {
                PlanTextField(title: "Name", value: v.name, disabled: !edit) { t in state.setField(s, ["name"], .string(t), action: "Rename Village") }
                Picker("Kind", selection: Binding(get: { v.kind }, set: { k in state.setField(s, ["kind"], .string(k), action: "Village Kind") })) {
                    ForEach(Self.villageKinds, id: \.self) { Text($0.planCapitalised).tag($0) }
                }
                .disabled(!edit)
                point("Middle", v.centre) { p in state.setField(s, ["centre"], .planMetres(p), action: "Move Village") }
                PlanNumberField(title: "Reach", value: v.radius, unit: "m", digits: 0, range: 20...5000, disabled: !edit) { r in
                    state.setField(s, ["radius"], .number(r), action: "Resize Village")
                }
                Toggle("Has a square", isOn: Binding(get: { v.square != nil }, set: { on in
                    state.setField(s, ["square"], on ? .number(30) : nil, action: on ? "Add Square" : "Remove Square")
                }))
                .disabled(!edit)
                if let sq = v.square {
                    PlanNumberField(title: "Square", value: sq, unit: "m", digits: 0, range: 5...1000,
                                    help: "The radius of its cobbled square: the roads within it are cobbled.", disabled: !edit) { r in
                        state.setField(s, ["square"], .number(r), action: "Resize Square")
                    }
                }
            }
            deleteSection(s, "Delete Village")
            PlanIssues(issues: state.project.planIssues("world.villages[\(i)]"))
        }
    }

    // MARK: A zone

    @ViewBuilder private func zonePanel(_ i: Int) -> some View {
        if let z = d.zones[ifAny: i] {
            let s = PlanSelection.zone(i)
            Section {
                header("Zone \(i + 1)", "square.stack.3d.down.right", z.indoors ? "Indoors" : z.changes.isEmpty ? "No look of its own yet" : "Changes the " + z.changes.joined(separator: ", "))
                Text("A stretch of the lap with a look of its own. Drag its square handles along the road to move its ends; its look is set in Look.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Section("Stretch") {
                Picker("Route", selection: Binding(get: { z.route }, set: { v in state.setField(s, ["route"], .string(v), action: "Zone Route") })) {
                    ForEach(d.routes, id: \.id) { Text($0.name.isEmpty ? $0.id : $0.name).tag($0.id) }
                }
                .disabled(!edit)
                PlanNumberField(title: "From", value: z.from * 100, unit: "%", digits: 2, range: 0...100, disabled: !edit) { v in
                    state.setField(s, ["from"], JSONValue.planRounded(v / 100, 4), action: "Change Zone")
                }
                PlanNumberField(title: "To", value: z.to * 100, unit: "%", digits: 2, range: 0...100,
                                help: "Below From, it runs on through the start line.", disabled: !edit) { v in
                    state.setField(s, ["to"], JSONValue.planRounded(v / 100, 4), action: "Change Zone")
                }
                PlanNumberField(title: "Blend", value: z.blend, unit: "m", digits: 0, range: 0...2000,
                                help: "The metres over which the look changes at each end.", disabled: !edit) { v in
                    state.setField(s, ["blend"], v == 40 ? nil : .number(v), action: "Zone Blend")
                }
                if let ri = d.routeIndex(z.route), let c = state.curves[ifAny: ri] {
                    LabeledContent("Length", value: Self.km(RouteCurve.wrap(z.to - z.from) * c.length))
                }
                LabeledContent("Gates", value: z.gate ? "Yes" : "No")
            }
            Section {
                Button("Edit Its Look in Look…", systemImage: "paintpalette") {
                    studio.show(StudioFocus(route: z.route, lap: z.from, path: "theme.json zones[\(i)]"), in: .look)
                }
                Button("Show in Street View", systemImage: "binoculars") { state.showInStreetView(s) }
                if edit { Button("Delete Zone", systemImage: "trash", role: .destructive) { state.delete(s) } }
            }
            PlanIssues(issues: state.project.planIssues("zones[\(i)]"))
        }
    }

    private func deleteSection(_ s: PlanSelection, _ title: String) -> some View {
        Section {
            Button("Show in Street View", systemImage: "binoculars") { state.showInStreetView(s) }
            if edit { Button(title, systemImage: "trash", role: .destructive) { state.delete(s) } }
        }
    }

    // MARK: Words

    static func km(_ m: Double) -> String { m >= 1000 ? String(format: "%.2f km", m / 1000) : "\(Int(clamped: m.rounded())) m" }

    static func hex(_ c: Color) -> String {
        let u = UIColor(c)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        u.getRed(&r, green: &g, blue: &b, alpha: &a)
        func byte(_ x: CGFloat) -> Int { Int((min(max(x, 0), 1) * 255).rounded()) }
        return String(format: "#%02x%02x%02x", byte(r), byte(g), byte(b))
    }
}
