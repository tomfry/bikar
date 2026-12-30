import Foundation
import BikarCore

extension Progress {
    /// What unlocks your jerseys (`JerseyCatalogue`): your level, rides, climbing, a race won, series won.
    public var jerseyFacts: JerseyFacts {
        JerseyFacts(level: level, rides: rideCount, climbed: totalAscent, raceWins: badges["first_win"] != nil ? 1 : 0,
                    seriesWins: seriesWins.count)
    }

    /// Your world titles as they show: the neon jersey while one is current, neon cuffs for any.
    func worn(now: Date = Date()) -> WornTitles { WornTitles.mine(worldTitles.keys, now: now) }
}

/// The World Championships on this device: your titles (from your progress on every device, published here by
/// `ProgressStore`), and the Worlds this phone has seen decided (`WorldsWitness`), which is what lets it draw another
/// rider's neon jersey: their card claims a title, and this phone saw them win that race by its own standings.
@MainActor public enum WorldsBook {
    /// Testing (`-bikar-titles 2026-10-B,2026-11-A`): hold these titles instead (the Kit page, screenshots).
    static let testTitles: [String]? = LaunchFlags.value("-bikar-titles").map { $0.split(separator: ",").map(String.init) }

    /// Your titles ("2026-11-B").
    static var mine: [String] { testTitles ?? Array(RacingBook.worldTitles.keys) }
    public static func myWorn(now: Date = Date()) -> WornTitles { WornTitles.mine(mine, now: now) }

    /// What your card claims (`PeerCard.worlds`).
    static var claims: [String]? { WorldTitle.claims(mine) }

    /// The Worlds this phone saw decided, kept on this device.
    private(set) static var witness: WorldsWitness = {
        UserDefaults.standard.data(forKey: storeKey).flatMap { try? JSONDecoder().decode(WorldsWitness.self, from: $0) } ?? WorldsWitness()
    }()
    private static let storeKey = "bikar.worldsWitness"

    /// A Worlds race this phone rode, decided by its own standings: who won it.
    static func note(_ title: WorldTitle, winner: String) {
        witness.note(title, winner: winner)
        if let data = try? JSONEncoder().encode(witness) { UserDefaults.standard.set(data, forKey: storeKey) }
    }

    /// Another rider's titles as this phone draws them: only those it saw them win.
    static func worn(card: PeerCard, key: String, now: Date = Date()) -> WornTitles {
        guard !card.isBot, card.worlds != nil else { return .none }
        return WornTitles.verified(claims: card.worlds, key: key, witness: witness, now: now)
    }
}

/// Launch flags for testing the Kit page and screenshots of the jerseys. None of them saves anything.
public enum JerseyTesting {
    /// `-bikar-level 12`: the Kit page unlocks as at this level.
    static let level: Int? = LaunchFlags.value("-bikar-level").flatMap(Int.init)
    /// `-bikar-feats first-win,everest`: as if these feats were done.
    static let feats: [JerseyFeat] = (LaunchFlags.value("-bikar-feats") ?? "").split(separator: ",").compactMap { JerseyFeat(rawValue: String($0)) }
    /// `-bikar-kit cadence-cola`: the Kit page shows you in this design.
    static let pattern: JerseyPattern? = LaunchFlags.value("-bikar-kit").flatMap(JerseyPattern.init(rawValue:))
    /// `-bikar-kit-color ffffff`: and in this jersey colour (the trim and socks off-white), to look at one colour in sun and shade.
    static let colour: UInt32? = LaunchFlags.value("-bikar-kit-color").flatMap { UInt32($0, radix: 16) }
    /// `-bikar-kit-angle 180`: the Kit page's rider stands still, turned this far (degrees), rather than turning.
    public static let angle: Double? = LaunchFlags.value("-bikar-kit-angle").flatMap(Double.init)
    /// `-bikar-kit-try`: the Kit page tries kits on without keeping them (nothing saved, synced or put on your card), for
    /// screenshots on a Mac or a device whose kit is someone's own.
    public static let tryOn = LaunchFlags.arguments.contains("-bikar-kit-try")

    public static func facts(_ f: JerseyFacts) -> JerseyFacts {
        var f = f
        if let level { f.level = level }
        for feat in feats {
            switch feat {
            case .rides100: f.rides = max(f.rides, 100)
            case .everest: f.climbed = max(f.climbed, JerseyFeat.everestMetres)
            case .firstWin: f.raceWins = max(f.raceWins, 1)
            case .seriesWin: f.seriesWins = max(f.seriesWins, 1)
            }
        }
        return f
    }

    /// A demo launch (`-bikar-demo`) rides in the kit new riders start in where you've never changed yours, and in
    /// `-bikar-kit`'s design. Only drawn: nothing's saved.
    static func ridden(_ k: Kit) -> Kit { kit(LaunchFlags.demoBike && k == Kit() ? .starter : k) }

    public static func kit(_ k: Kit) -> Kit {
        var k = k
        if let pattern { k.pattern = pattern }
        if let colour { (k.colorHex, k.accentHex, k.socksHex) = (colour, Kit.neutrals[4], Kit.neutrals[4]) }
        return k
    }
}
