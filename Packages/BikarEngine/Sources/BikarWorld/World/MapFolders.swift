import Foundation
import BikarCore

/// Where the maps a rider added are kept on the device.
public enum MapFolders {
    /// The folder of a map file the rider added, by its design's id (`<route>@<12 hex>`): Application
    /// Support/Maps/<map ID>/, whose ID starts with those 12.
    public static func installed(_ designID: String) -> URL? {
        guard let at = designID.lastIndex(of: "@") else { return nil }
        let prefix = String(designID[designID.index(after: at)...])
        guard prefix.count == 12, prefix.allSatisfy(\.isHexDigit) else { return nil }
        if let shown = shown.withLock({ $0[prefix] }) { return shown }
        let maps = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Maps", isDirectory: true)
        let names = (try? FileManager.default.contentsOfDirectory(atPath: maps.path)) ?? []
        return names.first { $0.count == 64 && $0.hasPrefix(prefix) }.map { maps.appendingPathComponent($0, isDirectory: true) }
    }

    /// Map folders shown without being added, found before Application Support/Maps: the working copies of the maps
    /// Bikar Maps is editing (its Street View), by the 12 hex digits their designs' ids end in.
    public static let shown = LockedBox<[String: URL]>([:])
}
