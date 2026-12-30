import Foundation
import Synchronization

/// The tally keys a server believes right now (`TallyTrust`: the maintainers' and the gallery's `tallies`), kept
/// current as the gallery changes while it runs. Its ledger policy asks it when a writer reaches the usual allowance
/// (`LedgerRules.policy(exempt:)`), so a tally key's thousands of totals are all kept, and a key the gallery drops
/// goes back to the usual allowance for anything new.
public final class TallyKeys: Sendable {
    private let held: Mutex<TallyTrust>

    public init(_ trust: TallyTrust = TallyTrust()) { held = Mutex(trust) }

    public var trust: TallyTrust {
        get { held.withLock { $0 } }
        set { held.withLock { $0 = newValue } }
    }

    public func trusts(_ key: Data) -> Bool { held.withLock { $0.trusts(key) } }

    /// The ledger's policy with these keys exempt from the usual allowance.
    public func policy(ratingWorkBits: Int = RatingBook.defaultWorkBits) -> ArchivePolicy {
        LedgerRules.policy(ratingWorkBits: ratingWorkBits) { [self] in trusts($0) }
    }
}
