import Foundation

/// What differs between the apps built on this code: Bikar, and Bikar Maps (the map studio, which rides a map as Bikar
/// does). Each app sets it at launch, before it makes its `AppModel`; Bikar keeps what's here.
@MainActor
public enum AppConfiguration {
    /// The maps that come with Bikar (`CustomMaps.addBundled`) join the rider's own at launch. Off in Bikar Maps, whose
    /// maps are the maker's.
    public static var addsBundledMaps = true
}
