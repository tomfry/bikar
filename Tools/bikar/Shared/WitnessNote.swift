import Foundation
import BikarCore

extension RatingWitness {
    /// How often a server saves what it has seen, if that has changed: a rider changes it once a day, and with thousands of
    /// them it's megabytes.
    static let savedEvery: TimeInterval = 600

    /// Notes a key seen (`saw`), and says whether that changed anything worth saving.
    mutating func note(_ key: Data, bot: Bool, at now: Double) -> Bool {
        let before = seen(key)
        saw(key, bot: bot, at: now)
        return seen(key) != before
    }
}
