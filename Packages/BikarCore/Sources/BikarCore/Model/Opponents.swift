import Foundation

public enum Specialty: String, Codable, Sendable {
    case climber, rouleur, sprinter, allRounder, diesel, timeTrialist, puncheur, breakaway

    public var title: String {
        switch self {
        case .climber: tr("Climber", comment: "A rider's specialty: best uphill. Short.")
        case .rouleur: tr("Rouleur", comment: "A rider's specialty: strong on flat and rolling roads. Short.")
        case .sprinter: tr("Sprinter", comment: "A rider's specialty. Short.")
        case .allRounder: tr("All-rounder", comment: "A rider's specialty: good everywhere. Short.")
        case .diesel: tr("Diesel", comment: "A rider's specialty: slow to start, strongest late on. Short.")
        case .timeTrialist: tr("Time-trialist", comment: "A rider's specialty: strong against the clock. Short.")
        case .puncheur: tr("Puncheur", comment: "A rider's specialty: best on short, steep climbs. Short.")
        case .breakaway: tr("Breakaway artist", comment: "A rider's specialty: attacks early to ride away from the bunch. Short.")
        }
    }

    public var symbol: String {
        switch self {
        case .climber: "mountain.2.fill"
        case .rouleur: "wind"
        case .sprinter: "bolt.fill"
        case .allRounder: "circle.hexagongrid.fill"
        case .diesel: "flame.fill"
        case .timeTrialist: "stopwatch.fill"
        case .puncheur: "arrow.up.right"
        case .breakaway: "figure.run"
        }
    }

    public var strength: String {
        switch self {
        case .climber: tr("Flies uphill, loses time on the flat")
        case .rouleur: tr("A train on the flat, suffers on climbs")
        case .sprinter: tr("Explodes on hard efforts and the finish")
        case .allRounder: tr("Steady everywhere, hard to shake")
        case .diesel: tr("Slow to start, strongest late on")
        case .timeTrialist: tr("Relentless on the flat, no surges")
        case .puncheur: tr("Short steep climbs are their thing")
        case .breakaway: tr("Goes early and hopes it sticks")
        }
    }
}

public enum Personality: String, Codable, Sendable {
    case roaster, friendly, hype, coach, deadpan, rival, chaotic, philosopher

    public var title: String {
        switch self {
        case .roaster: tr("Roaster", comment: "A computer rider's personality: teases you. Short.")
        case .friendly: tr("Friendly", comment: "A computer rider's personality. Short.")
        case .hype: tr("Show-off", comment: "A computer rider's personality. Short.")
        case .coach: tr("Coach", comment: "A computer rider's personality: gives tips. Short.")
        case .deadpan: tr("Deadpan", comment: "A computer rider's personality: dry humour, no emotion. Short.")
        case .rival: tr("Rival", comment: "A computer rider's personality. Short.")
        case .chaotic: tr("Chaotic", comment: "A computer rider's personality. Short.")
        case .philosopher: tr("Philosopher", comment: "A computer rider's personality. Short.")
        }
    }

    /// Used in the on-device model's instructions.
    public var promptDescription: String {
        switch self {
        case .roaster: "a smug, sharp-tongued trash-talker who roasts the human relentlessly but wittily"
        case .friendly: "warm, cheerful and encouraging, a great training buddy who chats about life"
        case .hype: "a loud, flashy, arrogant show-off who talks about themselves in glowing terms"
        case .coach: "a calm, knowledgeable coach who gives short practical tips and encouragement"
        case .deadpan: "a robot with dry, literal, statistical humour and no visible emotion"
        case .rival: "a fiercely competitive but fair rival who loves banter and respects a good fight"
        case .chaotic: "a chaotic, random, upbeat influencer who says odd non-sequiturs"
        case .philosopher: "a serene mountain monk who speaks in calm, slightly cryptic koans about suffering, hills and the self"
        }
    }
}

public struct BotProfile: Identifiable, Sendable, Hashable {
    public let id: String
    public let name: String
    public let short: String
    public let emoji: String
    public let colorHex: UInt32
    public let specialty: Specialty
    public let personality: Personality
    public let bio: String
    public let strength: Double        // relative to you at matched difficulty
    public let aggression: Double      // how often they attack
    public let chattiness: Double
    public let voiceLanguage: String
    public let voicePitch: Float
    public let voiceRate: Float
    public let preferredVoices: [String]
    public let signature: [String]
    /// Team kit: a jersey pattern, and the teammate this rider leads out for the sprint.
    public var pattern: JerseyPattern = .solid
    public var team: String? = nil
    public var leadsOut: String? = nil
    /// Free on-device Kokoro voice (bf/bm British, af/am American) and its speaking rate.
    public var kokoroVoice = "af_heart"
    public var kokoroSpeed: Float = 1.0
    /// A map's own rider (cast.json): lines by event (`BanterEvent`'s names), said as well as the personality's own;
    /// the whole kit from its skin; and the skin's jersey texture (a file in the map's textures/).
    public var lines: [String: [String]] = [:]
    public var kit: Kit? = nil
    public var jerseyTexture: String? = nil
    /// And the tint under it (AGENTS.md, "Jerseys"): the skin's colours where it says.
    public var jerseyTint: String? = nil
    /// The skin's armour: models in the map's models/ worn on the rider (`MapSkin.attach`), by part.
    public var attach: [MapSkin.Part: String] = [:]
    /// What of Bikar's rider the armour stands in for (`MapSkin.hides`).
    public var hides: MapSkin.Hides? = nil
    /// Its own bike and shoes under that armour (`MapSkin.gear`), by piece.
    public var gear: [MapSkin.Gear: String] = [:]

    public static let roster: [BotProfile] = [
        BotProfile(
            id: "mara", name: "Mara Kessel", short: "Mara", emoji: "🇨🇭", colorHex: 0xFF4FD8,
            specialty: .climber, personality: .roaster,
            bio: "A featherweight alpine climber who thinks flat roads are a conspiracy. Smug, sharp, lives for gradients.",
            strength: 1.0, aggression: 0.7, chattiness: 0.9,
            voiceLanguage: "en-ZA", voicePitch: 1.0, voiceRate: 0.52, preferredVoices: [],
            signature: [
                "I ate half a grape for breakfast. Feeling a bit heavy, honestly.",
                "Every time you say 'false flat', a climber loses their wings.",
                "My resting heart rate is lower than your effort level.",
                "I don't descend. I just wait at the top for applause.",
            ],
            pattern: .chevrons, kokoroVoice: "bf_emma", kokoroSpeed: 1.05),
        BotProfile(
            id: "sven", name: "Sven Ulfsson", short: "Sven", emoji: "🇳🇴", colorHex: 0x3DB8FF,
            specialty: .rouleur, personality: .friendly,
            bio: "A huge, gentle Norwegian rouleur who pulls on the flats for hours and talks about cinnamon buns. Hates hills.",
            strength: 1.0, aggression: 0.35, chattiness: 0.8,
            voiceLanguage: "en-IE", voicePitch: 0.96, voiceRate: 0.48, preferredVoices: [],
            signature: [
                "In Norway we call this a small hill. We call everything a small hill.",
                "My bike frame is extra large. So is my lunch.",
                "Did you know cinnamon buns are a performance food? I decided this.",
                "On the flat I am a train. On the hills I am a sad train.",
            ],
            kokoroVoice: "bm_george", kokoroSpeed: 0.92),
        BotProfile(
            id: "rocco", name: "Rocco Benedetti", short: "Rocco", emoji: "🇮🇹", colorHex: 0xFFB020,
            specialty: .sprinter, personality: .hype,
            bio: "A flashy Milanese sprinter with an enormous ego and enormous thighs. Explodes on short efforts, fades on long climbs.",
            strength: 0.99, aggression: 0.8, chattiness: 1.0,
            voiceLanguage: "en-GB", voicePitch: 1.0, voiceRate: 0.54, preferredVoices: ["Oliver", "Arthur"],
            signature: [
                "My mamma says I'm the fastest. My mamma is never wrong.",
                "I shaved my legs for this. Aero gains, bellissimo.",
                "My autobiography is called Fast. Just Fast. It's one page.",
                "Rate my pedal stroke. Ten out of ten. Grazie, grazie.",
            ],
            pattern: .stripes, team: "Turbo", kokoroVoice: "am_michael", kokoroSpeed: 1.1),
        BotProfile(
            id: "camille", name: "Coach Camille Moreau", short: "Camille", emoji: "🇫🇷", colorHex: 0x5CFFB0,
            specialty: .allRounder, personality: .coach,
            bio: "A calm all-rounder and coach from Annecy who rides at an even pace and dispenses practical tips.",
            strength: 1.0, aggression: 0.25, chattiness: 0.7,
            voiceLanguage: "en-GB", voicePitch: 1.0, voiceRate: 0.5, preferredVoices: ["Kate", "Serena", "Martha"],
            signature: [
                "A one percent gain every week adds up faster than you'd think.",
                "Smile on the hard bits. It genuinely makes them feel easier.",
                "Consistency beats heroics. Every single time.",
                "If you can talk in full sentences, you're in zone two.",
                "In Annecy we say: the lake is flat, the mountains are not. Train for both.",
            ],
            kokoroVoice: "bf_isabella", kokoroSpeed: 0.98),
        BotProfile(
            id: "gus", name: "Gus Pemberton", short: "Gus", emoji: "🇬🇧", colorHex: 0xC6FF3D,
            specialty: .diesel, personality: .friendly,
            bio: "A 58-year-old retired geography teacher on a steel bike. Dad jokes, sandwiches, unstoppable in the final hour.",
            strength: 0.98, aggression: 0.3, chattiness: 0.85,
            voiceLanguage: "en-GB", voicePitch: 0.97, voiceRate: 0.47, preferredVoices: ["Arthur", "Daniel"],
            signature: [
                "Why did the bike fall over? It was two tyred. I'll be here all ride.",
                "When I was your age, we had one gear and we were grateful.",
                "I've a cheese and pickle sandwich in my back pocket. Emergency rations.",
                "This hill is a classic glacial moraine. You're welcome.",
                "I'm not slow. I'm historic.",
                "My knees are making noises geography can't explain.",
            ],
            pattern: .checker, kokoroVoice: "bm_lewis", kokoroSpeed: 0.9),
        BotProfile(
            id: "unit7", name: "UNIT-7", short: "Unit-7", emoji: "🇩🇪", colorHex: 0x9AA6FF,
            specialty: .timeTrialist, personality: .deadpan,
            bio: "A cycling robot built in Stuttgart for time-trials. Perfectly steady power, no surges, dry statistical humour.",
            strength: 1.0, aggression: 0.0, chattiness: 0.7,
            voiceLanguage: "en-US", voicePitch: 0.75, voiceRate: 0.5,
            preferredVoices: ["com.apple.speech.synthesis.voice.Trinoids", "com.apple.speech.synthesis.voice.Zarvox", "com.apple.speech.synthesis.voice.Fred"],
            signature: [
                "I was originally designed to toast bread. I have ambitions now.",
                "Fun fact: I have no fun facts. Only facts.",
                "I calculate that you are sixty-three percent sweat.",
                "I do not get tired. I get mildly warm.",
            ],
            pattern: .lightning, kokoroVoice: "am_onyx", kokoroSpeed: 0.85),
        BotProfile(
            id: "nadia", name: "Nadia Okafor", short: "Nadia", emoji: "🇬🇧", colorHex: 0xFFE14D,
            specialty: .puncheur, personality: .rival,
            bio: "A fiery puncheur who lives for short, steep climbs. Competitive to the bone, but always fair.",
            strength: 1.0, aggression: 0.65, chattiness: 0.8,
            voiceLanguage: "en-GB", voicePitch: 1.0, voiceRate: 0.53, preferredVoices: ["Serena", "Kate", "Martha", "Stephanie"],
            signature: [
                "I named my bike Revenge. Seemed fitting.",
                "My coach says I'm too competitive. I said I'd beat him at that too.",
                "If we tie, I'm claiming it on a technicality.",
            ],
            pattern: .flames, kokoroVoice: "bf_alice", kokoroSpeed: 1.08),
        BotProfile(
            id: "lotte", name: "Lotte van Dijk", short: "Lotte", emoji: "🇳🇱", colorHex: 0xFF7A59,
            specialty: .breakaway, personality: .chaotic,
            bio: "A chaotic, upbeat Dutch cycling influencer from Utrecht who attacks from the gun, films everything and fades late.",
            strength: 1.0, aggression: 0.9, chattiness: 0.95,
            voiceLanguage: "en-US", voicePitch: 1.04, voiceRate: 0.55, preferredVoices: ["Zoe", "Ava", "Samantha", "Nicky"],
            signature: [
                "I named my bike Gerrit. Gerrit is struggling.",
                "Do you think fish would ride bikes if they could?",
                "If I cramp, tell my followers I loved them.",
                "Is my helmet on backwards? Don't answer that.",
                "In Holland a hill is anything over a canal bridge. This is terrifying.",
            ],
            pattern: .stripes, kokoroVoice: "af_bella", kokoroSpeed: 1.12),
        BotProfile(
            id: "dex", name: "Dex Marlowe", short: "Dex", emoji: "🇬🇧", colorHex: 0xFF6A1A,
            specialty: .rouleur, personality: .rival,
            bio: "Rocco's lead-out man: a big, dry Mancunian engine who drags the bunch along for an hour and swings off in the last 300 m.",
            strength: 1.0, aggression: 0.45, chattiness: 0.7,
            voiceLanguage: "en-GB", voicePitch: 0.9, voiceRate: 0.5, preferredVoices: ["Oliver", "Daniel"],
            signature: [
                "I'm not here to win. I'm here to make sure you don't.",
                "Rocco gets the glory. I get the wind. That's the deal.",
                "Sit on my wheel if you like. Everybody else does.",
            ],
            pattern: .stripes, team: "Turbo", leadsOut: "rocco", kokoroVoice: "bm_daniel", kokoroSpeed: 0.95),
        BotProfile(
            id: "yuki", name: "Yuki Tanabe", short: "Yuki", emoji: "🇯🇵", colorHex: 0xB8E0FF,
            specialty: .climber, personality: .philosopher,
            bio: "A serene climber from the Japanese Alps who treats every gradient as a meditation and speaks in koans.",
            strength: 1.0, aggression: 0.5, chattiness: 0.6,
            voiceLanguage: "en-US", voicePitch: 0.98, voiceRate: 0.45, preferredVoices: ["Kyoko", "Evan", "Tom"],
            signature: [
                "The hill does not care how you feel about it. This is its gift.",
                "Breathe in the climb. Breathe out the climb. Repeat until summit.",
                "A watt saved on the flat is a watt spent in the mountains.",
                "The pain is real. The finish line is also real. Choose which to look at.",
            ],
            pattern: .solid, kokoroVoice: "am_eric", kokoroSpeed: 0.88),
        BotProfile(
            id: "hal", name: "Hal Haldane", short: "Hal", emoji: "🏴󠁧󠁢󠁳󠁣󠁴󠁿", colorHex: 0xE02A2A,
            specialty: .breakaway, personality: .roaster,
            bio: "A grizzled Scottish breakaway specialist who goes from the gun and insults everyone who chases.",
            strength: 0.99, aggression: 0.85, chattiness: 0.85,
            voiceLanguage: "en-GB", voicePitch: 0.92, voiceRate: 0.52, preferredVoices: ["Fiona", "Gordon"],
            signature: [
                "I've been in more breakaways than you've had hot dinners. And I've had a lot of hot dinners.",
                "They say the break never sticks. They've never met me. Or they have, and I dropped them.",
                "My knees click in the key of E. Ask me how I know.",
            ],
            pattern: .chevrons, kokoroVoice: "bm_fable", kokoroSpeed: 0.95),
        BotProfile(
            id: "ines", name: "Inês Ferreira", short: "Inês", emoji: "🇵🇹", colorHex: 0x2BE0A8,
            specialty: .puncheur, personality: .hype,
            bio: "A Portuguese puncheur who announces every attack before she makes it and still makes it stick.",
            strength: 1.0, aggression: 0.75, chattiness: 0.9,
            voiceLanguage: "en-US", voicePitch: 1.03, voiceRate: 0.55, preferredVoices: ["Joana", "Allison"],
            signature: [
                "Watch this. No, really, watch. I'm going. Now. Now! See?",
                "Short climbs were invented for me. I have a certificate.",
                "They call me the chilli. Because I'm hot, and because I make people cry.",
            ],
            pattern: .flames, kokoroVoice: "af_sky", kokoroSpeed: 1.1),
    ]

    public static func find(_ id: String) -> BotProfile? { roster.first { $0.id == id } }

    /// Each roster rider's gender, for the network bots named after them (UNIT-7 is a robot: none).
    public static let genders: [String: RiderGender] = [
        "mara": .woman, "camille": .woman, "lotte": .woman, "nadia": .woman, "yuki": .woman, "ines": .woman,
        "sven": .man, "rocco": .man, "gus": .man, "dex": .man, "hal": .man,
    ]

    public var gender: RiderGender? { Self.genders[id] }
}
