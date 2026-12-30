import SwiftUI
import BikarCore
import BikarTrainers
import BikarApp

// MARK: - Along the top

/// Pause and resume (space bar on a keyboard).
struct PauseButton: View {
    let paused: @MainActor () -> Bool
    let action: () -> Void
    var size: CGFloat = 46

    init(engine: RideEngine, action: @escaping () -> Void, size: CGFloat = 46) {
        (paused, self.action, self.size) = ({ engine.isPaused }, action, size)
    }

    init(session: MultiplayerSession, action: @escaping () -> Void, size: CGFloat = 46) {
        (paused, self.action, self.size) = ({ session.heldByRider }, action, size)
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: paused() ? "play.fill" : "pause.fill")
                .font(.system(size: size * 0.37, weight: .bold))
                .frame(width: size, height: size)
                .background(Circle().fill(Theme.glass))
                .overlay(Circle().strokeBorder(Color.white.opacity(0.25)))
                .contentShape(Circle())
        }
        .buttonStyle(PressScale())
        .foregroundStyle(.white)
        .keyboardShortcut(.space, modifiers: [])
        .accessibilityLabel(paused() ? "Resume" : "Pause")
        .accessibilityIdentifier("pauseRide")
    }
}

/// A number over its small label, for the ride's top band.
struct HUDMetric: View {
    let value: String
    let label: String
    var size: CGFloat = 16
    var color: Color = .white

    var body: some View {
        VStack(spacing: 0) {
            Text(value).font(Theme.mono(size, .bold)).monospacedDigit().foregroundStyle(color)
            Text(label).font(Theme.mono(10, .bold)).labelTracking(0.5).foregroundStyle(Theme.glassLabel).lineLimit(1)
        }
        .fixedSize()
        // One stop for VoiceOver: "TIME, 12:04".
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(value)
    }
}

/// What's connected, small along the top: a heart beating at your heart rate while a strap is sending it, and the
/// trainer, marked ERG when it takes a power target (DEMO on the demo bike; dimmed when it goes quiet), NO ERG in yellow
/// when it can't, and a yellow bolt struck out with no trainer at all.
struct SensorIcons: View {
    let hub: TrainerHub
    let heartRate: @MainActor () -> Double?

    init(_ engine: RideEngine) { (hub, heartRate) = (engine.hub, { engine.heartRate }) }
    init(_ session: MultiplayerSession) { (hub, heartRate) = (session.hub, { session.heartRate }) }

    var body: some View {
        HStack(spacing: 6) {
            if let bpm = heartRate() { BeatingHeart(bpm: bpm) } else if hub.ble.hrID != nil { StrapAway() }
            if hub.isConnected {
                HStack(spacing: 2) {
                    Image(systemName: "bolt.fill").font(.system(size: 9, weight: .black))
                    Text(hub.useDemo ? "DEMO" : hub.onOwnGears ? "GEARS" : hub.ergReady ? "ERG" : "NO ERG").font(Theme.mono(9, .black))
                }
                .foregroundStyle(hub.isFresh || hub.useDemo ? (hub.ergReady ? Theme.cyan : Theme.yellow) : Theme.glassLabel)
                .padding(.horizontal, 5).padding(.vertical, 2)
                .overlay(Capsule().strokeBorder((hub.ergReady ? Theme.cyan : Theme.yellow).opacity(0.5), lineWidth: 1))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(hub.ergReady ? "Trainer connected, ERG" : "Trainer connected")
                .accessibilityIdentifier("sensorTrainer")
            } else {
                Image(systemName: "bolt.slash.fill").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.yellow)
                    .accessibilityLabel("Not connected")
                    .accessibilityIdentifier("sensorTrainerAway")
            }
        }
        .fixedSize()
    }
}

/// A small heart that beats at your heart rate.
struct BeatingHeart: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let bpm: Double

    var body: some View {
        Image(systemName: "heart.fill")
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(Theme.magenta)
            .shadow(color: Theme.magenta.opacity(0.6), radius: 4)
            .symbolEffect(.bounce, options: .repeat(.periodic(delay: max(60 / max(bpm, 30) - 0.3, 0.05))), isActive: !reduceMotion)
            .accessibilityLabel("Heart rate strap connected")
            .accessibilityIdentifier("sensorHeart")
    }
}

/// The heart-rate strap's away (dropped, or sending nothing): Bikar's connecting it again, and the heart rate shows "--"
/// until it's back.
struct StrapAway: View {
    var body: some View {
        Image(systemName: "heart.slash")
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(Theme.glassLabel)
            .accessibilityLabel("Heart rate strap reconnecting")
            .accessibilityIdentifier("sensorHeartAway")
    }
}

/// Easier and Harder (or the gears) in the middle under the numbers, with the power-up at their leading side in a ride
/// that has them, and as much room kept at the other side so they stay in the middle. The biggest that fits across.
struct PortraitControls: View {
    let engine: RideEngine
    let button: CGFloat
    let side: CGFloat

    var body: some View {
        if engine.hasPowerUps {
            ViewThatFits(in: .horizontal) {
                row(button, side, gap: 14, edge: 6)
                row(min(button, 62), min(side, 50), gap: 10, edge: 5)
                row(min(button, 58), min(side, 48), gap: 9, edge: 5)
                row(min(button, 54), min(side, 44), gap: 6, edge: 3)
            }
            .frame(maxWidth: .infinity)
        } else {
            IntensityControls(engine: engine, size: button).frame(maxWidth: .infinity, minHeight: side)
        }
    }

    private func row(_ button: CGFloat, _ side: CGFloat, gap: CGFloat, edge: CGFloat) -> some View {
        HStack(spacing: edge) {
            PowerUpButton(engine: engine, size: side).hudSpot("powerUp")
            Spacer(minLength: 0)
            IntensityControls(engine: engine, size: button, gap: gap)
            Spacer(minLength: 0)
            Color.clear.frame(width: side, height: side)
        }
    }
}

extension EnvironmentValues {
    /// Told where each of the ride's controls is, for the tests that check none is off the screen or over another.
    @Entry var hudSpots: (@MainActor @Sendable (String, CGRect) -> Void)?
}

private struct HUDSpot: ViewModifier {
    @Environment(\.hudSpots) private var spots
    let name: String

    func body(content: Content) -> some View {
        content.background {
            if let spots {
                Color.clear.onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { spots(name, $0) }
            }
        }
    }
}

extension View {
    func hudSpot(_ name: String) -> some View { modifier(HUDSpot(name: name)) }
}

/// ERG or GEARS, for a trainer that takes a power target, and in GEARS the gear you're in (not in ERG, where it isn't
/// known). In ERG, how far Harder and Easier have moved the plan's watts; tap it to go back to
/// the plan. Not shown where there's no choice: a trainer without ERG, the ramp test.
struct ErgBadge: View {
    let engine: RideEngine
    /// Over the world, on glass of its own; in a panel, without.
    var overWorld = false
    var body: some View {
        if engine.canUseGears {
            // With room, the switch over the gear; squeezed (a phone in landscape), one pill that never truncates.
            ViewThatFits(in: .horizontal) {
                full
                ResistancePill(mode: engine.resistanceMode, gear: engine.gears.gear) {
                    engine.setResistance(engine.resistanceMode == .erg ? .gears : .erg)
                }
                .fixedSize()
            }
            // A container: its own id mustn't overwrite the gear readout's and the switch's inside it.
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("ergBadge")
        }
    }

    private var full: some View {
        VStack(spacing: 4) {
                ResistanceModeSwitch(mode: engine.resistanceMode) { engine.setResistance($0) }
                // The gear only in GEARS, where it's the gear you're in. In ERG the bike holds the watts and a Wattbike
                // doesn't report its gear at all, so any number would be a guess.
                if engine.inGears { GearReadout(gear: engine.gears.gear, active: true, size: 20) }
                let pct = Int((engine.bias * 100).rounded())
                if !engine.inGears, pct != 0 {
                    Button { withAnimation(.snappy) { engine.autoIntensity() } } label: {
                        Text(pct > 0 ? "ERG +\(pct)%" : "ERG −\(abs(pct))%").font(Theme.mono(11, .heavy))
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .foregroundStyle(.black)
                            .background(Capsule().fill(pct < 0 ? Theme.cyan : Theme.magenta))
                            .tapRoom(10)
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut("a", modifiers: [])
                    .accessibilityLabel(pct > 0 ? "Effort plus \(abs(pct)) percent. Back to the plan" : "Effort minus \(abs(pct)) percent. Back to the plan")
                    .accessibilityIdentifier("ergBias")
                }
        }
        .padding(.horizontal, overWorld ? 8 : 0)
        .padding(.vertical, overWorld ? 4 : 0)
        .background { if overWorld { RoundedRectangle(cornerRadius: 16).fill(Theme.glass) } }
        .fixedSize()
    }
}

/// Harder or Easier in ERG (not in a race), the gear buttons in GEARS, or the same space left empty so the controls
/// either side of it don't move when they come and go.
struct IntensitySide: View {
    let engine: RideEngine
    let harder: Bool
    var size: CGFloat = 76

    var body: some View {
        if engine.inGears {
            GearButton(up: harder, size: size, enabled: harder ? !engine.gears.isHardest : !engine.gears.isEasiest) {
                harder ? engine.shiftUp() : engine.shiftDown()
            }
            .transition(.opacity.combined(with: .scale(scale: 0.85)))
        } else if engine.canChooseIntensity {
            IntensityButton(engine: engine, harder: harder, size: size)
                .transition(.opacity.combined(with: .scale(scale: 0.85)))
        } else {
            Color.clear.frame(width: size, height: size).accessibilityHidden(true)
        }
    }
}

// MARK: - Stats

struct StatTile: View {
    let label: String
    let value: String
    let unit: String
    var color: Color = .white
    var compact = false

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(Theme.mono(9, .bold)).labelTracking(1.5).foregroundStyle(Theme.glassLabel).lineLimit(1).minimumScaleFactor(0.6)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                // The unit keeps its width; the figure shrinks to fit beside it rather than cut to "39…".
                Text(value).font(Theme.mono(compact ? 19 : 24, .heavy)).monospacedDigit().foregroundStyle(color)
                    .lineLimit(1).minimumScaleFactor(0.4)
                Text(unit).font(Theme.mono(compact ? 9 : 10, .bold)).foregroundStyle(Theme.glassLabel)
                    .fixedSize()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10).padding(.vertical, compact ? 4 : 7)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.05)))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(color.opacity(0.25), lineWidth: 1))
    }
}

// MARK: - Controls

struct IntensityControls: View {
    let engine: RideEngine
    var vertical = false
    var size: CGFloat = 76
    var gap: CGFloat = 14

    var body: some View {
        let layout = vertical ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: gap))
        layout {
            if vertical { button(+1) } else { button(-1) }
            ErgBadge(engine: engine)
                .frame(minWidth: 96)
                .hudSpot("badge")
            if vertical { button(-1) } else { button(+1) }
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: engine.bias)
        .sensoryFeedback(.selection, trigger: engine.gears.gear)
    }

    private func button(_ dir: Int) -> some View {
        IntensitySide(engine: engine, harder: dir > 0, size: size).hudSpot(dir > 0 ? "harder" : "easier")
    }
}

struct IntensityButton: View {
    let engine: RideEngine
    let harder: Bool
    var size: CGFloat = 76

    var body: some View {
        let color = harder ? Theme.magenta : Theme.cyan
        Button {
            harder ? engine.harder() : engine.easier()
        } label: {
            VStack(spacing: 2) {
                Image(systemName: harder ? "plus" : "minus").font(.system(size: size * 0.34, weight: .black))
                Text(harder ? "HARDER" : "EASIER").font(Theme.mono(size * 0.12, .heavy)).lineLimit(1).minimumScaleFactor(0.6)
            }
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Circle().fill(RadialGradient(colors: [color.opacity(0.9), color.opacity(0.3)], center: .top, startRadius: 0, endRadius: size * 0.9)))
            .overlay(Circle().strokeBorder(color, lineWidth: 2))
            .shadow(color: color.opacity(0.7), radius: 12)
        }
        .buttonStyle(PressScale())
        // The ramp test is ridden as written.
        .disabled(engine.workout?.isTest == true)
        .opacity(engine.workout?.isTest == true ? 0.3 : 1)
        // With a keyboard (an iPad's, or a Bluetooth one): up for harder, down for easier.
        .keyboardShortcut(harder ? .upArrow : .downArrow, modifiers: [])
        .accessibilityIdentifier(harder ? "intensityHarder" : "intensityEasier")
    }
}

struct PressScale: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.9 : 1)
            .animation(.spring(duration: 0.2), value: configuration.isPressed)
    }
}

// MARK: - Chat

/// A rider's message at the biggest size that fits the height it's given, so a long one gets smaller words rather than
/// reaching under the controls.
struct FittedChatBubble: View {
    let message: ChatMessage
    var onClose: (() -> Void)?

    var body: some View {
        ViewThatFits(in: .vertical) {
            ChatBubble(message: message, onClose: onClose)
            ChatBubble(message: message, size: 13, onClose: onClose)
            ChatBubble(message: message, size: 11, onClose: onClose)
        }
    }
}

struct ChatBubble: View {
    let message: ChatMessage
    /// Its words' size; under 16, the bubble is drawn in round them.
    var size: CGFloat = 16
    /// Shows a × that closes the message.
    var onClose: (() -> Void)?

    var body: some View {
        let color = Color(hex: message.colorHex), small = size < 16
        HStack(alignment: .top, spacing: small ? 8 : 10) {
            // At its smallest the words need the width.
            if size > 11 { Avatar(emoji: message.emoji, hex: message.colorHex, size: small ? 30 : 40) }
            VStack(alignment: .leading, spacing: small ? 1 : 3) {
                HStack(spacing: 6) {
                    Text(message.name.uppercased()).font(Theme.mono(11, .heavy)).foregroundStyle(color)
                    if message.ai { Image(systemName: "sparkles").font(.system(size: 9)).foregroundStyle(Theme.glassLabel) }
                }
                Text(message.text).font(Theme.body(size, .semibold)).foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if let onClose {
                CloseX(label: tr("Close message", comment: "VoiceOver: the button that closes a rider's chat message."), action: onClose)
                    .padding(.top, -10)
                    .padding(.trailing, -10)
            }
        }
        .padding(small ? 8 : 12)
        .background(RoundedRectangle(cornerRadius: 18).fill(Theme.glass))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(color.opacity(0.8), lineWidth: 1.5))
        .shadow(color: color.opacity(0.5), radius: 12)
    }
}

// MARK: - Leaderboard

struct Leaderboard: View {
    let engine: RideEngine
    var horizontal = false
    var compact = false

    var body: some View {
        if horizontal {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) { ForEach(engine.standings) { row($0) } }
                    .padding(.horizontal, 12)
            }
        } else {
            VStack(alignment: .leading, spacing: 5) { ForEach(engine.standings) { row($0) } }
        }
    }

    private func row(_ s: RideEngine.Standing) -> some View {
        let color = Color(hex: s.colorHex)
        return HStack(spacing: 6) {
            Text(Format.integer(s.position)).font(Theme.mono(13, .black)).foregroundStyle(s.position == 1 ? Theme.yellow : .white)
                .lineLimit(1).fixedSize().frame(minWidth: 16)
            if s.isUser {
                Circle().fill(Theme.cyan).frame(width: 10, height: 10).shadow(color: Theme.cyan, radius: 4)
            } else {
                Text(s.emoji).font(.system(size: 15))
            }
            Text(s.isUser ? tr("YOU", comment: "Leaderboard: your own row. Very short.") : s.name.uppercased()).font(Theme.mono(compact ? 10 : 11, .bold)).foregroundStyle(s.isUser ? Theme.cyan : .white)
                .lineLimit(1).minimumScaleFactor(0.7)
            if let j = s.jersey {
                Image(systemName: "tshirt.fill").font(.system(size: 10, weight: .bold)).foregroundStyle(j == .polka ? Color(hex: 0xE0203A) : Color(hex: 0x1DB954))
            }
            if let m = s.mode, let (symbol, color) = Self.modeMark(m) {
                Image(systemName: symbol).font(.system(size: 9, weight: .black)).foregroundStyle(color)
            }
            if compact { Spacer(minLength: 0) }
            if s.out {
                Text("OUT", comment: "Leaderboard: a rider out of an elimination race. Very short.").font(Theme.mono(11, .heavy)).foregroundStyle(Theme.glassLabel)
            } else if let pts = s.points {
                Text("\(pts) PTS").font(Theme.mono(11, .heavy)).monospacedDigit().foregroundStyle(Theme.yellow)
            } else if !s.isUser {
                Text(gapText(s)).font(Theme.mono(11, .bold)).monospacedDigit().lineLimit(1).fixedSize()
                    .foregroundStyle((s.gap ?? 0) > 0 ? Theme.magenta : Theme.lime)
            }
        }
        .opacity(s.out ? 0.5 : 1)
        .padding(.horizontal, 8).padding(.vertical, 5)
        .frame(maxWidth: compact ? .infinity : nil)
        .background(Capsule().fill(Theme.glass))
        .overlay(Capsule().strokeBorder(color.opacity(s.isUser ? 0.9 : 0.35), lineWidth: 1))
        .accessibilityElement(children: .combine)
    }

    /// What a rival is up to, at a glance.
    static func modeMark(_ m: BotRider.Mode) -> (String, Color)? {
        switch m {
        case .attacking: ("flame.fill", Theme.magenta)
        case .covering: ("eye.fill", Theme.orange)
        case .cracked: ("battery.0percent", Theme.glassLabel)
        case .leadingOut: ("train.side.front.car", Theme.yellow)
        case .boosted: ("sparkles", Theme.cyan)
        case .sprinting: ("bolt.fill", Theme.lime)
        case .sittingIn: nil
        }
    }

    private func gapText(_ s: RideEngine.Standing) -> String {
        guard let g = s.gap else { return "·" }
        return Format.gap(g)
    }
}

// MARK: - Course strip

/// The whole course in retro pixel columns: done, now, and what's coming, with every rider marked.
struct CourseStrip: View {
    let engine: RideEngine
    @State private var heights = CourseHeights()

    var body: some View {
        let c = engine.course
        let profile = CourseProfile(course: c, stretch: Self.stretch(engine), heights: heights.range(of: c))
        let at = engine.distance
        ZStack {
            // The profile only changes as each column is done, so it's a drawing of its own under what moves.
            GeometryReader { geo in
                CourseColumns(profile: profile, done: profile.columnsDone(at, width: geo.size.width)).equatable()
            }
            Canvas { ctx, size in
                let h = size.height
                func x(_ d: Double) -> CGFloat { profile.x(d, size) }
                func y(_ d: Double) -> CGFloat { profile.y(c.elevation(at: d), size) }
                for mark in [c.raceStart, c.raceFinish] where mark > 0 && engine.isRace {
                    ctx.fill(Path(CGRect(x: x(mark) - 1, y: 0, width: 2, height: h)), with: .color(.white.opacity(0.6)))
                }
                for (i, mark) in engine.eliminationPoints.enumerated() where i >= engine.nextElimination {
                    ctx.fill(Path(CGRect(x: x(mark) - 1, y: 0, width: 2, height: h)), with: .color(Theme.magenta.opacity(0.9)))
                }
                for b in engine.bots where engine.eliminated[b.id] == nil && profile.stretch.contains(b.distance) {
                    let p = CGPoint(x: x(b.distance), y: y(b.distance) - 4)
                    ctx.fill(Path(ellipseIn: CGRect(x: p.x - 3, y: p.y - 3, width: 6, height: 6)), with: .color(Color(hex: b.profile.colorHex)))
                }
                // The climb or effort the card tells you about, bracketed under the road.
                if engine.workout == nil, let f = c.feature(containing: at) ?? c.nextFeature(after: at), f.start < profile.stretch.upperBound {
                    let a = x(f.start), b = max(x(min(f.end, profile.stretch.upperBound)), a + 6)
                    var mark = Path()
                    mark.addLines([CGPoint(x: a, y: h - 4), CGPoint(x: a, y: h), CGPoint(x: b, y: h), CGPoint(x: b, y: h - 4)])
                    ctx.stroke(mark, with: .color(.white), lineWidth: 2)
                }
                let ux = x(at)
                ctx.fill(Path(CGRect(x: ux - 1.5, y: 0, width: 3, height: h)), with: .color(Theme.cyan))
                ctx.fill(Path(ellipseIn: CGRect(x: ux - 5, y: y(at) - 9, width: 10, height: 10)), with: .color(.white))
            }
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.glass))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.violet.opacity(0.4), lineWidth: 1))
        .keepsLeftToRight()
    }

    /// A ride or workout runs by the clock on a long road: the strip shows the lap you're on.
    private static func stretch(_ engine: RideEngine) -> ClosedRange<Double> {
        let total = max(engine.course.totalLength, 0)
        guard engine.phase == .riding, let lap = engine.lapLength, lap > 0 else { return 0...total }
        let start = min((engine.distance / lap).rounded(.down) * lap, total)
        return start...min(start + lap, total)
    }
}

/// The lowest and highest points of the course, looked for once a course (and again when a fork changes its road).
private final class CourseHeights {
    private var key: CourseProfile.Road?
    private var found = 0.0...20.0

    func range(of c: Course) -> ClosedRange<Double> {
        let next = CourseProfile.Road(c)
        if key != next {
            key = next
            found = c.minElevation...max(c.maxElevation, c.minElevation + 20)
        }
        return found
    }
}

/// Where things fall on the course strip: the stretch of road across it, the course's heights up it.
struct CourseProfile: Equatable {
    /// A course is the same road until a fork is decided.
    struct Road: Equatable {
        let id: UUID
        let forks: [Bool?]
        init(_ c: Course) { id = c.id; forks = c.forks.map(\.tookAlt) }
    }

    /// Each column, and the gap after it.
    static let column: CGFloat = 3

    let course: Course
    let stretch: ClosedRange<Double>
    let heights: ClosedRange<Double>
    private let road: Road

    init(course: Course, stretch: ClosedRange<Double>, heights: ClosedRange<Double>) {
        (self.course, self.stretch, self.heights, road) = (course, stretch, heights, Road(course))
    }

    static func == (a: CourseProfile, b: CourseProfile) -> Bool { a.road == b.road && a.stretch == b.stretch && a.heights == b.heights }

    private var span: Double { max(stretch.upperBound - stretch.lowerBound, 1) }
    func x(_ d: Double, _ size: CGSize) -> CGFloat { CGFloat((d - stretch.lowerBound) / span) * size.width }
    func y(_ e: Double, _ size: CGSize) -> CGFloat {
        size.height - 4 - CGFloat((e - heights.lowerBound) / (heights.upperBound - heights.lowerBound)) * (size.height - 12)
    }
    /// The distance a column stands for.
    func distance(_ column: Int, width: CGFloat) -> Double { stretch.lowerBound + Double(CGFloat(column) * Self.column / width) * span }
    func columns(width: CGFloat) -> Int { max(Int((width / Self.column).rounded(.up)), 0) }

    /// How many columns are behind you at `d`.
    func columnsDone(_ d: Double, width: CGFloat) -> Int {
        let all = columns(width: width)
        guard all > 0 else { return 0 }
        var n = Int(((d - stretch.lowerBound) / span * Double(width / Self.column)).clamped(0, Double(all)))
        while n < all, distance(n, width: width) < d { n += 1 }
        while n > 0, distance(n - 1, width: width) >= d { n -= 1 }
        return n
    }
}

/// The course strip's columns, each in the colour of the zone its road asks for, the first `done` of them dimmed.
struct CourseColumns: View, Equatable {
    let profile: CourseProfile
    let done: Int

    var body: some View {
        Canvas { ctx, size in
            for i in 0..<profile.columns(width: size.width) {
                let d = profile.distance(i, width: size.width)
                let top = profile.y(profile.course.elevation(at: d), size)
                ctx.fill(Path(CGRect(x: CGFloat(i) * CourseProfile.column, y: top, width: CourseProfile.column - 1, height: size.height - top)),
                         with: .color(Zone(pct: profile.course.segment(at: d).targetPct).color.opacity(i < done ? 0.25 : 0.75)))
            }
        }
    }
}
