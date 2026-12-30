import Foundation
import os
import BikarCore

/// A map's kits beside its landmark book: its building kit (`city-kit.json`, `CityKit`) and its sign kit (`signs.json`,
/// `SignKit`), each read once per data folder.
public enum MapKits {
    private static let cities = OSAllocatedUnfairLock<[String: CityKit?]>(initialState: [:])
    private static let signKits = OSAllocatedUnfairLock<[String: SignKit?]>(initialState: [:])

    private static func read<T: Sendable>(_ data: String?, _ file: String, _ cache: OSAllocatedUnfairLock<[String: T?]>, _ parse: (Data) throws -> T) -> T? {
        guard let data, ModelNames.isValid(data) else { return nil }
        if let hit = cache.withLock({ $0[data] }) { return hit }
        var read: T?
        if let url = Bundle.main.url(forResource: file, withExtension: "json", subdirectory: "Maps/" + data), let d = try? Data(contentsOf: url) {
            do { read = try parse(d) } catch { print("[kits] Maps/\(data)/\(file).json doesn't read: \(error)") }
        }
        let loaded = read
        cache.withLock { $0[data] = .some(loaded) }
        return loaded
    }

    /// The building kit for a map's data folder (the engine's `MapKits.city` is this with the library its parts are in).
    package static func kit(_ data: String?) -> CityKit? { read(data, "city-kit", cities, CityKit.read) }

    public static func signs(_ data: String?) -> SignKit? { read(data, "signs", signKits, SignKit.read) }
}
