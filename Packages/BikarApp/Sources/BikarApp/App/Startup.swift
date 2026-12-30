import Foundation
import Observation
import BikarCore

/// The launch, as you see it. The startup screen (StartupView) is the first thing the window draws, so the app is on
/// screen at once, on the Mac too (which has no launch screen); on iPhone and iPad it carries on from the launch
/// screen, the wordmark in the same place. Underneath it the app then reads your rides, settings and workouts
/// (`AppModel`) and lays out the home screen, and when that has drawn, the startup screen fades into it.
///
/// No minimum time: a quick launch just passes through. It doesn't wait for the course map: that takes from a fraction
/// of a second to several (London's Hyde Park loop, about 3.5 s on an M-series Mac), and has its own "drawing the map"
/// sign, so waiting would mostly just keep you from the home screen. And never longer than `cap`.
///
/// Launches with test flags (any `-bikar-…`: the UI tests, the screenshot tour) skip it and start on the home screen.
/// `-bikar-startup` shows it anyway; `-bikar-startup hold` keeps it up, for screenshots.
@MainActor @Observable
public final class Startup {
    public static let shared = Startup()

    /// The startup screen is up (until it has faded).
    public private(set) var covering: Bool
    /// The startup screen is fading away (StartupView fades itself, on Core Animation's clock).
    public private(set) var fading = false
    /// The home screen may be built (under the startup screen, while that's up).
    public private(set) var homeBuilt: Bool
    /// The startup screen has gone: the home screen's own messages (AppStatusViews) may show.
    public private(set) var finished: Bool

    /// The longest the startup screen stays, from its first frame.
    static let cap: Duration = .seconds(5)

    @ObservationIgnored private var started = false
    @ObservationIgnored private var revealing = false
    @ObservationIgnored private let hold = LaunchFlags.startup == "hold"

    init() {
        let on = !LaunchFlags.scripted || LaunchFlags.startup != nil
        covering = on
        homeBuilt = !on
        finished = !on
    }

    /// From the startup screen's first frame to the home screen. `load` makes what the home screen needs; it runs once
    /// the startup screen is on screen, so nothing heavy comes before that.
    public func run(load: () -> Void) async {
        guard covering, !started else { return }
        started = true
        await LaunchClock.nextFrame()
        LaunchClock.mark("startup screen on screen")
        Task { [weak self] in
            try? await Task.sleep(for: Self.cap)
            self?.reveal("the cap")
        }
        load()
        homeBuilt = true
        // The home screen is laid out in the next update and drawn in the frame after that.
        await LaunchClock.nextFrame()
        await LaunchClock.nextFrame()
        LaunchClock.mark("home screen drawn")
        reveal("ready")
    }

    /// Starts the startup screen fading into the home screen.
    private func reveal(_ why: String) {
        guard covering, !revealing else { return }
        revealing = true
        homeBuilt = true
        guard !hold else {
            LaunchClock.mark("startup screen held (-bikar-startup hold)")
            return
        }
        LaunchClock.mark("startup screen fading (\(why))")
        fading = true
    }

    /// The startup screen has faded (StartupView): it goes, and the home screen is the app's.
    public func faded() {
        guard covering else { return }
        covering = false
        finished = true
        FirstRun.launched()
        LaunchClock.mark("home screen shown")
    }
}
