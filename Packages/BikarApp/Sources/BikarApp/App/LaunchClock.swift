import Foundation
import QuartzCore
import os

/// Times the launch from the moment the process started, for finding where it goes: each step is a signpost
/// (Instruments' "Points of Interest" for `Launch`) and a line on standard error, such as
///
///     bikar-launch:   212 ms  first frame
///
/// Steps after the first few seconds aren't logged: the clock is for the launch only.
public enum LaunchClock {
    /// When the process started, in seconds since 1970 (from the kernel: before `main`, before dyld loads anything).
    static let processStart: Double = {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0 else { return Date().timeIntervalSince1970 }
        let t = info.kp_proc.p_starttime
        return Double(t.tv_sec) + Double(t.tv_usec) / 1_000_000
    }()

    private static let signposter = OSSignposter(subsystem: Bundle.main.bundleIdentifier ?? "bikar", category: "Launch")

    /// Milliseconds since the process started.
    static var now: Double { (Date().timeIntervalSince1970 - processStart) * 1000 }

    /// Logs a step of the launch.
    public static func mark(_ step: String) {
        let ms = now
        guard ms < 20_000 else { return }
        signposter.emitEvent("Launch", "\(step, privacy: .public)")
        let pad = String(repeating: " ", count: max(0, 6 - String(Int(ms)).count))
        FileHandle.standardError.write(Data("bikar-launch: \(pad)\(Int(ms)) ms  \(step)\n".utf8))
    }

    /// Runs `work` and logs how long it took, during the launch, if it took a millisecond or more.
    static func span<T>(_ step: String, _ work: () throws -> T) rethrows -> T {
        let start = now
        let result = try work()
        let took = now - start
        if start < 20_000, took >= 1 { mark("\(step) (\(Int(took)) ms)") }
        return result
    }

    /// Waits for the next frame: the display's next refresh after this point, by when what's been laid out so far
    /// is on its way to the screen.
    @MainActor public static func nextFrame() async {
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            FrameWaiter(done).start()
        }
    }
}

/// One refresh of the display, then it calls back and goes away.
@MainActor private final class FrameWaiter: NSObject {
    private var done: CheckedContinuation<Void, Never>?
    private var link: CADisplayLink?
    private var me: FrameWaiter?

    init(_ done: CheckedContinuation<Void, Never>) { self.done = done }

    func start() {
        me = self
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func tick() {
        link?.invalidate()
        link = nil
        done?.resume()
        done = nil
        me = nil
    }
}
