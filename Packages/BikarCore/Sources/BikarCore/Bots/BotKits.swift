import Foundation

/// What Bikar's own bots wear where they're drawn: `Bikar/Resources/Kit/bots.json`, by the cast member's id. A design from
/// the kit's catalogue, its trim, and a bike and helmet to match, over the jersey colour the bot already has.
///
/// It's only how this version draws them: a bot's card still names one of the designs every version knows
/// (`JerseyPattern.classic`), so an older app can draw it too. People's kits, and a map's own cast, are never touched.
public struct BotKits: Sendable {
    public struct Wear: Equatable, Sendable {
        public let design: JerseyPattern
        public let trim: UInt32?
        public let bike: UInt32?
        public let helmet: UInt32?
    }

    public let bots: [String: Wear]

    /// What a cast member wears, if the book has it in a design this version can draw.
    public func wear(_ id: String?) -> Wear? { id.flatMap { bots[$0] } }

    private struct File: Decodable {
        struct Bot: Decodable { let design: String, trim: String?, bike: String?, helmet: String? }
        let format: String, version: Int, bots: [String: Bot]
    }

    /// Reads the book, leaving out any bot whose design isn't in the `catalogue` (they wear what their card says).
    public static func read(_ data: Data, catalogue: JerseyCatalogue = .shared) throws -> BotKits {
        let file = try JSONDecoder().decode(File.self, from: data)
        guard file.format == "bikar-bot-kits", file.version == 1 else {
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "not a bots.json this version reads"))
        }
        return BotKits(bots: file.bots.compactMapValues { b in
            guard let p = JerseyPattern(rawValue: b.design), catalogue.design(p)?.isChoosable == true else { return nil }
            return Wear(design: p, trim: colour(b.trim), bike: colour(b.bike), helmet: colour(b.helmet))
        })
    }

    private static func colour(_ s: String?) -> UInt32? {
        guard let s, s.count == 7, s.hasPrefix("#") else { return nil }
        return UInt32(s.dropFirst(), radix: 16)
    }

    /// The app's own, or, in a test run from the repository, the repository's. Empty if there's neither.
    public static let shared: BotKits = {
        // Packages/BikarCore/Sources/BikarCore/Bots/BotKits.swift → the repository's root.
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<6 { root.deleteLastPathComponent() }
        let urls = [Bundle.main.url(forResource: "bots", withExtension: "json"), root.appendingPathComponent("Bikar/Resources/Kit/bots.json")]
        for url in urls.compactMap({ $0 }) {
            if let data = try? Data(contentsOf: url), let kits = try? read(data) { return kits }
        }
        return BotKits(bots: [:])
    }()
}
