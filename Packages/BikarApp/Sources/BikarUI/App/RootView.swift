import SwiftUI
import UIKit
import BikarCore
import BikarApp

/// The window's content: the startup screen first (StartupView), then the app (`RootView`) once its model is made,
/// built under the startup screen until that fades (`Startup`).
public struct LaunchView: View {
    @Binding var app: AppModel?
    private let startup = Startup.shared

    public init(app: Binding<AppModel?>) {
        _app = app
    }

    public var body: some View {
        ZStack {
            if let app, startup.homeBuilt {
                RootView().environment(app)
            }
            if startup.covering {
                StartupView(fading: startup.fading)
                    .zIndex(1)
            }
        }
        // The launch screen's colour under everything, so the window is never any other colour.
        .background(Theme.bg.ignoresSafeArea())
        .task {
            // The Mac window's limits from the start (RootView sets them too, for a launch without the startup screen).
            if startup.covering { MacApp.configureWindows() }
            MemoryGauge.logIfAsked()
            await startup.run {
                if app == nil {
                    let model = AppModel()
                    LaunchClock.mark("AppModel made")
                    app = model
                }
                // Today's course for the home screen's map, started now in the background while the home screen is laid
                // out (the map's own task picks up the same job).
                if let app { Task { _ = await app.world(for: app.course, scenery: app.setup.scenery) } }
            }
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    /// What kind of ride today: asked once each launch (`RideChooser`).
    @State private var choosing = RideChooser.showsOnLaunch

    var body: some View {
        @Bindable var app = app
        HomeView()
            .overlay {
                // A ride waiting to be resumed comes first: the home screen asks about that.
                if choosing && app.interrupted.isEmpty {
                    RideChooser { mode in
                        withAnimation(.snappy) {
                            app.playMode = mode
                            choosing = false
                        }
                    }
                    .transition(.opacity)
                }
            }
            .onChange(of: choosing && app.interrupted.isEmpty, initial: true) { _, on in OpenPages.shared.choosing = on }
            .debugWindow()
            // On the Mac the interface scales up with the window; the covers and sheets are presented
            // separately, so each is scaled too (`MacScale`).
            .macScaled()
            // The covers are handed the app model explicitly: on the Mac (Mac Catalyst) a full-screen
            // cover doesn't inherit it from here, and the ride screens would stop with "No Observable
            // object of type AppModel found".
            .fullScreenCover(item: $app.ride) { engine in
                RideView(engine: engine).debugWindow().environment(app).macScaled().riderLanguage()
            }
            .fullScreenCover(item: $app.mpRide) { session in
                MultiplayerRideView(session: session).debugWindow().environment(app).macScaled().riderLanguage()
            }
            .onChange(of: scenePhase) { _, phase in
                // The network only runs in the foreground (App Store guideline 2.5.4). On a Mac, hiding or
                // minimising the window shouldn't take you off the road for everyone else, so it keeps running.
                #if !targetEnvironment(macCatalyst)
                if phase == .background { app.net.stop() }
                #endif
                // Closing the app from the app switcher passes through inactive and background: keep the ride so far.
                if phase != .active { app.checkpoint() }
                if phase == .active && app.playMode == .together { app.goOnline() }
                if phase == .active { app.retryUploads() }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.willTerminateNotification)) { _ in
                // Quitting (Cmd-Q on the Mac) needn't pass through the background: checkpoint, and wait for the write.
                app.checkpoint()
                app.checkpoints.flush()
            }
            .fullScreenCover(item: $app.privateRace) { request in
                NavigationStack { PrivateRacePage(incoming: request.code, link: request.link, initialMap: request.mapID) }
                    .environment(app)
                    .macScaled()
                    .riderLanguage()
                    .presentationBackground(Theme.bg)
            }
            .onOpenURL { OpenPages.shared.open($0, app: app) }
            .fullScreenCover(item: $app.summary) { record in
                NavigationStack { RideSummaryView(record: record, isFresh: true) }
                    .environment(app)
                    .macScaled()
                    .riderLanguage()
                    .presentationBackground(Theme.bg)
            }
            .onAppear {
                LaunchClock.mark("RootView appeared")
                Task { await LaunchClock.nextFrame(); LaunchClock.mark("RootView drawn") }
            }
            .task {
                app.retryUploads()
                MacApp.configureWindows()
                DebugSnapshot.scheduleFromLaunchFlags()
                #if !targetEnvironment(macCatalyst)
                if LaunchFlags.landscape,
                   let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene {
                    scene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight)) { _ in }
                }
                #endif
                if let path = LaunchFlags.surveyMap { MapSurvey.addMap(path, to: app) }
                if LaunchFlags.autoRide { app.startRide() }
                if app.playMode == .together { app.goOnline() }
                if LaunchFlags.mpAutoFree {
                    try? await Task.sleep(for: .seconds(2))
                    app.freeRide(app.mpMapID)
                }
                if LaunchFlags.mpQuickRace {
                    try? await Task.sleep(for: .seconds(2))
                    let start = Date(timeIntervalSince1970: (Date().timeIntervalSince1970 + 40).rounded())
                    app.startMultiplayer(EventSpec(mode: .scratch, mapID: app.mpMapID, laps: 1, start: start, isPrivate: true, nonce: 7))
                }
                if LaunchFlags.mpPractice {
                    try? await Task.sleep(for: .seconds(2))
                    app.startMultiplayer(.practice(map: app.mpMapID, category: app.racing.category, km: LaunchFlags.practiceKm ?? 8))
                }
                if LaunchFlags.mpAutoEvent, let e = EventCalendar.events(around: Date()).first(where: { $0.isJoinable(at: Date()) && $0.mode.isRace }) {
                    try? await Task.sleep(for: .seconds(2))
                    app.startMultiplayer(e)
                }
            }
    }
}
