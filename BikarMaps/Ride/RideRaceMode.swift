import SwiftUI
import UIKit
import CryptoKit
import BikarNet
import BikarCore
import BikarTrainers

/// Ride & Race: ride the map in Bikar's own ride screen with its cast as the bots, make a private race on it (code, link,
/// QR code), and sign and share it.
struct RideRaceMode: View {
    let project: MapProject
    @Environment(Studio.self) private var studio
    @AppStorage(RideTab.key) private var tab: RideTab = .ride

    var body: some View {
        let ride = TestRide.shared
        Group {
            if ride.isRiding, ride.ridingProject == project.id, let app = ride.app, let engine = ride.engine {
                LiveTestRide(project: project, ride: ride, app: app, engine: engine)
            } else {
                VStack(spacing: 0) {
                    Picker("Ride & Race", selection: $tab) {
                        ForEach(RideTab.allCases) { t in Label(t.title, systemImage: t.symbol).tag(t) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(maxWidth: 460)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .help("Test ride the map, race friends on it, or sign and share it")
                    Divider()
                    switch tab {
                    case .ride: TestRideSetup(project: project)
                    case .race: PrivateRaceView(project: project)
                    case .share: SignShareView(project: project)
                    }
                }
            }
        }
        // Leaving the mode (or the map) ends a test ride: its 3D view goes, and the map may change meanwhile.
        .onDisappear { if ride.ridingProject == project.id { ride.end() } }
        .onAppear { RideLaunch.applyTab() }
        .task {
            ride.makeApp()
            RideLaunch.applyOptions()
            if RideLaunch.startsRide, !RideLaunch.started {
                RideLaunch.started = true
                ride.start(project, routeID: studio.routeID)
                // `-maps-ride-press <n>`: n presses of ↑ (↓ if negative) 15 s in, through the ride's own Harder/Easier.
                if let n = LaunchFlags.value("-maps-ride-press").flatMap(Int.init) {
                    try? await Task.sleep(for: .seconds(15))
                    for _ in 0..<abs(n) { ride.harder(n > 0) }
                }
                if let after = RideLaunch.endsAfter {
                    try? await Task.sleep(for: .seconds(after))
                    ride.end()
                }
            }
        }
    }
}

enum RideTab: String, CaseIterable, Identifiable {
    case ride, race, share
    var id: String { rawValue }
    var title: String {
        switch self {
        case .ride: "Test Ride"
        case .race: "Private Race"
        case .share: "Sign & Share"
        }
    }
    var symbol: String {
        switch self {
        case .ride: "bicycle"
        case .race: "qrcode"
        case .share: "signature"
        }
    }

    static let key = "maps.ride.tab"

    /// Shows this tab (the menu's commands use it).
    static func show(_ tab: RideTab) { UserDefaults.standard.set(tab.rawValue, forKey: key) }

    /// `-maps-ride-tab ride|race|share`.
    static var launchTab: RideTab? { LaunchFlags.value("-maps-ride-tab").flatMap(RideTab.init(rawValue:)) }
}

/// Ride & Race's launch flags, for screenshots and checks: `-maps-ride-start` starts a test ride on the map opened with
/// `-maps-open` (with `-maps-ride-speed 1|2|4`, `-maps-ride-bots <n>`, `-maps-ride-at <fraction of the lap>`,
/// `-maps-ride-style steady|autopilot`, `-maps-ride-end <seconds>`; `-maps-ride-power simulated|trainer` sets the
/// power without riding), and `-maps-race-make` makes a race's code on the
/// Private Race tab.
@MainActor
enum RideLaunch {
    static let startsRide = LaunchFlags.arguments.contains("-maps-ride-start")
    static var started = false
    static let makesRace = LaunchFlags.arguments.contains("-maps-race-make")
    static var raceMade = false
    static var shared = false

    /// Debug builds only: `-maps-test-key <64 hex>` signs with a throwaway key instead of yours (never the Keychain's), and
    /// `-maps-sign-now` signs the open map with it on Sign & Share, so signing can be checked without touching your key.
    static let testKey: Identity? = {
        #if DEBUG
        guard let hex = LaunchFlags.value("-maps-test-key"), let d = Data(hex: hex),
              let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: d) else { return nil }
        return Identity(privateKey: key, nonce: 0)
        #else
        return nil
        #endif
    }()
    static let signsNow = testKey != nil && LaunchFlags.arguments.contains("-maps-sign-now")
    /// `-maps-ride-end <seconds>`: ends the launch's test ride that long after it was started.
    static let endsAfter = LaunchFlags.value("-maps-ride-end").flatMap(Double.init)
    private static var tabApplied = false

    /// `-maps-ride-tab`, once.
    static func applyTab() {
        guard !tabApplied else { return }
        tabApplied = true
        if let t = RideTab.launchTab { RideTab.show(t) }
    }

    private static var optionsApplied = false

    /// The flags' choices, over the remembered ones: once, before anything starts a ride.
    static func applyOptions() {
        guard !optionsApplied else { return }
        optionsApplied = true
        var o = TestRide.shared.options
        apply(&o)
        TestRide.shared.options = o
    }

    static func apply(_ o: inout TestRideOptions) {
        if let s = LaunchFlags.value("-maps-ride-speed").flatMap(Double.init) { o.speed = s }
        if let n = LaunchFlags.value("-maps-ride-bots").flatMap(Int.init) { o.bots = n }
        if let f = LaunchFlags.value("-maps-ride-at").flatMap(Double.init) { o.startAt = f }
        if let s = LaunchFlags.value("-maps-ride-style").flatMap(TestRideOptions.Style.init(rawValue:)) { o.style = s }
        if let p = LaunchFlags.value("-maps-ride-power").flatMap(TestRideOptions.Power.init(rawValue:)) { o.power = p }
        if startsRide { o.power = .simulated }
    }
}

// MARK: - Setting up a test ride

struct TestRideSetup: View {
    let project: MapProject
    @Environment(Studio.self) private var studio
    @Bindable private var ride = TestRide.shared

    private var report: MapReport? { project.report }
    private var routes: [MapRouteSummary] { report?.routes ?? [] }
    private var route: MapRouteSummary? { routes.first { $0.id == studio.routeID } ?? routes.first }
    private var castCount: Int { report?.cast.count ?? 0 }

    var body: some View {
        ScrollViewReader { proxy in
            Form {
                if let failure { failureSection(failure) }
                readiness
                if let last = ride.last { LastRideSection(result: last) }
                routeSection
                ridingSection
                ridersSection
                PowerSection(ride: ride).id("power")
                lookSection.id("look")
            }
            .formStyle(.grouped)
            .readableWidth()
            .task {
                // `-maps-ride-scroll power|look`, for screenshots.
                if let to = LaunchFlags.value("-maps-ride-scroll") {
                    try? await Task.sleep(for: .milliseconds(600))
                    proxy.scrollTo(to, anchor: .top)
                }
            }
        }
        // Start is always in reach, under the form.
        .safeAreaInset(edge: .bottom, spacing: 0) { startBar }
        .onAppear { RideLaunch.applyOptions() }
    }

    private var failure: String? { if case .failed(let why) = ride.phase { why } else { nil } }

    private func failureSection(_ why: String) -> some View {
        Section {
            Label(why, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            HStack {
                if why.contains("in Check") { Button("Show in Check") { ride.dismissFailure(); studio.mode = .check } }
                Button("OK") { ride.dismissFailure() }
            }
        }
    }

    /// Whether the map can be ridden: Bikar rides only a map that checks out.
    @ViewBuilder private var readiness: some View {
        if report == nil {
            Section { Label("Checking the map…", systemImage: "hourglass").foregroundStyle(.secondary) }
        } else if let report, !report.ok {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Label(report.errors.count == 1 ? "The map has an error" : "The map has \(report.errors.count) errors",
                          systemImage: "xmark.octagon.fill").foregroundStyle(.red).font(.headline)
                    Text("Bikar rides only a map that checks out. Fix what Check lists, then ride it here.")
                        .foregroundStyle(.secondary)
                    Button("Show in Check") { studio.mode = .check }
                }
            }
        }
    }

    private var routeSection: some View {
        Section("Route") {
            if routes.isEmpty {
                Text("The map has no route yet. Draw one in Plan.").foregroundStyle(.secondary)
            } else {
                Picker("Route", selection: Binding(get: { route?.id ?? "" }, set: { studio.routeID = $0 })) {
                    ForEach(routes, id: \.id) { r in Text(r.name).tag(r.id) }
                }
                if let route {
                    LabeledContent("Lap") {
                        Text("\(GalleryCheck.km(route.lapLength)) · \(Int(clamped: route.ascent.rounded())) m climbed")
                    }
                    RouteProfile(heights: route.lap.course.elevations, mark: ride.options.startAt)
                        .frame(height: 64)
                        .help("The lap's profile. The line shows where the ride starts.")
                    LabeledContent("Start") {
                        HStack {
                            Slider(value: $ride.options.startAt, in: 0...0.95)
                                .frame(minWidth: 160)
                            Text(ride.options.startAt == 0 ? "On the line" : "\(GalleryCheck.km(route.lapLength * ride.options.startAt)) in")
                                .monospacedDigit().foregroundStyle(.secondary).frame(width: 90, alignment: .trailing)
                        }
                    }
                    .help("Where round the lap the ride starts: the ride gets there at once, the bots with you")
                    if let lap = studio.focus?.lap, studio.focus?.route == nil || studio.focus?.route == route.id {
                        Button("Start Where Plan Is Looking (\(Int((lap * 100).rounded()))% Round)") { ride.options.startAt = min(max(lap, 0), 0.95) }
                    }
                }
            }
        }
    }

    private var ridingSection: some View {
        Section("Ride") {
            Picker("Kind of ride", selection: $ride.options.kind) {
                ForEach(TestRideOptions.Kind.allCases) { k in Text(k.title).tag(k) }
            }
            .pickerStyle(.segmented)
            if ride.options.kind == .justRide {
                Stepper(value: $ride.options.minutes, in: 5...240, step: 5) {
                    LabeledContent("How long", value: "\(ride.options.minutes) min")
                }
            } else {
                Stepper(value: $ride.options.laps, in: 1...40) {
                    LabeledContent("Laps") {
                        Text("\(ride.options.laps)" + (route.map { " · " + GalleryCheck.km($0.lapLength * Double(ride.options.laps)) } ?? ""))
                    }
                }
                Picker("Won by", selection: $ride.options.format) {
                    ForEach(RaceFormat.allCases) { f in Text(f.title).tag(f) }
                }
            }
            LabeledContent("Speed") {
                Picker("Speed", selection: $ride.options.speed) {
                    ForEach(TestRideOptions.speeds, id: \.self) { s in Text("\(Int(s))×").tag(s) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 220)
            }
            .help("Ride time runs this much faster than the clock: a 20-minute lap takes 5 at 4×")
            Text("Ride time runs faster than the clock: the riders, the physics and the day all keep up. You can change it as you ride.")
                .font(.callout).foregroundStyle(.secondary)
        }
    }

    private var ridersSection: some View {
        Section("Bots") {
            Stepper(value: $ride.options.bots, in: 0...TestRide.maxBots(castCount)) {
                LabeledContent("Riders with you", value: ride.options.bots == 0 ? "None" : "\(min(ride.options.bots, TestRide.maxBots(castCount)))")
            }
            if let cast = report?.cast, !cast.isEmpty {
                let riding = cast.prefix(ride.options.bots)
                Text("The map's own cast rides with you, in cast.json's order\(riding.isEmpty ? "." : ":")")
                    .font(.callout).foregroundStyle(.secondary)
                ForEach(Array(riding), id: \.id) { r in
                    LabeledContent("\(r.emoji)  \(r.name)", value: r.specialty.title)
                }
            } else {
                Text("The map has no cast of its own (cast.json), so Bikar's own riders come along. Add a cast in Look.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    private var lookSection: some View {
        Section("Light and sound") {
            Picker("Time of day", selection: $ride.options.time) {
                ForEach(TimeChoice.allCases) { t in Text(t == .auto ? "As the map says" : t.title).tag(t) }
            }
            Picker("Weather", selection: $ride.options.weather) {
                ForEach(WeatherChoice.allCases) { w in Text(w == .auto ? "As the map says" : w.title).tag(w) }
            }
            Toggle("Soundtrack and crowd", isOn: $ride.options.sound)
                .help("Bikar's soundtrack in the map's mood (theme.json's music), and the roadside crowd")
        }
    }

    private var startBar: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 12) {
                if case .preparing(let stage) = ride.phase {
                    ProgressView().controlSize(.small)
                    Text(stage).foregroundStyle(.secondary)
                    Spacer()
                    Button("Cancel") { ride.cancelPreparing() }
                } else {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(startNote).foregroundStyle(.secondary)
                        Text("Test rides are never saved. Edits made during one come in on the next.")
                            .font(.caption).foregroundStyle(.tertiary)
                    }
                    Spacer()
                    Button {
                        ride.start(project, routeID: route?.id)
                    } label: {
                        Label("Start Test Ride", systemImage: "play.fill").frame(minWidth: 150)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(!canStart)
                    .help("Ride the map as it is now, in Bikar's ride screen (⌘R)")
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(maxWidth: RideLayout.formWidth)
            .frame(maxWidth: .infinity)
        }
        .background(.bar)
    }

    private var canStart: Bool {
        guard let report, report.ok, !routes.isEmpty else { return false }
        if ride.options.power == .trainer, ride.app?.hub.ble.trainerReady != true { return false }
        return true
    }

    private var startNote: String {
        if ride.options.power == .trainer, ride.app?.hub.ble.trainerReady != true { return "Connect a trainer first, or ride the simulated rider." }
        let who = ride.options.power == .simulated ? (ride.options.style == .autopilot ? "On autopilot" : "At \(Int(ride.options.watts)) W") : "On your trainer"
        return "\(who), at \(Int(ride.options.speed))× speed"
    }
}

/// Where the power comes from: a simulated rider (the demo bike), or a smart trainer over Bluetooth.
struct PowerSection: View {
    @Bindable var ride: TestRide

    var body: some View {
        Section("Power") {
            Picker("Power from", selection: $ride.options.power) {
                ForEach(TestRideOptions.Power.allCases) { p in Text(p.title).tag(p) }
            }
            .pickerStyle(.segmented)
            if ride.options.power == .simulated {
                Picker("Rides", selection: $ride.options.style) {
                    ForEach(TestRideOptions.Style.allCases) { s in Text(s.title).tag(s) }
                }
                .pickerStyle(.segmented)
                if ride.options.style == .steady {
                    Stepper(value: $ride.options.watts, in: TestRideOptions.wattsRange, step: TestRideOptions.wattsStep) {
                        LabeledContent("Power", value: "\(Int(ride.options.watts)) W")
                    }
                    Text("Holds this power all the way round. While you ride, ↑ and ↓ (or Harder and Easier) change it by 10 W.")
                        .font(.callout).foregroundStyle(.secondary)
                } else {
                    Text("Rides each stretch at the power Bikar asks of a rider with this threshold: harder up the climbs, easier down them. ↑ and ↓ ride harder or easier.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                thresholdRow
            } else {
                if let app = ride.app { TrainerPicker(hub: app.hub) }
                thresholdRow
            }
        }
    }

    private var thresholdRow: some View {
        Stepper(value: $ride.options.threshold, in: TestRideOptions.thresholdRange, step: 5) {
            LabeledContent("Your threshold (FTP)", value: "\(Int(ride.options.threshold)) W")
        }
        .help("The bots ride to match a rider with this threshold, and the targets are worked out from it")
    }
}

/// Smart trainers found over Bluetooth, to connect one.
struct TrainerPicker: View {
    let hub: TrainerHub

    var body: some View {
        let ble = hub.ble
        if ble.trainerReady || ble.trainerLink != .idle {
            LabeledContent("Trainer") {
                HStack {
                    Image(systemName: ble.trainerReady ? "checkmark.circle.fill" : "antenna.radiowaves.left.and.right")
                        .foregroundStyle(ble.trainerReady ? .green : .secondary)
                    Text(ble.trainerName ?? "Trainer")
                    Text(ble.trainerReady ? (hub.isFresh ? "· \(Int(hub.power)) W" : "· ready") : "· connecting…").foregroundStyle(.secondary)
                }
            }
            Button("Disconnect", role: .destructive) { ble.forgetTrainer() }
        }
        let trainers = ble.devices.filter(\.isTrainer)
        if !ble.trainerReady {
            HStack {
                Button(ble.isScanning ? "Stop Looking" : "Find Trainers") { ble.isScanning ? ble.stopScan() : ble.startScan() }
                if ble.isScanning { ProgressView().controlSize(.small) }
                Spacer()
                if ble.bluetooth == .off { Text("Bluetooth is off").foregroundStyle(.orange) }
                else if ble.bluetooth == .notAllowed { Text("Bluetooth isn't allowed: turn it on in System Settings › Privacy").foregroundStyle(.orange) }
            }
            ForEach(trainers) { d in
                HStack {
                    Image(systemName: "bicycle")
                    Text(d.name)
                    Spacer()
                    Button("Connect") { ble.connectTrainer(d.id) }
                        .disabled(ble.trainerID == d.id && ble.trainerLink != .idle)
                }
            }
            if ble.isScanning && trainers.isEmpty {
                Text("Looking for trainers. Wake yours by pedalling, and close other apps using it.").font(.callout).foregroundStyle(.secondary)
            }
        }
    }
}

/// A lap's heights as a filled line, with a mark where the ride starts.
struct RouteProfile: View {
    let heights: [Double]
    var mark: Double?

    var body: some View {
        Canvas { ctx, size in
            guard heights.count > 1, let lo = heights.min(), let hi = heights.max() else { return }
            let range = max(hi - lo, 30)
            let w = size.width, h = size.height
            let step = max(1, heights.count / max(Int(w), 1))
            var line = Path()
            for i in stride(from: 0, to: heights.count, by: step) {
                let p = CGPoint(x: w * CGFloat(i) / CGFloat(heights.count - 1), y: h - 2 - CGFloat((heights[i] - lo) / range) * (h - 6))
                if i == 0 { line.move(to: p) } else { line.addLine(to: p) }
            }
            var fill = line
            fill.addLine(to: CGPoint(x: w, y: h))
            fill.addLine(to: CGPoint(x: 0, y: h))
            fill.closeSubpath()
            ctx.fill(fill, with: .color(.accentColor.opacity(0.18)))
            ctx.stroke(line, with: .color(.accentColor), lineWidth: 1.5)
            if let mark {
                let x = w * CGFloat(mark)
                ctx.stroke(Path { $0.move(to: CGPoint(x: x, y: 0)); $0.addLine(to: CGPoint(x: x, y: h)) }, with: .color(.orange), lineWidth: 2)
            }
        }
        .accessibilityLabel("The lap's profile")
    }
}

/// How the last test ride went.
struct LastRideSection: View {
    let result: TestRideResult

    var body: some View {
        Section("Last test ride") {
            LabeledContent("Ridden", value: "\(result.routeName) · \(GalleryCheck.km(result.metres))")
            LabeledContent("Time", value: clock(result.rideSeconds) + (abs(result.clockSeconds - result.rideSeconds) > 5 ? " of riding, in \(clock(result.clockSeconds))" : ""))
            LabeledContent("Average power", value: "\(Int(result.averageWatts.rounded())) W")
            if let p = result.position {
                LabeledContent("Place", value: "\(ordinal(p)) of \(result.field)" + (result.finished ? "" : " when it ended"))
            }
            if let f = result.frames {
                LabeledContent("3D view") {
                    Text("\(Int(f.averageFPS.rounded())) fps on average, \(f.lowestFPS) at worst · frames \(String(format: "%.1f", f.averageMs)) ms, longest \(Int(f.worstMs.rounded())) ms")
                        .foregroundStyle(f.lowestFPS < 30 ? .orange : .primary)
                }
            }
        }
    }

    private func clock(_ s: Double) -> String {
        let t = Int(s.rounded())
        return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, t / 60 % 60, t % 60) : String(format: "%d:%02d", t / 60, t % 60)
    }

    private func ordinal(_ n: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .ordinal
        f.locale = Locale(identifier: "en_GB")
        return f.string(from: NSNumber(value: n)) ?? "\(n)"
    }
}

/// Ride & Race's forms: as wide as reads well, in the middle of the window.
enum RideLayout {
    static let formWidth: CGFloat = 900
}

extension View {
    /// A form no wider than reads well, its sides margin rather than a column, so the whole window scrolls it.
    func readableWidth() -> some View {
        GeometryReader { g in
            self.safeAreaPadding(.horizontal, max(0, (g.size.width - RideLayout.formWidth) / 2))
        }
    }
}
