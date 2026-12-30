import Foundation

extension ForestBook {
    /// The low growth of a bank beside a road through the woods (forests.json's `banks`, by flavour): ivy, brambles, ferns,
    /// drifts of leaves, in clumps of one kind, on ground too steep for much else. Never on the simplest graphics level.
    ///
    /// ```json
    /// "banks": { "temperate": { "reach": 25, "slope": [0.05, 0.6], "spacing": 1.5, "fill": 0.8, "clumps": 5, "gaps": 0.6,
    ///            "size": [0.8, 1.3], "tone": [0.85, 1.1], "kinds": [["ivy", 4], ["fern", 3], ["bramble", 2]] } }
    /// ```
    public struct Bank: Sendable, Equatable {
        /// How far past the road's edge it grows (metres).
        public var reach: Float
        /// The steepness it grows on (0 level, 1 sheer, as the ground is drawn): from the first, until the second.
        public var slope: ClosedRange<Float>
        /// Metres between the spots a plant may stand on, and the share of them with one.
        public var spacing: Float
        public var fill: Float
        /// About how far across a clump of one kind is (metres), and how bare it is between them (0 as thick, 1 bare).
        public var clumps: Float
        public var gaps: Float
        public var size: ClosedRange<Float>
        /// How light or dark each is drawn.
        public var tone: ClosedRange<Float>
        public var kinds: [Pick]
    }

    static func readBanks(_ value: JSONValue, plants: [String: Plant]) throws -> [String: Bank] {
        var top = try JSONFields(value, "banks")
        var out: [String: Bank] = [:]
        for flavour in flavours {
            guard let v = top.value(flavour) else { continue }
            var f = try JSONFields(v, top.at(flavour))
            func number(_ key: String, _ ok: ClosedRange<Double>) throws -> Float {
                let n = try f.number(key)
                guard ok.contains(n) else { throw outside(f.at(key), key, ok) }
                return Float(n)
            }
            func range(_ key: String, _ ok: ClosedRange<Double>) throws -> ClosedRange<Float> {
                let p = try f.point(key)
                guard ok.contains(p.x), ok.contains(p.y), p.x <= p.y else { throw outside(f.at(key), "\(key), [least, most],", ok) }
                return Float(p.x)...Float(p.y)
            }
            let kinds: [Pick] = try f.list("kinds") { item, path -> Pick in
                let pair = try JSONValue.array(item, path)
                guard pair.count == 2, case .string(let name) = pair[0], case .number(let w) = pair[1], w > 0, w <= 1000 else {
                    throw MapDecodeError(path: path, message: "expected [\"plant\", weight]")
                }
                guard plants[name] != nil else { throw MapDecodeError(path: path, message: "“\(name)” isn't one of plants") }
                return Pick(name: name, weight: Float(w))
            }
            guard (1...32).contains(kinds.count) else { throw MapDecodeError(path: f.at("kinds"), message: "1–32 plants") }
            out[flavour] = Bank(reach: try number("reach", 1...60), slope: try range("slope", 0...0.9), spacing: try number("spacing", 0.6...20),
                                fill: try number("fill", 0...1), clumps: try number("clumps", 1...100), gaps: try number("gaps", 0...1),
                                size: try range("size", 0.05...5), tone: try range("tone", 0.2...2), kinds: kinds)
            if let extra = f.unknownKeys().first {
                throw MapDecodeError(path: f.at(extra), message: "isn't one of its fields (reach, slope, spacing, fill, clumps, gaps, size, tone, kinds)")
            }
        }
        if let extra = top.unknownKeys().first { throw MapDecodeError(path: top.at(extra), message: "banks are for a flavour: \(flavours.joined(separator: ", "))") }
        return out
    }

    private static func outside(_ path: String, _ key: String, _ ok: ClosedRange<Double>) -> MapDecodeError {
        MapDecodeError(path: path, message: "\(key) is within \(JSONValue.canonicalNumber(ok.lowerBound))–\(JSONValue.canonicalNumber(ok.upperBound))")
    }
}
