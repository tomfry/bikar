import Foundation

/// The first launch, and the first ride, of a new build are slow: after an install or an update (or a fresh build from
/// Xcode) the system prepares the app's code, and the graphics chip compiles the 3D world's shaders, once each, and
/// keeps them. Meanwhile the startup screen and the world's loading screen say "first-time setup", so the wait reads
/// as a one-off rather than as the app being slow.
@MainActor
public enum FirstRun {
    /// This build: the app binary's date and size. Xcode builds all carry the same version number, and each new one
    /// is set up afresh, so the binary itself is the thing to go by.
    private static let build: String = {
        guard let url = Bundle.main.executableURL,
              let a = try? FileManager.default.attributesOfItem(atPath: url.path) else { return "unknown" }
        let date = (a[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        let size = (a[.size] as? NSNumber)?.int64Value ?? 0
        return "\(Int(date))-\(size)"
    }()

    private static let launchKey = "bikar.firstRun.launch"
    private static let worldKey = "bikar.firstRun.world"

    /// This build hasn't launched as far as the home screen before. Read once, at launch.
    public static let launch = UserDefaults.standard.string(forKey: launchKey) != build

    /// This build hasn't built a ride's world before.
    public static var world: Bool { UserDefaults.standard.string(forKey: worldKey) != build }

    /// The home screen is up: later launches of this build are ordinary ones.
    static func launched() { UserDefaults.standard.set(build, forKey: launchKey) }

    /// A ride's world has been built: the shaders are compiled and kept.
    public static func builtAWorld() { UserDefaults.standard.set(build, forKey: worldKey) }
}
