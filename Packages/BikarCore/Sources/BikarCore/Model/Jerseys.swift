import Foundation

// MARK: - A jersey design's name

/// A jersey design, by its id in the kit's catalogue (`JerseyCatalogue`, `Bikar/Resources/Kit/jerseys/jerseys.json`):
/// what your kit says you wear, what a map's skin names, and what your card tells other riders (`PeerCard.pattern`).
/// The designs themselves are data; the engine draws whatever the catalogue holds.
///
/// An id is 1–40 of `a–z 0–9` in words joined by single hyphens (`cadence-cola`). One this version's catalogue doesn't
/// have (a newer version's) is kept as it is and drawn as a plain jersey in the rider's colours.
public struct JerseyPattern: RawRepresentable, Codable, Hashable, Sendable, Identifiable, Comparable {
    public let rawValue: String

    /// Nil for a string that can't be a design's id.
    public init?(rawValue: String) {
        guard Self.isID(rawValue) else { return nil }
        self.rawValue = rawValue
    }

    private init(known: String) { rawValue = known }

    public var id: String { rawValue }

    public static func isID(_ s: String) -> Bool {
        guard !s.isEmpty, s.utf8.count <= 40 else { return false }
        return s.range(of: #"^[a-z0-9]+(-[a-z0-9]+)*$"#, options: .regularExpression) != nil
    }

    public init(from decoder: Decoder) throws {
        let s = try decoder.singleValueContainer().decode(String.self)
        guard let p = JerseyPattern(rawValue: s) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "“\(s.prefix(48))” isn't a jersey's id"))
        }
        self = p
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(rawValue)
    }

    public static func < (a: JerseyPattern, b: JerseyPattern) -> Bool { a.rawValue < b.rawValue }

    /// The plain jersey: the rider's colour and nothing else. Every catalogue has it, and it's what any design this
    /// version can't draw becomes.
    public static let solid = JerseyPattern(known: "solid")
    public static let stripes = JerseyPattern(known: "stripes")
    public static let chevrons = JerseyPattern(known: "chevrons")
    public static let checker = JerseyPattern(known: "checker")
    public static let flames = JerseyPattern(known: "flames")
    public static let lightning = JerseyPattern(known: "lightning")
    /// The jerseys worn over your kit while you hold them (the catalogue's `worn` designs): the world champion's neon
    /// jersey, the KOM leader's and the sprint leader's. Nobody chooses them.
    public static let neon = JerseyPattern(known: "neon")
    public static let polka = JerseyPattern(known: "polka")
    public static let green = JerseyPattern(known: "green")
    /// Version 0.9.0's name for the world champion's jersey. No design has it: a kit or card that says it is drawn
    /// plain. (The champion wears `neon`, never the UCI's rainbow bands, which are the UCI's trade mark.)
    public static let rainbow = JerseyPattern(known: "rainbow")

    /// The designs a 0.9.0 app knows by name (it draws any other id as a plain jersey in the rider's colours). Bots
    /// wear these, so every version on the network draws them as they are.
    public static let classic: [JerseyPattern] = [.solid, .stripes, .chevrons, .checker, .flames, .lightning]
    /// Every name a 0.9.0 app knows, the worn jerseys included: what a map's skin may name when no catalogue is at hand.
    public static let known090: [JerseyPattern] = classic + [.rainbow, .polka, .green]

    /// This design in the catalogue, if it's there.
    public var design: JerseyDesign? { JerseyCatalogue.shared.design(self) }
    public var title: String { design?.name ?? rawValue.split(separator: "-").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ") }
    /// The level that unlocks it, if a level does (nil for a feat's design, and for the jerseys won on the road).
    public var unlockLevel: Int? { design?.unlock.level }
}

// MARK: - How a design is earned

/// A feat that unlocks a design, whatever your level.
public enum JerseyFeat: String, CaseIterable, Codable, Sendable {
    case rides100 = "rides-100", everest, firstWin = "first-win", seriesWin = "series-win"

    /// Everest's height, climbed in total.
    public static let everestMetres = 8_848.0

    public var title: String {
        switch self {
        case .rides100: tr("100 rides", comment: "Kit: what unlocks a jersey: a hundred rides. Very short (a label).")
        case .everest: tr("Everest", comment: "Kit: what unlocks a jersey: climbing Everest's height in all. Very short (a label).")
        case .firstWin: tr("First win", comment: "Kit: what unlocks a jersey: your first race win. Very short (a label).")
        case .seriesWin: tr("Series win", comment: "Kit: what unlocks a jersey: winning a weekly series. Very short (a label).")
        }
    }

    public var blurb: String {
        switch self {
        case .rides100: tr("Finish 100 rides")
        case .everest: tr("Climb 8,848 m in all", comment: "Kit: what unlocks a jersey: Everest's height, climbed over all your rides.")
        case .firstWin: tr("Win a race")
        case .seriesWin: tr("Win a weekly series")
        }
    }

    public func met(by f: JerseyFacts) -> Bool {
        switch self {
        case .rides100: f.rides >= 100
        case .everest: f.climbed >= Self.everestMetres
        case .firstWin: f.raceWins > 0
        case .seriesWin: f.seriesWins > 0
        }
    }
}

/// A jersey worn over your own kit while you hold it: won on the road, never chosen.
public enum JerseyWorn: String, CaseIterable, Codable, Sendable {
    /// The world champion's neon jersey: win your category's Worlds (`Worlds`), wear it until the next.
    case worlds
    /// The KOM leader's, in a race.
    case kom
    /// The sprint (or points) leader's, in a race.
    case sprint

    public var title: String {
        switch self {
        case .worlds: tr("World champion", comment: "Kit: a jersey worn by the world champion. Short (a label).")
        case .kom: tr("King of the mountains", comment: "Kit: the jersey of the race's best climber. Short (a label).")
        case .sprint: tr("Sprint leader", comment: "Kit: the jersey of the race's sprint leader. Short (a label).")
        }
    }

    public var blurb: String {
        switch self {
        case .worlds: tr("Win your category's Worlds; wear it until the next", comment: "Kit: how to earn the world champion's jersey. Worlds is the monthly World Championships.")
        case .kom: tr("Lead the climbs in a race")
        case .sprint: tr("Lead the sprints in a race")
        }
    }
}

public enum JerseyUnlock: Hashable, Sendable {
    case level(Int)
    case feat(JerseyFeat)
    case worn(JerseyWorn)

    public var level: Int? { if case .level(let n) = self { n } else { nil } }

    /// What earns it, short: "LEVEL 13", "100 RIDES", "WORLD CHAMPION".
    public var label: String {
        switch self {
        case .level(let n): tr("Level \(n)", comment: "Kit: a jersey unlocks at this level. Short (a label).")
        case .feat(let f): f.title
        case .worn(let w): w.title
        }
    }

    /// What earns it, said in full.
    public var blurb: String {
        switch self {
        case .level(let n): tr("Reach level \(n)", comment: "Kit: how to unlock a jersey.")
        case .feat(let f): f.blurb
        case .worn(let w): w.blurb
        }
    }
}

/// What a rider has done, for the designs feats unlock (from their progress).
public struct JerseyFacts: Hashable, Sendable {
    public var level: Int
    public var rides: Int
    /// Metres climbed in total.
    public var climbed: Double
    /// Races won (any race: solo or with others).
    public var raceWins: Int
    /// Weekly series won.
    public var seriesWins: Int

    public init(level: Int = 1, rides: Int = 0, climbed: Double = 0, raceWins: Int = 0, seriesWins: Int = 0) {
        self.level = level
        self.rides = rides
        self.climbed = climbed
        self.raceWins = raceWins
        self.seriesWins = seriesWins
    }
}

// MARK: - The designs

/// One jersey design: its name, its pictures (AGENTS.md, "Jerseys") and what unlocks it.
public struct JerseyDesign: Hashable, Sendable, Identifiable {
    public var id: JerseyPattern
    public var name: String
    /// The art: a PNG drawn over the cloth (`<id>.png`). Where it's opaque it shows as drawn; where it's clear, the cloth.
    public var art: String?
    /// The cloth: a PNG whose red is the rider's jersey colour, green their trim colour, blue white, and the rest black
    /// (`<id>-tint.png`). Without one, the cloth is the jersey colour.
    public var tint: String?
    public var unlock: JerseyUnlock

    public init(id: JerseyPattern, name: String, art: String? = nil, tint: String? = nil, unlock: JerseyUnlock) {
        self.id = id
        self.name = name
        self.art = art
        self.tint = tint
        self.unlock = unlock
    }

    /// Nothing to draw: the plain jersey in the rider's colour.
    public var isPlain: Bool { art == nil && tint == nil }
    /// A jersey you choose (by level or feat), as opposed to one you hold for a while (`worn`).
    public var isChoosable: Bool { if case .worn = unlock { false } else { true } }
}

/// The kit's jersey designs, read from `jerseys.json` (AGENTS.md, "Jerseys"): only the engine is code, every design is
/// data. The app reads the one in its bundle; tests and the `bikar` tool read the repository's.
public struct JerseyCatalogue: Sendable {
    public private(set) var designs: [JerseyDesign]
    /// The folder the file and its pictures are in (nil for a catalogue read from bytes).
    public var folder: URL?
    private var byID: [JerseyPattern: Int]

    public static let format = "bikar-jerseys"
    public static let version = 1
    public static let maxDesigns = 128
    public static let nameLimit = 24
    public static let maxLevel = 99

    public init(designs: [JerseyDesign], folder: URL? = nil) {
        self.designs = designs
        self.folder = folder
        byID = Dictionary(designs.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
    }

    public struct Problem: Error, CustomStringConvertible, Equatable {
        public let message: String
        public init(_ m: String) { message = m }
        public var description: String { message }
    }

    // MARK: Reading

    /// Reads and checks a catalogue: its format and version, every design's id, name, pictures and unlock, the plain
    /// jersey at level 1, and one design for each jersey that's worn (`JerseyWorn`). `files`: the pictures beside the
    /// file, if they're to be checked too.
    public static func read(_ data: Data, files: Set<String>? = nil, folder: URL? = nil) throws -> JerseyCatalogue {
        guard data.count <= 256 * 1024 else { throw Problem("jerseys.json is over 256 KB") }
        let v: JSONValue
        do { v = try JSONValue.parse(data, limits: JSONValue.ParseLimits(depth: 6, values: 10_000, stringBytes: 256)) } catch {
            throw Problem("jerseys.json isn't valid JSON (\(error))")
        }
        guard case .object(let top) = v else { throw Problem("jerseys.json should be an object") }
        guard case .string(let f)? = top["format"], f == format else { throw Problem("format should be \"\(format)\"") }
        guard case .number(let ver)? = top["version"], ver == Double(version) else { throw Problem("version should be \(version)") }
        for k in top.keys where !["format", "version", "jerseys"].contains(k) { throw Problem("\"\(k)\" isn't a field of jerseys.json") }
        guard case .array(let list)? = top["jerseys"] else { throw Problem("jerseys should be a list") }
        guard !list.isEmpty, list.count <= maxDesigns else { throw Problem("jerseys should have 1 to \(maxDesigns) designs") }
        var out: [JerseyDesign] = []
        for (i, item) in list.enumerated() {
            let d = try design(item, at: "jerseys[\(i)]", files: files)
            if out.contains(where: { $0.id == d.id }) { throw Problem("jerseys[\(i)]: the id \"\(d.id.rawValue)\" is used twice") }
            out.append(d)
        }
        guard let plain = out.first(where: { $0.id == .solid }), plain.unlock == .level(1), plain.isPlain else {
            throw Problem("needs \"solid\": the plain jersey (no pictures), at level 1")
        }
        for w in JerseyWorn.allCases {
            let n = out.filter { $0.unlock == .worn(w) }.count
            if n != 1 { throw Problem("needs exactly one design worn as \"\(w.rawValue)\" (has \(n))") }
        }
        return JerseyCatalogue(designs: out, folder: folder)
    }

    private static func design(_ v: JSONValue, at path: String, files: Set<String>?) throws -> JerseyDesign {
        guard case .object(let o) = v else { throw Problem("\(path) should be an object") }
        for k in o.keys where !["id", "name", "art", "tint", "unlock"].contains(k) { throw Problem("\(path): \"\(k)\" isn't a field of a jersey") }
        guard case .string(let idText)? = o["id"], let id = JerseyPattern(rawValue: idText) else {
            throw Problem("\(path): needs an id of 1–40 lower-case letters and digits in words joined by hyphens, like \"cadence-cola\"")
        }
        let at = "\(path) (\(id.rawValue))"
        guard case .string(let name)? = o["name"] else { throw Problem("\(at): needs a name") }
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, trimmed == name, name.count <= nameLimit,
              name.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }) else {
            throw Problem("\(at): the name should be 1–\(nameLimit) characters")
        }
        func picture(_ key: String) throws -> String? {
            guard let p = o[key] else { return nil }
            guard case .string(let file) = p, file.hasSuffix(".png"), MapWad.isName(file.dropLast(4)) else {
                throw Problem("\(at): \(key) should be a PNG's file name, like \"\(id.rawValue)\(key == "tint" ? "-tint" : "").png\"")
            }
            if let files, !files.contains(file) { throw Problem("\(at): \(key) \"\(file)\" isn't beside jerseys.json") }
            return file
        }
        let art = try picture("art"), tint = try picture("tint")
        guard case .object(let u)? = o["unlock"], u.count == 1, let rule = u.first else {
            throw Problem("\(at): unlock should be one of {\"level\": n}, {\"feat\": …} or {\"worn\": …}")
        }
        let unlock: JerseyUnlock
        switch (rule.key, rule.value) {
        case ("level", .number(let n)):
            guard n == n.rounded(), (1...Double(maxLevel)).contains(n) else { throw Problem("\(at): level should be 1 to \(maxLevel)") }
            unlock = .level(Int(n))
        case ("feat", .string(let s)):
            guard let f = JerseyFeat(rawValue: s) else {
                throw Problem("\(at): feat \"\(s)\" isn't one of \(JerseyFeat.allCases.map(\.rawValue).joined(separator: ", "))")
            }
            unlock = .feat(f)
        case ("worn", .string(let s)):
            guard let w = JerseyWorn(rawValue: s) else {
                throw Problem("\(at): worn \"\(s)\" isn't one of \(JerseyWorn.allCases.map(\.rawValue).joined(separator: ", "))")
            }
            unlock = .worn(w)
        default:
            throw Problem("\(at): unlock should be one of {\"level\": n}, {\"feat\": …} or {\"worn\": …}")
        }
        return JerseyDesign(id: id, name: name, art: art, tint: tint, unlock: unlock)
    }

    // MARK: The app's catalogue

    /// The catalogue this build draws: `jerseys/jerseys.json` in the app's bundle, or, for tests and the `bikar` tool run
    /// from the repository, the repository's own. Empty if there's neither (then the 0.9.0 names stand: `known090`).
    public static let shared: JerseyCatalogue = {
        for url in sources {
            guard let data = try? Data(contentsOf: url) else { continue }
            let folder = url.deletingLastPathComponent()
            let files = Set((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
            do {
                return try read(data, files: files, folder: folder)
            } catch {
                print("[jerseys] \(url.lastPathComponent): \(error)")
            }
        }
        return JerseyCatalogue(designs: [])
    }()

    private static var sources: [URL] {
        var out: [URL] = []
        if let u = Bundle.main.url(forResource: "jerseys", withExtension: "json", subdirectory: "jerseys") { out.append(u) }
        // Packages/BikarCore/Sources/BikarCore/Model/Jerseys.swift → the repository's root.
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<6 { root.deleteLastPathComponent() }
        out.append(root.appendingPathComponent("Bikar/Resources/Kit/jerseys/jerseys.json"))
        return out
    }

    // MARK: Asking it

    public var isEmpty: Bool { designs.isEmpty }
    public func design(_ id: JerseyPattern) -> JerseyDesign? { byID[id].map { designs[$0] } }
    public func contains(_ id: JerseyPattern) -> Bool { byID[id] != nil }

    /// The designs a rider chooses from, in the order they unlock: by level, then the feats'.
    public var choosable: [JerseyDesign] {
        designs.filter(\.isChoosable).sorted { a, b in
            switch (a.unlock, b.unlock) {
            case let (.level(x), .level(y)): x < y
            case (.level, _): true
            case (_, .level): false
            case let (.feat(x), .feat(y)): JerseyFeat.allCases.firstIndex(of: x)! < JerseyFeat.allCases.firstIndex(of: y)!
            default: false
            }
        }
    }

    /// The designs worn over your kit (the world champion's neon jersey, the leaders' jerseys).
    public var worn: [JerseyDesign] { designs.filter { !$0.isChoosable } }

    /// The design worn for `w` (the neon jersey for the Worlds): the catalogue's, or its usual name without one.
    public func worn(_ w: JerseyWorn) -> JerseyPattern {
        if let d = designs.first(where: { $0.unlock == .worn(w) }) { return d.id }
        switch w {
        case .worlds: return .neon
        case .kom: return .polka
        case .sprint: return .green
        }
    }

    public func isUnlocked(_ d: JerseyDesign, _ f: JerseyFacts) -> Bool {
        switch d.unlock {
        case .level(let n): f.level >= n
        case .feat(let feat): feat.met(by: f)
        case .worn: false
        }
    }

    public func unlocked(_ f: JerseyFacts) -> [JerseyDesign] { choosable.filter { isUnlocked($0, f) } }

    /// Whether a rider with these facts may wear `id` as their own: a choosable design they've unlocked. A design this
    /// version doesn't know isn't (it's drawn plain anyway).
    public func mayWear(_ id: JerseyPattern, _ f: JerseyFacts) -> Bool {
        design(id).map { isUnlocked($0, f) } ?? false
    }

    /// Designs these facts unlock that the facts before didn't (a ride's new jerseys).
    public func newlyUnlocked(from a: JerseyFacts, to b: JerseyFacts) -> [JerseyDesign] {
        choosable.filter { isUnlocked($0, b) && !isUnlocked($0, a) }
    }

    /// The design to draw for a rider whose card or kit says `id`: it, if it's one you choose; otherwise (a jersey that's
    /// won, which a card's claim can't give, or one this version doesn't know) the plain jersey.
    public func drawn(_ id: JerseyPattern) -> JerseyPattern {
        if isEmpty { return JerseyPattern.classic.contains(id) ? id : .solid }
        return design(id).map { $0.isChoosable ? id : .solid } ?? .solid
    }
}
