import SwiftUI
import BikarCore
import BikarApp
import BikarUI

/// Bikar: the app's window, its menus, and its model, made at launch. Everything else is in the BikarApp package
/// (Packages/BikarApp): what the app does in BikarApp, what you see in BikarUI. (Not called BikarApp, which is the
/// package's logic module.)
@main
struct BikarMain: App {
    /// Made once the startup screen is on screen (`Startup`), so the first frame waits for nothing heavy. A launch with
    /// test flags has no startup screen and makes it here, straight away.
    @State private var app: AppModel?

    init() {
        LaunchClock.mark("app init")
        // The engine, and what the app's logic asks of the screens (`AppPlatform`), before anything uses them.
        AppShell.start()
        // The rider's language before anything is drawn or said (Settings › Language).
        LanguageChoice.applyAtLaunch()
        if Startup.shared.covering {
            // The app's own workouts, read on a background thread while the window opens, ready for the model.
            Task.detached(priority: .userInitiated) { _ = WorkoutCatalog.bundled }
        } else {
            _app = State(initialValue: AppModel())
        }
    }

    var body: some Scene {
        WindowGroup {
            LaunchView(app: $app)
                .preferredColorScheme(.dark)
                .tint(Theme.cyan)
                .riderLanguage()
        }
        .commands { RideCommands(app: app) }
    }
}
