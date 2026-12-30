import Foundation
import Synchronization
import BikarModelKit

/// The ride's 3D view's frame rate and frame times, for a tool that shows them (Bikar Maps' test rides). The render
/// thread notes each second's frames (`RideScene`); anyone reads the latest.
public enum SceneFrameMeter {
    public struct Reading: Sendable, Equatable {
        /// Frames drawn in the last second.
        public var fps: Int
        /// The average time between frames over that second, and the longest, in milliseconds.
        public var meanMs: Double
        public var worstMs: Double
        /// When it was noted (system uptime, seconds).
        public var at: Double
    }

    private static let store = Mutex<Reading?>(nil)

    /// The latest second's reading, if one is fresh (from the last two seconds): nil when no 3D view is drawing.
    public static var latest: Reading? {
        let r = store.withLock { $0 }
        guard let r, ProcessInfo.processInfo.systemUptime - r.at < 2 else { return nil }
        return r
    }

    /// One second's frames (render thread). A first "second" that ran from the start of time is left out.
    static func note(frames: Int, seconds: Double, worst: Double) {
        guard frames > 0, seconds > 0, seconds < 3 else { return }
        let r = Reading(fps: frames, meanMs: seconds / Double(frames) * 1000, worstMs: worst * 1000,
                        at: ProcessInfo.processInfo.systemUptime)
        store.withLock { $0 = r }
    }
}
