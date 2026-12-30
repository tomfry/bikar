import Foundation

/// A rider kit from a map: `skins/<name>.json` (AGENTS.md, "skins"). Riders keep Bikar's own rider model.
public struct MapSkin: Hashable, Sendable {
    /// The file's name without `.json`: what cast.json calls it.
    public var id: String
    public var name: String
    public var pattern: JerseyPattern = .solid
    public var color: UInt32
    public var accent: UInt32?
    public var helmet: UInt32?
    public var shorts: UInt32?
    public var socks: UInt32?
    public var shoes: UInt32?
    public var bike: UInt32?
    public var skin: UInt32?
    /// A texture in textures/ wrapped round the jersey instead of the pattern: the jersey's art, as a kit's jersey
    /// design has (AGENTS.md, "Jerseys"): what's opaque shows as drawn, what's clear shows the cloth.
    public var jerseyTexture: String?
    /// A texture in textures/ that colours the cloth under it, as a design's tint does: red the skin's `color`, green
    /// its `accent`, blue white, the rest black. Without one, the cloth is `color`.
    public var jerseyTint: String?
    /// Models from the map's models/ worn on the rider (`attach`: AGENTS.md, "Armour"), by the part of the body they
    /// follow.
    public var attach: [Part: String] = [:]
    /// What of Bikar's own rider the armour stands in for (`hides`: AGENTS.md, "Armour"): `rider`, its body, thighs
    /// and shins not drawn wherever the armour covers them (`covers`). Nil: the rider is drawn under the armour.
    public var hides: Hides?
    /// Models from the map's models/ drawn in place of Bikar's bike and shoes (`gear`: AGENTS.md, "Armour"), under armour
    /// that `hides` the rider.
    public var gear: [Gear: String] = [:]

    /// What of the bike a skin can bring its own model for: the bike itself (its frame, bars and saddle, in the rider's
    /// frame), a wheel (on both axles, turning about its origin), the crank (at the bottom bracket) and a shoe (on both
    /// pedals).
    public enum Gear: String, CaseIterable, Hashable, Sendable {
        case bike, wheel, crank, shoe
    }

    /// The parts of Bikar's rider a skin can attach a model to: the helmet, torso, shoulders and forearms are fixed to
    /// the body (in the rider's frame); the thighs and shins follow the pedalling legs (each in its own bone's frame).
    public enum Part: String, CaseIterable, Hashable, Sendable {
        case helmet, torso
        case shoulderLeft = "shoulder-left", shoulderRight = "shoulder-right"
        case forearmLeft = "forearm-left", forearmRight = "forearm-right"
        case thighLeft = "thigh-left", thighRight = "thigh-right"
        case shinLeft = "shin-left", shinRight = "shin-right"
    }

    /// What a skin's armour can stand in for (`hides`).
    public enum Hides: String, CaseIterable, Hashable, Sendable {
        case rider
    }

    /// The pieces of Bikar's rider armour can stand in for: its body (head, torso, arms and hands, one mesh) and each
    /// thigh and shin. Its shoes and its bike always show.
    public enum Piece: String, CaseIterable, Hashable, Sendable {
        case body
        case thighLeft = "thigh-left", thighRight = "thigh-right", shinLeft = "shin-left", shinRight = "shin-right"
    }

    /// The parts that together cover the body: all six are needed before it can go.
    public static let bodyParts: Set<Part> = [.helmet, .torso, .shoulderLeft, .shoulderRight, .forearmLeft, .forearmRight]

    /// The pieces of Bikar's rider that armour on `parts` covers, so a skin that `hides` the rider can leave them out:
    /// the body only under all six of the helmet, torso, shoulders and forearms; a thigh or shin under its own part.
    /// Anything else stays drawn, so no rider is ever left without a body.
    public static func covers(_ parts: Set<Part>) -> Set<Piece> {
        var out: Set<Piece> = []
        if bodyParts.isSubset(of: parts) { out.insert(.body) }
        let legs: [(Part, Piece)] = [(.thighLeft, .thighLeft), (.thighRight, .thighRight), (.shinLeft, .shinLeft), (.shinRight, .shinRight)]
        for (part, piece) in legs where parts.contains(part) { out.insert(piece) }
        return out
    }

    /// A skin's attachments together: at most this many triangles in full, in their far versions (15 to 60 m off) and
    /// in their distant ones (beyond 60 m).
    public static let maxAttachTriangles = 2_500
    public static let maxAttachFarTriangles = 500
    public static let maxAttachDistantTriangles = 250
    /// A skin's gear together, both wheels and both shoes counted: in full, in its far versions and in its distant ones.
    public static let maxGearTriangles = 2_000
    public static let maxGearFarTriangles = 400
    public static let maxGearDistantTriangles = 160

    /// The designs a skin may name: the kit's catalogue (`JerseyCatalogue.shared`), or the names every version knows.
    static var patterns: [JerseyPattern] {
        let c = JerseyCatalogue.shared
        return c.isEmpty ? JerseyPattern.known090 : c.designs.map(\.id)
    }

    /// Reads one skin file. `textures` is the map's texture file names.
    public static func read(_ data: Data, id: String, textures: Set<String>, limits: MapWadLimits = .standard) -> (MapSkin?, [MapIssue]) {
        let path = "skins/\(id).json"
        guard data.count <= limits.skinBytes else { return (nil, [.error(path, "is \(data.count.formatted()) bytes; at most \(limits.skinBytes.formatted())")]) }
        let v: JSONValue
        do { v = try JSONValue.parse(data, limits: JSONValue.ParseLimits(depth: 4, values: 200, stringBytes: 256)) } catch {
            return (nil, [.error(path, "isn't valid JSON (\(error))")])
        }
        var issues: [MapIssue] = []
        do {
            var o = try JSONFields(v, "")
            let name = try o.string("name")
            if let p = MapText.problem(name, .title) { throw MapDecodeError(path: "name", message: p) }
            guard let color = try o.colour("color") else { throw MapDecodeError(path: "color", message: "is missing (it's required)") }
            var s = MapSkin(id: id, name: name, color: color)
            if let p = try o.optString("pattern") {
                if let old = JerseyPattern(rawValue: p), JerseyPattern.known090.contains(old), !patterns.contains(old) {
                    // A name from 0.9.0 that Bikar's kit hasn't got (`rainbow`): the plain jersey, as on riders.
                    issues.append(.warning("\(path) pattern", "“\(p)” is no longer one of Bikar's jerseys; the skin wears the plain one"))
                } else {
                    guard let pattern = JerseyPattern(rawValue: p), patterns.contains(pattern) else {
                        throw MapDecodeError(path: "pattern", message: "“\(p)” isn't one of \(patterns.map(\.rawValue).joined(separator: ", "))")
                    }
                    s.pattern = pattern
                }
            }
            s.accent = try o.colour("accent")
            s.helmet = try o.colour("helmet")
            s.shorts = try o.colour("shorts")
            s.socks = try o.colour("socks")
            s.shoes = try o.colour("shoes")
            s.bike = try o.colour("bike")
            s.skin = try o.colour("skin")
            s.jerseyTexture = try o.optString("jerseyTexture")
            if let t = s.jerseyTexture, !textures.contains(t) { throw MapDecodeError(path: "jerseyTexture", message: "“\(t)” isn't in textures/") }
            s.jerseyTint = try o.optString("jerseyTint")
            if let t = s.jerseyTint, !textures.contains(t) { throw MapDecodeError(path: "jerseyTint", message: "“\(t)” isn't in textures/") }
            if let a = o.value("attach") {
                var f = try JSONFields(a, "attach")
                for part in Part.allCases {
                    guard let model = try f.optString(part.rawValue) else { continue }
                    guard MapWad.isName(model) else { throw MapDecodeError(path: f.at(part.rawValue), message: "“\(model)” isn't a model's name in models/") }
                    s.attach[part] = model
                }
                if let k = f.unknownKeys().first {
                    throw MapDecodeError(path: f.at(k), message: "isn't a part: \(Part.allCases.map(\.rawValue).joined(separator: ", "))")
                }
            }
            if let h = try o.optString("hides") {
                guard let hides = Hides(rawValue: h) else {
                    throw MapDecodeError(path: "hides", message: "“\(h)” isn't one of \(Hides.allCases.map(\.rawValue).joined(separator: ", "))")
                }
                s.hides = hides
            }
            if let g = o.value("gear") {
                var f = try JSONFields(g, "gear")
                for piece in Gear.allCases {
                    guard let model = try f.optString(piece.rawValue) else { continue }
                    guard MapWad.isName(model) else { throw MapDecodeError(path: f.at(piece.rawValue), message: "“\(model)” isn't a model's name in models/") }
                    s.gear[piece] = model
                }
                // (A piece a later version knows is left out, not refused.)
                for k in f.unknownKeys() { issues.append(.warning("\(path) \(f.at(k))", "isn't a piece this version of Bikar knows; it's ignored")) }
            }
            for k in o.unknownKeys() { issues.append(.warning("\(path) \(k)", "isn't a field this version of Bikar knows; it's ignored")) }
            return (s, issues)
        } catch let e as MapDecodeError {
            return (nil, issues + [.error("\(path) \(e.path)", e.message)])
        } catch {
            return (nil, issues + [.error(path, "\(error)")])
        }
    }
}

/// One of the bots who ride a map: cast.json's `riders` (AGENTS.md, "cast.json").
public struct MapCastRider: Hashable, Sendable {
    public var id: String
    public var name: String
    public var emoji: String
    /// A skin in skins/, by name.
    public var skin: String?
    public var specialty: Specialty
    public var personality: Personality
    public var strength = 1.0
    public var aggression = 0.5
    public var chattiness = 0.5
    public var bio = ""
    /// Extra lines by event (`BanterEvent`'s names), added to the personality's own.
    public var lines: [String: [String]] = [:]

    /// The specialties a map may name, as AGENTS.md writes them.
    public static let specialties: [String: Specialty] = [
        "climber": .climber, "sprinter": .sprinter, "rouleur": .rouleur, "puncheur": .puncheur, "all-rounder": .allRounder,
        "time-trialist": .timeTrialist, "diesel": .diesel, "breakaway": .breakaway,
    ]
    /// The events a map's lines can be for.
    public static let events: Set<String> = [
        "warmup", "start", "passedYou", "youPassed", "climbAhead", "attack", "coverAttack", "cracked", "leading", "trailing",
        "halfway", "finalKm", "beatYou", "lostToYou", "segmentTaken", "segmentLost", "powerUp", "leadOut", "forkAhead", "idle",
    ]
    /// What a line may fill in.
    public static let placeholders: Set<String> = ["user", "gap", "grade", "len", "cad", "left"]
    public static let linesPerEvent = 20
    public static let lineLength = 140
    public static let bioLength = 200

    /// Reads cast.json. `skins` is the map's skin names.
    public static func read(_ data: Data, skins: Set<String>, limits: MapWadLimits = .standard) -> ([MapCastRider], [MapIssue]) {
        let path = "cast.json"
        guard data.count <= limits.castBytes else { return ([], [.error(path, "is \(data.count.formatted()) bytes; at most \(limits.castBytes.formatted())")]) }
        let v: JSONValue
        do { v = try JSONValue.parse(data, limits: JSONValue.ParseLimits(depth: 6, values: 100_000, stringBytes: 1024)) } catch {
            return ([], [.error(path, "isn't valid JSON (\(error))")])
        }
        var issues: [MapIssue] = []
        var out: [MapCastRider] = []
        do {
            var o = try JSONFields(v, "")
            var ids = Set<String>()
            let riders = try o.list("riders") { v, p -> MapCastRider in
                var f = try JSONFields(v, p)
                let id = try f.string("id")
                guard MapText.isIdentifier(id) else { throw MapDecodeError(path: f.at("id"), message: "“\(id)” isn't allowed: 2–40 of a–z, 0–9 and hyphens") }
                guard ids.insert(id).inserted else { throw MapDecodeError(path: f.at("id"), message: "“\(id)” is used by two riders") }
                let name = try f.string("name")
                if let problem = riderNameProblem(name) { throw MapDecodeError(path: f.at("name"), message: problem) }
                let emoji = try f.string("emoji")
                guard isEmoji(emoji) else { throw MapDecodeError(path: f.at("emoji"), message: "“\(emoji)” isn't one emoji") }
                guard !isRude(emoji) else { throw MapDecodeError(path: f.at("emoji"), message: "“\(emoji)” isn't an emoji a rider can have") }
                let sp = try f.string("specialty")
                guard let specialty = specialties[sp] else {
                    throw MapDecodeError(path: f.at("specialty"), message: "“\(sp)” isn't one of \(specialties.keys.sorted().joined(separator: ", "))")
                }
                let pe = try f.string("personality")
                guard let personality = Personality(rawValue: pe) else {
                    throw MapDecodeError(path: f.at("personality"), message: "“\(pe)” isn't one of roaster, friendly, hype, coach, deadpan, rival, chaotic, philosopher")
                }
                var r = MapCastRider(id: id, name: name, emoji: emoji, specialty: specialty, personality: personality)
                r.skin = try f.optString("skin")
                if let s = r.skin, !skins.contains(s) { throw MapDecodeError(path: f.at("skin"), message: "“\(s)” isn't in skins/ (skins/\(s).json)") }
                r.strength = try f.ranged("strength", 0.8, 1.2) ?? 1
                r.aggression = try f.ranged("aggression", 0, 1) ?? 0.5
                r.chattiness = try f.ranged("chattiness", 0, 1) ?? 0.5
                r.bio = try f.optString("bio") ?? ""
                if let problem = MapText.problem(r.bio, .blurb) { throw MapDecodeError(path: f.at("bio"), message: problem) }
                if r.bio.count > bioLength { throw MapDecodeError(path: f.at("bio"), message: "\(bioLength) characters at most (this is \(r.bio.count))") }
                if let lv = f.value("lines") {
                    guard case .object(let events) = lv else { throw MapDecodeError(path: f.at("lines"), message: "expected an object of events, each a list of lines") }
                    guard events.count <= 64 else { throw MapDecodeError(path: f.at("lines"), message: "too many events") }
                    for event in events.keys.sorted() {
                        let q = "\(f.at("lines")).\(event)"
                        let list = try JSONValue.list(events[event]!, q, JSONValue.string)
                        guard MapCastRider.events.contains(event) else {
                            issues.append(.warning("\(path) \(q)", "isn't an event this version knows; its lines are ignored"))
                            continue
                        }
                        guard list.count <= linesPerEvent else { throw MapDecodeError(path: q, message: "at most \(linesPerEvent) lines an event") }
                        for (i, line) in list.enumerated() {
                            if let problem = lineProblem(line) { throw MapDecodeError(path: "\(q)[\(i)]", message: problem) }
                        }
                        r.lines[event] = list
                    }
                }
                for k in f.unknownKeys() { issues.append(.warning("\(path) \(f.at(k))", "isn't a field this version of Bikar knows; it's ignored")) }
                return r
            }
            guard riders.count <= limits.castRiders else { throw MapDecodeError(path: "riders", message: "at most \(limits.castRiders) riders; this has \(riders.count)") }
            out = riders
            for k in o.unknownKeys() { issues.append(.warning("\(path) \(k)", "isn't a field this version of Bikar knows; it's ignored")) }
        } catch let e as MapDecodeError {
            return ([], issues + [.error("\(path) \(e.path)", e.message)])
        } catch {
            return ([], issues + [.error(path, "\(error)")])
        }
        return (out, issues)
    }

    /// A rider's name: the rider-name rules exactly (`NameRules`).
    public static func riderNameProblem(_ name: String) -> String? { NameRules.check(name)?.message }

    /// A bot's line: up to 140 characters under the blurb rules, with `{user}`-style placeholders.
    public static func lineProblem(_ line: String) -> String? {
        guard !line.isEmpty else { return "can't be empty" }
        guard line.count <= lineLength else { return "\(lineLength) characters at most (this is \(line.count))" }
        var plain = ""
        var rest = Substring(line)
        while let open = rest.firstIndex(of: "{") {
            plain += rest[..<open]
            guard let close = rest[open...].firstIndex(of: "}") else { return "a “{” with no “}”" }
            let key = String(rest[rest.index(after: open)..<close])
            guard placeholders.contains(key) else { return "{\(key)} isn't something a line can fill in ({user}, {gap}, {grade}, {len}, {cad}, {left})" }
            plain += "X"
            rest = rest[rest.index(after: close)...]
        }
        plain += rest
        if plain.contains("}") { return "a “}” with no “{”" }
        if let problem = MapText.problem(plain, .blurb) { return problem }
        // A word split by a placeholder ("fu{gap}ck") is read with the placeholder left out too.
        var joined = line
        for key in placeholders { joined = joined.replacingOccurrences(of: "{\(key)}", with: "") }
        if MapText.isOffensive(joined, whole: false) { return "has a word Bikar doesn't allow" }
        return nil
    }

    /// Emoji no rider of a map may have: a rude gesture, an adults-only sign.
    public static let rudeEmoji: Set<Unicode.Scalar> = ["\u{1F595}", "\u{1F51E}"]

    public static func isRude(_ emoji: String) -> Bool { emoji.unicodeScalars.contains { rudeEmoji.contains($0) } }

    /// One emoji (with its modifiers and joiners), nothing else.
    public static func isEmoji(_ s: String) -> Bool {
        guard s.count == 1, let first = s.unicodeScalars.first, first.value > 0x7F, s.unicodeScalars.count <= 16 else { return false }
        return s.unicodeScalars.allSatisfy { $0.properties.isEmoji || $0.value == 0xFE0F || $0.value == 0x200D || (0xE0020...0xE007F).contains($0.value) }
    }
}

// MARK: - Riding them

extension MapSkin {
    /// The kit it puts on Bikar's rider: its pattern and colours, and Bikar's own for any it leaves out (the helmet in
    /// the jersey's colour).
    public var kit: Kit {
        var k = Kit()
        k.pattern = pattern
        k.colorHex = color
        k.accentHex = accent ?? 0xFFFFFF
        k.helmetHex = helmet ?? color
        if let shorts { k.shortsHex = shorts }
        if let socks { k.socksHex = socks }
        if let shoes { k.shoesHex = shoes }
        if let bike { k.bikeHex = bike }
        if let skin { k.skinHex = skin }
        return k
    }

    /// The colour that names it on screen (the chat, the name tags): the brighter of its jersey and accent.
    public var nameColour: UInt32 {
        func lum(_ c: UInt32) -> Double { 0.2126 * Double(c >> 16 & 0xFF) + 0.7152 * Double(c >> 8 & 0xFF) + 0.0722 * Double(c & 0xFF) }
        guard let accent, lum(accent) > lum(color), lum(color) < 110 else { return color }
        return accent
    }
}

extension MapCastRider {
    /// Ids a map's rider goes by among the bots: its own, kept apart from Bikar's riders'.
    public var botID: String { "cast-" + id }

    /// The rider as one of the bots: its name, emoji, kit (`skin`), specialty, personality and numbers, its bio, its
    /// lines said beside its personality's own, and the voice of Bikar's first rider of that personality.
    public func bot(skin: MapSkin?, index: Int = 0) -> BotProfile {
        let voice = BotProfile.roster.first { $0.personality == personality } ?? BotProfile.roster[0]
        var p = BotProfile(
            id: botID, name: name, short: name, emoji: emoji,
            colorHex: skin?.nameColour ?? Kit.colors[index % Kit.colors.count],
            specialty: specialty, personality: personality, bio: bio,
            strength: strength, aggression: aggression, chattiness: chattiness,
            voiceLanguage: voice.voiceLanguage, voicePitch: voice.voicePitch, voiceRate: voice.voiceRate,
            preferredVoices: voice.preferredVoices, signature: [])
        p.kokoroVoice = voice.kokoroVoice
        p.kokoroSpeed = voice.kokoroSpeed
        p.pattern = skin?.pattern ?? .solid
        p.kit = skin?.kit
        p.jerseyTexture = skin?.jerseyTexture
        p.jerseyTint = skin?.jerseyTint
        p.attach = skin?.attach ?? [:]
        p.hides = skin?.hides
        p.gear = skin?.gear ?? [:]
        p.lines = lines
        return p
    }
}

extension RouteDesign {
    /// The bots of a solo ride on a map with a cast: its riders in the cast's order, as many as the ride would have
    /// had (`count`), the whole cast at most. Empty for a map without a cast (the rider's own choice stands).
    public func castBots(count: Int) -> [BotProfile] {
        guard !cast.isEmpty, count > 0 else { return [] }
        let skins = Dictionary(self.skins.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return cast.prefix(count).enumerated().map { i, r in r.bot(skin: r.skin.flatMap { skins[$0] }, index: i) }
    }

    /// The skin you ride in on a map that dresses its riders (theme.json's `youWear`).
    public var yourSkin: MapSkin? { theme?.youWear.flatMap { you in skins.first { $0.id == you } } }

    /// The skin anyone else rides in there, who has none from the cast: one of the map's, chosen by their ID (a rider's
    /// key, a bot's name), so it's theirs on every ride and every phone. Never yours, unless it's the map's only one. Nil
    /// on a map that doesn't dress its riders.
    public func skin(forRider id: String) -> MapSkin? {
        guard let yours = yourSkin else { return nil }
        let rest = skins.filter { $0.id != yours.id }
        // (The hash's middle bits: its lowest barely mix.)
        return rest.isEmpty ? yours : rest[(id.hashValueStable >> 20) % rest.count]
    }

    /// Whether every rider keeps their own kit everywhere on this map: it brings skins of its own, so the countries'
    /// own dressing (a pressure suit on Mars, a light-cycle in the Neon Quarter) is off.
    public var ridersKeepKit: Bool { !skins.isEmpty }
}
