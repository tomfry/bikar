import Foundation

/// Extra places for an app to start finding riders, signed by a maintainer and carried in bikar.app's status file
/// (`network.start`, docs/status-file.md):
///
/// - **routers**: DHT bootstrap routers, asked as well as the public ones built into the app (`MainlineDHT.routers`);
/// - **nodes**: always-on Bikar nodes (`bikar node`) to greet first, as well as `BikarNetwork.seedHosts`.
///
/// They only ever add to what's built in, so a list can't cut an app off, and the app works the same with no list at
/// all. The signature matters because these are the addresses every app connects to first: an unsigned list could
/// steer the whole network's traffic at someone else's machines. It's checked against the maintainers' keys
/// (`ModerationBook.maintainerKeys`), which aren't kept on HubSpot, so the file's host alone can't change it.
public struct NetworkStart: Codable, Sendable, Hashable {
    /// Goes up with each new list; an app keeps the highest it has seen.
    public var version: Int
    public var issued: Double
    /// "host:port", for the DHT.
    public var routers: [String]
    /// "host:port", Bikar nodes to greet.
    public var nodes: [String]
    /// Hex Ed25519 signature by `maintainer` over `signedBytes`.
    public var signature: String
    public var maintainer: String

    public static let maxEntries = 32

    public var signedBytes: Data {
        Data("bikar-network-start|\(BikarNetwork.main)|\(version)|\(Int(issued))|\(routers.joined(separator: ","))|\(nodes.joined(separator: ","))".utf8)
    }

    /// Sound and signed by one of `keys`: every address a plain "host:port", not too many, the numbers sane.
    public func isValid(trusting keys: [String]) -> Bool {
        guard issued.isFinite, (0...1e11).contains(issued), (1...1_000_000_000).contains(version),
              routers.count <= Self.maxEntries, nodes.count <= Self.maxEntries,
              (routers + nodes).allSatisfy(Self.isHostPort) else { return false }
        guard keys.contains(maintainer), let key = Data(hex: maintainer), let sig = Data(hex: signature) else { return false }
        return Identity.verify(sig, signedBytes, key: key)
    }

    /// "host.example.org:6881" or "203.0.113.5:6881": a name or IPv4 address, and a port. (IPv6 nodes are found
    /// through the DHT and peer exchange.)
    public static func isHostPort(_ s: String) -> Bool {
        let parts = s.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, let port = UInt16(parts[1]), port > 0 else { return false }
        let host = parts[0]
        guard (1...253).contains(host.count), host.first != "-", host.first != "." else { return false }
        return host.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-") }
    }

    /// The list signed with `key`.
    public static func signed(version: Int, routers: [String], nodes: [String], by key: Identity, issued: Date = Date()) -> NetworkStart {
        var s = NetworkStart(version: version, issued: issued.timeIntervalSince1970.rounded(), routers: routers, nodes: nodes,
                             signature: "", maintainer: key.publicKey.hex)
        s.signature = key.sign(s.signedBytes).hex
        return s
    }
}
