import Foundation
import BikarCore
#if canImport(FoundationModels)
import FoundationModels
#endif

public struct ChatMessage: Identifiable, Equatable, Sendable {
    public let id = UUID()
    let botID: String
    public let name: String
    public let emoji: String
    public let colorHex: UInt32
    public let text: String
    public let ai: Bool
}

struct BanterContext: Sendable {
    var user: String
    var route: String? = nil
    var segmentName: String? = nil
    var boost: String? = nil
    var record: String? = nil
    /// Where the ride is ("the coast at sunset"), for the on-device model.
    var place: String? = nil
    var gapSeconds: Double?
    var grade: Double?
    var length: Double?
    var cadence: Int
    var watts: Int
    var left: Double?
    var position: Int
    var field: Int
    var units: Units
    var racing: Bool
}

@MainActor
private final class OnceFlag {
    private var done = false
    func claim() -> Bool { defer { done = true }; return !done }
}

/// Decides when the opponents speak, what they say, and hands it to the voice.
@MainActor
public final class BanterEngine {
    var onMessage: ((ChatMessage) -> Void)?
    /// While this says so (the workout coach has a call on screen), a rider's line waits and follows the call,
    /// rather than landing on top of it and talking over the coach. Only the latest waiting line is kept.
    var holding: (() -> Bool)?
    private var waiting: (msg: ChatMessage, text: String, bot: BotProfile)?
    let voice = VoiceBox()

    private let frequency: ChatFrequency
    private let aiEnabled: Bool
    private var lastAny: Double = -1000
    private var lastByBot: [String: Double] = [:]
    private var recent: [String] = []
    private var busy: Set<String> = []
    private var nextIdleAt: Double
    private var aiBox: Any?

    init(settings: AppSettings) {
        frequency = settings.chat
        voice.settings = settings
        voice.enabled = settings.voiceEnabled
        voice.volume = Float(settings.voiceVolume)
        nextIdleAt = ProcessInfo.processInfo.systemUptime + 50
        var ai = false
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), settings.aiBanter, AIBanter.isAvailable {
            aiBox = AIBanter()
            ai = true
        }
        #endif
        aiEnabled = ai
    }

    public static var aiAvailable: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) { return AIBanter.isAvailable }
        #endif
        return false
    }

    private var globalGap: Double { switch frequency { case .quiet: 50; case .normal: 20; case .chatty: 9 } }
    private var botGap: Double { switch frequency { case .quiet: 140; case .normal: 55; case .chatty: 28 } }
    private var idleRange: ClosedRange<Double> { switch frequency { case .quiet: 160...280; case .normal: 65...130; case .chatty: 30...65 } }

    var idleDue: Bool { ProcessInfo.processInfo.systemUptime >= nextIdleAt }

    /// Returns true if the bot spoke (or is about to, once the on-device model answers).
    @discardableResult
    func say(_ event: BanterEvent, from bot: BotProfile, _ ctx: BanterContext, force: Bool = false) -> Bool {
        let now = ProcessInfo.processInfo.systemUptime
        let priority: Set<BanterEvent> = [.start, .attack, .beatYou, .lostToYou, .warmup, .turnAround, .forkAhead, .coverAttack, .leadOut, .segmentTaken]
        let isPriority = priority.contains(event)
        guard !busy.contains(bot.id) else { return false }
        if !force {
            guard now - lastAny >= (isPriority ? globalGap / 2 : globalGap) else { return false }
            if !isPriority { guard now - (lastByBot[bot.id] ?? -1000) >= botGap else { return false } }
            guard Double.random(in: 0...1) < probability(event) * (0.4 + 0.6 * bot.chattiness) else { return false }
        }
        guard let canned = cannedLine(event, bot, ctx) else { return false }
        lastAny = now
        lastByBot[bot.id] = now
        nextIdleAt = now + Double.random(in: idleRange)

        #if canImport(FoundationModels)
        let aiEvents: Set<BanterEvent> = [.idle, .leading, .trailing, .passedYou, .youPassed, .harder, .easier, .climbAhead, .warmup, .lowCadence]
        if #available(iOS 26.0, *), aiEnabled, aiEvents.contains(event), Double.random(in: 0...1) < 0.65,
           let ai = aiBox as? AIBanter {
            busy.insert(bot.id)
            let settled = OnceFlag()
            Task { [weak self] in
                let text = await ai.line(bot: bot, event: event, ctx: ctx)
                guard let self, settled.claim() else { return }
                self.busy.remove(bot.id)
                self.post(text ?? canned, bot: bot, ai: text != nil)
            }
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(6))
                guard let self, settled.claim() else { return }
                self.busy.remove(bot.id)
                self.post(canned, bot: bot, ai: false)
            }
            return true
        }
        #endif
        post(canned, bot: bot, ai: false)
        return true
    }

    func postponeIdle() {
        nextIdleAt = ProcessInfo.processInfo.systemUptime + Double.random(in: idleRange)
    }

    private func post(_ text: String, bot: BotProfile, ai: Bool) {
        let msg = ChatMessage(botID: bot.id, name: bot.short, emoji: bot.emoji, colorHex: bot.colorHex, text: text, ai: ai)
        #if DEBUG
        print("[banter] \(ai ? "AI " : "")\(bot.short): \(text)")
        #endif
        if holding?() == true {
            waiting = (msg, text, bot)
            return
        }
        onMessage?(msg)
        voice.speak(text, as: bot)
    }

    /// Says the line that waited for the coach, if any.
    func releaseWaiting() {
        guard let w = waiting else { return }
        waiting = nil
        onMessage?(w.msg)
        voice.speak(w.text, as: w.bot)
    }

    private func probability(_ e: BanterEvent) -> Double {
        switch e {
        case .passedYou: 0.9
        case .youPassed: 0.85
        case .climbAhead: 0.75
        case .effortStart: 0.65
        case .effortEnd: 0.45
        case .harder, .easier: 0.9
        case .lowCadence: 0.8
        case .halfway, .finalKm: 0.9
        case .attack: 0.8
        case .segmentLost, .yourPR, .jerseyYou: 0.7
        case .powerUp: 0.5
        default: 1
        }
    }

    private func cannedLine(_ event: BanterEvent, _ bot: BotProfile, _ ctx: BanterContext) -> String? {
        var pool = BanterLines.lines(bot.personality, event)
        if event == .idle { pool += bot.signature + bot.signature }
        // A map's rider's own lines (cast.json), beside its personality's, twice as likely as one of those.
        if let own = bot.lines[event.rawValue] { pool += own + own }
        let filled = pool.compactMap { fill($0, ctx) }.filter { !recent.contains($0) }
        guard let line = filled.randomElement() ?? pool.compactMap({ fill($0, ctx) }).randomElement() else { return nil }
        recent.append(line)
        if recent.count > 16 { recent.removeFirst() }
        return line
    }

    /// Fills placeholders; nil if the line needs a value we don't have.
    private func fill(_ line: String, _ ctx: BanterContext) -> String? {
        var s = line.replacingOccurrences(of: "{user}", with: ctx.user)
        if s.contains("{gap}") { guard let g = ctx.gapSeconds else { return nil }; s = s.replacingOccurrences(of: "{gap}", with: Format.spokenSeconds(abs(g))) }
        if s.contains("{grade}") { guard let g = ctx.grade else { return nil }; s = s.replacingOccurrences(of: "{grade}", with: String(Int(g.rounded()))) }
        if s.contains("{len}") { guard let l = ctx.length else { return nil }; s = s.replacingOccurrences(of: "{len}", with: Format.spokenDistance(l, ctx.units)) }
        if s.contains("{left}") { guard let l = ctx.left else { return nil }; s = s.replacingOccurrences(of: "{left}", with: Format.spokenDistance(l, ctx.units)) }
        if s.contains("{route}") { guard let r = ctx.route else { return nil }; s = s.replacingOccurrences(of: "{route}", with: r) }
        if s.contains("{seg}") { guard let r = ctx.segmentName else { return nil }; s = s.replacingOccurrences(of: "{seg}", with: r) }
        if s.contains("{boost}") { guard let r = ctx.boost else { return nil }; s = s.replacingOccurrences(of: "{boost}", with: r) }
        if s.contains("{pr}") { guard let r = ctx.record else { return nil }; s = s.replacingOccurrences(of: "{pr}", with: r) }
        s = s.replacingOccurrences(of: "{cad}", with: String(ctx.cadence))
        return s
    }
}

#if canImport(FoundationModels)
/// Fresh lines from Apple's on-device model, in each rider's personality.
@available(iOS 26.0, *)
@MainActor
final class AIBanter {
    static var isAvailable: Bool { SystemLanguageModel.default.isAvailable }

    func line(bot: BotProfile, event: BanterEvent, ctx: BanterContext) async -> String? {
        let instructions = """
        You are \(bot.short), a computer-controlled rider in a virtual indoor cycling race inside a training app. \
        \(bot.bio) Your personality: \(bot.personality.promptDescription). \
        You are talking to \(ctx.user), a real person riding a smart bike against you. \
        Reply with exactly one short spoken line, under 18 words. No emojis, hashtags, quotation marks or stage directions. \
        Teasing is fine, but never cruel, and never about appearance, body, weight or anything personal.
        """
        var facts = ["Situation: \(event.situation)"]
        if ctx.racing {
            facts.append("\(ctx.user) is in position \(ctx.position) of \(ctx.field).")
            if let g = ctx.gapSeconds, abs(g) >= 2 {
                facts.append(g > 0 ? "You are \(Int(abs(g))) seconds ahead of \(ctx.user)." : "You are \(Int(abs(g))) seconds behind \(ctx.user).")
            }
        }
        if let g = ctx.grade { facts.append("Road gradient: \(Int(g.rounded())) percent.") }
        if let place = ctx.place { facts.append("You are riding through \(place).") }
        if let seg = ctx.segmentName { facts.append("The segment is called \(seg).") }
        if let b = ctx.boost { facts.append("The power-up is \(b).") }
        if let r = ctx.record { facts.append("The record is a \(r) power best.") }
        facts.append("\(ctx.user) is pushing \(ctx.watts) watts at \(ctx.cadence) rpm.")
        let examples = (BanterLines.lines(bot.personality, event) + bot.signature + (bot.lines[event.rawValue] ?? [])).shuffled().prefix(3)
        if !examples.isEmpty {
            facts.append("Lines in your voice, for style only (don't repeat them): " + examples.map { "\"\($0.replacingOccurrences(of: "{user}", with: ctx.user))\"" }.joined(separator: " "))
        }
        facts.append("Say your new line now.")
        do {
            let session = LanguageModelSession(instructions: instructions)
            let r = try await session.respond(to: facts.joined(separator: " "),
                                              options: GenerationOptions(temperature: 0.95, maximumResponseTokens: 60))
            return Self.clean(r.content)
        } catch {
            return nil
        }
    }

    static func clean(_ raw: String) -> String? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let nl = s.firstIndex(of: "\n") { s = String(s[..<nl]) }
        s = s.trimmingCharacters(in: CharacterSet(charactersIn: "\"“”' "))
        if let colon = s.firstIndex(of: ":"), s.distance(from: s.startIndex, to: colon) < 14 {
            s = String(s[s.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
        }
        guard s.count >= 4 else { return nil }
        return s.count > 160 ? String(s.prefix(157)) + "…" : s
    }
}
#endif
