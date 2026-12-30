import SwiftUI
import simd
import BikarCore

/// Street View: the map in 3D, built by Bikar's own world builder from the map's working files. Ride along the road,
/// fly anywhere, or orbit for an overview; see it at any time of day and in the rain; click a placed model to select it,
/// drag it to move it (⌥-drag to turn it), Delete to remove it, and right-click the ground to add one there.
struct StreetViewMode: View {
    let project: MapProject
    @Environment(Studio.self) private var studio
    @State private var session: StreetSession?

    var body: some View {
        Group {
            if let session {
                StreetWorkspace(project: project, session: session)
            } else {
                Color.black
            }
        }
        .onAppear { session = StreetSession.session(for: project) }
    }
}

/// The 3D view with its bars and the inspector.
private struct StreetWorkspace: View {
    let project: MapProject
    @Bindable var session: StreetSession
    @Environment(Studio.self) private var studio

    var body: some View {
        VStack(spacing: 0) {
            StreetBar(project: project, session: session)
            Divider()
            ZStack {
                StreetCanvasView(session: session, interactive: true) { studio.modelToPlace = nil }
                    .accessibilityLabel("The map in 3D")
                overlays
            }
            if session.mode == .ride, session.stage != nil {
                Divider()
                RideBar(session: session)
            }
        }
        .inspector(isPresented: Binding(get: { session.selected != nil }, set: { if !$0 { session.selected = nil } })) {
            StreetInspector(project: project, session: session)
                .inspectorColumnWidth(min: 240, ideal: 280, max: 360)
        }
        .onAppear(perform: appear)
        .onChange(of: project.revision) { session.refresh() }
        .onChange(of: studio.focus) { takeFocus() }
        .onChange(of: session.selected) { _, i in if studio.selectedPlacement != i { studio.selectedPlacement = i } }
        .onChange(of: studio.selectedPlacement) { _, i in if session.selected != i { session.selected = i } }
        .onChange(of: session.routeID) { _, r in if let r, studio.routeID != r { studio.routeID = r } }
        .onChange(of: studio.routeID) { _, r in if let r, session.routeID != r, session.routes.contains(where: { $0.id == r }) { session.routeID = r } }
        .onChange(of: studio.modelToPlace) { _, m in session.placing = m.map { .model($0) } }
        .onChange(of: session.placing) { _, p in if p == nil, studio.modelToPlace != nil { studio.modelToPlace = nil } }
    }

    private func appear() {
        session.preview = nil
        session.previewOwner = nil
        session.showInPlan = { [weak studio] m in studio?.show(StudioFocus(point: m, route: studio?.routeID), in: .plan) }
        if let r = studio.routeID, session.routeID == nil || session.routes.contains(where: { $0.id == r }) { session.routeID = r }
        if let i = session.takeLaunchSelection() { studio.selectedPlacement = i } else { session.selected = studio.selectedPlacement }
        if let m = studio.modelToPlace { session.placing = .model(m) }
        session.appear()
        takeFocus()
    }

    private func takeFocus() {
        guard let f = studio.focus else { return }
        studio.focus = nil
        session.show(f)
    }

    @ViewBuilder private var overlays: some View {
        if let problem = session.problem, session.stage == nil {
            ContentUnavailableView {
                Label("Street View can't show this map yet", systemImage: "exclamationmark.triangle")
            } description: {
                Text(problem)
            } actions: {
                Button("Show the Issues") { studio.mode = .check }
                Button("Try Again") { session.rebuild() }
            }
            .background(.background)
        } else if session.stage == nil {
            VStack(spacing: 12) {
                ProgressView()
                Text(session.buildStage.isEmpty ? "Building the world" : session.buildStage)
                    .font(.callout).foregroundStyle(.white.opacity(0.85))
            }
        }
        VStack {
            HStack {
                Spacer()
                if session.building, session.stage != nil {
                    BuildingBadge(session: session)
                }
                if let thing = session.placing {
                    PlacingBadge(thing: thing) { session.placing = nil }
                }
                Spacer()
            }
            .padding(.top, 10)
            Spacer()
            HStack(alignment: .bottom) {
                StreetHints(mode: session.mode, canEdit: session.canEdit)
                Spacer()
            }
            .padding(10)
        }
    }
}

/// While a new world is built behind the one on screen.
private struct BuildingBadge: View {
    let session: StreetSession
    var body: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text(session.buildStage.isEmpty ? "Building" : session.buildStage).font(.callout)
            Button("Cancel") { session.cancelBuild() }
                .buttonStyle(.borderless)
                .help("Keep the world as it is on screen")
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(.regularMaterial, in: Capsule())
    }
}

private struct PlacingBadge: View {
    let thing: StreetThing
    let cancel: () -> Void
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "hand.point.up.left")
            Text("Click the ground to place \(thing.title)  ·  [ and ] turn it  ·  Esc cancels").font(.callout)
            Button("Cancel", action: cancel).buttonStyle(.borderless)
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(.regularMaterial, in: Capsule())
    }
}

/// What the keys and the pointer do, in the corner.
private struct StreetHints: View {
    let mode: StreetCameraMode
    let canEdit: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            switch mode {
            case .ride:
                Text("Drag to look round  ·  ← → or scroll to move along  ·  Space plays")
            case .fly:
                Text("W A S D to fly  ·  Q E down and up  ·  Shift faster  ·  drag to look")
            case .orbit:
                Text("Drag to go round  ·  scroll to zoom  ·  W A S D to move across")
            }
            Text(canEdit ? "Click a model to select it, drag to move it, ⌥-drag to turn it  ·  right-click to add one"
                 : "Click a model to see what it is  ·  right-click for more")
        }
        .font(.caption)
        .foregroundStyle(.white.opacity(0.9))
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 8))
        .allowsHitTesting(false)
    }
}

// MARK: - The bar along the top

private struct StreetBar: View {
    let project: MapProject
    @Bindable var session: StreetSession

    var body: some View {
        // Words and symbols where there's room; symbols alone where there isn't (the inspector open on a small window).
        ViewThatFits(in: .horizontal) {
            bar(compact: false)
            bar(compact: true)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity)
        .background(.bar)
    }

    private func bar(compact: Bool) -> some View {
        HStack(spacing: compact ? 8 : 12) {
            Picker("Camera", selection: $session.mode) {
                ForEach(StreetCameraMode.allCases) { m in
                    Label(m.title, systemImage: m.symbol).tag(m).help(m.help)
                }
            }
            .pickerStyle(.segmented)
            .fixedSize()
            .help("Ride along the road, fly anywhere, or orbit for an overview")

            if session.routes.count > 1 {
                Picker("Route", selection: Binding(get: { session.routeID ?? "" }, set: { session.routeID = $0 })) {
                    ForEach(session.routes, id: \.id) { r in Text(r.name).tag(r.id) }
                }
                .fixedSize()
                .help("Which of the map's routes to show")
            }

            Menu {
                Picker("Time of Day", selection: $session.time) {
                    ForEach(StreetTime.allCases) { t in Label(t.title, systemImage: t.symbol).tag(t) }
                }
                .pickerStyle(.inline)
            } label: {
                Label(session.time.title, systemImage: session.time.symbol)
            }
            .fixedSize()
            .help("See the map at another time of day (only here: it doesn't change the map)")

            Menu {
                Picker("Weather", selection: $session.weather) {
                    ForEach(StreetWeather.allCases) { w in Label(w.title, systemImage: w.symbol).tag(w) }
                }
                .pickerStyle(.inline)
            } label: {
                Label(session.weather.title, systemImage: session.weather.symbol)
            }
            .fixedSize()
            .help("See the map in the dry or the rain (only here: it doesn't change the map)")

            Spacer()

            if session.canEdit {
                AddModelMenu(project: project, session: session)
            }
            Button {
                session.rebuild()
            } label: {
                Label("Rebuild", systemImage: "arrow.clockwise")
            }
            .keyboardShortcut("r", modifiers: [.command, .option])
            .disabled(session.building)
            .help("Build the whole world again from the map's files (⌥⌘R)")
        }
        .labelStyle(StreetLabelStyle(compact: compact))
    }
}

/// A label's title and symbol, or the symbol alone when the bar's short of room.
private struct StreetLabelStyle: LabelStyle {
    let compact: Bool
    func makeBody(configuration: Configuration) -> some View {
        if compact {
            configuration.icon
        } else {
            HStack(spacing: 5) {
                configuration.icon
                configuration.title
            }
        }
    }
}

/// Chooses a model to place with the next click on the ground.
private struct AddModelMenu: View {
    let project: MapProject
    let session: StreetSession

    var body: some View {
        Menu {
            let own = StreetCatalog.models(project.files)
            if !own.isEmpty {
                Section("This Map's Models") {
                    ForEach(own, id: \.self) { n in Button(n) { session.placing = .model(n) } }
                }
            }
            let scenes = StreetCatalog.scenes(project.files)
            if !scenes.isEmpty {
                Section("This Map's Scenes") {
                    ForEach(scenes, id: \.self) { n in Button(n) { session.placing = .scene(n) } }
                }
            }
            Menu("Bikar's Models") {
                ForEach(StreetCatalog.base) { kind in
                    Menu(kind.name) {
                        ForEach(kind.models, id: \.ref) { m in Button(m.title) { session.placing = .model(m.ref) } }
                    }
                }
            }
        } label: {
            Label("Add Model", systemImage: "plus.circle")
        }
        .fixedSize()
        .help("Choose a model, then click the ground to place it")
    }
}

// MARK: - Riding along

private struct RideBar: View {
    @Bindable var session: StreetSession

    var body: some View {
        let L = max(session.lapLength, 1)
        HStack(spacing: 12) {
            Button {
                session.playing.toggle()
            } label: {
                Image(systemName: session.playing ? "pause.fill" : "play.fill").frame(width: 18)
            }
            .help(session.playing ? "Stop (Space)" : "Roll along the road (Space)")
            Menu {
                Picker("Speed", selection: $session.speedKmh) {
                    ForEach([15.0, 30, 45, 60, 120], id: \.self) { v in Text("\(Int(v)) km/h").tag(v) }
                }
                .pickerStyle(.inline)
            } label: {
                Text("\(Int(session.speedKmh)) km/h").monospacedDigit()
            }
            .fixedSize()
            .help("How fast to roll along")
            Button { session.step(-25) } label: { Image(systemName: "backward.frame").accessibilityLabel("Back 25 m") }
                .help("Back 25 m (←)")
            Slider(value: Binding(get: { min(max(session.rideS / L, 0), 1) }, set: { session.rideS = $0 * L }), in: 0...1)
                .help("Where round the lap")
            Button { session.step(25) } label: { Image(systemName: "forward.frame").accessibilityLabel("On 25 m") }
                .help("On 25 m (→)")
            Text(where_(L)).font(.callout.monospacedDigit()).foregroundStyle(.secondary).fixedSize()
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(.bar)
    }

    private func where_(_ L: Double) -> String {
        var parts = [String(format: "%.2f of %.2f km", session.rideS / 1000, L / 1000)]
        if let stage = session.stage {
            let lap = MapLap.of(stage.design)
            let s = min(max(session.rideS, 0), max(lap.course.totalLength - 0.1, 0))
            let g = lap.course.segment(at: s).grade
            parts.append(String(format: "%+.1f%%", g))
            if let seg = lap.segments.first(where: { s >= $0.start && s < $0.end }) { parts.append(seg.name) }
        }
        return parts.joined(separator: "  ·  ")
    }
}

// MARK: - The inspector

/// The selected placement: what it places, where, turned and sized how, with its edits.
private struct StreetInspector: View {
    let project: MapProject
    let session: StreetSession
    @State private var yaw: Double = 0
    @State private var turning = false

    var body: some View {
        let props = project.json("props.json")
        if let i = session.selected, let s = StreetEdits.summary(props, index: i) {
            Form {
                Section {
                    LabeledContent("Places", value: s.isScene ? "\(s.thing) (scene)" : s.thing)
                    LabeledContent("How", value: s.kind.title)
                    LabeledContent("Placement", value: "\(i + 1) of \(StreetEdits.placements(props).count)")
                }
                if let at = s.at {
                    Section("Where (metres east, south)") {
                        NumberRow(title: "East", value: at.x, step: 1) { session.setPosition(i, metres: SIMD2($0, at.y)) }
                        NumberRow(title: "South", value: at.y, step: 1) { session.setPosition(i, metres: SIMD2(at.x, $0)) }
                    }
                    .disabled(!session.canEdit)
                }
                Section("Turn") {
                    HStack {
                        Slider(value: Binding(get: { turning ? yaw : s.yaw }, set: { yaw = $0 }), in: 0...359.9, onEditingChanged: { editing in
                            if editing { yaw = s.yaw }
                            turning = editing
                            if !editing { session.turn(i, to: yaw) }
                        })
                        Text(String(format: "%.0f°", turning ? yaw : s.yaw)).monospacedDigit().frame(width: 40, alignment: .trailing)
                    }
                    HStack {
                        Button { session.turn(i, by: -15) } label: { Label("15°", systemImage: "rotate.left") }
                            .help("Turn it 15° anticlockwise ([)")
                        Button { session.turn(i, by: 15) } label: { Label("15°", systemImage: "rotate.right") }
                            .help("Turn it 15° clockwise (])")
                        Button { session.turn(i, by: 90) } label: { Label("90°", systemImage: "arrow.clockwise") }
                    }
                    .labelStyle(.titleAndIcon)
                }
                .disabled(!session.canEdit)
                Section("Size and Height") {
                    NumberRow(title: "Scale", value: s.scale, step: 0.1, range: 0.01...100) { session.set(i, "scale", to: $0) }
                    NumberRow(title: "Lift (m)", value: s.lift, step: 0.25) { session.set(i, "lift", to: $0) }
                    NumberRow(title: "Clear round (m)", value: s.clear, step: 5, range: 0...500) { session.set(i, "clear", to: $0) }
                        .help("Keeps Bikar's own trees, rocks, houses and crowd this far off")
                }
                .disabled(!session.canEdit)
                Section {
                    Button { session.lookAt(placement: i) } label: { Label("Look at It", systemImage: "scope") }
                        .help("Fly to where you can see it")
                    if s.kind == .at, session.canEdit {
                        Button { session.duplicate(i) } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
                    }
                    if let at = s.at {
                        Button { session.showInPlan?(at) } label: { Label("Show in Plan", systemImage: "map") }
                    } else {
                        Text("Placed along the road or scattered: change where in Plan.").font(.callout).foregroundStyle(.secondary)
                    }
                    if session.canEdit {
                        Button(role: .destructive) { session.delete(i) } label: { Label("Delete", systemImage: "trash") }
                            .help("Delete it (⌫ in the 3D view)")
                    }
                }
            }
            .formStyle(.grouped)
        } else {
            ContentUnavailableView("Nothing Selected", systemImage: "cube", description: Text("Click a model in the world to select it."))
        }
    }
}

/// A number you can type or step.
private struct NumberRow: View {
    let title: String
    let value: Double
    var step: Double = 1
    var range: ClosedRange<Double> = -1_000_000...1_000_000
    let set: (Double) -> Void
    @State private var text = ""

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 4) {
                TextField(title, text: $text)
                    .multilineTextAlignment(.trailing)
                    .labelsHidden()
                    .frame(width: 90)
                    .onSubmit { commit() }
                Stepper(title, onIncrement: { set(min(value + step, range.upperBound)) },
                        onDecrement: { set(max(value - step, range.lowerBound)) })
                    .labelsHidden()
            }
        }
        .onAppear { text = Self.format(value) }
        .onChange(of: value) { _, v in text = Self.format(v) }
    }

    private func commit() {
        guard let v = Double(text.replacingOccurrences(of: ",", with: "")) else { text = Self.format(value); return }
        set(min(max(v, range.lowerBound), range.upperBound))
    }

    static func format(_ v: Double) -> String {
        let s = String(format: "%.2f", v)
        return s.hasSuffix(".00") ? String(s.dropLast(3)) : s
    }
}
