import Charts
import MapKit
import SwiftUI
import simd
import UniformTypeIdentifiers
import BikarCore

/// New Map from GPX: drop or choose a GPX track, see it on the map with its profile, choose its name, its way back to the
/// start, its heights, OpenStreetMap's scenery and its look, then make it. The new map is written into the library and
/// handed to `onCreate` (which opens it in Plan).
struct NewMapFromGPXSheet: View {
    var start: URL?
    let onCreate: (URL) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(Library.self) private var library
    @Environment(Studio.self) private var studio
    @State private var model: GPXWizardModel
    /// Off, the track's map isn't drawn: Apple's servers aren't asked for it (a test's pictures of the sheet).
    private let showsMap: Bool
    @State private var importing = false
    @State private var targeted = false

    init(start: URL?, model: GPXWizardModel? = nil, showsMap: Bool = true, onCreate: @escaping (URL) -> Void) {
        self.start = start
        self.showsMap = showsMap
        self.onCreate = onCreate
        _model = State(initialValue: model ?? GPXWizardModel())
    }

    static let gpxType = UTType("com.topografix.gpx") ?? UTType(filenameExtension: "gpx") ?? .xml

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text("New Map from GPX").font(.title2.weight(.semibold))
                Text(model.track == nil ? "A map made from a ride or a route: its real roads, its real heights and what's around them."
                                        : "From \(model.fileName).")
                    .foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24).padding(.vertical, 16)
            Divider()
            content
            Divider()
            footer
        }
        .frame(width: 1000, height: 760)
        .fileImporter(isPresented: $importing, allowedContentTypes: [Self.gpxType, .xml]) { result in
            if case .success(let url) = result { model.load(url) }
        }
        .onAppear {
            if let start {
                model.load(start)
                applyLaunchFlags()
            }
        }
        .onDisappear { model.cancel() }
    }

    // MARK: The parts

    @ViewBuilder private var content: some View {
        switch model.phase {
        case .choose, .reading:
            dropZone
        case .options, .making, .failed:
            HStack(spacing: 0) {
                VStack(spacing: 12) {
                    Group { if showsMap { GPXTrackMap(model: model) } else { Color.secondary.opacity(0.1) } }
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.1)))
                    GPXProfileChart(model: model)
                        .frame(height: 150)
                    trackFacts
                }
                .padding(20)
                Divider()
                ScrollView {
                    choices
                        .padding(20)
                }
                .frame(width: 400)
                .disabled(model.phase == .making)
            }
        case .done(_, let notes):
            VStack(spacing: 16) {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 48)).foregroundStyle(.green)
                Text("“\(model.name)” is made").font(.title2.weight(.semibold))
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(notes, id: \.self) { n in
                        Label(n, systemImage: "info.circle").foregroundStyle(.secondary)
                    }
                    if let d = model.osmDate { Label(OSMAge.words(d), systemImage: "calendar").foregroundStyle(.secondary) }
                }
                .frame(maxWidth: 560)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var dropZone: some View {
        VStack(spacing: 18) {
            Spacer()
            Image(systemName: "point.bottomleft.forward.to.point.topright.scurvepath")
                .font(.system(size: 54, weight: .light))
                .foregroundStyle(targeted ? Color.accentColor : .secondary)
            Text(model.phase == .reading ? "Reading \(model.fileName)…" : "Drop a GPX file here")
                .font(.title2.weight(.semibold))
            Text("A ride or a route from your bike computer or ride app: a loop, out and back, or one way. The map is made on its real roads, with their real heights and what's around them.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 520)
            if model.phase == .reading {
                ProgressView().controlSize(.small)
            } else {
                Button("Choose GPX File…") { importing = true }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .keyboardShortcut("o", modifiers: .command)
            }
            if let e = model.loadError {
                Label(e, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                    .frame(maxWidth: 560)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                .foregroundStyle(targeted ? Color.accentColor : Color.primary.opacity(0.2))
                .padding(24)
        )
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first(where: { $0.pathExtension.lowercased() == "gpx" }) ?? urls.first else { return false }
            model.load(url)
            return true
        } isTargeted: { targeted = $0 }
    }

    private var trackFacts: some View {
        VStack(alignment: .leading, spacing: 6) {
            trackNumbers
            ForEach(model.trackNotes, id: \.self) { Label($0, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
        }
        .font(.callout)
    }

    private var trackNumbers: some View {
        HStack(spacing: 14) {
            if let a = model.analysis, let t = model.track {
                fact("ruler", String(format: "%.1f km", a.length / 1000))
                if let up = a.ascent { fact("arrow.up.right", String(format: "%.0f m up", up)) }
                fact(a.shape == .loop ? "arrow.triangle.2.circlepath" : (a.shape == .outAndBack ? "arrow.left.arrow.right" : "arrow.right"), a.shape.label)
                fact("mappin.and.ellipse", "\(t.points.count.formatted()) points")
                Spacer()
                Button("Choose Another…") { model.startOver(); importing = true }
                    .disabled(model.phase == .making)
            }
        }
    }

    private func fact(_ symbol: String, _ text: String) -> some View {
        Label(text, systemImage: symbol).foregroundStyle(.secondary).lineLimit(1)
    }

    private var choices: some View {
        @Bindable var model = model
        return VStack(alignment: .leading, spacing: 22) {
            section("Name") {
                TextField("Name", text: $model.name, prompt: Text("Box Hill Loop"))
                    .textFieldStyle(.roundedBorder)
                if let p = model.nameProblem {
                    Label(p, systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.orange)
                } else {
                    Text("Saved in \(Library.displayPath(library.newFolder(for: model.name).path))")
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
            }
            section("The way back to the start") {
                if let a = model.analysis {
                    Text(a.shape == .loop ? "The track ends where it starts." : (a.shape == .outAndBack
                         ? "The track goes out and comes back the same way."
                         : String(format: "The track ends %.1f km from its start. A lap has to come back round.", a.gap / 1000)))
                        .font(.caption).foregroundStyle(.secondary)
                    ForEach(a.choices) { w in
                        WayBackRow(way: w, selected: model.wayBack == w, suggested: w == a.recommended, note: note(for: w)) {
                            model.wayBack = w
                        }
                    }
                }
            }
            section("Heights") {
                Picker("Heights", selection: $model.heights) {
                    ForEach(MapMaker.HeightSource.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .disabled(model.track?.points.contains(where: { $0.ele != nil }) != true)
                Text(model.heights == .terrain
                     ? "The real ground all round the route, downloaded from AWS Terrain Tiles."
                     : "The heights the file recorded. The ground round the route is Bikar's own country.")
                    .font(.caption).foregroundStyle(.secondary)
                if model.track?.points.contains(where: { $0.ele != nil }) != true {
                    Text("This file has no heights of its own.").font(.caption).foregroundStyle(.secondary)
                }
            }
            section("OpenStreetMap") {
                ForEach(OSMBridge.layers, id: \.id) { layer in
                    Toggle(isOn: Binding(get: { model.layers.contains(layer.id) },
                                         set: { if $0 { model.layers.insert(layer.id) } else { model.layers.remove(layer.id) } })) {
                        Text(layer.title)
                    }
                    .help(layer.detail)
                }
                Toggle("Road names", isOn: $model.nameRoads)
                    .help("Climbs and sprints are named after their roads, and the ride shows the street you're on.")
                Text("Map data © OpenStreetMap contributors. Maps made with it carry its licence (ODbL).")
                    .font(.caption).foregroundStyle(.secondary)
            }
            section("Look") {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    ForEach(LookPreset.all) { p in
                        LookChip(preset: p, selected: p == model.look) { model.look = p }
                            .help(p.summary)
                    }
                }
                Picker("Time of day", selection: $model.time) {
                    ForEach(GPXWizardModel.times, id: \.id) { Text($0.title).tag($0.id) }
                }
            }
        }
    }

    private func note(for w: WayBack) -> String? {
        guard let a = model.analysis else { return nil }
        switch w {
        case .byRoads:
            guard model.wayBack == .byRoads else { return nil }
            switch model.roadsState {
            case .idle: return nil
            case .finding: return "Finding the roads…"
            case .found(let m):
                let age = model.roadsDate.map { " " + OSMAge.words($0) } ?? ""
                return (model.roadsBackIsTheTrack ? "The shortest way back is the road you came by: it's ridden back the same way."
                                                  : String(format: "%.1f km by the roads.", m / 1000)) + age
            case .failed(let why): return why
            }
        case .straight:
            if let h0 = a.ele.first ?? nil, let h1 = a.ele.last ?? nil, a.gap > 50 {
                let g = abs(h1 - h0) / a.gap * 100
                let most = ProfileFitter.roadGrade(surveyed: model.heights == .terrain)
                if g >= most { return String(format: "%.0f%% steep: the road would be levelled to %.0f%%.", g, most) }
            }
            return String(format: "%.1f km straight back", a.gap / 1000)
        case .sameWay:
            return String(format: "A %.1f km lap", (a.shape == .outAndBack ? a.length : 2 * a.length) / 1000)
        case .asRecorded:
            return a.gap > 30 ? String(format: "Its last %.0f m joined straight to the start", a.gap) : nil
        }
    }

    private func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            content()
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            switch model.phase {
            case .making:
                ProgressView(value: model.progress)
                    .frame(width: 260)
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.step).lineLimit(2)
                    if let d = model.osmDate { Text(OSMAge.words(d)).font(.caption) }
                }
                .font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("Stop") { model.cancel() }
                    .keyboardShortcut(.cancelAction)
            case .failed(let why):
                Label(why, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red).lineLimit(3).font(.callout)
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Try Again") { make() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            case .done(let folder, _):
                Spacer()
                Button("Open Map") { opened(folder, model.made) }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            case .options:
                if let b = model.blocker {
                    Label(b, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.callout).lineLimit(2)
                } else if let lap = model.estimatedLap {
                    Text(String(format: "The lap will be about %.1f km. It opens in Plan when it's made.", lap / 1000))
                        .font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Make Map") { make() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.blocker != nil)
            case .choose, .reading:
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 14)
    }

    private func make() {
        model.make(library: library, author: StudioSettings.authorName) { folder, made in opened(folder, made) }
    }

    /// Hands the new map over (it opens in Plan), saying at the foot of the window what was made.
    private func opened(_ folder: URL, _ made: MapMaker.Result?) {
        let name = model.name.trimmingCharacters(in: .whitespaces)
        onCreate(folder)
        if let made {
            let more = made.brought.isEmpty ? "" : " From OpenStreetMap: " + made.brought.joined(separator: "; ") + "."
            let age = made.osmDate.map { " " + OSMAge.words($0) } ?? ""
            studio.notice = StudioNotice("Made “\(name)”: \(made.summary).\(more)\(age)", undo: false)
        }
    }

    /// For screenshots and checks: `-maps-gpx-back <loop|same|roads|straight>`, `-maps-gpx-heights <terrain|gpx>`,
    /// `-maps-gpx-look <look id>`, `-maps-gpx-time <time>`, `-maps-gpx-name <name>`, `-maps-gpx-osm <all|none|layer,…>`,
    /// `-maps-gpx-names YES|NO` and `-maps-gpx-make YES` (make it straight away), applied once the track opened at
    /// launch (`-maps-open <file.gpx>`) is read.
    private func applyLaunchFlags() {
        let d = UserDefaults.standard
        guard d.string(forKey: "maps-open")?.lowercased().hasSuffix(".gpx") == true else { return }
        Task {
            for _ in 0..<100 where model.phase != .options { try? await Task.sleep(for: .milliseconds(100)) }
            if let b = d.string(forKey: "maps-gpx-back").flatMap(WayBack.init(rawValue:)) { model.wayBack = b }
            if let h = d.string(forKey: "maps-gpx-heights").flatMap(MapMaker.HeightSource.init(rawValue:)) { model.heights = h }
            if let l = d.string(forKey: "maps-gpx-look").flatMap(LookPreset.named) { model.look = l }
            if let t = d.string(forKey: "maps-gpx-time") { model.time = t }
            if let n = d.string(forKey: "maps-gpx-name") { model.name = n }
            if let l = d.string(forKey: "maps-gpx-osm") {
                model.layers = l == "all" ? Set(OSMBridge.layers.map(\.id)) : (l == "none" ? [] : Set(l.split(separator: ",").map(String.init)))
            }
            if d.object(forKey: "maps-gpx-names") != nil { model.nameRoads = d.bool(forKey: "maps-gpx-names") }
            if d.bool(forKey: "maps-gpx-make") {
                for _ in 0..<300 where model.wayBack == .byRoads && model.roadsState == .finding { try? await Task.sleep(for: .milliseconds(100)) }
                make()
            }
        }
    }
}

/// One way back, as a radio choice: its name, what it does, and a note (its length, or why it won't do).
private struct WayBackRow: View {
    let way: WayBack
    let selected: Bool
    let suggested: Bool
    let note: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(selected ? Color.accentColor : .secondary)
                    .font(.system(size: 15))
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(way.title).font(.callout.weight(.medium))
                        if suggested {
                            Text("Suggested").font(.caption2.weight(.semibold))
                                .padding(.horizontal, 6).padding(.vertical, 1)
                                .background(Color.accentColor.opacity(0.15), in: Capsule())
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                    Text(way.detail).font(.caption).foregroundStyle(.secondary)
                    if let note, selected || way == .straight {
                        Text(note).font(.caption).foregroundStyle(note.contains("No roads") || note.contains("levelled") ? .orange : .secondary)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 8).fill(selected ? Color.accentColor.opacity(0.1) : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// A look to choose: its symbol on its sky's colour, and its name.
private struct LookChip: View {
    let preset: LookPreset
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: preset.symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 22, height: 22)
                    .background(LinearGradient(colors: [Color(hex: preset.swatch[0]), Color(hex: preset.swatch[1])], startPoint: .top, endPoint: .bottom),
                                in: RoundedRectangle(cornerRadius: 5))
                Text(preset.name).font(.callout).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(5)
            .background(RoundedRectangle(cornerRadius: 7).fill(selected ? Color.accentColor.opacity(0.16) : Color(uiColor: .secondarySystemBackground)))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.08), lineWidth: selected ? 2 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// The track on Apple's map (a snapshot of it, as Plan's underlay is): the ride in Bikar's orange, the way back dashed
/// blue, the start and the end. Drawn on a plain ground if the map can't be had (offline).
struct GPXTrackMap: View {
    let model: GPXWizardModel
    @Environment(\.colorScheme) private var scheme
    @State private var shot: MKMapSnapshotter.Snapshot?
    @State private var shotSize: CGSize = .zero
    @State private var failed = false

    private struct Key: Equatable {
        var size: CGSize
        var file: String
        var back: Int
        var dark: Bool
    }

    var body: some View {
        GeometryReader { geo in
            let track = model.trackLine, back = model.wayBackLine
            ZStack {
                if let shot, shotSize == geo.size {
                    Image(uiImage: shot.image).resizable().interpolation(.high)
                } else {
                    Color(uiColor: .secondarySystemBackground)
                }
                Canvas { ctx, size in
                    let project = projector(size: size, track: track, back: back)
                    func path(_ line: [SIMD2<Double>]) -> Path {
                        var p = Path()
                        p.addLines(line.map(project))
                        return p
                    }
                    if track.count >= 2 {
                        ctx.stroke(path(track), with: .color(Color(hex: 0x101418).opacity(0.55)), style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
                        ctx.stroke(path(track), with: .color(Color(hex: 0xFF8A3D)), style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                    }
                    if back.count >= 2 {
                        ctx.stroke(path(back), with: .color(Color(hex: 0x2E7CF6)), style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round, dash: [7, 6]))
                    }
                    if let s = track.first, let e = track.last {
                        let ps = project(s), pe = project(e)
                        if hypot(ps.x - pe.x, ps.y - pe.y) > 8 {
                            ctx.fill(Path(ellipseIn: CGRect(x: pe.x - 6, y: pe.y - 6, width: 12, height: 12)), with: .color(Color(hex: 0xFF4A3A)))
                            ctx.stroke(Path(ellipseIn: CGRect(x: pe.x - 6, y: pe.y - 6, width: 12, height: 12)), with: .color(.white), lineWidth: 2)
                        }
                        ctx.fill(Path(ellipseIn: CGRect(x: ps.x - 7, y: ps.y - 7, width: 14, height: 14)), with: .color(.white))
                        ctx.stroke(Path(ellipseIn: CGRect(x: ps.x - 7, y: ps.y - 7, width: 14, height: 14)), with: .color(Color(hex: 0x101418)), lineWidth: 3)
                    }
                }
                VStack {
                    Spacer()
                    HStack(spacing: 10) {
                        if shot == nil && !failed { ProgressView().controlSize(.small) }
                        if failed { Text("Apple's map couldn't be loaded: the track is drawn on its own.").font(.caption).foregroundStyle(.secondary) }
                        Spacer()
                        Label("Start", systemImage: "circle").font(.caption2.weight(.semibold))
                        if back.count >= 2 { Label("The way back", systemImage: "line.diagonal").font(.caption2.weight(.semibold)).foregroundStyle(Color(hex: 0x2E7CF6)) }
                    }
                    .padding(8)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8))
                    .padding(8)
                }
            }
            .task(id: Key(size: geo.size, file: model.fileName, back: back.count, dark: scheme == .dark)) {
                await snap(size: geo.size, track: track, back: back)
            }
        }
    }

    /// The bounds to show: the track and its way back, padded, grown to the view's shape (Web Mercator points).
    private func bounds(size: CGSize, track: [SIMD2<Double>], back: [SIMD2<Double>]) -> MKMapRect {
        var lo = SIMD2(Double.greatestFiniteMagnitude, Double.greatestFiniteMagnitude), hi = -lo
        for c in track + back {
            let p = MKMapPoint(CLLocationCoordinate2D(latitude: c.x, longitude: c.y))
            lo = simd_min(lo, SIMD2(p.x, p.y))
            hi = simd_max(hi, SIMD2(p.x, p.y))
        }
        guard lo.x <= hi.x else { return .world }
        var w = hi.x - lo.x, h = hi.y - lo.y
        let pad = max(w, h) * 0.12 + 200
        w += 2 * pad
        h += 2 * pad
        let aspect = Double(max(size.width, 1) / max(size.height, 1))
        if w / h < aspect { w = h * aspect } else { h = w / aspect }
        let mid = (lo + hi) / 2
        return MKMapRect(x: mid.x - w / 2, y: mid.y - h / 2, width: w, height: h)
    }

    /// Where a latitude and longitude falls in the view: through the snapshot, or the same bounds without one.
    private func projector(size: CGSize, track: [SIMD2<Double>], back: [SIMD2<Double>]) -> (SIMD2<Double>) -> CGPoint {
        if let shot, shotSize == size {
            return { shot.point(for: CLLocationCoordinate2D(latitude: $0.x, longitude: $0.y)) }
        }
        let r = bounds(size: size, track: track, back: back)
        return { c in
            let p = MKMapPoint(CLLocationCoordinate2D(latitude: c.x, longitude: c.y))
            return CGPoint(x: (p.x - r.minX) / r.width * size.width, y: (p.y - r.minY) / r.height * size.height)
        }
    }

    private func snap(size: CGSize, track: [SIMD2<Double>], back: [SIMD2<Double>]) async {
        guard size.width > 20, size.height > 20, track.count >= 2 else { return }
        // Wait for the size to settle (a sheet opening animates).
        try? await Task.sleep(for: .milliseconds(250))
        guard !Task.isCancelled else { return }
        let opts = MKMapSnapshotter.Options()
        opts.mapRect = bounds(size: size, track: track, back: back)
        opts.size = size
        opts.scale = 2
        opts.mapType = .standard
        opts.pointOfInterestFilter = .excludingAll
        opts.traitCollection = UITraitCollection(userInterfaceStyle: scheme == .dark ? .dark : .light)
        do {
            let s = try await MKMapSnapshotter(options: opts).start()
            guard !Task.isCancelled else { return }
            shot = s
            shotSize = size
            failed = false
        } catch {
            if !Task.isCancelled { failed = true }
        }
    }
}

/// The track's heights against distance.
struct GPXProfileChart: View {
    let model: GPXWizardModel

    var body: some View {
        let p = model.profile
        if p.count >= 2 {
            let lo = p.map(\.m).min() ?? 0, hi = p.map(\.m).max() ?? 1
            let pad = max((hi - lo) * 0.1, 10)
            Chart {
                ForEach(Array(p.enumerated()), id: \.offset) { _, q in
                    AreaMark(x: .value("Distance", q.km), yStart: .value("Base", lo - pad), yEnd: .value("Height", q.m))
                        .foregroundStyle(LinearGradient(colors: [Color(hex: 0xFF8A3D).opacity(0.55), Color(hex: 0xFF8A3D).opacity(0.1)], startPoint: .top, endPoint: .bottom))
                    LineMark(x: .value("Distance", q.km), y: .value("Height", q.m))
                        .foregroundStyle(Color(hex: 0xFF8A3D))
                        .lineStyle(StrokeStyle(lineWidth: 2))
                }
            }
            .chartYScale(domain: (lo - pad)...(hi + pad))
            .chartXAxisLabel("km")
            .chartYAxisLabel("m")
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: 10).fill(Color(uiColor: .secondarySystemBackground))
                Text(model.track == nil ? "" : "No heights in this file: they'll come from the terrain.")
                    .foregroundStyle(.secondary)
            }
        }
    }
}
