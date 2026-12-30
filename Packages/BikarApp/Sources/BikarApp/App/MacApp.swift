import Foundation
import BikarCore

/// The Mac build: the same app through Mac Catalyst, with the iPad interface in a resizable window (the Mac
/// draws it at 77% of its size). Layouts follow the window's size (`Room`), so a small window gets the
/// iPhone layouts and a big one the iPad ones.
public enum MacApp {
    /// True in the Mac build, and for the iPad app run on an Apple silicon Mac.
    public static let isMac = ProcessInfo.processInfo.isMacCatalystApp || ProcessInfo.processInfo.isiOSAppOnMac

    /// The smallest window, in the app's points: about an iPhone SE either way up, so the phone layouts
    /// still fit. (On screen that's 308 × 493 Mac points.)
    public static let minimumWindow = CGSize(width: 400, height: 640)

    #if targetEnvironment(macCatalyst)
    @MainActor private static var rideActivity: (any NSObjectProtocol)?
    #endif

    /// While a ride is on: keep the display awake (the idle timer, which does it on iPhone and iPad, doesn't
    /// on a Mac), and keep App Nap from slowing the ride's ticks and the trainer's ERG updates when the window
    /// is covered or hidden.
    @MainActor static func riding(_ on: Bool) {
        #if targetEnvironment(macCatalyst)
        if on, rideActivity == nil {
            rideActivity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleDisplaySleepDisabled], reason: "Riding")
        } else if !on, let activity = rideActivity {
            ProcessInfo.processInfo.endActivity(activity)
            rideActivity = nil
        }
        #endif
    }
}
