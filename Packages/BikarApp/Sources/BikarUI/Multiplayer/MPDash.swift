import SwiftUI
import BikarCore
import BikarEngine
import BikarApp

/// Everything over the world riding with others: the dashboard of a ride of your own (`RideDash`), with a race's standings
/// and your reserve under your panel, the riders near you under the road's, and the moves that make it a race (lanes,
/// sitting in, the sprint, the tuck) with the resistance along the bottom.
struct MPDash: View {
    let session: MultiplayerSession
    let window: CGSize
    @Binding var level: HUDLevel
    let pause: () -> Void
    var camera = CameraMode.chase
    var nextCamera: () -> Void = {}
    let onPick: (MultiplayerSession.Rider) -> Void

    var body: some View {
        let size = DashSize(window)
        Group {
            if size.kind == .phone { upright(size) } else { over(size) }
        }
        .animation(.snappy, value: level)
    }

    private var numbers: @MainActor () -> RideNumbers { { [session] in RideNumbers(session) } }
    private func you(_ size: DashSize) -> some View { YouPanel(read: numbers, size: size, level: level, sensors: SensorIcons(session)) }
    private func road(_ size: DashSize) -> some View { RoadPanel(source: RoadSource(session), size: size, level: level) }
    private func strip(_ size: DashSize, pause: PauseButton? = nil) -> some View {
        RideSummaryStrip(read: numbers, size: size, level: level, pause: pause)
    }
    private func buttons(_ size: CGFloat) -> some View {
        HStack(spacing: 8) {
            CameraButton(mode: camera, size: size, action: nextCamera).hudSpot("camera")
            HUDLevelButton(level: $level, size: size).hudSpot("level")
        }
    }

    private func over(_ size: DashSize) -> some View {
        let small: CGFloat = size.kind == .side ? 46 : 54
        // The smallest phone on its side has no room for them in the row along the bottom: they're over its ends.
        let corners = size.kind == .side && window.width < 700
        return VStack(spacing: size.gap) {
            if size.kind == .tall { strip(size) }
            HStack(alignment: .top, spacing: 8) {
                you(size).frame(width: size.side)
                // Laid over the gap, not in the row: what comes and goes here never makes the panels taller.
                Color.clear.overlay(alignment: .top) { VStack(spacing: size.gap) {
                    if size.kind != .tall { strip(size) }
                    // The choice at a fork takes the sign's place: lower down it would cover your rider.
                    Group {
                        if size.kind != .tall, session.upcomingFork != nil {
                            MPForkPrompt(session: session).frame(maxWidth: 560)
                        } else if level != .simple {
                            MPRoadSign(session: session)
                        }
                    }
                    .hudPanel("call").hudSpot("call")
                }
                .fixedSize(horizontal: false, vertical: true) }
                road(size).frame(width: size.side)
            }
            .fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 6) {
                    if !session.toasts.isEmpty { MPToasts(session: session, most: size.kind == .side ? 1 : 3) }
                    if level != .simple {
                        if session.toasts.isEmpty || size.kind != .side { MPGauges(session: session) }
                        if session.isRace, !session.standings.isEmpty {
                            GeometryReader { geo in MPStandings(session: session, most: MPStandings.fits(geo.size.height, session)) }
                                .frame(minHeight: 0)
                        }
                    }
                    if level == .everything, size.kind != .side { ExtraFigures(items: { [session] in ExtraFigures.of(session) }, size: size) }
                    Spacer(minLength: 0)
                    if corners { PauseButton(session: session, action: pause, size: small).hudSpot("pause") }
                }
                .frame(width: size.side, alignment: .leading)
                VStack {
                    Spacer(minLength: 0)
                    if size.kind == .tall { MPForkPrompt(session: session).frame(maxWidth: 560) }
                }
                .frame(maxWidth: .infinity)
                VStack(alignment: .trailing, spacing: 6) {
                    if level == .simple {
                        Spacer(minLength: 0)
                    } else {
                        GeometryReader { geo in MPNearby(session: session, most: min(MPNearby.fits(geo.size.height), level == .everything ? 12 : 7), onPick: onPick) }
                            .frame(minHeight: 0)
                    }
                    if corners { buttons(small) }
                }
                .frame(width: size.side, alignment: .trailing)
            }
            .frame(minHeight: 0, maxHeight: .infinity)
            HStack(spacing: size.kind == .side ? 8 : 12) {
                if !corners { PauseButton(session: session, action: pause, size: small).hudSpot("pause") }
                MPControls(session: session).frame(maxWidth: corners ? .infinity : 760).hudPanel("controls").hudSpot("controls")
                    .frame(maxWidth: .infinity)
                if !corners { buttons(small) }
            }
        }
        .padding(.horizontal, size.margin)
        .padding(.vertical, size.kind == .side ? 6 : 12)
    }

    private func upright(_ size: DashSize) -> some View {
        let panel = Self.panelHeight(window.height, level)
        return VStack(spacing: 0) {
            VStack(spacing: 8) {
                strip(size, pause: PauseButton(session: session, action: pause)).padding(.horizontal, 10)
                if level != .simple { MPRoadSign(session: session) }
                MPToasts(session: session, most: 2).padding(.horizontal, 12)
                HStack(alignment: .top, spacing: 8) {
                    if level != .simple {
                        GeometryReader { geo in
                            if session.isRace, !session.standings.isEmpty { MPStandings(session: session, most: MPStandings.fits(geo.size.height, session)) }
                        }
                        GeometryReader { geo in MPNearby(session: session, most: min(MPNearby.fits(geo.size.height), 5), onPick: onPick) }
                    }
                }
                .frame(minHeight: 0, maxHeight: .infinity)
                .padding(.horizontal, 12)
                MPForkPrompt(session: session).padding(.horizontal, 12)
                buttons(46).frame(maxWidth: .infinity, alignment: .trailing).padding(.horizontal, 10)
            }
            .padding(.bottom, 6)
            .frame(height: max(window.height - panel, 0))
            SteadyFit(axis: .vertical, levels: 4, same: [CGFloat(level.rank)]) { fit in
                let size = size.scaled([1, 0.9, 0.8, 0.7][fit])
                VStack(spacing: fit == 0 ? 10 : 6) {
                    HStack(spacing: 8) { you(size); road(size) }.frame(maxHeight: level == .simple ? 150 : 260)
                    if level == .everything { ExtraFigures(items: { [session] in ExtraFigures.of(session) }, size: size, wide: true) }
                    if level != .simple { MPGauges(session: session, wide: true) }
                    MPControls(session: session, rows: 2)
                }
                .padding(.horizontal, 12)
                .padding(.top, 4)
                .padding(.bottom, 8)
            }
            .frame(height: panel, alignment: .top)
        }
        .frame(width: window.width)
    }

    /// The height of what's under the world on a phone held upright: a little more than on a ride of your own, for the
    /// second row of controls.
    static func panelHeight(_ height: CGFloat, _ level: HUDLevel) -> CGFloat {
        switch level {
        case .simple: max(height * 0.34, min(280, height * 0.42))
        case .standard: max(height * 0.46, min(372, height * 0.54))
        case .everything: max(height * 0.5, min(410, height * 0.58))
        }
    }
}

/// The sign for the street you're on. It reads the road as you ride along it, so the ride screen round it needn't.
private struct MPRoadSign: View {
    let session: MultiplayerSession

    var body: some View { RoadSign(name: session.roadName, design: session.design) }
}

/// Your reserve for hard efforts, what the slipstream saves you, and the wind from the side.
struct MPGauges: View {
    let session: MultiplayerSession
    /// Side by side, across a phone held upright.
    var wide = false

    var body: some View {
        let s = session
        let layout = wide ? AnyLayout(HStackLayout(spacing: 12)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
        layout {
            gauge(tr("MATCHES", comment: "Ride screen: the gauge of your reserve for hard efforts. Very short, in capitals."), s.matches, s.matches < 0.25 ? Theme.orange : .white)
            if s.event.mode.drafting { gauge(tr("DRAFT", comment: "Ride screen: the gauge of how much the slipstream saves you. Very short, in capitals."), min(s.draftSaving / 0.32, 1), .white) }
            if abs(s.crosswind) > 2 {
                Label(tr("Crosswind \((s.crosswind > 0 ? "→" : "←") as String) \(Format.number(abs(s.crosswind), decimals: 0)) m/s", comment: "Ride screen: the wind from the side. %1$@ is an arrow, %2$@ the wind's speed in metres a second. Short."), systemImage: "wind")
                    .font(Theme.mono(9, .bold)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .dash(.none, name: "gauges")
    }

    private func gauge(_ label: String, _ v: Double, _ color: Color) -> some View {
        HStack(spacing: 6) {
            Text(label).font(Theme.mono(10, .bold)).foregroundStyle(Theme.glassLabel).lineLimit(1).minimumScaleFactor(0.7).frame(width: 58 * Theme.textScale, alignment: .leading)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.16))
                    Capsule().fill(color).frame(width: max(4, g.size.width * v.clamped(0, 1)))
                }
            }
            .frame(height: 6)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue("\(Int((v.clamped(0, 1) * 100).rounded()))%")
    }
}
