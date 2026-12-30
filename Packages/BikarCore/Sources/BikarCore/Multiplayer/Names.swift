import Foundation

/// Rider names: what's allowed, and the filter every phone runs on every name it receives. Running it on
/// receipt matters as much as on entry: the app is open source, so anyone can build a client without the
/// entry check.
public enum NameRules {
    public static let minLength = 2
    public static let maxLength = 16
    public static let renameInterval: TimeInterval = 7 * 24 * 3600

    public enum Problem: Equatable {
        case tooShort, tooLong, characters, looksLikeLink, tooManyDigits, reserved, offensive

        public var message: String {
            switch self {
            case .tooShort: tr("At least \(NameRules.minLength) characters.", comment: "Your rider name is too short: %lld is the fewest characters allowed.")
            case .tooLong: tr("\(NameRules.maxLength) characters at most.", comment: "Your rider name is too long: %lld is the most characters allowed.")
            case .characters: tr("Letters, numbers, spaces, hyphens, apostrophes and full stops only.", comment: "Your rider name has characters that aren't allowed.")
            case .looksLikeLink: tr("No links or handles.", comment: "Your rider name looks like a web link or a social media handle.")
            case .tooManyDigits: tr("No more than four digits.", comment: "Your rider name has too many digits.")
            case .reserved: tr("That name is reserved.", comment: "Your rider name is kept for Bikar's own riders.")
            case .offensive: tr("Please choose a different name.", comment: "Your rider name isn't allowed (it's rude). Polite.")
            }
        }
    }

    public static func tidy(_ s: String) -> String {
        s.split(whereSeparator: \.isWhitespace).joined(separator: " ").trimmingCharacters(in: .whitespaces)
    }

    /// What's wrong with a name, if anything. A ride with others asks about everyone's name ten times a second, so the
    /// latest answers are kept (the rules are the same for a name every time).
    public static func check(_ raw: String) -> Problem? {
        if let known = verdicts.withLock({ $0[raw] }) { return known }
        let found = judge(raw)
        if raw.utf8.count <= 64 {
            verdicts.withLock {
                if $0.count >= 1_024 { $0.removeAll(keepingCapacity: true) }
                $0[raw] = .some(found)
            }
        }
        return found
    }

    private static let verdicts = LockedBox<[String: Problem?]>([:])

    private static func judge(_ raw: String) -> Problem? {
        let name = tidy(raw)
        if name.count < minLength { return .tooShort }
        if name.count > maxLength { return .tooLong }
        for u in name.unicodeScalars {
            let v = u.value
            let latinLetter = (0x41...0x5A).contains(v) || (0x61...0x7A).contains(v) || (0xC0...0x24F).contains(v) && v != 0xD7 && v != 0xF7
            let ok = latinLetter || (0x30...0x39).contains(v) || " -'.’".unicodeScalars.contains(u)
            if !ok { return .characters }
        }
        let lower = name.lowercased()
        if ["http", "www", ".com", ".net", ".org", ".io", ".gg", ".tv", ".co", "@"].contains(where: lower.contains) { return .looksLikeLink }
        if name.filter(\.isNumber).count > 4 { return .tooManyDigits }
        let squashed = normalise(name)
        if reserved.contains(where: { squashed == $0 || squashed.hasPrefix($0 + "official") || squashed.hasSuffix("official") }) { return .reserved }
        if isOffensive(name) { return .offensive }
        return nil
    }

    public static func isAcceptable(_ name: String) -> Bool { check(name) == nil }

    /// Lower case, accents folded, look-alike digits and symbols mapped to letters, everything else dropped,
    /// and runs of a letter squashed to one.
    public static func normalise(_ s: String) -> String { String(decoding: Spelt(s).letters, as: UTF8.self) }

    /// Whether a name has a word on the filter in it: anywhere, spaces and all ("F u c k"), or as a word of its own.
    public static func isOffensive(_ name: String) -> Bool {
        if hasBlockedString(Spelt(name)) { return true }
        // Its words, and words spelt out a letter at a time ("K K K").
        var spelling = Spelt(), letters = 0
        for word in words(name).map(Optional.some) + [nil] {
            if let word {
                if isBlockedWord(word) { return true }
                if word.letters.isEmpty { continue }
                if word.letters.count == 1 {
                    spelling.add(word)
                    letters += 1
                    continue
                }
            }
            if letters >= 2, isBlockedWord(spelling) || holdsShortString(spelling) { return true }
            spelling.clear()
            letters = 0
        }
        return false
    }

    /// Whether any word of a line is on the filter, or any word spelt out in it a letter at a time ("f u c k"): the same
    /// as asking `isOffensive` of each, in one pass.
    public static func hasOffensiveWord(_ line: String) -> Bool {
        guard line.utf8.allSatisfy({ $0 < 0x80 }) else {
            var run = ""
            for w in line.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init) + [""] {
                if w.count == 1 { run += w; continue }
                if run.count >= 2, isOffensive(run) { return true }
                run = ""
                if isOffensive(w) { return true }
            }
            return false
        }
        func offends(_ w: Spelt) -> Bool { hasBlockedString(w) || isBlockedWord(w) }
        var word = Spelt(), size = 0
        var run = Spelt(), runSize = 0
        /// The word just read is over. Returns whether it, or the spelling it ends, is on the filter.
        func end() -> Bool {
            guard size > 0 else { return false }
            defer { word.clear(); size = 0 }
            if size == 1 {
                run.add(word)
                runSize += 1
                return false
            }
            defer { run.clear(); runSize = 0 }
            return offends(word) || (runSize >= 2 && offends(run))
        }
        for b in line.utf8 {
            if isLetterOrDigit(b) {
                word.add(ascii: b)
                size += 1
            } else if end() {
                return true
            }
        }
        return end() || (runSize >= 2 && offends(run))
    }

    // MARK: The filter

    /// Text as the filter reads it (`normalise`): its letters with runs squashed to one, and how long each run was.
    private struct Spelt {
        var letters: [UInt8] = []
        var runs: [Int] = []

        init() {}

        init(_ s: String) {
            if s.utf8.allSatisfy({ $0 < 0x80 }) {
                letters.reserveCapacity(s.utf8.count)
                runs.reserveCapacity(s.utf8.count)
                for b in s.utf8 { add(ascii: b) }
                return
            }
            for ch in s.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil).lowercased() {
                if ch == "€" { add(UInt8(ascii: "e")) } else if let b = ch.asciiValue { add(ascii: b) }
            }
        }

        mutating func add(ascii b: UInt8) {
            let c = NameRules.letter[Int(b)]
            if c != 0 { add(c) }
        }

        mutating func add(_ c: UInt8, _ run: Int = 1) {
            if letters.last == c { runs[runs.count - 1] += run } else {
                letters.append(c)
                runs.append(run)
            }
        }

        mutating func add(_ other: Spelt) { for (c, n) in zip(other.letters, other.runs) { add(c, n) } }

        mutating func clear() {
            letters.removeAll(keepingCapacity: true)
            runs.removeAll(keepingCapacity: true)
        }
    }

    /// The letter each ASCII character reads as (0: none, it's dropped).
    private static let letter: [UInt8] = (0..<128).map { (i: UInt8) -> UInt8 in
        let looks: [Character: Character] = ["0": "o", "1": "i", "3": "e", "4": "a", "5": "s", "7": "t", "8": "b", "@": "a", "$": "s", "!": "i", "|": "i"]
        let ch = Character(Unicode.Scalar(i))
        if let l = looks[ch] { return l.asciiValue! }
        return ch.isLetter ? Character(ch.lowercased()).asciiValue! : 0
    }

    private static func isLetterOrDigit(_ b: UInt8) -> Bool {
        (0x61...0x7A).contains(b) || (0x41...0x5A).contains(b) || (0x30...0x39).contains(b)
    }

    /// A name's words, as the filter reads them.
    private static func words(_ s: String) -> [Spelt] {
        let plain = s.utf8.allSatisfy { $0 < 0x80 } ? s : s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
        return plain.split { !$0.isLetter && !$0.isNumber }.map { Spelt(String($0)) }
    }

    /// An entry of the lists, squashed as names are, with how long each letter's run must be at least. Squashing makes
    /// some entries into ordinary short words or names ("coon" and Con, "ass" and "as", "kkk" and the K in Maria K,
    /// "gook" and Gokhan), so an entry left with three letters or fewer needs its doubled letters; longer ones match
    /// however they're spelt.
    private struct Entry {
        let letters: [UInt8]
        let runs: [Int]

        init(_ s: String) {
            let t = Spelt(s)
            letters = t.letters
            runs = t.letters.count <= 3 ? t.runs : t.runs.map { _ in 1 }
        }

        /// Whether it's in `t` from its letter `i` on.
        func matches(_ t: Spelt, at i: Int) -> Bool {
            guard i + letters.count <= t.letters.count else { return false }
            for k in letters.indices where t.letters[i + k] != letters[k] || t.runs[i + k] < runs[k] { return false }
            return true
        }
    }

    /// The lists as the filter uses them, squashed once, by their first letter (a to z).
    private static func byLetter(_ list: [Entry]) -> [[Entry]] {
        var out = [[Entry]](repeating: [], count: 26)
        for e in list { out[Int(e.letters[0] - UInt8(ascii: "a"))].append(e) }
        return out
    }
    // An entry under three letters ("kkk") would match inside ordinary names, so it only counts as a whole word.
    private static let strings = byLetter(blockedAnywhere.map(Entry.init).filter { $0.letters.count >= 3 })
    private static let shortStrings = blockedAnywhere.map(Entry.init).filter { $0.letters.count < 3 }
    private static let wholeWords = byLetter(blockedWords.map(Entry.init) + shortStrings)
    private static let innocent = allowed.map { Spelt($0).letters }

    private static func holds(_ t: Spelt) -> Bool {
        for i in t.letters.indices where t.letters[i] != 0 {
            for e in strings[Int(t.letters[i] - UInt8(ascii: "a"))] where e.matches(t, at: i) { return true }
        }
        return false
    }

    /// Whether a string blocked anywhere is in it, once the innocent words that hold one are taken out.
    private static func hasBlockedString(_ t: Spelt) -> Bool {
        guard holds(t) else { return false }
        var t = t
        for ok in innocent where ok.count <= t.letters.count {
            var i = 0
            while i + ok.count <= t.letters.count {
                if t.letters[i..<(i + ok.count)].elementsEqual(ok) {
                    for k in i..<(i + ok.count) { t.letters[k] = 0 }
                    i += ok.count
                } else { i += 1 }
            }
        }
        return holds(t)
    }

    private static func isBlockedWord(_ t: Spelt) -> Bool {
        guard let first = t.letters.first else { return false }
        return wholeWords[Int(first - UInt8(ascii: "a"))].contains { $0.letters.count == t.letters.count && $0.matches(t, at: 0) }
    }

    /// Whether a word spelt out a letter at a time holds one of the short strings ("J K K K").
    private static func holdsShortString(_ t: Spelt) -> Bool {
        shortStrings.contains { e in t.letters.indices.contains { e.matches(t, at: $0) } }
    }

    private static let reserved = ["bikar", "admin", "administrator", "moderator", "mod", "support", "official", "system", "staff"]

    /// Blocked wherever they appear in a name.
    private static let blockedAnywhere = [
        "fuck", "fuk", "fck", "shit", "cunt", "wank", "twat", "bitch", "bastard", "bollock", "nigger", "nigga", "niga", "faggot",
        "fagot", "retard", "whore", "slut", "prick", "dickhead", "cocksuck", "motherf", "asshole", "arsehole", "rapist", "rape",
        "hitler", "nazi", "paedo", "pedo", "porn", "penis", "vagina", "pussy", "dildo", "spunk", "jizz", "jiz", "tranny", "kike",
        "chink", "gook", "wetback", "raghead", "towelhead", "beaner", "sieg", "heil", "kkk", "isis", "jihad", "genocide",
        "merde", "putain", "connard", "salope", "encule", "pute", "mierda", "cabron", "pendejo", "joder", "gilipollas",
        "scheiss", "arschloch", "fotze", "wichser", "cazzo", "vaffanculo", "stronzo", "puttana", "klootzak", "godverdomme",
        "kanker", "kurwa", "pizda", "huesos", "caralho", "porra", "buceta",
    ]

    /// Blocked as whole words only (they hide inside innocent words: "Arsenal", "Scunthorpe", "Dickens").
    private static let blockedWords = [
        "ass", "arse", "cum", "tit", "tits", "dick", "cock", "coon", "spic", "wog", "paki", "fag", "fags", "homo", "dyke",
        "cock", "knob", "piss", "poo", "puta", "puto", "hure", "troia", "kut", "lul", "hoer", "sex", "nonce", "slag",
    ]

    /// Innocent words that contain a blocked string.
    private static let allowed = [
        "scunthorpe", "penistone", "cumbria", "cumberland", "shiitake", "shitake", "hancock", "dickens", "peacock",
        "cocktail", "hitchcock", "cockburn", "assassin", "classic", "grape", "drape", "therapist", "analysis", "pedometer",
        "pedro", "pedal", "pedalo", "torpedo", "speedo", "expedition", "pedestrian", "encyclopedia", "titus", "parisian",
        "sussex", "essex", "middlesex", "wessex", "snigger", "nigeria", "niger", "nazir", "nazim", "canazei", "kunst",
        "skunk", "therapy", "rapide", "rapha", "grapefruit", "scrape", "rapeseed", "penisula", "peninsula", "kanken",
    ]
}

/// The flags you can ride under: every country, England, Scotland and Wales, and a few that aren't countries.
public struct FlagChoice: Identifiable, Hashable, Sendable {
    public var code: String
    public var emoji: String
    /// Its English name (also what the flag list's search matches, as well as `title`).
    public var name: String
    public var id: String { code }

    /// Its name in the rider's language: a country's from the system, the others from the language files.
    public var title: String {
        switch code {
        case "": tr("No flag", comment: "The flag list: riding under no flag.")
        case "CHEQUERED": tr("Chequered", comment: "The flag list: the chequered racing flag.")
        case "RAINBOW": tr("Rainbow", comment: "The flag list: the rainbow flag.")
        case "WHITE": tr("White", comment: "The flag list: a plain white flag.")
        case "GB-ENG": tr("England", comment: "The flag list: England's flag.")
        case "GB-SCT": tr("Scotland", comment: "The flag list: Scotland's flag.")
        case "GB-WLS": tr("Wales", comment: "The flag list: Wales's flag.")
        default: Localizer.shared.locale.localizedString(forRegionCode: code) ?? name
        }
    }

    public static let neutral: [FlagChoice] = [
        FlagChoice(code: "", emoji: "🚲", name: "No flag"),
        FlagChoice(code: "CHEQUERED", emoji: "🏁", name: "Chequered"),
        FlagChoice(code: "RAINBOW", emoji: "🏳️‍🌈", name: "Rainbow"),
        FlagChoice(code: "WHITE", emoji: "🏳️", name: "White"),
    ]

    public static let home: [FlagChoice] = [
        FlagChoice(code: "GB-ENG", emoji: "\u{1F3F4}\u{E0067}\u{E0062}\u{E0065}\u{E006E}\u{E0067}\u{E007F}", name: "England"),
        FlagChoice(code: "GB-SCT", emoji: "\u{1F3F4}\u{E0067}\u{E0062}\u{E0073}\u{E0063}\u{E0074}\u{E007F}", name: "Scotland"),
        FlagChoice(code: "GB-WLS", emoji: "\u{1F3F4}\u{E0067}\u{E0062}\u{E0077}\u{E006C}\u{E0073}\u{E007F}", name: "Wales"),
    ]

    public static let all: [FlagChoice] = {
        let regions = Locale.Region.isoRegions.map(\.identifier).filter { $0.count == 2 && $0.allSatisfy(\.isLetter) }
        let countries = regions.map { code in
            FlagChoice(code: code, emoji: emoji(for: code), name: Locale(identifier: "en_GB").localizedString(forRegionCode: code) ?? code)
        }.sorted { $0.name < $1.name }
        return neutral + home + countries
    }()

    private static let byCode: [String: FlagChoice] = Dictionary(all.map { ($0.code, $0) }, uniquingKeysWith: { a, _ in a })

    public static func find(_ code: String) -> FlagChoice { byCode[code] ?? neutral[0] }
    public static func emoji(_ code: String) -> String { byCode[code]?.emoji ?? (code.count == 2 ? emoji(for: code) : "🚲") }

    public static func emoji(for code: String) -> String {
        var s = ""
        for u in code.uppercased().unicodeScalars where (65...90).contains(u.value) {
            if let r = Unicode.Scalar(0x1F1E6 + u.value - 65) { s.unicodeScalars.append(r) }
        }
        return s
    }
}

/// Reports and the maintainers' signed hide list. Hiding only changes what you see: hidden riders still ride,
/// and you can still draft them.
public struct ModerationBook: Codable, Sendable {
    /// The maintainers' public keys (hex), made with `bikar keygen`; the private halves never leave their Macs. What
    /// they sign is trusted by every build that lists them: hide lists, the status file's signed parts (the network's
    /// start, the maps list) and maps marked **Checked by Bikar**. A fork with its own network lists its own keys.
    public static let maintainerKeys: [String] = HideList.maintainerKeys
    /// A name is hidden for you once riders at this many different places have reported it: riders you've been
    /// linked to for `reporterMinutes` and seen ride, counted once per address (`ReportOrigin`), so one person
    /// running several identities, or a bot fleet on one machine, counts once.
    public static let reportThreshold = 5
    public static let reporterMinutes: Double = 5
    /// The most riders one rider's reports count against.
    public static let reportsEach = 32
    /// Where reports and questions go (App Store guideline 1.2).
    public static let contactEmail = "support@bikar.app"

    public var hiddenByMe: Set<String> = []
    /// Reported riders (key, hex): who reported them, and from where.
    public var reports: [String: [String: String]] = [:]
    public var hideList: HideList?

    public init() {}

    private enum CodingKeys: String, CodingKey { case hiddenByMe, reports, hideList }

    /// Every field is optional on reading, so a book saved by an older version keeps what's still meaningful
    /// (reports that don't say where they came from are dropped).
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        hiddenByMe = (try? c.decodeIfPresent(Set<String>.self, forKey: .hiddenByMe)) ?? []
        reports = (try? c.decodeIfPresent([String: [String: String]].self, forKey: .reports)) ?? [:]
        hideList = try? c.decodeIfPresent(HideList.self, forKey: .hideList)
    }

    /// How many different places a rider has been reported from.
    public func reportCount(key: String) -> Int { Set(reports[key]?.values.map { $0 } ?? []).count }

    /// Should this rider's name be hidden from you?
    public func hidesName(key: String, name: String) -> Bool {
        if hiddenByMe.contains(key) { return true }
        if reportCount(key: key) >= Self.reportThreshold { return true }
        if !NameRules.isAcceptable(name) { return true }
        if let list = hideList, list.entries.contains(where: { $0.key == key || $0.nameHash == Self.nameHash(name) }) { return true }
        return false
    }

    public func isBarred(key: String) -> Bool {
        hideList?.entries.contains { $0.key == key && $0.action == .bar } ?? false
    }

    /// Notes a report. `origin` is where the reporter is (`ReportOrigin.of`), nil if they don't count yet.
    public mutating func noteReport(target: String, reporter: String, origin: String?) {
        guard let origin, reporter != target else { return }
        // One rider can't fill the book (it's kept on this device, and nothing in it goes with age) with made-up ones.
        guard reports[target]?[reporter] != nil || reports.values.count(where: { $0[reporter] != nil }) < Self.reportsEach else { return }
        reports[target, default: [:]][reporter] = origin
    }

    /// Takes a maintainer's list that's newer than the one held. A copy of the held list that lost its maps on the way
    /// (re-sent by a version before 2.3, which doesn't keep the field) never replaces it, and the whole list, maps and
    /// all, replaces such a copy.
    public mutating func adopt(_ list: HideList, trusting keys: [String] = Self.maintainerKeys) -> Bool {
        guard list.isValid(trusting: keys) else { return false }
        let held = hideList?.version ?? 0
        guard list.version > held || (list.version == held && list.mapsAreSigned && hideList?.mapsAreSigned != true) else { return false }
        hideList = list
        return true
    }

    /// The maps the maintainers' list hides (by ID).
    public var hiddenMaps: Set<String> { hideList?.hiddenMaps ?? [] }

    public static func nameHash(_ name: String) -> String { Data(NameRules.normalise(name).utf8).sha256().prefix(8).hex }

    /// What to call a rider: their name, or "Rider 3F2A" if it's hidden.
    public func display(key: Data, name: String) -> String {
        hidesName(key: key.hex, name: name)
            ? tr("Rider \(Identity.shortID(key))", comment: "What a rider whose name is hidden is called: %@ is a short code (3F2A).")
            : NameRules.tidy(name)
    }
}

/// Where a report comes from, for counting reports once per place rather than once per identity.
public enum ReportOrigin {
    /// The reporter's place, if their report counts: linked to us for a while (`ModerationBook.reporterMinutes`),
    /// and riding. Riders reached straight from the internet are placed by address (an IPv6 address by its /64);
    /// riders on our own network count as one place; riders reached through a relay, as one place per relay.
    public static func of(_ p: PeerSnapshot) -> String? {
        guard p.connected, p.state != nil, p.linkedFor >= ModerationBook.reporterMinutes * 60 else { return nil }
        if p.viaRelay { return p.relay.map { "relay \($0.hex)" } }
        guard let ep = p.endpoint else { return nil }
        return ep.isPrivate ? "local" : ep.site.description
    }
}
