import SwiftUI
import UIKit
import BikarCore
import BikarEngine
import BikarApp

public struct RideView: View {
    @Environment(AppModel.self) private var app
    let engine: RideEngine
    @State private var confirmEnd = false
    /// The ride's long enough to save (over a minute), as END RIDE was pressed: the clock isn't read here every tick.
    @State private var worthSaving = false
    @State private var finishBanner = false
    @State private var world: WorldModel?
    @State private var status = SceneStatus()
    /// The one world for this ride, kept when the layout changes (turning the device round).
    @State private var sceneHost = SceneHost()
    /// How much data stands over the world (`HUDLevel`).
    @AppStorage(HUDLevel.key) private var level = HUDLevel.first

    public init(engine: RideEngine) {
        self.engine = engine
    }

    public var body: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack {
                Theme.bg.ignoresSafeArea()
                if LaunchFlags.clean {
                    // The picture alone, for screenshots (`-bikar-clean`).
                    scene3D.ignoresSafeArea()
                } else {
                    let upright = DashSize(size).kind == .phone
                    VStack(spacing: 0) {
                        scene3D
                            .overlay(alignment: .bottom) {
                                if upright { LinearGradient(colors: [.clear, Theme.bg], startPoint: .top, endPoint: .bottom).frame(height: 70) }
                            }
                            .ignoresSafeArea(edges: upright ? .top : .all)
                        if upright { Color.clear.frame(height: RideDash<EmptyView>.panelHeight(size.height, level)) }
                    }
                    RideDash(engine: engine, window: size, level: $level, ready: status.ready, camera: status.cameraMode, nextCamera: nextCamera) {
                        if usesSpotify { SpotifyMiniPlayer(collapsible: true) }
                    }
                    .environment(\.hudPanels) { [status] in status.cover($0, $1) }
                }
                WorkoutCountdown(engine: engine)
                if finishBanner { finishFlash.transition(.calm(.scale.combined(with: .opacity))) }
                // Only the pause button brings up the pause screen. Stopping pedalling just stops the rider, a foot
                // on the road, until you pedal again.
                if engine.phase != .finished && engine.isPaused {
                    RidePaused(engine: engine) {
                        worthSaving = engine.elapsed > 60
                        confirmEnd = true
                    }
                }
                if engine.phase == .finished { doneOverlay }
            }
            .environment(\.hudWindow, size)
        }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            TextSize.shared.riding(true)
            engine.keepClose(GraphicsProfile.current(engine.settings).closeRiders)
            if usesSpotify { app.spotify.startPolling() }
            if LaunchFlags.forkAlt { for f in engine.course.forks { engine.choose(f, alternative: true) } }
        }
        .task { world = await app.riddenWorld(for: engine.baseCourse, scenery: app.setup.scenery) }
        // The ride starts as its world shows (`RideEngine.worldReady`): no clock, bots or workout behind the loading screen.
        .onChange(of: status.ready, initial: true) { _, ready in
            if ready {
                engine.worldReady()
                if let file = LaunchFlags.survey { MapSurvey.run(file, engine: engine) }
            }
        }
        .onDisappear {
            sceneHost.stop()
            UIApplication.shared.isIdleTimerDisabled = false
            TextSize.shared.riding(false)
            if usesSpotify { app.spotify.stopPolling() }
        }
        .onChange(of: engine.toasts.last?.id) { if let t = engine.toasts.last { announce(t.title, t.detail) } }
        .onChange(of: engine.phase) { _, phase in
            guard phase == .finished, LaunchFlags.autoResults else { return }
            Task {
                try? await Task.sleep(for: .seconds(2))
                app.closeRide(save: true)
            }
        }
        .onChange(of: engine.userFinishTime) { _, t in
            guard t != nil else { return }
            withAnimation(.spring) { finishBanner = true }
            Task {
                try? await Task.sleep(for: .seconds(5))
                withAnimation { finishBanner = false }
            }
        }
        .modifier(EndRideDialog(isPresented: $confirmEnd, demo: isDemo, worthSaving: worthSaving) { app.closeRide(save: $0) })
    }

    /// A ride on the demo bike: never saved, so never asked about.
    private var isDemo: Bool { engine.demoRide || app.settings.demoBike }

    private var usesSpotify: Bool { engine.settings.music == .spotify && app.spotify.isConnected }

    /// The 3D world, with a loading screen while it builds.
    private var scene3D: some View {
        ZStack {
            if let world {
                RideSceneView(feed: engine, world: world, status: status, shots: app.shots, host: sceneHost)
                    .overlay {
                        // Reserve the CRT treatment for pixel art. The multiply
                        // layer bands clear skies and adds a full-screen blend.
                        if world.course.request.design.theme?.pixelArt == true {
                            Scanlines(opacity: 0.012)
                        }
                    }
            }
            if !status.ready {
                WorldLoading(stage: world == nil ? tr("Mapping the course", comment: "Ride screen, while the world is built: the first stage. Short.") : status.stage, plan: world?.plan)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("worldLoading")
            }
        }
        .animation(.easeOut(duration: 0.6), value: status.ready)
    }

    /// The next way of watching the ride.
    private func nextCamera() {
        status.nextCamera()
        engine.toast(tr("CAMERA · \(status.cameraMode.title.inCapitals)", comment: "Ride screen notice: the camera view you switched to (CAMERA · CHASE). Short."),
                     tr("Drag to look round · pinch to zoom · double-tap to reset"),
                     symbol: status.cameraMode.symbol, color: 0x22E4FF, kind: .camera)
    }

    // MARK: Overlays

    private var finishFlash: some View {
        let out = engine.eliminated["you"] != nil
        let pts = engine.standings.first(where: \.isUser)?.points
        return VStack(spacing: 6) {
            Text(out ? "ELIMINATED" : "FINISH!").font(Theme.display(44)).foregroundStyle(Theme.sunset).shadow(color: Theme.magenta, radius: 14)
                .multilineTextAlignment(.center).minimumScaleFactor(0.5)
            Text(tr("\(Format.ordinal(engine.position).inCapitals) OF \(engine.fieldSize)", comment: "Finish banner: your place (1ST) out of how many riders. Short."))
                .font(Theme.mono(28, .black)).foregroundStyle(.white)
            if let pts {
                Text("\(pts) POINTS").font(Theme.mono(18, .bold)).foregroundStyle(Theme.yellow)
            } else if let t = engine.userFinishTime, !out {
                Text(Format.clock(t)).font(Theme.mono(18, .bold)).foregroundStyle(Theme.glassLabel)
            }
            Text(out ? "Last over the checkpoint" : "Cool-down: spin it out").font(Theme.body(14)).foregroundStyle(Theme.cyan)
        }
        .padding(28)
        .background(RoundedRectangle(cornerRadius: 24).fill(Color.black.opacity(0.75)))
        .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(Theme.neon, lineWidth: 2))
        .allowsHitTesting(false)
    }

    private var doneOverlay: some View {
        ZStack {
            Color.black.opacity(0.6).ignoresSafeArea()
            VStack(spacing: 14) {
                Text(engine.workout?.isTest == true ? "TEST COMPLETE" : (engine.workout != nil ? "WORKOUT COMPLETE" : (engine.eliminated["you"] != nil ? "ELIMINATED" : "RIDE COMPLETE"))).font(Theme.display(34)).foregroundStyle(Theme.sunset).shadow(color: Theme.magenta, radius: 12)
                    .multilineTextAlignment(.center).minimumScaleFactor(0.5)
                if let ftp = engine.ftpEstimate {
                    Text("THRESHOLD \(Int(ftp)) W").font(Theme.mono(28, .black)).foregroundStyle(.white)
                }
                if engine.userFinishTime != nil {
                    Text(tr("\(Format.ordinal(engine.position).inCapitals) OF \(engine.fieldSize)", comment: "Finish banner: your place (1ST) out of how many riders. Short."))
                        .font(Theme.mono(30, .black)).foregroundStyle(.white)
                }
                Button { app.closeRide(save: true) } label: {
                    Text("SEE RESULTS").font(Theme.mono(18, .heavy))
                        .padding(.horizontal, 30).padding(.vertical, 14)
                        .background(Capsule().fill(Theme.sunset)).foregroundStyle(.black)
                }
            }
        }
        .coversRide()
    }
}

extension View {
    /// A screen over the ride (paused, finished, the results): VoiceOver reads only it, not the figures behind it.
    func coversRide() -> some View { accessibilityElement(children: .contain).accessibilityAddTraits(.isModal) }
}

/// The pause screen. It reads the ride itself, so the ride screen round it needn't.
private struct RidePaused: View {
    let engine: RideEngine
    let end: () -> Void

    var body: some View {
        PauseScreen(time: engine.elapsed, distance: engine.ridden, averagePower: PauseScreen.average(engine.samples),
                    units: engine.settings.units, resume: engine.togglePause, end: end)
    }
}
