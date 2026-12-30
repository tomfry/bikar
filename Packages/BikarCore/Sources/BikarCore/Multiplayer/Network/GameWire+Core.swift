// What Bikar says over the network is BikarWire (Packages/BikarNetwork: the network's own repository, with BikarNet,
// the relay and docs/protocol.md). It's re-exported here, so everything that imports BikarCore has it. These are the
// few parts of it that need the game: a rider's age band and gender as the race rules know them, and which of a hide
// list's names are map IDs.
@_exported import BikarWire
import Foundation

extension PeerCard {
    /// The age band and gender as this version knows them (anything else counts as not given).
    public var riderAgeBand: AgeBand? { ageBand.flatMap(AgeBand.init(rawValue:)) }
    public var riderGender: RiderGender? { gender.flatMap(RiderGender.init(rawValue:)) }
}

extension ResultMsg {
    public var riderAgeBand: AgeBand? { ageBand.flatMap(AgeBand.init(rawValue:)) }
    public var riderGender: RiderGender? { gender.flatMap(RiderGender.init(rawValue:)) }
}

extension HideList {
    /// The maps this list hides: its `maps` if they're signed, and only what are map IDs.
    public var hiddenMaps: Set<String> {
        guard mapsAreSigned, let maps else { return [] }
        return Set(maps.filter(CustomMapNet.isMapID))
    }
}
