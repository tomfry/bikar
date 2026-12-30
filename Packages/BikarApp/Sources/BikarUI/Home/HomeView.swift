import SwiftUI
import BikarCore
import BikarTrainers
import BikarEngine
import BikarApp

struct HomeView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let pages = OpenPages.shared
    @State private var sheet: Sheet?
    /// The unsaved ride you've asked to discard, while the dialog asks if you're sure.
    @State private var discarding: RideCheckpoint?
    /// The two-column layout's right-hand column: its height and its content's, and the extra height the
    /// course map takes so a tall window doesn't leave the bottom of the column empty.
    @State private var sideViewport: CGFloat = 0
    @State private var sideContent: CGFloat = 0
    @State private var mapExtra: CGFloat = 0
    /// The phone's page is scrolled: its cards need covering under the clock, where the sunset shows otherwise.
    @State private var scrolled = false

    enum Sheet: String, Identifiable {
        case devices, profile, settings, history, trophies, voices, kit, fitness
        /// Testing only (`-bikar-sheet strava`): Settings' Strava page on its own.
        case strava
        /// Testing and screenshots only (`-bikar-sheet language`): Settings' Language page on its own.
        case language
        var id: String { rawValue }
    }

    var body: some View {
        GeometryReader { geo in
            if Room.isWide(geo.size) {
                wideLayout(side: Room.sideColumn(geo.size.width), mapHeight: Room.mapHeight(geo.size.height), short: Room.isShort(geo.size),
                           oneRow: Room.oneHeaderRow(geo.size))
            } else {
                stackedLayout
            }
        }
        .bikarDialog(tr("Discard this ride?", comment: "Home screen: asked before throwing away a ride the app closed during."), isPresented: Binding(get: { discarding != nil }, set: { if !$0 { discarding = nil } }),
                     message: tr("Its XP and records won't be saved.")) {
            BikarDialogButton(tr("Discard ride"), role: .destructive) { [discarding] in
                if let discarding { app.discardInterrupted(discarding) }
            }
            BikarDialogButton(tr("Keep it"), role: .cancel) {}
        }
        // Bike & sensors and your kit fill the screen (below); everything else is a sheet.
        .sheet(item: Binding(get: { sheet == .devices || sheet == .kit ? nil : sheet }, set: { sheet = $0 })) { s in
            NavigationStack {
                switch s {
                case .devices: DevicesView()
                case .profile: ProfileView()
                case .settings: SettingsView()
                case .history: HistoryView()
                case .trophies: TrophiesView()
                case .fitness: FitnessView()
                case .voices: VoiceSettingsView()
                case .kit: KitView()
                case .strava: StravaSettingsView()
                case .language: LanguageSettingsView()
                }
            }
            .macScaled()
            // On iPad, the history and trophy cabinet get a page-sized sheet; the rest stay form-sized.
            .sheetSizing(page: s == .history || s == .trophies || s == .fitness)
            .presentationBackground(Theme.bg)
        }
        .fullScreenCover(isPresented: Binding(get: { sheet == .devices }, set: { if !$0 { sheet = nil } })) {
            NavigationStack { DevicesView() }
                .macScaled()
                .presentationBackground(Theme.bg)
        }
        // Your kit: the rider large and every choice round them, the whole window (KitView). Handed the app model
        // explicitly, as on the Mac a full-screen cover doesn't inherit it.
        .fullScreenCover(isPresented: Binding(get: { sheet == .kit }, set: { if !$0 { sheet = nil } })) {
            NavigationStack { KitView() }
                .environment(app)
                .macScaled()
                .presentationBackground(Theme.bg)
        }
        // Choose your map: a page of its own, full screen like the workouts. Handed the app model explicitly: on the Mac a
        // full-screen cover doesn't inherit it.
        .fullScreenCover(isPresented: Binding(get: { app.mapsOpen }, set: { app.mapsOpen = $0 })) {
            NavigationStack { MapScreen() }
                .environment(app)
                .macScaled()
                .presentationBackground(Theme.bg)
        }
        // The workouts and the training plan: full pages, opened from the home screen's cards but presented here, outside the
        // two layouts, so they stay open when the window is resized from one to the other.
        .fullScreenCover(isPresented: Binding(get: { pages.workouts }, set: { pages.workouts = $0 })) {
            NavigationStack(path: Binding(get: { pages.workoutPath }, set: { pages.workoutPath = $0 })) { WorkoutBrowser() }
                .environment(app)
                .macScaled()
                .presentationBackground(Theme.bg)
        }
        .fullScreenCover(isPresented: Binding(get: { pages.plan }, set: { pages.plan = $0 })) {
            PlansPage()
                .environment(app)
                .macScaled()
                .presentationBackground(Theme.bg)
        }
        .onChange(of: pages.workouts || pages.plan, initial: true) { _, open in app.workoutsOpen = open }
        .onChange(of: sheet) { _, s in pages.sheet = s != nil }
        .onChange(of: pages.closings) { sheet = nil }
        // The status file from bikar.app: a welcome, an update notice, or a screen asking you to update (AppStatusViews).
        .appStatusPrompts()
        .onAppear { LaunchClock.mark("HomeView appeared") }
    }

    // MARK: Layouts

    /// iPhone, the iPad mini in portrait, and iPad windows too narrow for two columns: one full-width column.
    private var stackedLayout: some View {
        ZStack(alignment: .top) {
            Theme.bg.ignoresSafeArea()
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: Space.section) {
                        VStack(alignment: .leading, spacing: Space.part) {
                            wordmark().padding(.top, Space.part)
                            HomeNav(fill: true) { sheet = $0 }
                        }
                        ForEach(app.interrupted) { cp in InterruptedRideCard(checkpoint: cp) { discarding = cp } }
                        PlayModeSwitch()
                        // The ride, top to bottom, with nothing in between: what kind, where, and in what light. Then you:
                        // your bike, your level and your week.
                        if app.playMode == .solo {
                            if app.planSchedule != nil { TodaySessionCard().id("plan") }
                            SoloModePicker().id("mode")
                            CoursePreviewCard().id("map")
                            conditions
                            if app.planSchedule == nil { TodaySessionCard().id("plan") }
                        } else {
                            MultiplayerHome()
                        }
                        equipment
                        ProgressCard { sheet = .trophies } onFitness: { sheet = .fitness }
                    }
                    .padding(.horizontal, Space.page)
                    .padding(.top, 8)
                    .padding(.bottom, 24)
                    .onGeometryChange(for: Bool.self) { $0.frame(in: .scrollView).minY < -4 } action: { scrolled = $0 }
                    .background(alignment: .top) {
                        RetroBackdrop(paused: pages.cover(app) || reduceMotion)
                            .frame(height: 420)
                            .offset(y: -90)
                            .mask(LinearGradient(colors: [.black, .black, .clear], startPoint: .top, endPoint: .bottom).offset(y: -90))
                    }
                }
                .scrollIndicators(.hidden)
                .task { await launchHooks(proxy) }
            }
        }
        .overlay(alignment: .top) {
            // Keeps scrolled content from running under the status bar.
            VStack(spacing: 0) {
                Theme.bg.ignoresSafeArea(edges: .top).frame(height: 0)
                LinearGradient(colors: [Theme.bg, Theme.bg.opacity(0)], startPoint: .top, endPoint: .bottom).frame(height: 10)
            }
            .opacity(scrolled ? 1 : 0)
            .animation(.easeOut(duration: 0.2), value: scrolled)
            .allowsHitTesting(false)
        }
        .safeAreaInset(edge: .bottom) { startBar(inset: Space.page) }
    }

    /// A full-size iPad window: the header across the top, your choices on the left, and on the right
    /// today's course, your bike and the start button. An iPhone on its side has the width for it but little height
    /// (`short`), so its header and its map are smaller.
    private func wideLayout(side: CGFloat, mapHeight: CGFloat, short: Bool, oneRow: Bool) -> some View {
        ScrollViewReader { proxy in
            VStack(spacing: 0) {
                VStack(spacing: Space.part) {
                    HStack(alignment: .center, spacing: Space.page) {
                        wordmark(size: short ? 28 : 40, tagline: !short).fixedSize()
                        Spacer(minLength: 0)
                        if oneRow {
                            PlayModeSwitch().frame(maxWidth: 440)
                            Spacer(minLength: 0)
                        }
                        HomeNav { sheet = $0 }
                    }
                    if !oneRow { PlayModeSwitch() }
                }
                .padding(.horizontal, Space.section)
                .padding(.top, short ? 6 : 12)
                .padding(.bottom, short ? 6 : 14)

                ForEach(app.interrupted) { cp in
                    InterruptedRideCard(checkpoint: cp, wide: true) { discarding = cp }
                        .padding(.horizontal, 24)
                        .padding(.bottom, 14)
                }

                HStack(alignment: .top, spacing: 0) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 24) {
                            if app.playMode == .together {
                                MultiplayerHome(part: .rides)
                            } else {
                                // On a plan, its session today comes first; the offer of one waits under your choices.
                                if app.planSchedule != nil { TodaySessionCard().id("plan") }
                                SoloModePicker().id("mode")
                                conditions
                                if app.planSchedule == nil { TodaySessionCard().id("plan") }
                                ProgressCard { sheet = .trophies } onFitness: { sheet = .fitness }
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.top, 6)
                        .padding(.bottom, 24)
                    }
                    ScrollView {
                        VStack(alignment: .leading, spacing: 20) {
                            if app.playMode == .together {
                                MultiplayerHome(part: .rider)
                            } else {
                                CoursePreviewCard(mapHeight: mapHeight + mapExtra).id("map")
                            }
                            equipment
                            if app.playMode == .together {
                                ProgressCard { sheet = .trophies } onFitness: { sheet = .fitness }
                                MultiplayerHome(part: .records)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.top, 6)
                        .padding(.bottom, 24)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { sideContent = $0; fitMap(limit: side - mapHeight) }
                    }
                    .onGeometryChange(for: CGFloat.self) { $0.size.height - $0.safeAreaInsets.top - $0.safeAreaInsets.bottom } action: {
                        sideViewport = $0; fitMap(limit: side - mapHeight)
                    }
                    // The start button lines up with the column's cards: the column's width, the cards' margins.
                    .safeAreaInset(edge: .bottom) { startBar(inset: 12, short: short) }
                    .frame(width: side)
                }
                .scrollIndicators(.hidden)
                .padding(.horizontal, 12)
            }
            .background(alignment: .top) {
                // Up under the clock, so the sun isn't cut off along the status bar.
                RetroBackdrop(paused: pages.cover(app) || reduceMotion)
                    // Behind an iPhone's own header only: any taller and its sun would be behind a heading.
                    .frame(height: short ? 170 : 380)
                    .mask(LinearGradient(colors: [.black, .black, .clear], startPoint: .top, endPoint: .bottom))
                    .frame(maxHeight: .infinity, alignment: .top)
                    .ignoresSafeArea()
            }
            .background(Theme.bg.ignoresSafeArea())
            .task { await launchHooks(proxy) }
        }
    }

    /// In a window taller than the right-hand column's cards, the course map takes the spare height, up to
    /// `limit` more (so it's at most about square), rather than leaving the bottom of the column empty. The
    /// column grows by what the map does, so one step settles it.
    private func fitMap(limit: CGFloat) {
        guard app.playMode == .solo, sideViewport > 0, sideContent > 0 else { return }
        let extra = min(max(mapExtra + sideViewport - sideContent, 0), max(limit, 0)).rounded(.down)
        if abs(extra - mapExtra) >= 1 { mapExtra = extra }
    }

    /// Bike and heart-rate strap (one card) and the music player: the same in every layout. Your threshold is in
    /// Settings.
    @ViewBuilder private var equipment: some View {
        BikeStatusCard { sheet = .devices }
        if app.settings.music == .spotify && app.spotify.isConnected {
            SpotifyMiniPlayer(compact: false)
                .onAppear { app.spotify.startPolling() }
                .onDisappear { app.spotify.stopPolling() }
        }
    }

    /// The solo ride's choices after what kind of ride and the course: the light and weather, and, in a race only, your
    /// rivals. A ride brings its own bunch and so does a workout (if you want company), so neither asks.
    @ViewBuilder private var conditions: some View {
        SceneryPicker().id("scenery")
        if app.solo.mode == .race { PelotonPicker().id("peloton") }
    }

    private func launchHooks(_ proxy: ScrollViewProxy) async {
        if let s = LaunchFlags.sheet { sheet = Sheet(rawValue: s) }
        if LaunchFlags.sheet == "maps" { app.mapsOpen = true }
        if let target = LaunchFlags.scrollTo {
            try? await Task.sleep(for: .milliseconds(400))
            withAnimation { proxy.scrollTo(target == "preview" ? "map" : target, anchor: .bottom) }
        }
    }

    private func wordmark(size: CGFloat = 40, tagline: Bool = true) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Wordmark(size: size)
            if tagline {
                Text("RACE THE MACHINES · ERG TRAINING").font(Theme.mono(10, .bold)).labelTracking(2).foregroundStyle(Theme.cyan.opacity(0.8))
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
        }
    }

    /// The start button, `inset` from the sides: the stacked layout's margin, or the side column's cards'. Under its word,
    /// what it starts, so the choices needn't be on screen to know them.
    private func startBar(inset: CGFloat, short: Bool = false) -> some View {
        let ready = app.hub.isConnected
        let together = app.playMode == .together
        // Riding with others is off on this version (the With others screen says why): the button goes to Solo instead.
        let closed = together && app.net.gate != nil
        let title = !ready ? tr("CONNECT YOUR BIKE", comment: "Home screen: the big button when no trainer is connected. Short, in capitals.")
            : closed ? tr("RIDE SOLO", comment: "Home screen: the big start button when riding with others is closed. Short, in capitals.")
            : together ? tr("FREE RIDE · \((MapLibrary.find(app.mpMapID)?.name ?? "").uppercased())", comment: "Home screen: the big start button for a free ride with others. %@ is the map's name. Short, in capitals.")
            : tr("START RIDE", comment: "Home screen: the big start button. Short, in capitals.")
        return MainButton(title: title, detail: together ? nil : app.solo.startLine(on: app.design),
                          symbol: ready ? (together && !closed ? "person.3.fill" : "play.fill") : "dot.radiowaves.left.and.right",
                          look: ready ? .go : .connect, short: short) {
            if !ready { sheet = .devices } else if closed { withAnimation(.snappy) { app.playMode = .solo } } else if together { app.freeRide(app.mpMapID) } else { app.startRide() }
        }
        .accessibilityIdentifier("startRide")
        .mainButtonBar(inset: inset)
    }
}

extension SoloPlan {
    /// The ride the start button starts, in a line: "JUST RIDE · 45 MIN · LAKESIDE".
    func startLine(on course: RouteDesign) -> String {
        let what: String = switch mode {
        case .justRide: tr("\(rideMinutes) MIN", comment: "Home screen, Just ride: the length chosen, in minutes. Very short, in capitals.")
        case .race: Self.laps(raceLaps)
        case .workout: chosenWorkout.title.inCapitals
        }
        return [mode.title.inCapitals, what, course.name.uppercased()].joined(separator: " · ")
    }

    /// "3 LAPS", or "1 LAP".
    static func laps(_ n: Int) -> String {
        n == 1 ? Format.integer(1) + " " + tr("LAP", comment: "Home screen, the course card: under the number of laps (one). Very short, in capitals.")
            : tr("\(n) LAPS", comment: "Home screen, Race: a race length in laps on a small chip. Very short, in capitals.")
    }
}

// MARK: - Bike and rider

struct BikeStatusCard: View {
    @Environment(AppModel.self) private var app
    let onTap: () -> Void

    /// The colour of the bike's light: a trainer connected, the demo bike, or nothing.
    static func light(_ hub: TrainerHub) -> Color {
        hub.useDemo ? Theme.yellow : hub.isConnected ? Theme.lime : Theme.magenta
    }

    var body: some View {
        let hub = app.hub
        let ble = hub.ble
        let (status, color): (String, Color) = {
            if hub.useDemo { return (tr("Demo bike · ERG simulated", comment: "Home screen, the bike's card: the demo bike is on. ERG is the trainer mode that holds your power: keep it as ERG."), Theme.yellow) }
            switch ble.trainerLink {
            case .ready:
                switch ble.control {
                case .granted: return (tr("Connected · ERG ready", comment: "Home screen, the bike's card. ERG is a trainer mode: keep it as ERG."), Theme.lime)
                case .requesting: return (tr("Connected · asking for ERG control", comment: "Home screen, the bike's card. ERG is a trainer mode: keep it as ERG."), Theme.yellow)
                case .unsupported: return (tr("Connected · no ERG on this device", comment: "Home screen, the bike's card. ERG is a trainer mode: keep it as ERG."), Theme.orange)
                case .denied(let why): return (tr("ERG refused: \(why)", comment: "Home screen, the bike's card: the trainer refused ERG control. %@ is its reason."), Theme.orange)
                case .none: return (tr("Connected", comment: "Home screen, the bike's card: the trainer is connected."), Theme.lime)
                }
            case .connected, .connecting: return (tr("Connecting…"), Theme.yellow)
            case .idle: return (tr("Not connected · tap to pair", comment: "Home screen, the bike's card: no trainer. Short."), Theme.magenta)
            }
        }()
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 14) {
                    ZStack {
                        Circle().fill(color.opacity(0.18)).frame(width: 48, height: 48)
                        Image(systemName: "bicycle").font(.system(size: 22, weight: .bold)).foregroundStyle(color)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(hub.sourceName.uppercased()).font(Theme.mono(15, .heavy)).foregroundStyle(.white)
                        Text(status).font(Theme.body(13, .medium)).foregroundStyle(color)
                    }
                    Spacer()
                    if hub.isConnected {
                        Text(tr("\(Format.integer(Int(hub.power))) W", comment: "Power in watts: %@ is the number. W is the unit (watts).")).font(Theme.mono(15, .bold)).monospacedDigit().foregroundStyle(.white)
                    }
                    Image(systemName: "chevron.forward").foregroundStyle(Theme.dim)
                }
                .overlay(alignment: .bottom) { Rectangle().fill(Theme.faint).frame(height: 1).offset(y: 8) }
                .padding(.bottom, 8)
                heartRate(ble)
            }
            .neonCard(color, padding: 14)
        }
        .buttonStyle(.plain)
    }

    /// The heart-rate strap, as a line of the bike's card: the same Bike & sensors page pairs both.
    private func heartRate(_ ble: BLEManager) -> some View {
        let bpm = app.hub.heartRate
        let connected = ble.hrReady
        let status: String = switch ble.hrLink {
        case .ready: tr("Connected", comment: "Home screen, the bike's card: the heart-rate strap is connected.")
        case .connected, .connecting: tr("Connecting…")
        case .idle where bpm != nil && app.hub.useDemo: tr("Simulated by the demo bike", comment: "Home screen, the bike's card: heart rate made up by the demo bike.")
        case .idle: ble.hrName == nil ? tr("Pair a Bluetooth strap or armband", comment: "Home screen, the bike's card: no heart-rate monitor yet. Short.")
            : tr("Not connected · tap to reconnect", comment: "Home screen, the bike's card: the heart-rate monitor isn't connected. Short.")
        }
        return HStack(spacing: 14) {
            Image(systemName: connected ? "heart.fill" : "heart")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(Theme.magenta)
                .symbolEffect(.pulse, isActive: connected)
                .frame(width: 48)
            VStack(alignment: .leading, spacing: 1) {
                Text(ble.hrName?.uppercased() ?? tr("Heart rate", comment: "Home screen, the bike's card: the heart-rate line's title when the monitor has no name.").inCapitals).font(Theme.mono(12, .heavy)).foregroundStyle(.white).lineLimit(1)
                Text(status).font(Theme.body(12, .medium)).foregroundStyle(connected ? Theme.lime : Theme.dim).lineLimit(1)
            }
            Spacer()
            if let bpm {
                Text(verbatim: Format.integer(Int(bpm))).font(Theme.mono(18, .black)).monospacedDigit().foregroundStyle(Theme.magenta)
                Text("BPM").font(Theme.mono(10, .bold)).foregroundStyle(Theme.dim)
            }
            // Keeps the numbers in line with the power above, which has the chevron after it.
            Image(systemName: "chevron.forward").hidden()
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Opponents

struct PelotonPicker: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var app = app
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: tr("The peloton", comment: "Home screen, Race: the heading over the rivals you race."),
                          trailing: tr("\(app.setup.opponentIDs.count) RIVALS", comment: "Home screen, Race: how many rivals you've picked. Short, in capitals."))
            // How hard they ride comes first: it changes the race the most, and twelve rivals would hide it.
            HStack(spacing: Space.tight) {
                ForEach(Difficulty.allCases) { d in
                    Chip(title: d.title.inCapitals, selected: app.setup.difficulty == d, color: Theme.magenta, fill: true) {
                        app.setup.difficulty = d
                    }
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(app.setup.difficulty.blurb)
                Text(tr("Rivals you keep beating come back stronger."))
            }
            .font(Theme.body(12, .medium)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
            // Two across on a phone, more on an iPad.
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 10)], spacing: 10) {
                ForEach(BotProfile.roster) { bot in
                    let on = app.setup.opponentIDs.contains(bot.id)
                    Button { withAnimation(.snappy) { app.toggleOpponent(bot.id) } } label: {
                        HStack(spacing: 10) {
                            Avatar(emoji: bot.emoji, hex: bot.colorHex, size: 42, selected: on)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(bot.short.uppercased()).font(Theme.mono(13, .heavy)).foregroundStyle(on ? .white : Theme.dim)
                                Label(bot.specialty.title, systemImage: bot.specialty.symbol)
                                    .font(Theme.body(11, .semibold)).foregroundStyle(Color(hex: bot.colorHex).opacity(on ? 1 : 0.5))
                                HStack(spacing: 4) {
                                    Text(bot.personality.title).font(Theme.body(10, .medium)).foregroundStyle(Theme.dim)
                                    RivalryTag(bot: bot)
                                }
                            }
                            .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 14).fill(on ? Color(hex: bot.colorHex).opacity(0.12) : Color.white.opacity(0.03)))
                        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.panel))
                        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color(hex: bot.colorHex).opacity(on ? 0.8 : 0.15)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
    }
}

// MARK: - Preview

struct CoursePreviewCard: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var mapHeight: CGFloat = 250
    enum Tab { case map, profile, workout }
    @State private var tab: Tab = .map
    @State private var map: (data: MapData, world: WorldModel)?
    /// The map's card isn't scrolled out of the page, where it would go on turning unseen.
    @State private var onScreen = true

    var body: some View {
        let course = app.course
        let units = app.settings.units
        let plan = app.plan
        let key = WorldModel.cacheKey(course, app.setup.scenery)
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: tr("Today's course", comment: "Home screen: the heading over the course card."),
                          trailing: (app.customMaps.map(for: app.design.id)?.name ?? MapPicker.World.of(app.design)?.title ?? "").uppercased())
            VStack(alignment: .leading, spacing: 10) {
                MapRow()
                ZStack {
                    if app.homeIsCovered {
                        // On a Mac the home screen stays in the window under a ride (or its results, or the
                        // workouts), and its 3D view would go on drawing there, so it's put away meanwhile.
                        Color(hex: 0x0A0618)
                    } else if tab == .map {
                        if let map {
                            // The map on show stays while the next one is drawn (a new route, a new time of day), and is
                            // swapped for it in place: the map never blanks to a spinner and back.
                            CourseMap(data: map.data, world: map.world, settings: app.settings, kit: app.progress.progress.kit,
                                      covered: OpenPages.shared.cover(app) || !onScreen, still: reduceMotion)
                                .onScreenChange { onScreen = $0 }
                                .onAppear {
                                    LaunchClock.mark("map: view made")
                                    Task { await LaunchClock.nextFrame(); LaunchClock.mark("map: drawn") }
                                }
                                .overlay(alignment: .bottom) {
                                    if map.data.key != key {
                                        HStack(spacing: 6) {
                                            ProgressView().controlSize(.mini).tint(Theme.cyan)
                                            Text("DRAWING THE MAP").font(Theme.mono(9, .bold)).foregroundStyle(Theme.dim)
                                        }
                                        .padding(.horizontal, 10).padding(.vertical, 5)
                                        .background(Capsule().fill(Color.black.opacity(0.6)))
                                        .padding(.bottom, 26)
                                        .transition(.opacity)
                                        .allowsHitTesting(false)
                                    }
                                }
                        } else {
                            VStack(spacing: 8) {
                                ProgressView().tint(Theme.cyan)
                                Text("Drawing the map…").font(Theme.mono(10, .bold)).foregroundStyle(Theme.dim)
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(Color(hex: 0x0A0618))
                        }
                    } else if tab == .workout, let w = app.solo.workout {
                        WorkoutStrip(workout: w.ramped(ftp: app.profile.ftp), showsLabels: true)
                            .padding(.horizontal, 12).padding(.top, 44).padding(.bottom, 26)
                            .background(Color(hex: 0x0A0618))
                    } else {
                        // The road: the race as it'll be ridden, or one lap for a ride or workout on the clock.
                        CourseDiorama(course: app.solo.mode == .race ? course : MapLap.of(app.design).course)
                    }
                }
                .frame(height: mapHeight)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .overlay(alignment: .topLeading) {
                    HStack(spacing: 0) {
                        tabButton(tr("MAP", comment: "Home screen, the course card: the tab that shows the map. Very short, in capitals."), on: tab == .map) { tab = .map }
                        tabButton(app.solo.mode == .race ? tr("PROFILE", comment: "Home screen, the course card: the tab that shows the race's road in 3D. Very short, in capitals.")
                                  : tr("LAP", comment: "Home screen, the course card: the tab that shows one lap's road in 3D. Very short, in capitals."), on: tab == .profile) { tab = .profile }
                        if app.solo.mode == .workout { tabButton(tr("WORKOUT", comment: "Home screen, the course card: the tab that shows the workout. Very short, in capitals."), on: tab == .workout) { tab = .workout } }
                    }
                    .background(Capsule().fill(Color.black.opacity(0.55)))
                    .padding(8)
                }
                .overlay(alignment: .bottomLeading) {
                    // The card's map only turns on its own; the controls are in the full map, a tap away.
                    VStack(alignment: .leading, spacing: 2) {
                        // A real place's map is drawn from OpenStreetMap, whose licence asks for the credit on the map.
                        if tab == .map, app.design.dataFile != nil {
                            Text(MapCredits.openStreetMap).font(.system(size: 9, weight: .semibold)).foregroundStyle(Theme.dim)
                                .accessibilityIdentifier("cardMapCredit")
                        }
                        let kind = plan.isLoop ? tr("CIRCUIT", comment: "Home screen, the course card: the route is a loop. Short, in capitals.")
                            : tr("POINT TO POINT", comment: "Home screen, the course card: the route goes from one place to another. Short, in capitals.")
                        Text(tab != .map ? kind
                             : MacApp.isMac ? tr("\(kind) · CLICK FOR THE FULL MAP", comment: "Home screen, the course card on a Mac: %@ is CIRCUIT or POINT TO POINT. Short, in capitals.")
                             : tr("\(kind) · TAP FOR THE FULL MAP", comment: "Home screen, the course card: %@ is CIRCUIT or POINT TO POINT. Short, in capitals."))
                            .font(Theme.mono(9, .bold)).foregroundStyle(Theme.dim)
                    }
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .padding(8)
                    .padding(.trailing, tab == .map ? 56 : 0) // clear of the map's buttons
                }
                .task(id: key + (MapMemory.tight && app.homeIsCovered ? "|covered" : "")) {
                    // On a 4 GB device the map is let go while a ride (or its results) covers the home screen, so the
                    // ride's world has the room, and is made again after.
                    if MapMemory.tight && app.homeIsCovered { map = nil; return }
                    // And the old map goes before the next is built, so the two are never in memory at once (iPadOS can
                    // stop the app if they are). The card shows "Drawing the map…" meanwhile; with
                    // room to spare, the old map stays on show until the new one replaces it.
                    if MapMemory.tight { map = nil }
                    let world = await app.world(for: course, scenery: app.setup.scenery)
                    LaunchClock.mark("map: world built")
                    let data = await Task.detached(priority: .userInitiated) { MapData.build(world) }.value
                    LaunchClock.mark("map: map data built")
                    // The course changed (or the card went) while this was built: a newer task has the say.
                    guard !Task.isCancelled, data.key == key else { return }
                    map = (data, world)
                }
                .task {
                    // Debug: `-bikar-mapcycle <seconds>` steps through the chosen world's courses, for watching the map
                    // change from one to the next.
                    guard let i = ProcessInfo.processInfo.arguments.firstIndex(of: "-bikar-mapcycle"),
                          i + 1 < ProcessInfo.processInfo.arguments.count,
                          let secs = Double(ProcessInfo.processInfo.arguments[i + 1]) else { return }
                    let ids = (MapPicker.World.of(app.design) ?? MapPicker.World.shown[0]).courses.map(\.id)
                    var n = ids.firstIndex(of: app.design.id) ?? 0
                    while !Task.isCancelled {
                        try? await Task.sleep(for: .seconds(secs))
                        n = (n + 1) % max(ids.count, 1)
                        withAnimation(.snappy) { app.setup.request.mapID = ids[n] }
                    }
                }
                stats(course, units: units)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        chip(plan.time.title.inCapitals, timeSymbol(plan.time), Theme.orange)
                        if plan.weather == .rain { chip(plan.weatherTitle.inCapitals, plan.isMars ? "wind" : "cloud.rain.fill", Theme.cyan) }
                        if !course.forks.isEmpty {
                            chip(tr("\(course.forks.count) ROUTE CHOICES", comment: "Home screen, the course card: how many forks in the road the course has. Short, in capitals."), "arrow.triangle.branch", Theme.yellow)
                        }
                    }
                }
                Text(footnote(course))
                    .font(Theme.body(11, .medium)).foregroundStyle(Theme.dim)
            }
            .neonCard(Theme.orange, padding: 14)
        }
    }

    private func tabButton(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: { withAnimation(.snappy) { action() } }) {
            Text(title).font(Theme.mono(11, .heavy))
                .padding(.horizontal, 12).padding(.vertical, 8)
                .foregroundStyle(on ? .black : .white)
                .background(Capsule().fill(on ? Theme.cyan : .clear))
                .touchRoom()
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func chip(_ text: String, _ symbol: String, _ color: Color) -> some View {
        Label(text, systemImage: symbol).font(Theme.mono(10, .heavy))
            .padding(.horizontal, 9).padding(.vertical, 5)
            .foregroundStyle(color)
            .background(Capsule().fill(color.opacity(0.12)))
            .overlay(Capsule().strokeBorder(color.opacity(0.4)))
    }

    /// The numbers that matter for the mode: a race's distance and time, a ride's laps, a workout's stress.
    @ViewBuilder private func stats(_ course: Course, units: Units) -> some View {
        let solo = app.solo
        let lap = MapLap.of(app.design)
        HStack(spacing: 0) {
            switch solo.mode {
            case .race:
                stat(Format.distance(course.raceFinish, units), Format.distanceUnit(units).inCapitals)
                stat(Format.integer(solo.raceLaps), solo.raceLaps == 1 ? tr("LAP", comment: "Home screen, the course card: under the number of laps (one). Very short, in capitals.")
                     : tr("LAPS", comment: "Home screen, the course card: under the number of laps. Very short, in capitals."))
                stat(Format.clock(max(course.remainingTime(from: 0) - course.remainingTime(from: course.raceFinish), 0)), tr("TIME", comment: "Home screen, the course card: under how long it takes. Very short, in capitals."))
                stat(Format.elevation(course.ascent, units), tr("CLIMB", comment: "Home screen, the course card: under the height climbed. Very short, in capitals."))
                stat(Format.integer(app.setup.opponentIDs.count), app.setup.opponentIDs.count == 1 ? tr("RIVAL", comment: "Home screen, the course card: under the number of rivals (one). Very short, in capitals.")
                     : tr("RIVALS", comment: "Home screen, the course card: under the number of rivals. Very short, in capitals."))
            case .justRide:
                let lapTime = max(course.remainingTime(from: 0) - course.remainingTime(from: min(lap.length, course.totalLength)), 1)
                stat(Format.clock(Double(solo.rideMinutes * 60)), tr("TIME"))
                stat(Format.distance(lap.length, units), tr("\(Format.distanceUnit(units).inCapitals) LAP", comment: "Home screen, the course card: under a lap's length. %@ is KM or MI. Very short, in capitals."))
                stat(Format.elevation(lap.course.ascent, units), tr("CLIMB/LAP", comment: "Home screen, the course card: under the height climbed each lap. Very short, in capitals."))
                stat("≈" + Format.number(Double(solo.rideMinutes * 60) / lapTime, decimals: 1), tr("LAPS"))
                stat(Format.integer(app.rideOpponents.count), tr("IN THE BUNCH", comment: "Home screen, the course card: under the number of bots riding with you. Very short, in capitals."))
            case .workout:
                if let w = solo.workout, w.isTest {
                    stat("≈" + Format.clock(20 * 60), tr("TIME"))
                    stat(tr("\(Format.integer(Int(Workout.rampWatts(ftp: app.profile.ftp).step))) W", comment: "Power in watts: %@ is the number. W is the unit (watts)."),
                         tr("EVERY MINUTE", comment: "Home screen, the ramp test: under how much the power rises each minute. Very short, in capitals."))
                    stat(tr("\(Format.integer(Int(app.profile.ftp))) W", comment: "Power in watts: %@ is the number. W is the unit (watts)."),
                         tr("FTP NOW", comment: "Home screen, the ramp test: under your threshold power (FTP) today. Very short, in capitals."))
                } else if let w = solo.workout {
                    stat(Format.clock(w.duration), tr("TIME"))
                    stat(Format.integer(Int(w.tss.rounded())), tr("TSS", comment: "Training Stress Score: how hard a workout is. Keep TSS if your language uses it."))
                    stat(Format.integer(w.workCount), w.workCount == 1 ? tr("EFFORT", comment: "Home screen, a workout: under the number of hard efforts (one). Very short, in capitals.")
                         : tr("EFFORTS", comment: "Home screen, a workout: under the number of hard efforts. Very short, in capitals."))
                    stat(w.focus.title.inCapitals, tr("FOCUS", comment: "Home screen, a workout: under what it trains (Endurance, Threshold…). Very short, in capitals."))
                    stat(Format.integer(app.rideOpponents.count), tr("IN THE BUNCH"))
                }
            }
        }
    }

    private func footnote(_ course: Course) -> String {
        let ftp = Int(app.profile.ftp)
        switch app.solo.mode {
        case .race:
            return tr("Laps of the route's own road, paced from your \(ftp) W threshold.", comment: "Home screen, a race: %lld is your threshold power in watts.")
                + (course.forks.isEmpty ? "" : " " + tr("At each fork, take the planned road or the other one: your call."))
                + " " + app.solo.raceFormat.blurb
        case .justRide:
            return tr("Laps of the route's own road: its hills set the effort, from your \(ftp) W threshold. On the ride, HARDER and EASIER change it.",
                      comment: "Home screen, Just ride: %lld is your threshold power in watts. HARDER and EASIER are the ride screen's two big buttons: write them as you translated those.")
        case .workout:
            guard let w = app.solo.workout else { return "" }
            if w.isTest {
                return tr("\(w.summary). Your threshold comes from your best minute. The route is your scenery.", comment: "Home screen, the ramp test: %@ is the test's one-line summary.")
            }
            let road = w.steps.contains { $0.role == .work && ($0.cue == .climb || $0.cue == .sprint) }
                ? tr("You start where the route's hills and flats best meet the efforts.") : tr("The route is your scenery.")
            return tr("\(w.summary). Held in ERG from your \(ftp) W threshold, with a countdown into every effort. \(road)",
                      comment: "Home screen, a workout: placeholder 1 is the workout's one-line summary, 2 your threshold power in watts, 3 a sentence about the route. ERG is a trainer mode: keep it as ERG.")
        }
    }

    private func timeSymbol(_ t: TimeOfDay) -> String {
        switch t {
        case .sunrise: "sunrise.fill"
        case .day: "sun.max.fill"
        case .sunset: "sunset.fill"
        case .night: "moon.stars.fill"
        }
    }

    private func stat(_ v: String, _ l: String) -> some View { StatCell(v, l) }
}

// MARK: - Scenery

struct SceneryPicker: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var app = app
        // The times of day and weather this road allows (its map's): the others can't be picked.
        let times = app.design.allowedTimes, weathers = app.design.allowedWeather
        VStack(alignment: .leading, spacing: 10) {
            // The scenery comes with the course; you pick the time of day and the weather.
            SectionHeader(title: tr("Time & weather", comment: "Home screen: the heading over the time of day and weather choices."))
            // One row where there's room, or the time over the weather: never a choice off the screen's edge.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Space.tight) {
                    timePills(times)
                    Rectangle().fill(Theme.faint).frame(width: 1, height: 26)
                    weatherPills(weathers)
                }
                .fixedSize()
                VStack(alignment: .leading, spacing: Space.tight) {
                    HStack(spacing: Space.tight) { timePills(times) }
                    HStack(spacing: Space.tight) { weatherPills(weathers) }
                }
            }
            // A map that keeps to some times of day or weather (its theme.json's, or a route's own) keeps to them, whatever's
            // chosen here: "sunset or night".
            if !times.isEmpty || !weathers.isEmpty {
                let locale = Localizer.shared.locale
                let timeText = times.isEmpty ? nil : times.map(\.title.inSentence).formatted(.list(type: .or).locale(locale))
                let weatherText = weathers.isEmpty ? nil : weathers.map(\.title.inSentence).formatted(.list(type: .or).locale(locale))
                let fixed = [timeText, weatherText].compactMap { $0 }.formatted(.list(type: .and).locale(locale))
                let name = app.design.name
                Text(timeText != nil && weatherText != nil
                     ? tr("\(name)'s map sets the time of day and weather: \(fixed).", comment: "Home screen: placeholder 1 is the map's name, 2 what it sets (night and rain).")
                     : timeText != nil ? tr("\(name)'s map sets the time of day: \(fixed).", comment: "Home screen: placeholder 1 is the map's name, 2 the time of day it sets (night).")
                     : tr("\(name)'s map sets the weather: \(fixed).", comment: "Home screen: placeholder 1 is the map's name, 2 the weather it sets (rain)."))
                    .font(Theme.body(11, .medium)).foregroundStyle(Theme.dim)
            } else if app.setup.scenery.time == .auto || app.setup.scenery.weather == .auto {
                // What Auto picked for this road, and only when something is on Auto.
                let plan = app.plan
                Text(plan.weather == .rain
                     ? tr("Auto picked \(plan.time.title.inSentence) and \(plan.weatherTitle.inSentence) for this road; it picks again for each new road.",
                          comment: "Home screen: placeholder 1 is the time of day Auto picked (sunset), 2 the weather (rain).")
                     : tr("Auto picked \(plan.time.title.inSentence) for this road; it picks again for each new road.", comment: "Home screen: %@ is the time of day Auto picked (sunset)."))
                    .font(Theme.body(11, .medium)).foregroundStyle(Theme.dim)
            }
        }
    }

    private func timePills(_ times: [TimeOfDay]) -> some View {
        ForEach(TimeChoice.allCases) { t in
            let allowed = t.time.map { times.isEmpty || times.contains($0) } ?? true
            pill(t == .auto ? tr("AUTO", comment: "Home screen: let Bikar pick the time of day or weather. Very short, in capitals.") : "", t.symbol, on: app.setup.scenery.time == t, color: Theme.orange) {
                app.setup.scenery.time = t
            }
            .disabled(!allowed).opacity(allowed ? 1 : 0.3)
            .accessibilityLabel(t.title)
        }
    }

    private func weatherPills(_ weathers: [Weather]) -> some View {
        ForEach(WeatherChoice.allCases) { w in
            let allowed = w.weather.map { weathers.isEmpty || weathers.contains($0) } ?? true
            pill(w == .auto ? tr("AUTO") : "", w.symbol, on: app.setup.scenery.weather == w, color: Theme.cyan) {
                app.setup.scenery.weather = w
            }
            .disabled(!allowed).opacity(allowed ? 1 : 0.3)
            .accessibilityLabel(w.title)
        }
    }

    private func pill(_ title: String, _ symbol: String, on: Bool, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: { withAnimation(.snappy) { action() } }) {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 13, weight: .bold))
                if !title.isEmpty { Text(title).font(Theme.mono(11, .heavy)).fixedSize() }
            }
            .padding(.horizontal, 12)
            .frame(minWidth: 44, minHeight: 44)
            .foregroundStyle(on ? .black : color)
            .background(Capsule().fill(on ? AnyShapeStyle(color) : AnyShapeStyle(Theme.faint)))
            .overlay(Capsule().strokeBorder(color.opacity(on ? 0 : 0.35)))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
