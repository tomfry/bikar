import Foundation
import Observation
import BikarCore

/// Everyone's totals for the courses the rider looks at (docs/ledger.md, `tally`): "Ridden by 312 riders" on a course's
/// card, and a map file's stars from its map's tally.
///
/// Only tally records signed by a key the device trusts count (`TallyTrust`: the maintainers' keys and the map
/// gallery's `tallies`). The screens say which courses they show (`want`); while the node is linked to an archive
/// server it fetches their slots (`due`, at most every half hour each: tallies are written once a day), and what comes
/// back is kept on the device (`TallyBook`) for next time. With no server and nothing kept, nothing network-wide shows,
/// and nothing else changes.
@MainActor @Observable
public final class CourseTallies {
    private(set) var book = TallyBook()
    @ObservationIgnored private(set) var trust: TallyTrust
    /// Called when what the book holds changes (map ratings keep figures worked out from it).
    @ObservationIgnored var onChange: (() -> Void)?

    @ObservationIgnored private let file: URL?
    /// The records as saved, read again whenever the trust changes: the gallery's tally keys are known only once its
    /// saved copy has been read, and records they signed mustn't be lost before then.
    @ObservationIgnored private var saved: Data?
    /// Subjects the screens show, each with when it was last asked for (0: not yet).
    @ObservationIgnored private var wanted: [TallySubject: Double] = [:]
    @ObservationIgnored private var pendingSave: Task<Void, Never>?

    /// A subject is asked for again after this long.
    static let refetchAfter = 30 * 60.0
    /// The most subjects remembered as wanted; past it, those asked longest ago go.
    static let maxWanted = 512

    /// `folder` nil keeps the book in memory (tests).
    init(folder: URL? = LedgerFeed.folder, trust: TallyTrust = TallyTrust()) {
        self.trust = trust
        file = folder?.appendingPathComponent("tallies.json")
        saved = file.flatMap { try? Data(contentsOf: $0) }
        book = saved.map { TallyBook($0, trust: trust) } ?? TallyBook()
    }

    /// The map gallery's signed index was read: its tally keys are trusted from now on, beside `keys` (the maintainers').
    func adopt(gallery: MapGallery?, keys: [String] = ModerationBook.maintainerKeys) {
        let t = TallyTrust(gallery: gallery, maintainers: keys)
        guard t != trust else { return }
        trust = t
        var b = saved.map { TallyBook($0, trust: t) } ?? TallyBook()
        for r in book.records { b.take(raw: r.raw, trust: t) }
        b.keep(trusted: t)
        guard b != book else { return }
        book = b
        changed()
    }

    /// A ledger record the node fetched (`NetEvent.archived`): kept if it's a tally a trusted key signed, and newer than
    /// what's held.
    func received(_ raw: Data) {
        guard book.take(raw: raw, trust: trust) else { return }
        changed()
    }

    // MARK: What screens show

    /// Everyone's totals for the version of a course this device rides, if a trusted server has published them.
    func course(_ design: RouteDesign) -> CourseTally? {
        guard case .course(let t)? = book.latest(Self.subject(design))?.msg else { return nil }
        return t
    }

    /// A map's totals over its courses (and a map file's ratings), by its ledger name (`RiddenMsg.names`).
    func map(_ map: String) -> MapTally? {
        guard case .map(let t)? = book.latest(.map(map))?.msg else { return nil }
        return t
    }

    /// The subject of a course's tally: the course as the ledger names it, at this device's version of it.
    static func subject(_ design: RouteDesign) -> TallySubject {
        let (map, course) = RiddenMsg.names(of: design)
        return .course(map: map, course: course, version: MapLap.of(design).physicsHash)
    }

    /// What a course's card shows: its course tally, and for a map file's course its map's too (for its stars).
    static func subjects(_ design: RouteDesign) -> [TallySubject] {
        let course = subject(design)
        guard let mapID = MapLibrary.customMapID(of: design.id) else { return [course] }
        return [course, .map(mapID)]
    }

    // MARK: Fetching

    /// The courses a screen is showing: their tallies are fetched the next time the node is linked to an archive server.
    public func want(_ designs: [RouteDesign]) {
        for d in designs {
            for s in Self.subjects(d) where wanted[s] == nil { wanted[s] = 0 }
        }
        if wanted.count > Self.maxWanted {
            for (s, _) in wanted.sorted(by: { $0.value < $1.value }).prefix(wanted.count - Self.maxWanted) { wanted[s] = nil }
        }
    }

    /// The slots to fetch now (`PeerNode.fetch`): the trusted keys' records of each wanted subject not asked for lately.
    /// Each is noted as asked.
    func due(now: Double = Date().timeIntervalSince1970) -> [Data] {
        let due = wanted.filter { now - $0.value >= Self.refetchAfter }.keys.sorted { $0.description < $1.description }
        for s in due { wanted[s] = now }
        return due.flatMap { trust.slots($0) }
    }

    // MARK: Inside

    private func changed() {
        onChange?()
        scheduleSave()
    }

    /// Saves a few seconds from now, at most once in that time: a fetch brings records in a few at a time.
    private func scheduleSave() {
        guard let file, pendingSave == nil else { return }
        pendingSave = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard let self, !Task.isCancelled else { return }
            self.pendingSave = nil
            let data = self.book.encoded()
            self.saved = data
            await Task.detached(priority: .utility) {
                try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? data.write(to: file, options: .atomic)
            }.value
        }
    }
}
