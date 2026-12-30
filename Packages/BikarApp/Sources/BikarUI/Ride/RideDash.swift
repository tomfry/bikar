import SwiftUI
import BikarCore
import BikarEngine
import BikarApp

/// Everything over the world on a ride of your own, at the level of detail the rider chose (`HUDLevel`), laid out for the
/// window: you at the left, the road at the right in a panel the same size, the ride's strip between them, a workout's
/// steps and what's said to you under the left, your rivals under the right, and everything you press along the bottom.
/// The middle is your rider's. On a phone held upright the two panels are under the world instead.
struct RideDash<Player: View>: View {
    let engine: RideEngine
    let window: CGSize
    @Binding var level: HUDLevel
    /// The world's built: its camera can be changed.
    var ready = true
    var camera = CameraMode.chase
    var nextCamera: () -> Void = {}
    /// The music's controls, where there are any.
    @ViewBuilder let player: Player

    var body: some View {
        let size = DashSize(window)
        Group {
            if size.kind == .phone { upright(size) } else { over(size) }
        }
        .animation(.snappy, value: level)
    }

    private var numbers: @MainActor () -> RideNumbers { { [engine] in RideNumbers(engine) } }
    private func you(_ size: DashSize) -> some View { YouPanel(read: numbers, size: size, level: level, sensors: SensorIcons(engine)) }
    private func road(_ size: DashSize) -> some View { RoadPanel(source: RoadSource(engine), size: size, level: level) }
    private func strip(_ size: DashSize, pause: PauseButton? = nil) -> some View {
        RideSummaryStrip(read: numbers, size: size, level: level, pause: pause)
    }

    // MARK: Over the world

    private func over(_ size: DashSize) -> some View {
        VStack(spacing: size.gap) {
            if size.kind == .tall { strip(size) }
            HStack(alignment: .top, spacing: 8) {
                you(size).frame(width: size.side)
                // Laid over the gap, not in the row: what comes and goes here never makes the panels taller.
                Color.clear.overlay(alignment: .top) {
                    VStack(spacing: size.gap) {
                        if size.kind != .tall { strip(size) }
                        RideCall(engine: engine, sign: level != .simple, fork: size.kind != .tall, compact: size.kind == .side)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                road(size).frame(width: size.side)
            }
            // Both panels as tall as the taller.
            .fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .top, spacing: 8) {
                UnderYou(engine: engine, size: size, level: level).frame(width: size.side)
                VStack(spacing: 8) {
                    Spacer(minLength: 0)
                    if size.kind == .tall { ForkPrompt(engine: engine).frame(maxWidth: 600) }
                    EaseOfferCard(engine: engine).frame(maxWidth: 560)
                    player.frame(maxWidth: 560)
                }
                .frame(maxWidth: .infinity)
                Group {
                    if engine.isRace, level != .simple { RivalRows(engine: engine, most: level == .everything ? 20 : 5) } else { Color.clear }
                }
                .frame(width: size.side)
            }
            .frame(minHeight: 0, maxHeight: .infinity)
            if !LaunchFlags.noControls { controls(size) }
        }
        .padding(.horizontal, size.margin)
        .padding(.vertical, size.kind == .side ? 6 : 12)
    }

    /// Along the bottom: pause at one end, the camera and the levels at the other, and Easier and Harder (or the gears)
    /// either side of the road's profile (the workout, in a workout), the ERG switch beside Easier and a power-up beside
    /// Harder. On an iPad upright the profile has a row of its own over them.
    private func controls(_ size: DashSize) -> some View {
        let small: CGFloat = size.kind == .side ? 46 : 54
        let height: CGFloat = (size.kind == .side ? 46 : 80) + (engine.workout != nil ? 10 : 0)
        return VStack(spacing: 10) {
            if size.kind == .tall, level != .simple { RideStrip(engine: engine).frame(height: height).hudPanel("profile").hudSpot("profile") }
            HStack(alignment: .center, spacing: size.kind == .side ? 7 : 12) {
                PauseButton(engine: engine, action: engine.togglePause, size: small).hudSpot("pause")
                IntensitySide(engine: engine, harder: false, size: size.button).hudSpot("easier")
                ErgBadge(engine: engine, overWorld: true).layoutPriority(1).hudSpot("badge")
                if size.kind != .tall, level != .simple {
                    RideStrip(engine: engine).frame(height: height).frame(maxWidth: .infinity).hudPanel("profile").hudSpot("profile")
                } else {
                    Spacer(minLength: 0)
                }
                if engine.activePowerUp != nil || engine.heldPowerUp != nil { PowerUpButton(engine: engine, size: 48).hudSpot("powerUp") }
                IntensitySide(engine: engine, harder: true, size: size.button).hudSpot("harder")
                if ready { CameraButton(mode: camera, size: small, action: nextCamera).hudSpot("camera") }
                HUDLevelButton(level: $level, size: small).hudSpot("level")
            }
        }
        .animation(.snappy, value: engine.resistanceMode)
        .sensoryFeedback(.impact(weight: .medium), trigger: engine.bias)
    }

    // MARK: A phone held upright

    private func upright(_ size: DashSize) -> some View {
        let panel = Self.panelHeight(window.height, level)
        return VStack(spacing: 0) {
            VStack(spacing: 8) {
                strip(size, pause: PauseButton(engine: engine, action: engine.togglePause))
                    .padding(.horizontal, 10)
                // What's said to you, over your rider's head; the street's sign when nothing is.
                VStack(spacing: 6) {
                    if level != .simple, engine.message == nil, engine.toasts.isEmpty, engine.shout == nil { RideRoadSign(engine: engine) }
                    // One at a time, a notice before a rider's words: two would reach down over your rider.
                    ToastStack(engine: engine, compact: true, most: 1)
                    if engine.toasts.isEmpty { RideChat(engine: engine).frame(maxHeight: 96, alignment: .top) }
                    CoachShoutView(engine: engine, big: 30)
                }
                .padding(.horizontal, 12)
                Spacer(minLength: 0)
                PortraitFoot(engine: engine, level: level) {
                    if ready {
                        HStack(spacing: 10) {
                            CameraButton(mode: camera, action: nextCamera)
                            HUDLevelButton(level: $level)
                        }
                    }
                } cards: {
                    SegmentCard(engine: engine).padding(.horizontal, 12)
                    ForkPrompt(engine: engine).padding(.horizontal, 12)
                    EaseOfferCard(engine: engine).padding(.horizontal, 12)
                    player.padding(.horizontal, 12)
                }
            }
            .padding(.bottom, 6)
            .frame(height: max(window.height - panel, 0))
            SteadyFit(axis: .vertical, levels: PortraitNumbers.fits, same: [CGFloat(level.rank)]) { fit in
                PortraitNumbers(engine: engine, window: window, level: level, fit: fit)
            }
            .frame(height: panel, alignment: .top)
        }
        // Exactly the screen's width: a child too wide for it overflows on its own instead of widening every row.
        .frame(width: window.width)
    }

    /// The height of the numbers' panel under the world on a phone held upright: 44% of the screen, or up to half of a
    /// short phone's; less with the least data, a little more with everything.
    static func panelHeight(_ height: CGFloat, _ level: HUDLevel) -> CGFloat {
        switch level {
        case .simple: max(height * 0.3, min(236, height * 0.36))
        case .standard: max(height * 0.44, min(352, height * 0.5))
        case .everything: max(height * 0.48, min(392, height * 0.54))
        }
    }
}

// MARK: - Its parts

/// The street's sign under the ride's strip, or the coach's call in its place.
private struct RideCall: View {
    let engine: RideEngine
    let sign: Bool
    /// The choice at a fork goes here too, in place of the rest: lower down it would cover your rider.
    var fork = false
    var compact = false

    var body: some View {
        ZStack(alignment: .top) {
            if fork, ForkPrompt.shows(engine) {
                ForkPrompt(engine: engine, compact: compact).frame(maxWidth: 600)
            } else {
                if sign, engine.shout == nil { RideRoadSign(engine: engine) }
                CoachShoutView(engine: engine, big: compact ? 24 : 30)
            }
        }
        .hudPanel("call")
        .hudSpot("call")
    }
}

/// The sign for the street you're on. It reads the road as you ride along it, so the ride screen round it needn't.
private struct RideRoadSign: View {
    let engine: RideEngine

    var body: some View { RoadSign(name: engine.roadName, design: engine.course.request.design, mars: engine.onMars) }
}

/// A rider's words, at the biggest size that fits.
private struct RideChat: View {
    let engine: RideEngine

    var body: some View {
        ZStack {
            if let m = engine.message {
                FittedChatBubble(message: m) { withAnimation(.snappy) { engine.dismissMessage() } }
                    .id(m.id)
                    .transition(.calm(.move(edge: .top).combined(with: .opacity)))
            }
        }
        .animation(.spring(duration: 0.45), value: engine.message?.id)
    }
}

/// Under your panel, clear of your rider and the road ahead: a KOM's timer, a rider's words and the ride's notices, then a
/// workout's steps and the averages and totals, as many of them as there's room for. While they need the room, the steps
/// and the totals step aside for what's said.
struct UnderYou: View {
    let engine: RideEngine
    let size: DashSize
    let level: HUDLevel

    private struct Fill { var steps: Int, extras: Bool, words: CGFloat }

    /// What's under the panel at each fit, the most first.
    private var fills: [Fill] {
        let workout = level != .simple && WorkoutSteps.shows(engine), all = level == .everything
        let most = size.kind == .side ? 4 : 6
        return switch (workout, all) {
        // A phone on its side has room for the figures or the steps, not both: what's next has the coming one.
        case (true, true) where size.kind == .side: [Fill(steps: 2, extras: true, words: 13), Fill(steps: 0, extras: true, words: 13), Fill(steps: 0, extras: false, words: 13), Fill(steps: 0, extras: false, words: 11)]
        case (true, true): [Fill(steps: most, extras: true, words: 13), Fill(steps: 2, extras: true, words: 13), Fill(steps: 3, extras: false, words: 13), Fill(steps: 0, extras: false, words: 11)]
        case (true, false): [Fill(steps: most, extras: false, words: 13), Fill(steps: 3, extras: false, words: 13), Fill(steps: 1, extras: false, words: 13), Fill(steps: 0, extras: false, words: 11)]
        case (false, true): [Fill(steps: 0, extras: true, words: 13), Fill(steps: 0, extras: false, words: 13), Fill(steps: 0, extras: false, words: 11)]
        case (false, false): [Fill(steps: 0, extras: false, words: 13), Fill(steps: 0, extras: false, words: 11)]
        }
    }

    var body: some View {
        let fills = fills
        SteadyFit(axis: .vertical, levels: fills.count, same: [CGFloat(level.rank), WorkoutSteps.shows(engine) ? 1 : 0]) { fit in
            column(fills[min(fit, fills.count - 1)])
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func column(_ fill: Fill) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            SegmentCard(engine: engine, compact: true).hudPanel("segment")
            // Nothing in the column but what's there: an empty place would push down what's under it.
            if let m = engine.message {
                ChatBubble(message: m, size: fill.words) { withAnimation(.snappy) { engine.dismissMessage() } }
                    .hudPanel("message")
                    .hudSpot("message")
                    .id(m.id)
                    .transition(.calm(.opacity))
            }
            if !engine.toasts.isEmpty { ToastStack(engine: engine, compact: true, most: size.kind == .side ? 1 : 3).transition(.opacity) }
            if fill.steps > 0 { WorkoutSteps(engine: engine, rows: fill.steps, compact: size.kind == .side) }
            if fill.extras { ExtraFigures(items: { [engine] in ExtraFigures.of(engine) }, size: size) }
        }
        .animation(.easeOut(duration: 0.25), value: engine.message?.id)
        .animation(.easeOut(duration: 0.25), value: engine.toasts.isEmpty)
    }
}

/// The next way of watching the ride.
struct CameraButton: View {
    let mode: CameraMode
    var size: CGFloat = 46
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: mode.symbol).font(.system(size: size * 0.37, weight: .bold))
                .frame(width: size, height: size)
                .background(Circle().fill(Theme.glass))
                .overlay(Circle().strokeBorder(Color.white.opacity(0.25)))
                .contentShape(Circle())
        }
        .buttonStyle(PressScale())
        .foregroundStyle(.white)
        .accessibilityLabel("Camera: \(mode.title)")
        .accessibilityIdentifier("cameraMode")
    }
}

/// Your numbers, the road and the controls under the world on a phone held upright, at one of a few sizes (`fit`, 0 the
/// biggest): the ride screen takes the biggest its panel has the height for, so nothing in it is squeezed.
struct PortraitNumbers: View {
    let engine: RideEngine
    let window: CGSize
    var level = HUDLevel.standard
    var fit = 0

    static let fits = 4

    var body: some View {
        let size = DashSize(window).scaled([1, 0.9, 0.8, 0.7][fit])
        let workout = WorkoutSteps.shows(engine)
        VStack(spacing: fit == 0 ? 10 : 6) {
            HStack(spacing: 8) {
                YouPanel(read: { [engine] in RideNumbers(engine) }, size: size, level: level, sensors: SensorIcons(engine))
                RoadPanel(source: RoadSource(engine), size: size, level: level)
            }
            .frame(maxHeight: level == .simple ? 150 : 260)
            if level == .everything { ExtraFigures(items: { [engine] in ExtraFigures.of(engine) }, size: size, wide: true) }
            if level != .simple, workout { WorkoutSteps(engine: engine, rows: [3, 2, 2, 1][fit], compact: fit > 0) }
            PortraitControls(engine: engine, button: [70, 62, 56, 50][fit], side: fit == 0 ? 56 : 50)
        }
        .padding(.horizontal, 12)
        .padding(.top, 4)
        .padding(.bottom, 8)
    }
}

/// What stands along the bottom of the world on a phone held upright: the buttons at the trailing side, over whatever
/// cards are up, then those cards, the rivals either side of you and the course strip.
struct PortraitFoot<Buttons: View, Cards: View>: View {
    let engine: RideEngine
    let level: HUDLevel
    @ViewBuilder let buttons: Buttons
    @ViewBuilder let cards: Cards

    var body: some View {
        VStack(spacing: 8) {
            // They take no height, so a small phone's cards are never pushed down for them.
            buttons.hudSpot("hide")
                .padding(.trailing, 10)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .frame(height: 0, alignment: .bottom)
            cards
            if level != .simple {
                if engine.isRace { RivalRows(engine: engine, most: 3, across: true).padding(.horizontal, 12) }
                RideStrip(engine: engine).frame(height: engine.workout != nil ? 54 : 44).padding(.horizontal, 12).hudSpot("strip")
            }
        }
    }
}
