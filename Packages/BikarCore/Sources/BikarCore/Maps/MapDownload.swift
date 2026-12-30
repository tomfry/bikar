import Foundation

/// A map bikar.app's status file offers (`maps`, docs/status-file.md): where to download it, which map it must be
/// (its ID, the SHA-256 of its map.json), and the network number each of its routes goes by.
public struct MapOffer: Equatable, Sendable {
    /// The map's ID: 64 lower-case hex digits.
    public var id: String
    public var url: URL
    /// Route id → network number (`MapLibrary.downloadIndexes`). A route without one can be ridden solo, and in a
    /// special, but not in free rides with others.
    public var indexes: [String: Int]

    public static let maxCount = 20

    /// One offer as the file writes it.
    public struct Raw: Decodable, Sendable {
        public var id: String?
        public var url: String?
        public var indexes: [String: Int]?
    }

    /// Reads the offers, leaving out (and saying why) any that don't make sense. Network numbers must be in range and
    /// used once: two maps on one number would put riders of different roads on one channel.
    public static func read(_ raws: [Raw?]) -> (offers: [MapOffer], problems: [String]) {
        var out: [MapOffer] = [], problems: [String] = [], used: [Int: String] = [:]
        for (i, raw) in raws.prefix(maxCount).enumerated() {
            let name = "maps[\(i)]"
            guard let raw else { problems.append("\(name): unreadable; left out"); continue }
            let id = raw.id?.lowercased().trimmingCharacters(in: .whitespaces) ?? ""
            guard id.count == 64, id.allSatisfy(\.isHexDigit) else {
                problems.append("\(name): id must be the map's ID, 64 hex digits (`bikar map hash`); left out")
                continue
            }
            guard let s = raw.url?.trimmingCharacters(in: .whitespaces), let url = URL(string: s), url.scheme?.lowercased() == "https",
                  url.host?.isEmpty == false else {
                problems.append("\(name): url must be an https link to the .bikarmap file; left out")
                continue
            }
            guard !out.contains(where: { $0.id == id }) else { problems.append("\(name): the same map is offered twice; left out"); continue }
            var indexes: [String: Int] = [:]
            for (route, n) in (raw.indexes ?? [:]).sorted(by: { $0.key < $1.key }) {
                if !MapLibrary.downloadIndexes.contains(n) {
                    problems.append("\(name).indexes.\(route): \(n) isn't \(MapLibrary.downloadIndexes.lowerBound) to \(MapLibrary.downloadIndexes.upperBound); that route is solo only")
                } else if let other = used[n] {
                    problems.append("\(name).indexes.\(route): \(n) is already \(other)'s; that route is solo only")
                } else {
                    used[n] = route
                    indexes[route] = n
                }
            }
            out.append(MapOffer(id: id, url: url, indexes: indexes))
        }
        if raws.count > maxCount { problems.append("maps: only the first \(maxCount) are read") }
        return (out, problems)
    }

    public init(id: String, url: URL, indexes: [String: Int]) {
        self.id = id
        self.url = url
        self.indexes = indexes
    }
}

/// Checking a downloaded map before the app keeps it: the right map, sound, signed by a maintainer, and one this
/// version can draw.
public enum MapDownload {
    /// The most a package may be (a map with a whole city in it is a few MB).
    public static var maxBytes: Int { MapLimits.standard.packageBytes }

    public struct Failure: Error, CustomStringConvertible, Equatable {
        public let message: String
        public init(_ m: String) { message = m }
        public var description: String { message }
    }

    /// A map ready to keep: its package, and its routes as the app's designs.
    public struct Checked: Sendable {
        public var package: MapPackage
        public var file: MapFile
        /// The short key its data lumps go by (`MapLibrary.dataURL`): the first 12 hex digits of its ID.
        public var dataKey: String
        public var designs: [RouteDesign]
    }

    /// Checks a package against the offer it came from. `trusting` is the maintainers' keys: a map needs a signature
    /// from one of them (the author's own isn't enough), because the app installs it without asking.
    public static func check(_ data: Data, offer: MapOffer, trusting keys: [String]) throws -> Checked {
        guard data.count <= maxBytes else { throw Failure("\(data.count) bytes is too big for a map") }
        let pkg: MapPackage
        do { pkg = try MapPackage.decode(data) } catch { throw Failure("not a map package: \(error)") }
        guard pkg.contentHash.hex == offer.id else {
            throw Failure("it's map \(pkg.contentHash.hex.prefix(12))…, not the \(offer.id.prefix(12))… the file offers")
        }
        guard pkg.signatureCheck().good.contains(where: { keys.contains($0.key.hex) }) else {
            throw Failure("no maintainer has signed it (`bikar map sign <file> --key ~/.bikar/maintainer.key --countersign`)")
        }
        // Terrain is drawn by loaders that read the app's own Velora files; until they read packages, a map with
        // terrain would ride on flat ground. Better not to offer it at all.
        if let file = try? pkg.file().0, file.world.terrain != nil { throw Failure("it has terrain, which this version of Bikar can't draw yet") }
        let report = MapValidation.check(package: pkg)
        guard report.ok, let file = report.file else {
            throw Failure("it doesn't check out: \(report.errors.prefix(3).map { "\($0.path): \($0.message)" }.joined(separator: "; "))")
        }
        let key = String(offer.id.prefix(12))
        let designs = file.designs(contentHash: pkg.contentHash).map { d -> RouteDesign in
            var d = d
            let route = String(d.id.prefix { $0 != "@" })
            d.index = offer.indexes[route] ?? 0
            // Its data lumps are read from where the app keeps them, never from the app's own resources.
            if let name = d.dataFile { d.dataFile = "maps/\(key)/\(name)" }
            return d
        }
        guard !designs.isEmpty else { throw Failure("it has no routes") }
        return Checked(package: pkg, file: file, dataKey: key, designs: designs)
    }
}
