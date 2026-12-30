import Foundation

// MARK: - Traits

/// How a bot races, as six numbers from 0 to 1. Its style (climber, sprinter…) says where it's strong; its traits
/// say what it does about it: when it attacks, whether it chases, how deep it digs, whether it remembers you.
/// Every device knows a bot's traits without being told: a cast member's are in the app (`BotCast`), and any other
/// bot's come from its key (`seeded`).
public struct BotTraits: Codable, Hashable, Sendable {
    /// Low: waits for the finish. High: attacks often.
    public var aggression: Double
    /// Low: goes at the first chance. High: waits for the hard part of the course.
    public var patience: Double
    /// Low: sits up when it starts to hurt. High: empties the tank to make a move stick.
    public var nerve: Double
    /// Low: never takes a turn. High: pulls long turns and chases breaks.
    public var workRate: Double
    /// Low: ignores who attacked. High: marks the rider who beat it last time.
    public var grudge: Double
    /// Low: goes too early, misses splits, covers moves it can't hold. High: reads the race well.
    public var craft: Double

    /// From six digits 0–9, "738254": aggression, patience, nerve, work rate, grudge, craft.
    public init(_ digits: String) {
        let v = digits.compactMap { $0.wholeNumberValue }.map { Double($0) / 9 }
        func at(_ i: Int) -> Double { i < v.count ? v[i] : 0.5 }
        self.init(aggression: at(0), patience: at(1), nerve: at(2), workRate: at(3), grudge: at(4), craft: at(5))
    }

    public init(aggression: Double, patience: Double, nerve: Double, workRate: Double, grudge: Double, craft: Double) {
        self.aggression = aggression.clamped(0, 1)
        self.patience = patience.clamped(0, 1)
        self.nerve = nerve.clamped(0, 1)
        self.workRate = workRate.clamped(0, 1)
        self.grudge = grudge.clamped(0, 1)
        self.craft = craft.clamped(0, 1)
    }

    /// A bot outside the cast: traits from its key, the same on every device.
    public static func seeded(_ key: Data, style: BotStyle) -> BotTraits {
        var rng = SeededRNG(seed: UInt64(truncatingIfNeeded: "\(key.hex)|traits".hashValueStable))
        func r(_ mid: Double) -> Double { (mid + Double.random(in: -0.35...0.35, using: &rng)).clamped(0.02, 0.98) }
        let (a, p, n, w): (Double, Double, Double, Double) = switch style {
        case .climber: (0.55, 0.6, 0.6, 0.4)
        case .sprinter: (0.35, 0.75, 0.7, 0.25)
        case .rouleur: (0.4, 0.55, 0.55, 0.75)
        case .puncheur: (0.65, 0.45, 0.65, 0.45)
        case .timeTrialist: (0.2, 0.7, 0.5, 0.75)
        case .allRounder: (0.5, 0.55, 0.55, 0.55)
        case .pace: (0.0, 1.0, 0.3, 0.9)
        }
        return BotTraits(aggression: style == .pace ? 0 : r(a), patience: r(p), nerve: r(n), workRate: r(w), grudge: r(0.5), craft: r(0.6))
    }

    public var archetype: BotArchetype { BotArchetype.of(self) }

    /// The six as (name, value) pairs, for the rider sheet's bars.
    public var bars: [(String, Double)] {
        [("Aggression", aggression), ("Patience", patience), ("Nerve", nerve), ("Work rate", workRate), ("Grudge", grudge), ("Race craft", craft)]
    }
}

/// The kind of racer a bot's traits add up to, shown on its rider sheet and in the colour of its visor.
public enum BotArchetype: String, CaseIterable, Codable, Sendable {
    case terrier, gambler, wheelSucker, metronome, workhorse, diesel, schemer, opportunist

    public static func of(_ t: BotTraits) -> BotArchetype {
        if t.aggression >= 0.65 && t.patience < 0.4 { return .terrier }
        if t.nerve >= 0.7 && t.craft < 0.45 { return .gambler }
        if t.workRate < 0.3 && t.craft >= 0.6 { return .wheelSucker }
        if t.aggression < 0.2 { return .metronome }
        if t.workRate >= 0.75 && t.aggression < 0.5 { return .workhorse }
        if t.patience >= 0.75 && t.nerve >= 0.55 && t.workRate >= 0.5 { return .diesel }
        if t.craft >= 0.7 && t.patience >= 0.6 { return .schemer }
        return .opportunist
    }

    public var title: String {
        switch self {
        case .terrier: tr("Terrier", comment: "A bot's racing character: attacks again and again. Short.")
        case .gambler: tr("Gambler", comment: "A bot's racing character: all in on one move. Short.")
        case .wheelSucker: tr("Wheel-sucker", comment: "A bot's racing character: never takes a turn at the front. Short.")
        case .metronome: tr("Metronome", comment: "A bot's racing character: rides its own steady pace. Short.")
        case .workhorse: tr("Workhorse", comment: "A bot's racing character: does the work at the front. Short.")
        case .diesel: tr("Diesel", comment: "A bot's racing character: slow to start, strongest late. Short.")
        case .schemer: tr("Schemer", comment: "A bot's racing character: waits for the right moment. Short.")
        case .opportunist: tr("Opportunist", comment: "A bot's racing character. Short.")
        }
    }

    public var blurb: String {
        switch self {
        case .terrier: tr("Attacks early and often, and keeps coming back")
        case .gambler: tr("Goes all in on one move, sometimes too soon")
        case .wheelSucker: tr("Never pulls, always there at the finish")
        case .metronome: tr("Rides its own pace and lets the race come to it")
        case .workhorse: tr("Does the turns at the front and chases everything")
        case .diesel: tr("Slow to wake up, strongest at the end")
        case .schemer: tr("Waits, watches, then picks the moment")
        case .opportunist: tr("Follows the right wheel and jumps when it's handed a chance")
        }
    }

    public var symbol: String {
        switch self {
        case .terrier: "hare.fill"
        case .gambler: "dice.fill"
        case .wheelSucker: "arrow.down.right.and.arrow.up.left"
        case .metronome: "metronome.fill"
        case .workhorse: "figure.strengthtraining.traditional"
        case .diesel: "flame.fill"
        case .schemer: "eye.fill"
        case .opportunist: "sparkles"
        }
    }

    /// The robot's visor colour.
    public var visor: UInt32 {
        switch self {
        case .terrier: 0xFF2E4D
        case .gambler: 0xFF8A3D
        case .wheelSucker: 0x8B5CFF
        case .metronome: 0x9AA6FF
        case .workhorse: 0x3DFF9A
        case .diesel: 0xFFD166
        case .schemer: 0x22E4FF
        case .opportunist: 0xFF4FD8
        }
    }
}

// MARK: - The cast

/// One of Bikar's bot characters. The same character on every device and whoever runs it: "Mara Bot" is a
/// climber who waits for the steep part, with her own kit, voice and temper, whether a Bikar Server or a rider's
/// phone is riding her. That's what lets you have a rival in a bot and a record against it.
public struct CastMember: Identifiable, Hashable, Sendable {
    public let id: String
    /// "Mara" (the bot is "Mara Bot").
    public let first: String
    /// Flag code, as `FlagChoice` knows it.
    public let flag: String
    public let gender: RiderGender?
    public let style: BotStyle
    public let traits: BotTraits
    public let personality: Personality
    public let jersey: UInt32
    public let pattern: JerseyPattern
    /// The solo rival this is (for their lines and voice), if any.
    public let profile: String?

    public var name: String { BotNames.name(first) }
    public var archetype: BotArchetype { traits.archetype }

    /// Who speaks its lines: its solo rival's profile, or one made for it (its voice, personality and colour).
    public var voice: BotProfile {
        if let p = profile.flatMap(BotProfile.find) { return p }
        let specialty: Specialty = switch style {
        case .climber: .climber
        case .sprinter: .sprinter
        case .rouleur, .pace: .rouleur
        case .puncheur: .puncheur
        case .timeTrialist: .timeTrialist
        case .allRounder: .allRounder
        }
        return BotProfile(id: "cast-\(id)", name: name, short: first, emoji: "", colorHex: jersey, specialty: specialty,
                          personality: personality, bio: "", strength: 1, aggression: traits.aggression, chattiness: 0.8,
                          voiceLanguage: "en-GB", voicePitch: 1, voiceRate: 0.5, preferredVoices: [], signature: [],
                          pattern: pattern, kokoroVoice: kokoroVoice, kokoroSpeed: 0.92 + Float(traits.aggression) * 0.16)
    }

    /// The Kokoro voice it speaks in (a solo rival's own, otherwise one for its gender picked by its id).
    public var kokoroVoice: String {
        if let p = profile.flatMap(BotProfile.find) { return p.kokoroVoice }
        let pool = gender == .woman ? ["af_heart", "af_bella", "af_sky", "bf_emma", "bf_isabella", "bf_alice"]
            : ["am_michael", "am_eric", "am_onyx", "bm_george", "bm_lewis", "bm_daniel", "bm_fable"]
        return pool[abs(id.hashValueStable) % pool.count]
    }
}

public enum BotCast {
    /// The whole cast: the twelve solo rivals, then 52 more.
    public static let all: [CastMember] = roster + others

    public static func find(_ id: String) -> CastMember? { byID[id] }
    /// `find` as a function value, for optional chains.
    public static func member(_ id: String) -> CastMember? { byID[id] }
    /// The cast member with this bot name ("Mara Bot"), for fleet bots made before bots knew their cast.
    public static func find(name: String) -> CastMember? { byName[name] }

    private static let byID = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
    private static let byName = Dictionary(uniqueKeysWithValues: all.map { ($0.name, $0) })

    /// The traits of any bot from its card: the cast member's, else seeded from its key.
    public static func traits(cast: String?, key: Data, style: BotStyle) -> BotTraits {
        cast.flatMap(member)?.traits ?? BotTraits.seeded(key, style: style)
    }

    private static func m(_ id: String, _ first: String, _ flag: String, _ g: RiderGender?, _ style: BotStyle, _ traits: String,
                          _ p: Personality, _ jersey: UInt32, _ pattern: JerseyPattern, profile: String? = nil) -> CastMember {
        CastMember(id: id, first: first, flag: flag, gender: g, style: style, traits: BotTraits(traits), personality: p,
                   jersey: jersey, pattern: pattern, profile: profile)
    }

    /// The solo rivals, with traits to match the riders they are.
    private static let roster: [CastMember] = BotProfile.roster.map { p in
        let traits: String = switch p.id {
        case "mara": "656387"
        case "sven": "353828"
        case "rocco": "478176"
        case "camille": "264618"
        case "gus": "385625"
        case "unit7": "085705"
        case "nadia": "645385"
        case "lotte": "817543"
        case "dex": "354947"
        case "yuki": "475416"
        case "hal": "828565"
        case "ines": "747354"
        default: "555555"
        }
        return CastMember(id: p.id, first: p.short, flag: BotNames.flagCode(for: p), gender: p.gender, style: BotStyle(p.specialty),
                          traits: BotTraits(traits), personality: p.personality, jersey: p.colorHex, pattern: p.pattern, profile: p.id)
    }

    /// Made once from a seeded script and kept here, so they never change: id, name, flag, gender, style, traits
    /// (aggression, patience, nerve, work rate, grudge, craft, 0–9), personality, jersey and pattern.
    private static let others: [CastMember] = [
        m("sara", "Sara", "AU", .woman, .climber, "657115", .roaster, 0xFFD166, .chevrons),
        m("rosa", "Rosa", "GB", .woman, .allRounder, "374575", .friendly, 0xFFE14D, .chevrons),
        m("lena", "Lena", "NZ", .woman, .puncheur, "345388", .hype, 0xB8E0FF, .flames),
        m("hugo", "Hugo", "CA", .man, .sprinter, "446224", .coach, 0x22E4FF, .chevrons),
        m("omar", "Omar", "FR", .man, .rouleur, "403924", .deadpan, 0x118AB2, .lightning),
        m("otto", "Otto", "NZ", .man, .climber, "446254", .rival, 0xFF2E88, .solid),
        m("zac", "Zac", "IE", .man, .sprinter, "488138", .chaotic, 0x9AA6FF, .checker),
        m("rhys", "Rhys", "CH", .man, .rouleur, "643977", .philosopher, 0xFFB020, .checker),
        m("max", "Max", "JP", .man, .puncheur, "348607", .roaster, 0xFF7A59, .solid),
        m("joel", "Joel", "CH", .man, .rouleur, "464789", .friendly, 0x2BE0A8, .lightning),
        m("noor", "Noor", "AT", .woman, .allRounder, "574443", .hype, 0xFFE14D, .checker),
        m("quinn", "Quinn", "CH", .woman, .allRounder, "354387", .coach, 0x3DB8FF, .solid),
        m("kai", "Kai", "CH", .man, .allRounder, "369432", .deadpan, 0x3DB8FF, .flames),
        m("uma", "Uma", "PL", .woman, .sprinter, "194424", .rival, 0x3DB8FF, .lightning),
        m("iris", "Iris", "GB", .woman, .allRounder, "256505", .chaotic, 0xFF7A59, .lightning),
        m("bea", "Bea", "US", .woman, .puncheur, "717324", .philosopher, 0x9AA6FF, .stripes),
        m("milo", "Milo", "NO", .man, .timeTrialist, "174720", .roaster, 0xEF476F, .chevrons),
        m("nia", "Nia", "DE", .woman, .rouleur, "266765", .friendly, 0xE02A2A, .stripes),
        m("jack", "Jack", "SE", .man, .allRounder, "446354", .hype, 0x8B5CFF, .lightning),
        m("dan", "Dan", "ES", .man, .climber, "546263", .coach, 0x2BE0A8, .flames),
        m("ava", "Ava", "NO", .woman, .rouleur, "536553", .deadpan, 0x1A1A22, .lightning),
        m("lia", "Lia", "CO", .woman, .rouleur, "289716", .rival, 0xE02A2A, .stripes),
        m("vera", "Vera", "DE", .woman, .allRounder, "644473", .chaotic, 0xFF7A59, .flames),
        m("gina", "Gina", "DK", .woman, .rouleur, "165687", .philosopher, 0xE02A2A, .lightning),
        m("yara", "Yara", "DK", .woman, .timeTrialist, "251988", .roaster, 0x06D6A0, .stripes),
        m("bram", "Bram", "CH", .man, .climber, "647148", .friendly, 0xB8E0FF, .chevrons),
        m("theo", "Theo", "NL", .man, .sprinter, "359256", .hype, 0x3DFF9A, .solid),
        m("emil", "Emil", "JP", .man, .allRounder, "755673", .coach, 0xE02A2A, .stripes),
        m("eva", "Eva", "GB-WLS", .woman, .puncheur, "856568", .deadpan, 0x5CFFB0, .lightning),
        m("tara", "Tara", "NL", .woman, .climber, "569697", .rival, 0xFFB020, .lightning),
        m("ida", "Ida", "AT", .woman, .rouleur, "558668", .chaotic, 0x7B2CBF, .flames),
        m("cleo", "Cleo", "IT", .woman, .sprinter, "169426", .philosopher, 0xFF6A1A, .solid),
        m("cai", "Cai", "GB-SCT", .man, .sprinter, "398254", .roaster, 0xEF476F, .flames),
        m("vik", "Vik", "PT", .man, .puncheur, "533294", .friendly, 0xB8E0FF, .flames),
        m("wes", "Wes", "SI", .man, .climber, "043487", .hype, 0xE02A2A, .flames),
        m("elin", "Elin", "SI", .woman, .timeTrialist, "274597", .coach, 0xB8E0FF, .chevrons),
        m("sam", "Sam", "DE", .man, .puncheur, "556102", .deadpan, 0x8B5CFF, .lightning),
        m("hans", "Hans", "CO", .man, .puncheur, "557757", .rival, 0xB8E0FF, .stripes),
        m("ugo", "Ugo", "DK", .man, .timeTrialist, "483727", .chaotic, 0x9AA6FF, .chevrons),
        m("zoe", "Zoe", "IT", .woman, .sprinter, "036636", .philosopher, 0x1A1A22, .solid),
        m("ben", "Ben", "CA", .man, .puncheur, "636306", .roaster, 0xC6FF3D, .chevrons),
        m("kofi", "Kofi", "GB-SCT", .man, .puncheur, "518735", .friendly, 0xFF7A59, .flames),
        m("jonas", "Jonas", "NO", .man, .climber, "672340", .hype, 0x22E4FF, .checker),
        m("pia", "Pia", "IT", .woman, .climber, "985275", .coach, 0xFF2E88, .solid),
        m("pablo", "Pablo", "IT", .man, .timeTrialist, "033869", .deadpan, 0x118AB2, .solid),
        m("greta", "Greta", "NO", .woman, .climber, "846375", .rival, 0xEF476F, .checker),
        m("luca", "Luca", "GB-WLS", .man, .allRounder, "454581", .chaotic, 0xE02A2A, .lightning),
        m("finn", "Finn", "DE", .man, .allRounder, "658326", .philosopher, 0xFF6A1A, .lightning),
        m("dani", "Dani", "DE", .woman, .allRounder, "595875", .roaster, 0xF77F00, .solid),
        m("aled", "Aled", "GB-WLS", .man, .rouleur, "182645", .friendly, 0xFF6A1A, .solid),
        m("sol", "Sol", "AT", .woman, .sprinter, "589372", .hype, 0x2BE0A8, .checker),
        m("dora", "Dora", "GB-WLS", .woman, .sprinter, "674461", .coach, 0x7B2CBF, .flames),
    ]
}
