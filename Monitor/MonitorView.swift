import SwiftUI
import BikarCore

/// The server's one window.
enum ServerWindow { static let id = "main" }

/// The window's panes; `course` is one course, by its network number.
enum Pane: Hashable {
    case overview, live, course(Int), riders, races, records, network, map, ledger, activity, bots, settings

    /// A pane by its name, as `-pane <name>` gives it.
    init?(named name: String) {
        switch name {
        case "overview": self = .overview
        case "live": self = .live
        case "riders": self = .riders
        case "races": self = .races
        case "records": self = .records
        case "network": self = .network
        case "map": self = .map
        case "ledger": self = .ledger
        case "activity": self = .activity
        case "bots": self = .bots
        case "settings": self = .settings
        default: return nil
        }
    }

    /// Those the View menu lists, in the sidebar's order.
    static let listed: [Pane] = [.overview, .live, .riders, .races, .records, .network, .map, .ledger, .activity, .bots]

    var title: String {
        switch self {
        case .overview: "Overview"
        case .live: "Live race"
        case .course(let i): MapGroups.courseName(i)
        case .riders: "Riders"
        case .races: "Races"
        case .records: "Records"
        case .network: "Network"
        case .map: "Network map"
        case .ledger: "Ledger"
        case .activity: "Activity"
        case .bots: "Your bots"
        case .settings: "Settings"
        }
    }

    var symbol: String {
        switch self {
        case .overview: "gauge.with.dots.needle.67percent"
        case .live: "tv"
        case .course: "point.bottomleft.forward.to.point.topright.scurvepath"
        case .riders: "person.3.fill"
        case .races: "flag.checkered"
        case .records: "trophy"
        case .network: "point.3.connected.trianglepath.dotted"
        case .map: "circle.hexagongrid"
        case .ledger: "books.vertical"
        case .activity: "list.bullet.rectangle"
        case .bots: "cpu"
        case .settings: "gearshape"
        }
    }
}

struct MonitorView: View {
    @Environment(MonitorModel.self) private var model
    @Environment(\.dismissWindow) private var dismissWindow
    @State private var columns = NavigationSplitViewVisibility.all
    /// Maps folded away in the sidebar (each shows its courses until it's folded).
    @State private var folded: Set<String> = []

    var body: some View {
        @Bindable var model = model
        NavigationSplitView(columnVisibility: $columns) {
            List(selection: $model.pane) {
                Section("Bikar network") {
                    item(.overview)
                    item(.live) {
                        if !model.races.isEmpty { Text("LIVE").font(.caption2.weight(.heavy)).foregroundStyle(.red) }
                    }
                    item(.riders) { count(model.riders.count) }
                    item(.races) { count(model.races.count) }
                    item(.records)
                    item(.network)
                    item(.map)
                    item(.ledger)
                    item(.activity)
                }
                Section("This Mac") {
                    item(.bots) {
                        if model.botsRunning { Text("\(model.myBots.count)").monospacedDigit().foregroundStyle(.purple).accessibilityLabel("\(model.myBots.count) riding") }
                    }
                    item(.settings)
                }
                // Each map with its courses under it, and how many are riding on each (a map's count is its courses').
                Section("Maps") {
                    ForEach(MapGroups.all(riders: model.riders)) { m in
                        if m.courses.isEmpty {
                            row(m.name, m.kind == .file ? "doc" : "questionmark.folder", m.riders(model.riders).count)
                                .help(m.kind == .file ? "A map file a rider added. This server hasn't got it, so it can't show its courses." : "Courses this server doesn't know.")
                        } else {
                            DisclosureGroup(isExpanded: Binding(get: { !folded.contains(m.id) },
                                                                set: { if $0 { folded.remove(m.id) } else { folded.insert(m.id) } })) {
                                ForEach(m.courses) { d in
                                    row(d.name, "point.bottomleft.forward.to.point.topright.scurvepath", model.riders(onCourse: d.index).count)
                                        .tag(Pane.course(d.index))
                                }
                            } label: {
                                row(m.name, "map", m.riders(model.riders).count)
                                    .help("\(m.name): \(courseCount(m.courses.count))")
                            }
                        }
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 220, ideal: 240)
        } detail: {
            if model.tvMode {
                // The race fills the screen: no sidebar, no controls (Escape, or the button in the corner, leaves).
                ScrollView { BroadcastBoard(model: model).padding(28) }
                    .overlay(alignment: .topTrailing) {
                        Button("Leave TV") { model.tvMode = false }.opacity(0.4).padding(8)
                    }
                    .onExitCommand { model.tvMode = false }
            } else {
                VStack(spacing: 0) {
                    header
                    Divider()
                    switch model.pane ?? .overview {
                    case .overview: OverviewPane()
                    case .live: LivePane()
                    case .course(let i): CoursePane(index: i)
                    case .riders: RidersPane()
                    case .races: RacesPane()
                    case .records: RecordsPane()
                    case .network: NetworkPane()
                    case .map: NetworkMapPane()
                    case .ledger: LedgerPane()
                    case .activity: ActivityPane()
                    case .bots: BotsPane()
                    case .settings: SettingsPane()
                    }
                }
            }
        }
        .confirmationDialog("Change the network and bring your bots home?", isPresented: Binding(get: { model.networkAsked != nil }, set: { if !$0 { model.networkAsked = nil } })) {
            Button("Change the network", role: .destructive) {
                if let n = model.networkAsked { model.network = n }
                model.networkAsked = nil
            }
            Button("Cancel", role: .cancel) { model.networkAsked = nil }
        } message: {
            Text("Your \(model.myBots.count) bots ride on the network this server is on. They stop when it changes, and races they're in lose them.")
        }
        .onChange(of: model.tvMode) { _, tv in
            columns = tv ? .detailOnly : .all
            if let w = NSApp.keyWindow ?? NSApp.windows.first(where: \.isVisible), w.styleMask.contains(.fullScreen) != tv { w.toggleFullScreen(nil) }
        }
    }

    private func item(_ pane: Pane) -> some View { item(pane) { EmptyView() } }

    /// A pane's row in the sidebar, with what's worth knowing about it at the end.
    private func item<Extra: View>(_ pane: Pane, @ViewBuilder _ extra: () -> Extra) -> some View {
        HStack {
            Label(pane.title, systemImage: pane.symbol)
            Spacer()
            extra()
        }
        .accessibilityElement(children: .combine)
        .tag(pane)
    }

    private func count(_ n: Int) -> some View { Text("\(n)").monospacedDigit().foregroundStyle(n > 0 ? Color.green : .secondary) }

    /// A sidebar row: a map or a course, with how many are riding on it.
    private func row(_ name: String, _ symbol: String, _ n: Int) -> some View {
        HStack {
            Label(name, systemImage: symbol)
            Spacer()
            count(n).accessibilityLabel("\(n) riding")
        }
        .accessibilityElement(children: .combine)
    }

    private var header: some View {
        @Bindable var model = model
        return HStack(spacing: 16) {
            Text((model.pane ?? .overview).title).font(.title3.bold()).lineLimit(1)
            // What this Mac is doing, wherever you are in the window: a click goes to where it's set.
            Button { model.pane = .settings } label: {
                Label(model.relayWords, systemImage: !model.relayEnabled ? "xmark.circle" : model.relayRuns ? "arrow.triangle.swap" : "exclamationmark.triangle")
                    .foregroundStyle(!model.relayEnabled ? Color.secondary : model.relayReachable && !model.relaySnap.health.isProblem ? .green : .orange)
            }
            .buttonStyle(.plain).font(.callout).help(model.relayStatus)
            if model.botsRunning {
                Button { model.pane = .bots } label: { Label("\(model.myBots.count) bots riding", systemImage: "cpu").foregroundStyle(.purple) }
                    .buttonStyle(.plain).font(.callout).help("Your bots")
            }
            Spacer()
            // The main network is the usual one: said only when it isn't.
            if model.network != BikarNetwork.main {
                Label("Test network", systemImage: "testtube.2").font(.callout).foregroundStyle(.yellow)
                    .help("This server is on the test network, apart from real riders. Settings changes it.")
            }
            Toggle(isOn: $model.paused) { Label(model.paused ? "Paused" : "Pause", systemImage: model.paused ? "play.fill" : "pause.fill") }
                .toggleStyle(.button)
                .help("Hold the picture still to read it. The server carries on, and records what it hears.")
            // Back to the menu bar: the window goes, and so does watching; the relay and any bots carry on.
            Button { dismissWindow(id: ServerWindow.id) } label: {
                Label("To the menu bar", systemImage: "menubar.arrow.up.rectangle")
            }
            .help("Close the window and keep running in the menu bar (the relay and your bots carry on)")
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
    }
}
