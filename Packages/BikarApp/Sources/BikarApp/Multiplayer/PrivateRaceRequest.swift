import Foundation
import BikarCore

/// What opens the private race page: from the button (nothing filled in), or from a race's link (a friend's QR code,
/// scanned with the camera, or the link they sent), which lands on Join with the code in; on a map a rider added, the
/// link also says the map's ID and where to download it.
public struct PrivateRaceRequest: Identifiable, Equatable {
    public let id = UUID()
    public var code: String?
    public var link: RaceLink.Parts? = nil
    /// A route to make the race on (the Map gallery's "Race friends on it").
    public var mapID: String? = nil

    public init(code: String? = nil, link: RaceLink.Parts? = nil, mapID: String? = nil) {
        self.code = code
        self.link = link
        self.mapID = mapID
    }
}
