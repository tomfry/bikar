import Foundation
import BikarWorld

/// What the app's logic asks of the device and its screens, which only the side that draws them can answer: on Apple's
/// platforms BikarUI fills these in at launch (`AppShell.start`, with UIKit), before anything else runs. The logic
/// itself imports no UIKit, so another front end (an Android app, say) fills them in its own way. Until they're set
/// they do nothing.
@MainActor
public enum AppPlatform {
    /// The rider's language reads right to left, or not: the screens' own views mirror to match (`LanguageChoice`).
    public static var mirror: (_ rightToLeft: Bool) -> Void = { _ in }
    /// The same for the windows already open, when the language changes while the app runs.
    public static var mirrorWindows: (_ rightToLeft: Bool) -> Void = { _ in }
    /// Whether another app can open this address (Spotify's `spotify:`).
    public static var canOpen: (URL) -> Bool = { _ in false }
    /// Opens an address in whichever app takes it.
    public static var open: (URL) -> Void = { _ in }
    /// A tablet rather than a phone (`StatusDevice.current`: which download the status file offers).
    public static var isTablet: () -> Bool = { false }
    /// The worlds the app kept have been let go of: whatever draws them lets go of the models, materials and pictures
    /// their maps read (the engine's `ModelLibrary.release`).
    public static var releaseModels: () -> Void = {}
    /// The ride's figures (`SceneCaption`) drawn as the ride screen draws them, to lay over a screenshot of the ride
    /// `width` by `height` pixels (`RideShots`), and where on it; nil draws none.
    public static var caption: (_ caption: SceneCaption, _ width: Double, _ height: Double) -> SceneOverlay? = { _, _, _ in nil }
}
