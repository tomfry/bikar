import Darwin
import Foundation
import os
import BikarCore

/// How much memory the app is using, as the system counts it against the app's limit, and how far it is from that
/// limit. Over the limit, iOS stops the app outright (signal 9, no crash report), which looks like a crash.
/// `-bikar-memlog` prints both every second, for chasing those.
public enum MemoryGauge {
    /// The app's footprint (what Xcode's memory gauge shows), in MB.
    public static var usedMB: Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return kr == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : -1
    }

    /// How much more the app may use before the system stops it, in MB (nil on the Mac, which has no such limit).
    static var headroomMB: Double? {
        #if targetEnvironment(macCatalyst)
        return nil
        #else
        return Double(os_proc_available_memory()) / 1_048_576
        #endif
    }

    static var line: String {
        let left = headroomMB.map { String(format: " · %.0f MB to the limit", $0) } ?? ""
        return String(format: "[mem] %.0f MB used", usedMB) + left
    }

    /// With `-bikar-memlog`: the gauge every second, from launch.
    @MainActor public static func logIfAsked() {
        guard LaunchFlags.arguments.contains("-bikar-memlog") else { return }
        Task { @MainActor in
            while true {
                print(line)
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }
}
