import SwiftUI
import UIKit
import BikarCore
import BikarEngine
import BikarApp

/// Street View: any point of the route from the saddle, in the ride's own world (the same roads, buildings,
/// signs, sky and time of day you'll ride through). Opened from the setup screen's map by tapping the rider button
/// and then the route, or dragging the rider onto it. Drag to look round, pinch to zoom, hold the arrows (or the
/// arrow keys) to roll along the road, or drag along the profile to jump.
struct StreetView: View {
    let world: WorldModel
    let close: () -> Void
    @State private var feed: StreetFeed
    @State private var status: SceneStatus
    /// -1 rolling back, 1 rolling on, 0 standing.
    @State private var rolling = 0
    /// The arrow under the finger. It lets go by itself when the system takes the touch away (a call, a swipe Home), which
    /// ends no gesture.
    @GestureState private var held = 0
    @Environment(\.scenePhase) private var scenePhase
    private let units: Units
    private let lap: MapLap
    /// The route's height every so often, for the profile you scrub along.
    private let heights: [Double]

    init(world: WorldModel, start: Double, settings: AppSettings, kit: Kit, close: @escaping () -> Void) {
        let world = world.ridden()
        self.world = world
        self.close = close
        let feed = StreetFeed(world: world, s: start, settings: settings, kit: kit)
        _feed = State(initialValue: feed)
        let status = SceneStatus()
        status.streetView = true
        _status = State(initialValue: status)
        units = settings.units
        lap = MapLap.of(world.course.request.design)
        let line = world.route.main
        heights = (0...160).map { Double(line.point(Double($0) / 160 * line.length).y) }
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            RideSceneView(feed: feed, world: world, status: status)
                .ignoresSafeArea()
            if !status.ready {
                WorldLoading(stage: status.stage, plan: world.plan).ignoresSafeArea().transition(.opacity)
            }
        }
        .overlay(alignment: .top) { topBar }
        .overlay(alignment: .bottom) { if status.ready { bottomBar.transition(.move(edge: .bottom).combined(with: .opacity)) } }
        .animation(.easeOut(duration: 0.5), value: status.ready)
        .task(id: rolling) { await roll() }
        .onChange(of: held) { _, dir in rolling = dir }
        .onChange(of: scenePhase) { _, phase in if phase != .active { rolling = 0 } }
        .background {
            // The arrow keys move you along the road; Esc closes (on the close button).
            Group {
                Button { feed.move(by: 20) } label: { Text(verbatim: "On") }.keyboardShortcut(.upArrow, modifiers: [])
                Button { feed.move(by: -20) } label: { Text(verbatim: "Back") }.keyboardShortcut(.downArrow, modifiers: [])
            }
            .opacity(0)
            .accessibilityHidden(true)
        }
    }

    // MARK: Where you are

    private var lapS: Double { feed.lapPosition }

    private var place: String {
        lap.roadName(at: lapS) ?? lap.design.name
    }

    private var grade: Double {
        lap.course.segment(at: min(lapS, max(lap.course.totalLength - 0.1, 0))).grade
    }

    private var topBar: some View {
        HStack(alignment: .top, spacing: 10) {
            Button(action: close) {
                Image(systemName: "xmark").font(.system(size: 15, weight: .black))
                    .frame(width: 42, height: 42)
                    .background(Circle().fill(Color.black.opacity(0.6)))
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.25)))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white)
            .keyboardShortcut(.cancelAction)
            .accessibilityLabel("Close Street View")
            .accessibilityIdentifier("streetClose")
            VStack(alignment: .leading, spacing: 2) {
                Label("STREET VIEW", systemImage: "figure.outdoor.cycle").font(Theme.mono(10, .heavy)).labelTracking(1.5)
                    .foregroundStyle(Theme.yellow)
                Text(place.uppercased()).font(Theme.mono(17, .black)).foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .contentTransition(.opacity)
                    .animation(.easeOut(duration: 0.3), value: place)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.black.opacity(0.6)))
            .accessibilityElement(children: .combine)
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(verbatim: (grade >= 0 ? "+" : "") + Format.number(grade, decimals: 1) + "%").font(Theme.mono(17, .black)).monospacedDigit()
                    .foregroundStyle(grade > 3 ? Theme.orange : grade < -3 ? Theme.cyan : .white)
                Text(verbatim: "\(Format.distance(lapS, units)) / \(Format.distance(lap.length, units)) \(Format.distanceUnit(units).inCapitals)")
                    .font(Theme.mono(10, .heavy)).monospacedDigit().foregroundStyle(Theme.dim)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.black.opacity(0.6)))
            .accessibilityElement(children: .combine)
            .accessibilityLabel(tr("Gradient \(Format.number(grade, decimals: 1)) percent, \(Format.distance(lapS, units)) of \(Format.distance(lap.length, units))",
                                    comment: "Street View, VoiceOver: placeholder 1 is the road's gradient, 2 how far round the lap you are, 3 the lap's length."))
        }
        .padding(.horizontal, 14)
        .padding(.top, 8)
    }

    // MARK: Moving along

    private var bottomBar: some View {
        VStack(spacing: 10) {
            HStack(spacing: 18) {
                rollButton(-1, symbol: "chevron.down", label: tr("Roll back along the route", comment: "Street View, VoiceOver: the button that moves you back along the road."))
                rollButton(1, symbol: "chevron.up", label: tr("Roll on along the route", comment: "Street View, VoiceOver: the button that moves you on along the road."))
            }
            ProfileScrubber(heights: heights, at: lapS / max(world.route.main.length, 1)) { u in
                feed.jump(to: u * world.route.main.length)
            }
            .frame(height: 56)
            .frame(maxWidth: 720)
            Text(MacApp.isMac ? "DRAG TO LOOK ROUND · HOLD AN ARROW OR ↑ ↓ TO ROLL · DRAG THE PROFILE TO JUMP · DOUBLE-CLICK TO LOOK AHEAD"
                 : "DRAG TO LOOK ROUND · PINCH TO ZOOM · HOLD AN ARROW TO ROLL · DRAG THE PROFILE TO JUMP · DOUBLE-TAP TO LOOK AHEAD")
                .font(Theme.mono(8, .bold)).foregroundStyle(Theme.dim)
                .lineLimit(2).multilineTextAlignment(.center).minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 16)
        .padding(.top, 18)
        .padding(.bottom, 10)
        .frame(maxWidth: .infinity)
        .background(LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
    }

    /// An arrow you hold to roll along the road (it steps on a tap), like Street View's arrows on the tarmac.
    private func rollButton(_ dir: Int, symbol: String, label: String) -> some View {
        Image(systemName: symbol).font(.system(size: 22, weight: .black))
            .frame(width: 58, height: 46)
            .foregroundStyle(rolling == dir ? .black : .white)
            .background(Capsule().fill(rolling == dir ? AnyShapeStyle(Theme.yellow) : AnyShapeStyle(Color.black.opacity(0.6))))
            .overlay(Capsule().strokeBorder(Theme.yellow.opacity(0.6)))
            .contentShape(Capsule())
            .gesture(DragGesture(minimumDistance: 0)
                .updating($held) { _, state, _ in state = dir })
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { feed.move(by: Double(dir) * 50) }
            .accessibilityIdentifier(dir > 0 ? "streetOn" : "streetBack")
    }

    /// While an arrow's held: a step at once, then rolling, faster the longer you hold (up to a sprint).
    private func roll() async {
        guard rolling != 0 else { return }
        let dir = Double(rolling)
        feed.move(by: dir * 5)
        try? await Task.sleep(for: .milliseconds(250))
        var speed = 6.0
        var last = Date()
        while !Task.isCancelled, rolling != 0 {
            let now = Date()
            let dt = min(now.timeIntervalSince(last), 0.1)
            last = now
            speed = min(speed + dt * 7, 22)
            feed.move(by: dir * speed * dt)
            try? await Task.sleep(for: .milliseconds(16))
        }
    }
}

/// The route's profile, with where you're standing; drag along it to go anywhere.
private struct ProfileScrubber: View {
    let heights: [Double]
    let at: Double
    let jump: (Double) -> Void

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let lo = heights.min() ?? 0, hi = max(heights.max() ?? 1, lo + 1)
            let x = CGFloat(min(max(at, 0), 1)) * w
            ZStack(alignment: .topLeading) {
                Canvas { ctx, size in
                    var area = Path()
                    area.move(to: CGPoint(x: 0, y: size.height))
                    for (i, v) in heights.enumerated() {
                        let px = CGFloat(i) / CGFloat(max(heights.count - 1, 1)) * size.width
                        let py = size.height - 4 - CGFloat((v - lo) / (hi - lo)) * (size.height - 12)
                        area.addLine(to: CGPoint(x: px, y: py))
                    }
                    area.addLine(to: CGPoint(x: size.width, y: size.height))
                    area.closeSubpath()
                    ctx.fill(area, with: .linearGradient(Gradient(colors: [Theme.magenta.opacity(0.75), Theme.violet.opacity(0.25)]),
                                                         startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
                    // Ridden so far this lap: brighter.
                    var done = Path()
                    done.addRect(CGRect(x: 0, y: 0, width: x, height: size.height))
                    ctx.clip(to: done)
                    ctx.fill(area, with: .color(Theme.cyan.opacity(0.35)))
                }
                Rectangle().fill(Theme.yellow).frame(width: 2, height: h).offset(x: x - 1)
                Image(systemName: "figure.outdoor.cycle").font(.system(size: 14, weight: .black)).foregroundStyle(.black)
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(Theme.yellow))
                    .offset(x: min(max(x - 13, 0), w - 26), y: 3)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                jump(Double(min(max(v.location.x / max(w, 1), 0), 0.9999)))
            })
        }
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.45)))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .keepsLeftToRight()
        .accessibilityElement()
        .accessibilityLabel("Where on the route")
        .accessibilityValue("\(Int((at * 100).rounded())) percent of the lap")
        .accessibilityAdjustableAction { d in
            jump(min(max(at + (d == .increment ? 0.02 : -0.02), 0), 0.9999))
        }
    }
}

/// Feeds the ride's 3D scene a rider standing on the route: no bunch, no clock, the time of day as chosen.
@MainActor @Observable
final class StreetFeed: SceneFeed {
    @ObservationIgnored let settings: AppSettings
    @ObservationIgnored let kit: Kit
    @ObservationIgnored var crowdLevel = 0.0
    @ObservationIgnored private let course: Course
    @ObservationIgnored private let length: Double
    /// A circuit carries on round; a point-to-point road stops at its ends.
    @ObservationIgnored private let loops: Bool
    /// Metres along the main road. On a circuit it runs on past the line (the world wraps it), so rolling over the
    /// line doesn't jump.
    private(set) var s: Double

    init(world: WorldModel, s: Double, settings: AppSettings, kit: Kit) {
        self.settings = settings
        self.kit = kit
        course = world.course
        length = max(world.route.main.length, 1)
        loops = world.route.wraps || world.route.isLoop
        self.s = s
    }

    /// Where you are on the lap, 0 up to its length.
    var lapPosition: Double {
        guard loops else { return s }
        let v = s.truncatingRemainder(dividingBy: length)
        return v < 0 ? v + length : v
    }

    func move(by metres: Double) {
        s = loops ? s + metres : min(max(s + metres, 0), length)
    }

    /// The road as it's dressed with no one riding it (`RouteDressing.Race.preview`): the arches of the solo race being
    /// set up, or a free ride's line.
    var sceneRace: RouteDressing.Race? { RouteDressing.Race.preview(course) }

    func jump(to metres: Double) {
        s = min(max(metres, 0), length)
    }

    var sceneRiders: [SceneRiderSpec] { [] }

    func sceneFrames() -> SceneFrames {
        SceneFrames(course: course,
                    you: RiderFrame(distance: lapPosition, speed: 0, cadence: 0, drafting: false, wrongWay: nil, line: -1, s: s),
                    others: [], tickUptime: ProcessInfo.processInfo.systemUptime, running: false)
    }

    func sceneJersey(_ slot: Int) -> JerseyPattern? { nil }
    func sceneSlotUpdates() -> [SceneSlotUpdate] { [] }
    var dayClock: DayClock? { nil }
}

/// Presents Street View over whatever's on screen, full screen (scaled for the Mac like the rest of the app), and
/// tells the map underneath when it's gone.
@MainActor
final class StreetViewController: UIHostingController<AnyView> {
    var onClose: (() -> Void)?

    init(world: WorldModel, start: Double, settings: AppSettings, kit: Kit) {
        let box = CloseBox()
        super.init(rootView: AnyView(StreetView(world: world, start: start, settings: settings, kit: kit) { box.close() }.macScaled()))
        box.controller = self
        modalPresentationStyle = .fullScreen
        modalTransitionStyle = .crossDissolve
        view.backgroundColor = .black
    }

    @MainActor required dynamic init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isBeingDismissed || presentingViewController == nil {
            onClose?()
            onClose = nil
        }
    }

    @MainActor private final class CloseBox {
        weak var controller: UIViewController?
        func close() { controller?.dismiss(animated: true) }
    }
}
