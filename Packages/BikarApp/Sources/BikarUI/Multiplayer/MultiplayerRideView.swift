import SwiftUI
import UIKit
import BikarCore
import BikarEngine
import BikarApp

/// Riding with others: the shared road in 3D, the riders around you, and the controls that make it a race
/// (lanes, sitting in, the sprint, the tuck, the effort dial).
struct MultiplayerRideView: View {
    @Environment(AppModel.self) private var app
    let session: MultiplayerSession
    @State private var world: WorldModel?
    @State private var status = SceneStatus()
    /// The one world for this ride, kept when the layout changes (turning the device round).
    @State private var sceneHost = SceneHost()
    @State private var confirmEnd = false
    /// The ride's long enough to save (over a minute), as END RIDE was pressed: the clock isn't read here every tick.
    @State private var worthSaving = false
    @State private var picked: MultiplayerSession.Rider?
    @State private var resultsDismissed = false
    /// Reporting a rider's name: who, and the dialog of reasons.
    @State private var reportTarget: MultiplayerSession.Rider?
    @State private var reporting = false
    /// How much data stands over the world (`HUDLevel`), the same as on a ride of your own.
    @AppStorage(HUDLevel.key) private var level = HUDLevel.first

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack {
                Theme.bg.ignoresSafeArea()
                let upright = DashSize(size).kind == .phone
                VStack(spacing: 0) {
                    scene
                        .overlay(alignment: .bottom) {
                            if upright { LinearGradient(colors: [.clear, Theme.bg], startPoint: .top, endPoint: .bottom).frame(height: 50).allowsHitTesting(false) }
                        }
                        .ignoresSafeArea(edges: upright ? .top : .all)
                    if upright { Color.clear.frame(height: MPDash.panelHeight(size.height, level)) }
                }
                MPDash(session: session, window: size, level: $level, pause: { withAnimation(.snappy) { Self.toggleSpace(session) } },
                       camera: status.cameraMode, nextCamera: { status.nextCamera() }) { picked = $0 }
                    .environment(\.hudPanels) { [status] in status.cover($0, $1) }
                start
                if session.heldByRider && !showResults {
                    MPPaused(session: session) {
                        worthSaving = session.elapsed > 60
                        confirmEnd = true
                    }
                    .transition(.opacity)
                }
                if showResults {
                    MPResults(session: session, onKeepRiding: { resultsDismissed = true }, onEnd: { app.closeMultiplayer(save: true) })
                        .frame(maxWidth: 540)
                        .coversRide()
                        .transition(.opacity)
                }
            }
            .environment(\.hudWindow, size)
        }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .task { world = await app.riddenWorld(for: session.course, scenery: app.setup.scenery) }
        // A free ride starts as its world shows; a race's start is fixed, and it shows the loading screen until then.
        .onChange(of: status.ready, initial: true) { _, ready in if ready { session.worldReady() } }
        .task {
            // Testing and screenshots: the nearest bot's sheet, part-way into the ride.
            guard let wait = LaunchFlags.mpBotSheet else { return }
            try? await Task.sleep(for: .seconds(wait))
            picked = session.riders.filter(\.isBot).min { abs($0.gap) < abs($1.gap) }
        }
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            TextSize.shared.riding(true)
        }
        .onChange(of: session.toasts.last?.id) { if let t = session.toasts.last { announce(t.title, t.detail) } }
        .onDisappear {
            sceneHost.stop()
            UIApplication.shared.isIdleTimerDisabled = false
            TextSize.shared.riding(false)
        }
        .sheet(item: $picked) { r in
            RiderSheet(session: session, rider: r) {
                // The sheet closes and the reasons come up over the ride.
                reportTarget = r
                picked = nil
                reporting = true
            }
                .macScaled()
                // A bot's sheet has its character too: taller.
                .presentationDetents(r.isBot ? [.height(620), .large] : [.height(350)])
                // iPad: a form-width sheet only as tall as what's in it.
                .presentationSizing(.form.fitted(horizontal: false, vertical: true))
                .presentationBackground(Theme.bg)
        }
        .modifier(EndRideDialog(isPresented: $confirmEnd, demo: session.demoRide || app.settings.demoBike, worthSaving: worthSaving) { app.closeMultiplayer(save: $0) })
        // Over the ride rather than in the rider sheet, which is too short for it.
        .bikarDialog(tr("Report this name", comment: "Riding with others: reporting a rider's name. A dialog's title."), isPresented: $reporting,
                     message: tr("The name is hidden for you straight away, and your report goes to the network and the moderators (\(ModerationBook.contactEmail)).",
                                 comment: "Reporting a rider's name. %@ is the moderators' email address.")) {
            BikarDialogButton(tr("Offensive", comment: "A reason to report a rider's name: it's offensive. A button."), role: .destructive) { report(.offensive) }
            BikarDialogButton(tr("Impersonation", comment: "A reason to report a rider's name: it pretends to be someone else. A button."), role: .destructive) { report(.impersonation) }
            BikarDialogButton(tr("Advertising", comment: "A reason to report a rider's name: it advertises something. A button."), role: .destructive) { report(.advertising) }
            BikarDialogButton(tr("Cancel"), role: .cancel) { reportTarget = nil }
        }
        .animation(.snappy, value: session.phase)
    }

    private func report(_ reason: ReportMsg.Reason) {
        if let r = reportTarget, let key = r.key { app.net.report(key: key, name: r.name, reason: reason) }
        reportTarget = nil
    }

    /// The pause button and Space: pause, or resume when paused.
    static func toggleSpace(_ session: MultiplayerSession) {
        if session.heldByRider { session.resume() } else { session.pause() }
    }

    private var showResults: Bool { session.phase == .finished && session.isRace && !resultsDismissed && session.finishTime != nil || (session.eliminatedOnLap != nil && !resultsDismissed) }

    /// The world, or what it's doing until it's built.
    private var scene: some View {
        ZStack {
            if let world {
                RideSceneView(feed: session, world: world, status: status, shots: app.shots, host: sceneHost)
                    .opacity(status.ready ? 1 : 0)
            }
            if !status.ready {
                VStack(spacing: 10) {
                    ProgressView().tint(Theme.cyan)
                    Text(status.stage.inCapitals).font(Theme.mono(11, .bold)).labelTracking(2).foregroundStyle(Theme.dim)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    /// Before the start: a private race's pen, or the countdown.
    @ViewBuilder private var start: some View {
        if session.waitingForRiders {
            MPPen(session: session).frame(maxWidth: 520).padding(.horizontal, 20).frame(maxHeight: .infinity)
        } else if session.phase == .waiting {
            VStack(spacing: 12) {
                MPCountdown(session: session)
                // A practice race: only you and the bots, so no need to wait once they're lined up.
                if session.canStartNow {
                    Button { withAnimation(.snappy) { session.startNow() } } label: {
                        Label("START NOW!", systemImage: "flag.checkered").font(Theme.mono(16, .black))
                            .padding(.horizontal, 22).padding(.vertical, 12)
                            .background(Capsule().fill(Theme.lime)).foregroundStyle(.black)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("startNow")
                }
            }
            .frame(maxWidth: 520).padding(.horizontal, 20).frame(maxHeight: .infinity)
        }
    }
}

/// Paused: resume, or end the ride. Everyone else rides on meanwhile.
private struct MPPaused: View {
    let session: MultiplayerSession
    let end: () -> Void

    var body: some View {
        PauseScreen(note: session.isRace ? tr("You've stopped at the roadside. The race clock keeps running.") : tr("You've stopped at the roadside. Everyone else rides on."),
                    time: session.elapsed, distance: session.distance, averagePower: PauseScreen.average(session.samples), units: session.settings.units,
                    resume: { withAnimation(.snappy) { session.resume() } }, end: end)
    }
}

// MARK: - Notices, riders, standings

struct MPToasts: View {
    let session: MultiplayerSession
    /// The most shown at once, the newest first to stay.
    var most = 3

    var body: some View {
        VStack(spacing: 6) {
            ForEach(session.toasts.suffix(most)) { t in
                HStack(spacing: 8) {
                    Image(systemName: t.symbol).foregroundStyle(Color(hex: t.color))
                    VStack(alignment: .leading, spacing: 0) {
                        Text(t.title).font(Theme.mono(13, .black))
                        if let d = t.detail { Text(d).font(Theme.body(11, .medium)).foregroundStyle(Theme.glassLabel) }
                    }
                    Spacer(minLength: 0)
                    CloseX(label: tr("Close notice", comment: "Read aloud by VoiceOver: the × that closes a message on the ride screen.")) { session.dismissToast(t.id) }
                        .padding(.vertical, -10)
                        .padding(.trailing, -8)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 16).fill(Theme.glass))
                .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color(hex: t.color).opacity(0.6)))
                .transition(.calm(.move(edge: .top).combined(with: .opacity)))
            }
        }
        .hudPanel("toasts")
        .animation(.snappy, value: session.toasts)
    }
}

/// The riders around you, nearest first. Tap one to give a thumbs up, hide their name or report it.
struct MPNearby: View {
    let session: MultiplayerSession
    /// The most shown: whole rows only.
    var most = 7
    let onPick: (MultiplayerSession.Rider) -> Void

    /// A rider's gap on the road, signed, in the rider's units: metres, or yards in imperial.
    static func gapText(_ metres: Double, _ units: Units) -> String {
        let v = units == .metric ? metres : metres * 1.09361
        let n = (v < 0 ? "-" : "+") + Format.number(abs(v), decimals: 0)
        return units == .metric ? tr("\(n) m", comment: "A distance or height in metres: %@ is the number.") : tr("\(n) yd", comment: "A distance in yards: %@ is the number.")
    }

    static var rowHeight: CGFloat { 28 * Theme.textScale }

    /// How many whole rows fit a height.
    static func fits(_ height: CGFloat) -> Int { max(Int(((height - 2 * RivalRows.pad) / rowHeight).rounded(.down)), 0) }

    var body: some View {
        let near = session.riders.filter { abs($0.gap) < 400 }.sorted { abs($0.gap) < abs($1.gap) }.prefix(most).sorted { $0.gap > $1.gap }
        if !near.isEmpty { list(near) }
    }

    private func list(_ near: [MultiplayerSession.Rider]) -> some View {
        VStack(spacing: 0) {
            ForEach(near) { r in
                Button { onPick(r) } label: {
                    HStack(spacing: 5) {
                        if !r.flag.isEmpty { Text(r.flag).font(.system(size: 12 * Theme.textScale)) }
                        Text(shortName(r)).font(Theme.mono(12, .bold)).lineLimit(1).minimumScaleFactor(0.6)
                        if let c = RiderCategory(rawValue: r.category) {
                            // Their category; dimmed if they're in another category's race (on the road, not in yours).
                            Text(c.rawValue).font(Theme.mono(9, .black)).foregroundStyle(otherRace(r) ? Theme.glassLabel : c.color)
                        }
                        if r.isBot, let l = r.look {
                            // A bot shows what it's doing: sitting in, on the front, attacking, cracked.
                            Image(systemName: l.symbol).font(.system(size: 8, weight: .bold)).foregroundStyle(Color(hex: l.color))
                        } else if r.kind != .human {
                            Image(systemName: icon(r.kind)).font(.system(size: 8)).foregroundStyle(r.isBot ? Theme.violet : Theme.glassLabel)
                        }
                        if session.isRival(r) { Image(systemName: "star.fill").font(.system(size: 8)).foregroundStyle(Theme.yellow) }
                        if session.thumbsFlash[r.id] != nil { Text(verbatim: "👍").transition(.scale) }
                        Spacer(minLength: 0)
                        Text(Self.gapText(r.gap, session.settings.units)).font(Theme.mono(11, .bold)).monospacedDigit().lineLimit(1).fixedSize()
                            .foregroundStyle(r.gap > 0 ? .white : Theme.glassLabel)
                    }
                    .padding(.horizontal, 6)
                    .frame(maxWidth: .infinity)
                    .frame(height: Self.rowHeight)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white)
            }
        }
        .padding(RivalRows.pad)
        .dash(.none, name: "nearby")
        .animation(.snappy, value: near.map(\.id))
    }

    private func shortName(_ r: MultiplayerSession.Rider) -> String { String(r.name.split(separator: "·").first ?? "").trimmingCharacters(in: .whitespaces) }

    /// Racing, and this rider is in another race on the same road (another category's).
    private func otherRace(_ r: MultiplayerSession.Rider) -> Bool { session.isRace && session.race64 != 0 && r.race != session.race64 }

    private func icon(_ k: MultiplayerSession.Kind) -> String {
        switch k {
        case .bot: "cpu"
        case .leader: "flag.fill"
        case .ghost: "clock.arrow.circlepath"
        case .human: "person.fill"
        }
    }
}

struct MPStandings: View {
    let session: MultiplayerSession
    /// The most riders shown, yours always one of them: whole rows only.
    var most = 6

    static var rowHeight: CGFloat { 19 * Theme.textScale }

    /// How many whole rows fit a height, under whose race it is and the rankings to choose from.
    static func fits(_ height: CGFloat, _ session: MultiplayerSession) -> Int {
        let head = (session.raceCategory == nil ? 0 : 16) + (session.rankingChoices.count > 1 ? 26 : 0)
        return max(Int(((height - 16 - CGFloat(head) * Theme.textScale) / rowHeight).rounded(.down)), 0)
    }

    var body: some View { if most > 0 { list } }

    @ViewBuilder private var list: some View {
        // The race's standings, or your age band's within it (numbered within the ranking).
        let ranking = session.rankingChoices.contains(session.ranking) ? session.ranking : .race
        let rows = session.standings(in: ranking)
        let shown = RivalRows.shown(count: rows.count, you: rows.firstIndex { $0.isYou } ?? 0, rows: min(most, 8)).map { rows[$0] }
        VStack(alignment: .leading, spacing: 0) {
            if let c = session.raceCategory {
                // Whose race this is: only your category's riders (and anyone racing up) are in it.
                Text(session.racingUp ? tr("CAT \(c.rawValue) RACE · RACING UP", comment: "Ride screen, over the standings: your category's race, which you've joined from a lower category. Short, in capitals.")
                     : tr("CAT \(c.rawValue) RACE", comment: "Ride screen, over the standings: whose race this is. %@ is the category letter. Short, in capitals."))
                    .font(Theme.mono(8, .black)).labelTracking(1.2).foregroundStyle(c.color)
                    .accessibilityIdentifier("standingsCategory")
            }
            RankingChips(session: session, selected: ranking, size: 10)
            if rows.isEmpty {
                Text("Nobody in this ranking yet").font(Theme.body(10, .medium)).foregroundStyle(Theme.glassLabel)
            }
            ForEach(shown) { s in
                HStack(spacing: 5) {
                    Text(Format.integer(s.position)).font(Theme.mono(12, .black)).lineLimit(1).fixedSize().frame(minWidth: 18 * Theme.textScale, alignment: .trailing)
                        .foregroundStyle(s.position == 1 ? Theme.yellow : Theme.glassLabel)
                    Text(s.flag).font(.system(size: 11))
                    Text(s.isYou ? tr("You") : s.name).font(Theme.mono(12, .bold)).lineLimit(1).minimumScaleFactor(0.6)
                    if let c = RiderCategory(rawValue: s.category), session.raceCategory.map({ c != $0 }) ?? true {
                        // In an open race everyone's category; in a category race, only riders racing up.
                        Text(c.rawValue).font(Theme.mono(9, .black)).foregroundStyle(c.color)
                    }
                    let r = session.riders.first { $0.id == s.id }
                    if s.isBot {
                        Image(systemName: r?.look?.symbol ?? "cpu").font(.system(size: 8, weight: .bold))
                            .foregroundStyle(r?.look.map { Color(hex: $0.color) } ?? Theme.violet).accessibilityLabel("Bot")
                    }
                    if let r, session.isRival(r) { Image(systemName: "star.fill").font(.system(size: 8)).foregroundStyle(Theme.yellow).accessibilityLabel("Rival") }
                    if session.event.mode.scoresPoints { Text(Format.integer(s.points)).font(Theme.mono(10, .black)).foregroundStyle(Theme.lime) }
                    if s.eliminatedOnLap != nil { Image(systemName: "xmark").font(.system(size: 8, weight: .black)).foregroundStyle(Theme.magenta) }
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: Self.rowHeight)
                .padding(.horizontal, 4)
                .background { if s.isYou { RoundedRectangle(cornerRadius: 5).fill(Color.white.opacity(0.2)) } }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 7)
        .dash(.none, name: "standings")
    }
}

/// Switches the standings (live and in the results) between your race and your age band's:
/// "CAT B · 40–49".
struct RankingChips: View {
    let session: MultiplayerSession
    let selected: Ranking
    var size: CGFloat = 8
    /// Accessibility identifiers are "<id>-race" and "<id>-age".
    var id = "ranking"

    var body: some View {
        HStack(spacing: 4) {
            ForEach(session.rankingChoices, id: \.self) { r in
                let on = r == selected
                Button { withAnimation(.snappy) { session.ranking = r } } label: {
                    Text(session.title(r).inCapitals).font(Theme.mono(size, .black)).labelTracking(0.6).lineLimit(1)
                        .padding(.horizontal, size * 0.8).padding(.vertical, size * 0.55)
                        .foregroundStyle(on ? .black : .white)
                        .background(Capsule().fill(on ? AnyShapeStyle(color(r)) : AnyShapeStyle(Theme.faint)))
                        .padding(.vertical, 3)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(session.title(r)) ranking")
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier("\(id)-\(key(r))")
            }
        }
        .fixedSize()
    }

    private func color(_ r: Ranking) -> Color {
        switch r {
        case .race: session.raceCategory?.color ?? Theme.cyan
        case .age: Theme.yellow
        }
    }

    private func key(_ r: Ranking) -> String {
        switch r {
        case .race: "race"
        case .age: "age"
        }
    }
}

struct MPForkPrompt: View {
    let session: MultiplayerSession

    var body: some View {
        if let f = session.upcomingFork {
            let alt = session.forkChoice[f.id] ?? false
            let dist = f.start - session.you.s
            let units = session.settings.units
            VStack(spacing: 6) {
                Text("ROUTE CHOICE IN \(Format.shortDistance(dist, units).inCapitals)").font(Theme.mono(10, .bold)).labelTracking(2).foregroundStyle(Theme.yellow)
                HStack(spacing: 8) {
                    option(Self.roadTitle(f.mainTitle), Self.road(f.mainLength, f.mainClimbs, units), !alt) {
                        session.choose(f, alternative: false)
                    }
                    option(Self.roadTitle(f.altTitle), Self.road(f.altLength, f.altClimbs, units), alt) {
                        session.choose(f, alternative: true)
                    }
                }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 14).fill(Theme.glass))
        }
    }

    /// "3.2 km · 2 climbs", in the rider's units.
    static func road(_ metres: Double, _ climbs: Int, _ units: Units) -> String {
        tr("\(Format.distance(metres, units)) \(Format.distanceUnit(units)) · \(climbs) climbs",
           comment: "Route choice at a fork: a road's length with its unit, then how many climbs it has.")
    }

    /// A road at a fork: made-up ones are "HILLS" and "FLATS" (in the rider's language); a real road keeps its name.
    static func roadTitle(_ title: String) -> String {
        switch title {
        case "HILLS": tr("HILLS", comment: "Route choice at a fork: the hillier of two roads. Very short.")
        case "FLATS": tr("FLATS", comment: "Route choice at a fork: the flatter of two roads. Very short.")
        default: title
        }
    }

    private func option(_ title: String, _ sub: String, _ on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Text(title).font(Theme.mono(13, .black))
                Text(sub).font(Theme.mono(9, .semibold)).opacity(0.8)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 8)
            .foregroundStyle(on ? .black : .white)
            .background(RoundedRectangle(cornerRadius: 10).fill(on ? AnyShapeStyle(Theme.yellow) : AnyShapeStyle(Theme.faint)))
        }
    }
}

// MARK: - Controls

/// Your moves in the bunch and the resistance, in one row along the bottom, or two on a phone held upright.
struct MPControls: View {
    let session: MultiplayerSession
    var rows = 1

    private var compact: Bool { rows == 1 }

    var body: some View {
        let layout = compact ? AnyLayout(HStackLayout(spacing: 8)) : AnyLayout(VStackLayout(spacing: 8))
        layout {
            moves
            HStack(spacing: compact ? 8 : 10) { resistance }
        }
        .padding(compact ? 6 : 0)
        .background { if compact { DashShape(cut: .none).fill(Theme.glass) } }
        .sensoryFeedback(.impact(weight: .medium), trigger: session.bias)
        .sensoryFeedback(.selection, trigger: session.gears.gear)
    }

    /// Moving across the road, sitting in, sprinting and tucking. Left is on the left in every language.
    private var moves: some View {
        let s = session
        return HStack(spacing: 8) {
            round("chevron.left") { s.moveLane(-1) }.keyboardShortcut(.leftArrow, modifiers: []).accessibilityLabel("Move left")
            // Sit in and Sprint set the ERG target (holding a wheel, twice FTP for 12 s): in GEARS your legs do both.
            if !s.inGears {
                toggle(s.sitIn ? tr("SITTING IN", comment: "Ride screen: a button that's on: you're sheltering on the wheel ahead. Very short, in capitals.")
                       : tr("SIT IN", comment: "Ride screen: a button: shelter on the wheel ahead. Very short, in capitals."), s.sitIn, Theme.cyan) { s.sitIn.toggle() }
                action(tr("SPRINT", comment: "Ride screen: a button: sprint flat out. Very short, in capitals."), s.isSprinting, Theme.magenta, enabled: s.matches > 0.15 && s.phase != .waiting) { s.sprint() }
            }
            if s.canTuck || s.tucked {
                action(s.tucked ? tr("TUCKED", comment: "Ride screen: a button that's on: you're crouched low going downhill. Very short, in capitals.")
                       : tr("TUCK", comment: "Ride screen: a button: crouch low for a descent. Very short, in capitals."), s.tucked, Theme.yellow, enabled: true) { s.toggleTuck() }
            }
            round("chevron.right") { s.moveLane(1) }.keyboardShortcut(.rightArrow, modifiers: []).accessibilityLabel("Move right")
        }
        .keepsLeftToRight()
    }

    /// A power-up in hand, ERG or GEARS, and what changes the effort or the gear.
    @ViewBuilder private var resistance: some View {
        let s = session
        if let p = s.powerUp {
            Button { s.usePowerUp() } label: {
                Group {
                    // One row has the room for its symbol alone.
                    if compact { Image(systemName: p.symbol).font(.system(size: 17, weight: .black)).frame(width: 46, height: 46) } else {
                        Label(p.title, systemImage: p.symbol).font(Theme.mono(11, .black)).padding(.horizontal, 10).padding(.vertical, 8)
                    }
                }
                .background(Capsule().fill(Theme.yellow)).foregroundStyle(.black)
            }
            .accessibilityLabel(p.title)
        }
        if !compact { Spacer() }
        if s.canUseGears {
            ResistanceModeSwitch(mode: s.resistanceMode, compact: true) { s.setResistance($0) }
        }
        if s.inGears {
            // GEARS: you choose the gear (the arrows, or the bike's own shifters).
            round("minus") { s.shiftDown() }.keyboardShortcut(.downArrow, modifiers: []).accessibilityLabel("Gear down")
                .disabled(s.gears.isEasiest)
            GearReadout(gear: s.gears.gear, active: true, size: 18)
            round("plus") { s.shiftUp() }.keyboardShortcut(.upArrow, modifiers: []).accessibilityLabel("Gear up")
                .disabled(s.gears.isHardest)
        } else {
            // In a race the effort is yours to give: no Easier or Harder.
            if !s.isRace {
                round("minus") { s.easier() }.keyboardShortcut(.downArrow, modifiers: []).accessibilityLabel("Easier")
                VStack(spacing: 0) {
                    let pct = Int((s.bias * 100).rounded())
                    if pct != 0 { Text(verbatim: (pct > 0 ? "+" : "−") + Format.integer(abs(pct)) + "%").font(Theme.mono(12, .heavy)).foregroundStyle(.white) }
                    Text("EFFORT").font(Theme.mono(9, .bold)).foregroundStyle(Theme.glassLabel)
                }
                .lineLimit(1).fixedSize()
                round("plus") { s.harder() }.keyboardShortcut(.upArrow, modifiers: []).accessibilityLabel("Harder")
            }
        }
    }

    private func round(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 16, weight: .black)).frame(width: 48, height: 48)
                .background(Circle().fill(Theme.faint)).overlay(Circle().strokeBorder(Theme.violet.opacity(0.6)))
        }
        .buttonStyle(PressScale())
        .foregroundStyle(.white)
    }

    private func toggle(_ title: String, _ on: Bool, _ color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(Theme.mono(13, .black)).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity).padding(.vertical, 14)
                .foregroundStyle(on ? .black : .white)
                .background(Capsule().fill(on ? AnyShapeStyle(color) : AnyShapeStyle(Theme.faint)))
        }
        .buttonStyle(PressScale())
    }

    private func action(_ title: String, _ on: Bool, _ color: Color, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(Theme.mono(13, .black)).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity).padding(.vertical, 14)
                .foregroundStyle(on ? .black : (enabled ? .white : Theme.glassLabel))
                .background(Capsule().fill(on ? AnyShapeStyle(color) : AnyShapeStyle(Theme.faint)))
                .overlay(Capsule().strokeBorder(color.opacity(enabled ? 0.7 : 0.2)))
        }
        .buttonStyle(PressScale())
        .disabled(!enabled && !on)
    }
}

// MARK: - Countdown, rider sheet, results

struct MPCountdown: View {
    let session: MultiplayerSession

    var body: some View {
        let t = -(session.raceTime - session.myStartDelay)
        VStack(spacing: 8) {
            Text(session.event.title.inCapitals).font(Theme.mono(13, .bold)).labelTracking(2).foregroundStyle(Theme.cyan)
            Text(t > 60 ? Format.clock(Double(Int(t))) : Format.number(max(t, 0), decimals: 0))
                .font(Theme.mono(64, .black)).monospacedDigit().foregroundStyle(.white)
            Text(session.event.subtitle).font(Theme.body(13, .medium)).foregroundStyle(Theme.dim)
            if session.myStartDelay > 0 {
                Text("Chase: you start \(Int(session.myStartDelay)) s after the D riders").font(Theme.body(12)).foregroundStyle(Theme.yellow)
            }
            let others = session.riders.filter { $0.flags.contains(.inPen) && $0.race == session.race64 }.count
            if let c = session.raceCategory {
                Text(session.racingUp ? "Racing up: you're Cat \(session.category.rawValue) in the Cat \(c.rawValue) race." : "You race the Cat \(c.rawValue) riders.")
                    .font(Theme.mono(12, .heavy)).foregroundStyle(c.color)
                Text("Warm up — you're in the Cat \(c.rawValue) pen. \(others) others in your race. The other categories race on the same road.",
                     comment: "Before a race: %@ is your category letter, %lld how many other riders are in your race.")
                    .font(Theme.body(12)).foregroundStyle(Theme.dim).multilineTextAlignment(.center)
            } else {
                Text("Warm up — you're in the start pen. \(others) others here.")
                    .font(Theme.body(12)).foregroundStyle(Theme.dim)
            }
            if FieldFill.fills(session.event) {
                // Nobody races alone: bots take the empty places, from a server or riders' devices.
                let hosting = session.hostingBots
                // A server fills to the race's field; riders' devices, when there's no server, to twelve.
                let field = session.event.splitsByCategory && session.event.category == nil ? FieldFill.serverField : FieldFill.size(session.event)
                Label(hosting > 0 ? "Bots fill the field to \(FieldFill.deviceField). Your device is riding \(hosting) of them."
                      : "Bots fill the field to \(field) before the start.", systemImage: "cpu")
                    .font(Theme.body(11, .medium)).foregroundStyle(Theme.violet)
            }
        }
        .padding(22)
        .background(RoundedRectangle(cornerRadius: 20).fill(Color.black.opacity(0.7)))
        .allowsHitTesting(false)
    }
}

/// The pen of a private race that waits for its riders: who's in, who's ready, and Ready. It starts 10 seconds after
/// everyone in it is ready (or once as many riders are in as the race waits for); a race its organiser starts, 10
/// seconds after they press Start, which only they have.
struct MPPen: View {
    let session: MultiplayerSession

    var body: some View {
        let others = session.penRiders
        let count = others.count + 1
        let readyCount = others.filter(\.ready).count + (session.ready ? 1 : 0)
        VStack(spacing: 12) {
            Text(session.event.title.inCapitals).font(Theme.mono(13, .bold)).labelTracking(2).foregroundStyle(Theme.cyan)
            Text(session.event.subtitle).font(Theme.body(13, .medium)).foregroundStyle(Theme.dim)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(Format.integer(readyCount)).font(Theme.mono(56, .black)).foregroundStyle(Theme.lime).contentTransition(.numericText())
                Text("OF \(count) READY").font(Theme.mono(16, .heavy)).foregroundStyle(.white)
            }
            .accessibilityElement(children: .combine)
            Text(line(count: count)).font(Theme.body(12, .medium)).foregroundStyle(Theme.dim).multilineTextAlignment(.center)
            VStack(alignment: .leading, spacing: 6) {
                row(name: tr("You"), flag: "", ready: session.ready)
                ForEach(others.prefix(7)) { r in row(name: r.name, flag: r.flag, ready: r.ready) }
                if others.count > 7 { Text("and \(others.count - 7) more").font(Theme.body(12, .medium)).foregroundStyle(Theme.dim) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.faint))
            if session.isOrganiser {
                // Yours to start: ten seconds after you do, everyone's off.
                Button { withAnimation(.snappy) { session.startRace() } } label: {
                    Label("START THE RACE", systemImage: "play.fill")
                        .font(Theme.mono(18, .black))
                        .frame(maxWidth: .infinity).padding(.vertical, 15)
                        .foregroundStyle(.black)
                        .background(Capsule().fill(Theme.sunset))
                        .shadow(color: Theme.magenta.opacity(0.5), radius: 12)
                }
                .buttonStyle(PressScale())
                .keyboardShortcut(.return, modifiers: [])
                .accessibilityIdentifier("startRace")
            } else {
                readyButton
            }
        }
        .padding(22)
        .background(RoundedRectangle(cornerRadius: 20).fill(Color.black.opacity(0.78)))
        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Theme.lime.opacity(0.35)))
    }

    private var readyButton: some View {
            Button { withAnimation(.snappy) { session.toggleReady() } } label: {
                Label(session.ready ? "READY · TAP TO WAIT" : "I'M READY", systemImage: session.ready ? "checkmark.circle.fill" : "flag.checkered")
                    .font(Theme.mono(18, .black))
                    .frame(maxWidth: .infinity).padding(.vertical, 15)
                    .foregroundStyle(.black)
                    .background(Capsule().fill(session.ready ? AnyShapeStyle(Theme.lime) : AnyShapeStyle(Theme.sunset)))
                    .shadow(color: (session.ready ? Theme.lime : Theme.magenta).opacity(0.5), radius: 12)
            }
            .buttonStyle(PressScale())
            .keyboardShortcut(.return, modifiers: [])
            .accessibilityIdentifier("ready")
    }

    private func row(name: String, flag: String, ready: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: ready ? "checkmark.circle.fill" : "circle").foregroundStyle(ready ? Theme.lime : Theme.dim)
            Text(flag.isEmpty ? name : "\(flag) \(name)").font(Theme.mono(13, .bold)).foregroundStyle(.white).lineLimit(1)
            Spacer(minLength: 0)
            Text(ready ? "READY" : "WARMING UP").font(Theme.mono(10, .heavy)).foregroundStyle(ready ? Theme.lime : Theme.dim)
        }
        .accessibilityElement(children: .combine)
    }

    private func line(count: Int) -> String {
        if session.event.organiserStarts {
            if session.isOrganiser {
                return count < 2 ? tr("Waiting for your friends to join. Start whenever you like.") : tr("Start when you're ready: ten seconds later, you're all off.")
            }
            return tr("\(session.organiserName ?? tr("Whoever made the race")) starts it. Press Ready so they know you're set.",
                      comment: "A private race's pen: %@ is the organiser's name. Ready is the button.")
        }
        let n = session.event.waitFor ?? 0
        if count < 2 { return tr("Waiting for your friends to join. Pedal away to warm up.") }
        if n >= 2 { return tr("Starts 10 seconds after everyone's ready, or once \(n) riders are in.", comment: "A private race's pen: %lld is a number of riders.") }
        return tr("Starts 10 seconds after everyone's ready.")
    }
}

struct RiderSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let session: MultiplayerSession
    let rider: MultiplayerSession.Rider
    /// "Report name": the ride view closes this sheet and asks for the reason.
    let onReport: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Text(rider.flag).font(.system(size: 40))
                VStack(alignment: .leading, spacing: 2) {
                    Text(rider.name).font(Theme.mono(18, .black)).foregroundStyle(.white)
                    Text(subtitle).font(Theme.mono(11, .bold)).foregroundStyle(Theme.cyan)
                    if let line = categoryLine { Text(line).font(Theme.body(12, .medium)).foregroundStyle(Theme.dim) }
                }
                Spacer(minLength: 0)
                if let c = RiderCategory(rawValue: rider.category) { CategoryBadge(category: c, size: 48) }
            }
            if rider.isBot { Text(botBlurb).font(Theme.body(13)).foregroundStyle(Theme.dim) }
            if rider.isBot, let t = rider.traits { BotCharacter(rider: rider, traits: t) }
            if let line = session.rivalLine(rider) {
                Label(line, systemImage: session.isRival(rider) ? "star.fill" : "person.2.fill")
                    .font(Theme.mono(12, .heavy)).foregroundStyle(session.isRival(rider) ? Theme.yellow : .white)
            }
            if rider.onNetwork, let key = rider.key {
                Button { session.thumbsUp(rider.id); dismiss() } label: {
                    Label("Thumbs up", systemImage: "hand.thumbsup.fill").font(Theme.mono(16, .black)).frame(maxWidth: .infinity).padding(.vertical, 14)
                        .background(Capsule().fill(Theme.lime)).foregroundStyle(.black)
                }
                HStack(spacing: 10) {
                    Button { app.net.hide(key); dismiss() } label: {
                        Label("Hide name", systemImage: "eye.slash").frame(maxWidth: .infinity).padding(.vertical, 12)
                            .background(Capsule().fill(Theme.faint))
                    }
                    Button { onReport() } label: {
                        Label("Report name", systemImage: "flag").frame(maxWidth: .infinity).padding(.vertical, 12)
                            .background(Capsule().fill(Theme.faint))
                    }
                }
                .font(Theme.mono(12, .bold)).foregroundStyle(.white)
                Text("Hiding only changes what you see. They still ride, and you can still draft them.")
                    .font(Theme.body(11)).foregroundStyle(Theme.dim)
            } else {
                Text(botBlurb).font(Theme.body(13)).foregroundStyle(Theme.dim)
            }
        }
        .padding(20)
    }

    /// "Cat C · 6/10 points to Cat B", "In the Cat B race", "Cat B bot, from its 3.4 W/kg".
    private var categoryLine: String? {
        guard let c = RiderCategory(rawValue: rider.category) else { return nil }
        var parts: [String] = []
        if rider.isBot {
            parts.append(rider.botWkg.map { tr("Cat \(c.rawValue) bot, from its \(Format.number($0, decimals: 1)) W/kg", comment: "A bot's sheet: its category (from its watts per kilogram, %2$@). %1$@ is the category letter.") }
                         ?? tr("Cat \(c.rawValue) bot", comment: "A bot's sheet: its category. %@ is the category letter."))
        } else if let n = c.up, let p = rider.categoryPoints {
            parts.append(tr("Cat \(c.rawValue) · \(p)/\(CategoryLadder.pointsToPromotion) points to Cat \(n.rawValue)",
                            comment: "A rider's sheet: their category, then their points out of those needed to move up, and the next category."))
        } else {
            parts.append(tr("Cat \(c.rawValue)", comment: "A racing category, short for Category: Cat A to Cat D. %@ is the letter."))
        }
        if session.isRace, session.race64 != 0 {
            parts.append(rider.race == session.race64 ? tr("in your race", comment: "A rider's sheet: they're in the same race as you.")
                         : tr("in another race on this road", comment: "A rider's sheet: they're in another category's race on the same road."))
        }
        // Their age band's ranking, as their card says: "40–49".
        if let b = rider.ageBand { parts.append(b.title) }
        return parts.joined(separator: " · ")
    }

    private var subtitle: String {
        var parts: [String] = []
        if !rider.category.isEmpty { parts.append(tr("CAT \(rider.category)", comment: "A racing category in capitals: CAT A to CAT D. %@ is the letter.")) }
        parts.append(tr("\(((rider.gap < 0 ? "-" : "+") as String) + Format.number(abs(rider.gap), decimals: 0)) M", comment: "A rider's sheet: how far ahead (+) or behind (-) they are, in metres. Very short, in capitals."))
        if rider.isBot, let style = rider.botStyle { parts.append(tr("\(style.title.inCapitals) BOT", comment: "A bot's sheet: its riding style, then BOT. In capitals.")) }
        if rider.onNetwork { parts.append(tr("\(rider.power) W", comment: "Power in watts: %lld is the number. Very short.")) }
        // Power over their weight right now: what levels the field.
        if rider.onNetwork, let w = rider.wkgNow { parts.append(tr("\(Format.number(w, decimals: 1)) W/KG")) }
        if rider.unverified { parts.append(tr("UNVERIFIED", comment: "A rider's sheet: their numbers haven't been checked yet. Short, in capitals.")) }
        return parts.joined(separator: " · ")
    }

    private var botBlurb: String {
        switch rider.kind {
        case .bot:
            // "Bot run by 3F2A. Climber: strong uphill, light, slower on the flat. 3.4 W/kg."
            let op = rider.botOperator ?? tr("someone unknown", comment: "A bot's sheet: who runs it, when nobody's named.")
            let run = rider.botFill != nil ? tr("Filling a place in this race, run by \(op).", comment: "A bot's sheet: %@ is who runs the bot.")
                : tr("Bot run by \(op).", comment: "A bot's sheet: %@ is who runs the bot.")
            let style = rider.botStyle.map { st in
                // English runs the style on in lower case ("Climber: strong uphill…"); other languages keep its own capital.
                let blurb = Localizer.shared.language.code == "en" ? st.blurb.prefix(1).lowercased() + st.blurb.dropFirst() : st.blurb
                return " " + tr("\(st.title): \(blurb).", comment: "A bot's sheet: its riding style (%1$@) and what that means (%2$@).")
            } ?? ""
            let wkg = rider.botWkg.map { " " + tr("\(Format.number($0, decimals: 2)) W/kg.", comment: "A bot's sheet: its watts per kilogram. %@ is the number.") } ?? ""
            return run + style + wkg
        case .leader: return tr("The ride leader sets the pace. Everyone is kept within reach of them.")
        case .ghost: return tr("Your best lap on this map, replayed.")
        case .human: return ""
        }
    }
}

struct MPResults: View {
    @Environment(AppModel.self) private var app
    let session: MultiplayerSession
    let onKeepRiding: () -> Void
    let onEnd: () -> Void

    var body: some View {
        let outcome = session.categoryOutcome(app.progress.progress)
        let ranking = session.rankingChoices.contains(session.ranking) ? session.ranking : .race
        VStack(spacing: 14) {
            Text(title).font(Theme.mono(26, .black)).foregroundStyle(Theme.yellow)
            Text(session.event.title + " · " + session.event.subtitle).font(Theme.body(12, .medium)).foregroundStyle(Theme.dim)
            if let places = session.rankingSummary {
                // Your place in each ranking you're in: "4th Cat B · 1st 40–49".
                Text(places).font(Theme.mono(13, .heavy)).foregroundStyle(.white).multilineTextAlignment(.center)
                    .accessibilityIdentifier("rankingPlaces")
            }
            if outcome.after > outcome.before {
                promotion(outcome.before, outcome.after, byPoints: outcome.have >= CategoryLadder.pointsToPromotion)
            } else if let c = session.raceCategory, session.categoryFinish != nil {
                // "+2 category points · 8/10 to Cat B"
                let next = session.category.up
                let gained = outcome.points > 0 ? tr("+\(outcome.points) category points", comment: "After a race: points towards moving up a racing category. %lld is the points.")
                    : tr("No category points (top three score)", comment: "After a race: only the top three in a category race get points.")
                Label(next.map { tr("\(gained) · \(outcome.have)/\(CategoryLadder.pointsToPromotion) to Cat \($0.rawValue)", comment: "After a race: the points line, then your points out of those needed to move up, and the next category's letter.") } ?? gained,
                      systemImage: "chevron.up.2")
                    .font(Theme.mono(12, .heavy)).foregroundStyle(outcome.points > 0 ? c.color : Theme.dim)
                    .accessibilityIdentifier("categoryPoints")
            }
            if let line = RaceRankings.placesLine(of: session.standings.first(where: \.isYou)?.id ?? "", in: session.standings),
               session.standings.contains(where: \.isBot) {
                Text(line).font(Theme.mono(11, .bold)).foregroundStyle(Theme.dim).accessibilityIdentifier("peoplePlace")
            }
            RankingChips(session: session, selected: ranking, size: 11, id: "resultsRanking")
            ScrollView {
                VStack(spacing: 4) {
                    if let story = session.story, !story.lines.isEmpty { StoryCard(story: story, rivals: session.rivalsInResults) }
                    let rows = session.standings(in: ranking)
                    if rows.isEmpty {
                        Text("Nobody in this ranking.")
                            .font(Theme.body(12, .medium)).foregroundStyle(Theme.dim).padding(.vertical, 8)
                    }
                    ForEach(rows) { s in
                        HStack(spacing: 8) {
                            Text(Format.integer(s.position)).font(Theme.mono(13, .black)).frame(width: 26, alignment: .trailing)
                            Text(s.flag)
                            Text(s.isYou ? tr("You") : s.name).font(Theme.mono(13, .bold)).lineLimit(1)
                            if let c = RiderCategory(rawValue: s.category) {
                                Text(tr("CAT \(c.rawValue)") + (session.raceCategory.map { c < $0 ? " ↑" : "" } ?? "")).font(Theme.mono(9, .bold)).foregroundStyle(c.color)
                            }
                            if s.isBot { Image(systemName: "cpu").font(.system(size: 9)).foregroundStyle(Theme.dim) }
                            Spacer()
                            if session.event.mode.scoresPoints { Text("\(s.points) pts").font(Theme.mono(12, .bold)).foregroundStyle(Theme.lime) }
                            Text(s.time.map(Format.clock) ?? (s.eliminatedOnLap.map { tr("out lap \($0)", comment: "Results of an elimination race: the lap a rider went out on. Very short.") } ?? "—")).font(Theme.mono(12, .bold)).monospacedDigit()
                        }
                        .foregroundStyle(s.isYou ? Theme.cyan : .white)
                        .padding(.vertical, 4).padding(.horizontal, 8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(s.isYou ? Theme.cyan.opacity(0.12) : .clear))
                    }
                }
            }
            .frame(maxHeight: 360)
            if session.outOfCategory && outcome.after <= outcome.before {
                Text("Marked out of category: your power was above Cat \(session.category.rawValue)'s ceiling.").font(Theme.body(12)).foregroundStyle(Theme.orange)
            }
            HStack(spacing: 10) {
                // The whole capsule is the button, not just its words.
                Button(action: onKeepRiding) {
                    Text("Keep riding").font(Theme.mono(14, .bold)).frame(maxWidth: .infinity).padding(.vertical, 14)
                        .background(Capsule().fill(Theme.faint)).foregroundStyle(.white).contentShape(Capsule())
                }
                .buttonStyle(PressScale())
                Button(action: onEnd) {
                    Text("End and save").font(Theme.mono(14, .black)).frame(maxWidth: .infinity).padding(.vertical, 14)
                        .background(Capsule().fill(Theme.sunset)).foregroundStyle(.black).contentShape(Capsule())
                }
                .buttonStyle(PressScale())
            }
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 22).fill(Theme.bg.opacity(0.94)))
        .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(Theme.violet.opacity(0.6)))
        .padding(16)
    }

    private var title: String {
        if let lap = session.eliminatedOnLap { return tr("OUT ON LAP \(lap)", comment: "Results of an elimination race: the lap you went out on. In capitals.") }
        let p = session.myPosition
        return p == 1 ? tr("YOU WIN!") : tr("FINISHED P\(p)", comment: "Results: your place, P3 is third. Short, in capitals.")
    }

    /// The moment you move up: "PROMOTED TO CAT B".
    private func promotion(_ from: RiderCategory, _ to: RiderCategory, byPoints: Bool) -> some View {
        HStack(spacing: 12) {
            CategoryBadge(category: to, size: 52)
            VStack(alignment: .leading, spacing: 3) {
                Text("PROMOTED TO CAT \(to.rawValue)").font(Theme.mono(18, .black)).foregroundStyle(to.color)
                Text(byPoints
                     ? tr("\(CategoryLadder.pointsToPromotion) podium points in Cat \(from.rawValue). Save the ride and you race Cat \(to.rawValue) from now on.",
                          comment: "Moving up a category by podium points: %lld is the points, then the old and new category letters.")
                     : tr("Your power was above Cat \(from.rawValue)'s limit. Save the ride and you race Cat \(to.rawValue) from now on.",
                          comment: "Moving up a category by power: the old and new category letters."))
                    .font(Theme.body(12, .medium)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14).fill(to.color.opacity(0.12)))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(to.color.opacity(0.7)))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("promotion")
    }
}

/// A bot's character on its rider sheet: the kind of racer it is, what it's doing now, and its six traits.
struct BotCharacter: View {
    let rider: MultiplayerSession.Rider
    let traits: BotTraits

    var body: some View {
        let a = traits.archetype
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: a.symbol).font(.system(size: 16, weight: .bold)).foregroundStyle(Color(hex: a.visor))
                VStack(alignment: .leading, spacing: 1) {
                    Text(tr("The \(a.title)", comment: "A bot's sheet: the kind of racer it is, as in The Climber. Shown in capitals.").inCapitals).font(Theme.mono(13, .black)).foregroundStyle(Color(hex: a.visor))
                    Text(a.blurb).font(Theme.body(12, .medium)).foregroundStyle(Theme.dim)
                }
                Spacer(minLength: 0)
                if let l = rider.look {
                    Label(l.title, systemImage: l.symbol).font(Theme.mono(10, .heavy)).foregroundStyle(Color(hex: l.color))
                }
            }
            ForEach(traits.bars, id: \.0) { name, v in
                HStack(spacing: 8) {
                    Text(name).font(Theme.mono(10, .bold)).foregroundStyle(Theme.dim).frame(width: 82, alignment: .leading)
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Theme.faint)
                            Capsule().fill(Color(hex: a.visor)).frame(width: max(4, g.size.width * v))
                        }
                    }
                    .frame(height: 6)
                }
            }
            HStack(spacing: 6) {
                Text("Reserve").font(Theme.mono(10, .bold)).foregroundStyle(Theme.dim).frame(width: 82, alignment: .leading)
                Capsule().fill(Color(hex: BotLook.reserveColor(rider.matches))).frame(width: max(4, 120 * rider.matches), height: 6)
                Text(verbatim: "\(Format.integer(Int((rider.matches * 100).rounded())))%").font(Theme.mono(10, .bold)).foregroundStyle(Theme.dim)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.faint))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("botCharacter")
    }
}

/// The race told back to you, on the results: how it unfolded, one thing to try, and your rivals' records.
struct StoryCard: View {
    let story: RaceStory.Telling
    let rivals: [(name: String, line: String)]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("THE RACE").font(Theme.mono(10, .black)).labelTracking(1.5).foregroundStyle(Theme.violet)
            ForEach(story.lines) { l in
                Label(l.text, systemImage: l.symbol).font(Theme.body(12, .medium)).foregroundStyle(.white)
            }
            if let tip = story.tip {
                Label(tip, systemImage: "lightbulb.fill").font(Theme.body(12, .semibold)).foregroundStyle(Theme.yellow)
            }
            ForEach(rivals, id: \.name) { r in
                Label(r.line, systemImage: "star.fill").font(Theme.mono(11, .heavy)).foregroundStyle(Theme.yellow)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.violet.opacity(0.12)))
        .padding(.bottom, 6)
        .accessibilityIdentifier("raceStory")
    }
}
