import Foundation
import BikarCore

/// How much memory the map may take. A 4 GB iPad (an iPad Air) stops the app at about 2.8 GB, so there the drawn map
/// is a size smaller and a new map replaces the old one rather than being built beside it. `-bikar-lowmem` acts as one.
public enum MapMemory {
    public static let tight = ProcessInfo.processInfo.physicalMemory < 5_500_000_000 || LaunchFlags.arguments.contains("-bikar-lowmem")
}
