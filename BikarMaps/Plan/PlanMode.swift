import SwiftUI
import simd
import BikarCore

/// The Plan mode: the map from above, to draw and change its routes and profile, its country (regions, hills, lakes,
/// villages), what's placed on it and its zones. The map in the middle, the profile under it, the inspector on the
/// right.
struct PlanMode: View {
    let project: MapProject
    @Environment(Studio.self) private var studio
    @Environment(\.colorScheme) private var scheme
    @State private var showingPicker = false
    @State private var showingUnderlay = false
    @AppStorage("plan-inspector") private var showInspector = true
    @AppStorage("plan-profile") private var showProfile = true
    @AppStorage("plan-profile-height") private var profileHeight = 230.0
    @State private var dragHeight: Double?
    @State private var pendingUnderlay: UnderlayKind?

    private var state: PlanState { PlanState.for(project) }

    var body: some View {
        let state = self.state
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                PlanBar(state: state, showingPicker: $showingPicker, showingUnderlay: $showingUnderlay,
                        showInspector: $showInspector, showProfile: $showProfile)
                Divider()
                ZStack(alignment: .top) {
                    PlanCanvas(state: state, underlay: state.underlay)
                    VStack(spacing: 8) {
                        if project.isReadOnly { readOnlyBanner }
                        if state.loading || state.underlay.busy {
                            ProgressView(state.loading ? "Reading the map…" : "Loading the underlay…")
                                .controlSize(.small)
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .background(.regularMaterial, in: Capsule())
                        }
                    }
                    .padding(10)
                    VStack {
                        Spacer()
                        PlanStatusBar(state: state)
                    }
                }
                .clipped()
                if showProfile {
                    profileHandle
                    ProfileEditor(state: state)
                        .frame(height: dragHeight ?? profileHeight)
                }
            }
            if showInspector {
                Divider()
                PlanInspector(state: state)
                    .frame(width: 320)
            }
        }
        .onAppear {
            state.studio = studio
            state.reload()
            state.adoptStudio()
            configureUnderlay()
            applyLaunchFlags(state)
        }
        .onChange(of: project.revision) { _, _ in
            state.reload()
            configureUnderlay()
        }
        .onChange(of: scheme) { _, _ in configureUnderlay() }
        .onChange(of: state.loading) { _, _ in
            configureUnderlay()
            // An underlay asked for at launch, once a big map's in and knows what it can have.
            if let u = pendingUnderlay, state.underlay.available.contains(u) {
                state.underlay.choose(u, doc: state.doc, project: project)
                pendingUnderlay = nil
            }
        }
        .onChange(of: studio.focus) { _, f in if f != nil, studio.mode == .plan { state.adoptStudio() } }
        .onChange(of: studio.modelToPlace) { _, m in if m != nil, studio.mode == .plan { state.adoptStudio() } }
        .onChange(of: studio.selectedPlacement) { _, p in
            if let p, state.selection != .placement(p), state.doc.placements.indices.contains(p) { state.selection = .placement(p) }
        }
        .onChange(of: studio.routeID) { _, id in
            if let id, let i = state.doc.routeIndex(id), i != state.active { state.active = i }
        }
        .popover(isPresented: Binding(get: { state.pickModelAt != nil }, set: { if !$0 { state.pickModelAt = nil } })) {
            PlanModelPicker(state: state)
        }
    }

    private func configureUnderlay() {
        state.underlay.configure(doc: state.doc, project: project, dark: scheme == .dark)
    }

    private var readOnlyBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "lock.fill")
            Text("This map is read-only. Edit a copy to change it.")
            Button("Edit a Copy") { studio.editCopy() }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
        }
        .font(.callout)
        .padding(.horizontal, 12).padding(.vertical, 7)
        .background(.regularMaterial, in: Capsule())
    }

    /// The bar between the map and the profile: drag it to make the profile taller or shorter.
    private var profileHandle: some View {
        ZStack {
            Divider()
            Capsule().fill(.secondary.opacity(0.5)).frame(width: 36, height: 4)
        }
        .frame(height: 8)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
            .onChanged { v in dragHeight = min(max(profileHeight - v.translation.height, 140), 520) }
            .onEnded { _ in
                if let h = dragHeight { profileHeight = h }
                dragHeight = nil
            })
        .help("Drag to make the profile taller or shorter")
    }

    /// For screenshots and checks: `-maps-plan-select <what>` selects something (`route:0`, `point:0:3`, `fork:0:0`,
    /// `region:1`, `hill:0`, `lake:2`, `village:0`, `placement:4`, `zone:1`), `-maps-plan-underlay <kind>` picks the
    /// underlay (`appleMap`, `satellite`, `chart`, `terrain`, `plain`), `-maps-plan-look x,y,span` looks at a spot,
    /// `-maps-plan-leg <n>` selects a leg in the profile and `-maps-plan-add <region|hill|lake|village|zone|route>`
    /// starts adding one.
    private func applyLaunchFlags(_ state: PlanState) {
        let d = UserDefaults.standard
        guard !Self.flagsApplied else { return }
        Self.flagsApplied = true
        if let u = d.string(forKey: "maps-plan-underlay").flatMap(UnderlayKind.init(rawValue:)) {
            if state.underlay.available.contains(u) { state.underlay.choose(u, doc: state.doc, project: project) } else { pendingUnderlay = u }
        }
        if let s = d.string(forKey: "maps-plan-select") {
            let bits = s.split(separator: ":").map(String.init)
            let n = bits.dropFirst().compactMap { Int($0) }
            let sel: PlanSelection? = switch (bits.first ?? "", n.count) {
            case ("route", 1): .route(n[0])
            case ("point", 2): .routePoint(n[0], n[1])
            case ("fork", 2): .fork(n[0], n[1])
            case ("region", 1): .region(n[0])
            case ("hill", 1): .hill(n[0])
            case ("lake", 1): .lake(n[0])
            case ("village", 1): .village(n[0])
            case ("placement", 1): .placement(n[0])
            case ("zone", 1): .zone(n[0])
            case ("coast", 1): .coast(n[0])
            default: nil
            }
            if let sel {
                state.selection = sel
                if d.string(forKey: "maps-plan-look") == nil, let p = state.spot(of: sel) { state.look(at: p, span: nil) }
            }
        }
        if let l = d.string(forKey: "maps-plan-look") {
            let v = l.split(separator: ",").compactMap { Double($0) }
            if v.count >= 2 { state.look(at: SIMD2(v[0], v[1]), span: v.count >= 3 ? v[2] : nil) }
        }
        if let leg = d.string(forKey: "maps-plan-leg").flatMap(Int.init) { state.selectedLeg = leg }
        if let add = d.string(forKey: "maps-plan-add") {
            let tool: PlanAdd? = switch add {
            case "region": .region
            case "hill": .hill
            case "lake": .lake
            case "village": .village
            case "zone": .zone
            case "route": .route
            default: nil
            }
            if let tool { state.tool = tool; state.note = tool.prompt + " Esc to stop." }
        }
        if d.bool(forKey: "maps-plan-picker") { showingPicker = true }
    }
    @MainActor private static var flagsApplied = false
}

/// The bar over Plan's map: the route, Add, what to show, the underlay, zoom, and the panels.
struct PlanBar: View {
    let state: PlanState
    @Binding var showingPicker: Bool
    @Binding var showingUnderlay: Bool
    @Binding var showInspector: Bool
    @Binding var showProfile: Bool

    var body: some View {
        HStack(spacing: 10) {
            routeMenu
            if state.editable {
                Menu {
                    Button("Model…", systemImage: "cube") { showingPicker = true }
                    Divider()
                    Button("Region", systemImage: "circle.dashed") { arm(.region) }
                    Button("Hill", systemImage: "mountain.2") { arm(.hill) }
                    Button("Lake", systemImage: "drop") { arm(.lake) }
                    Button("Village", systemImage: "house") { arm(.village) }
                    Button("Zone", systemImage: "square.stack.3d.down.right") { arm(.zone) }
                    Divider()
                    Button("Route", systemImage: "point.topleft.down.to.point.bottomright.curvepath") { arm(.route) }
                } label: {
                    Label("Add", systemImage: "plus")
                }
                .fixedSize()
                .help("Put something new on the map: choose what, then click where")
                .popover(isPresented: $showingPicker) { PlanModelPicker(state: state) }
            }
            Menu {
                ForEach(PlanLayer.allCases, id: \.self) { l in
                    Toggle(l.title, isOn: Binding(get: { state.layers.contains(l) }, set: { on in
                        if on { state.layers.insert(l) } else { state.layers.remove(l) }
                    }))
                }
            } label: {
                Label("Show", systemImage: "square.3.layers.3d")
            }
            .fixedSize()
            .help("Choose what the map shows")
            Button {
                showingUnderlay = true
            } label: {
                Label(state.underlay.kind.title, systemImage: state.underlay.kind.symbol)
            }
            .help("What's under the map")
            .popover(isPresented: $showingUnderlay) { UnderlayPanel(state: state) }
            Spacer(minLength: 8)
            lapChip
            Button("Fit", systemImage: "arrow.up.left.and.arrow.down.right") { state.fitSerial += 1 }
                .labelStyle(.iconOnly)
                .help("Show the whole map")
            Button("Show in Street View", systemImage: "binoculars") {
                if let s = state.selection { state.showInStreetView(s) } else { state.showInStreetView(route: state.active, lap: 0) }
            }
            .labelStyle(.iconOnly)
            .help("Show the selection (or the start line) in Street View")
            Toggle(isOn: $showProfile) { Label("Profile", systemImage: "chart.xyaxis.line") }
                .toggleStyle(.button)
                .labelStyle(.iconOnly)
                .help("Show or hide the profile")
            Toggle(isOn: $showInspector) { Label("Inspector", systemImage: "sidebar.right") }
                .toggleStyle(.button)
                .labelStyle(.iconOnly)
                .help("Show or hide the inspector")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .controlSize(.regular)
    }

    private func arm(_ t: PlanAdd) {
        state.tool = t
        state.note = t.prompt + " Esc to stop."
    }

    private var routeMenu: some View {
        Menu {
            ForEach(Array(state.doc.routes.enumerated()), id: \.offset) { r, route in
                Button {
                    state.active = r
                    state.selection = .route(r)
                } label: {
                    Label(route.name.isEmpty ? route.id : route.name, systemImage: r == state.active ? "checkmark" : "circle.fill")
                }
            }
        } label: {
            HStack(spacing: 6) {
                Circle().fill(Color(uiColor: PlanOverlayView.routeColour(state.active))).frame(width: 10, height: 10)
                Text(state.activeRoute.map { $0.name.isEmpty ? $0.id : $0.name } ?? "No routes")
            }
        }
        .fixedSize()
        .help("The route you're working on")
    }

    private var lapChip: some View {
        let target = state.activeCurve?.lap ?? 0
        let sum = LegsMath.total(state.activeRoute?.legs ?? [])
        let off = target > 0 ? sum / target - 1 : 0
        let ok = abs(off) <= LegsMath.lengthTolerance
        return HStack(spacing: 5) {
            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(ok ? .green : .orange)
            Text("Lap \(PlanInspector.km(target))")
            if !ok { Text(String(format: "legs %+.0f%%", off * 100)).foregroundStyle(.orange) }
        }
        .font(.callout.monospacedDigit())
        .help(ok ? "The legs add up to the drawn road (within 5%)." : "The legs don't add up to the drawn road: use Fit Legs to the Drawn Length in the profile.")
    }
}

/// Chooses what's under the map, and how strongly it shows.
struct UnderlayPanel: View {
    let state: PlanState

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Under the Map").font(.headline)
            ForEach(UnderlayKind.allCases) { k in
                let ok = state.underlay.available.contains(k)
                Button {
                    state.underlay.choose(k, doc: state.doc, project: state.project)
                } label: {
                    HStack {
                        Image(systemName: k.symbol).frame(width: 22)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(k.title)
                            Text(Self.about(k, ok: ok)).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if state.underlay.kind == k { Image(systemName: "checkmark").foregroundStyle(.tint) }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!ok)
                .opacity(ok ? 1 : 0.45)
            }
            Divider()
            HStack {
                Text("Strength")
                Slider(value: Binding(get: { state.underlay.opacity }, set: { state.underlay.opacity = $0 }), in: 0.15...1)
            }
            if let p = state.underlay.problem { Text(p).font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
            Text("Apple's map is shown here only, to draw by: nothing of it goes into the map.").font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(width: 320)
    }

    static func about(_ k: UnderlayKind, ok: Bool) -> String {
        switch k {
        case .appleMap: ok ? "The real place, from Apple Maps" : "For a map placed on the Earth"
        case .satellite: ok ? "The real place from above" : "For a map placed on the Earth"
        case .chart: ok ? "The map's own drawn picture (chart.json)" : "This map has no drawn picture"
        case .terrain: ok ? "Its ground's heights, shaded" : "This map has no height grid"
        case .plain: "The country, coloured by its regions"
        }
    }
}

/// The line along the foot of the map: what a click will do, what's under the pointer, or what just happened.
struct PlanStatusBar: View {
    let state: PlanState
    @Environment(Studio.self) private var studio

    var body: some View {
        let shown = state.tool != nil || state.note != nil || state.ghost != nil || state.hover != nil || state.underlay.problem != nil
        HStack(spacing: 12) {
            if let tool = state.tool {
                Label(state.note ?? tool.prompt, systemImage: "plus.circle.fill").foregroundStyle(.tint)
                Button("Stop") {
                    state.tool = nil
                    state.note = nil
                    studio.modelToPlace = nil
                }
                .controlSize(.small)
            } else if let note = state.note {
                Label(note, systemImage: "info.circle")
                Button("OK") { state.note = nil }.controlSize(.small).buttonStyle(.borderless)
            } else if state.ghost != nil {
                Label("Click to add a point here; drag to pull one out.", systemImage: "plus.circle")
            } else if let h = state.hover, let text = state.describe(h) {
                Label(text, systemImage: "cursorarrow.rays")
            } else if let underlayProblem = state.underlay.problem {
                Label(underlayProblem, systemImage: "exclamationmark.triangle").foregroundStyle(.secondary)
            }
        }
        .font(.callout)
        .lineLimit(1)
        .padding(.horizontal, shown ? 12 : 0).padding(.vertical, shown ? 6 : 0)
        .background(shown ? AnyShapeStyle(.regularMaterial) : AnyShapeStyle(.clear), in: Capsule())
        .frame(maxWidth: .infinity)
        .padding(.leading, 180)
        .padding(.trailing, 12)
        .padding(.bottom, 8)
        .allowsHitTesting(state.tool != nil || state.note != nil)
    }
}
