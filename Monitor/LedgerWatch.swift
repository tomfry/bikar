import Foundation
import Observation
import BikarCore

/// The relay node's ledger (docs/ledger.md): Bikar Server keeps everyone's records as an archive server, copies other
/// servers', and if this Mac's key is a tally key adds each day up at 00:15 UTC and checks other tally keys' days
/// (`LedgerServer`). This holds what the Ledger pane shows, refreshed with the relay's state.
@MainActor @Observable
final class LedgerWatch {
    /// The network side: records kept, servers linked, catching up, intake, busy, disk.
    private(set) var archive = ArchiveStatus()
    /// The tally: whether this key is trusted, the last day added up, who checked it.
    private(set) var tally = LedgerServer.Status()
    /// What the ledger holds, for the totals (refreshed every couple of minutes).
    private(set) var survey: LedgerSurvey?
    /// The network the relay keeps it for, and whether it's running.
    private(set) var network = BikarNetwork.main
    private(set) var running = false
    /// Map files' names from the gallery, by ID.
    private(set) var mapNames: [String: String] = [:]

    @ObservationIgnored private var server: LedgerServer?
    @ObservationIgnored private var node: PeerNode?
    let keys = TallyKeys()
    private let authors = LockedBox<[String: String]>([:])
    private let witness = LockedBox(RatingWitness())
    @ObservationIgnored private var gallery: Task<Void, Never>?

    /// Where the ledger lives: the container's Application Support/Ledger, a folder per network inside.
    static var directory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Ledger", isDirectory: true)
    }

    /// Test network only, for trying servers out: more tally keys to trust (`-ledger-trust <hex,…>`), a clock moved
    /// on so a day can be added up now (`-ledger-clock-ahead <hours>`), and how long to catch up first
    /// (`-ledger-settle <seconds>`).
    private static func argument(_ name: String) -> String? {
        let a = CommandLine.arguments
        return a.firstIndex(of: name).flatMap { $0 + 1 < a.count ? a[$0 + 1] : nil }
    }

    private var extraTrust: [String] {
        guard network == BikarNetwork.test, let v = Self.argument("-ledger-trust") else { return [] }
        return v.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.filter { Data(hex: $0)?.count == 32 }
    }

    /// The relay's config, made an archive server.
    func configure(_ cfg: inout PeerNode.Config, network: String) {
        self.network = network
        keys.trust = TallyTrust(maintainers: ModerationBook.maintainerKeys, tallies: (keys.trust.keys.map(\.hex)) + extraTrust)
        cfg.archive = keys.policy()
        cfg.archives = true
        cfg.archiveDirectory = Self.directory
    }

    /// The relay node started: its ledger's tally runner, and the gallery read now and every hour.
    func attach(_ n: PeerNode) {
        node = n
        running = true
        let test = network == BikarNetwork.test
        let ahead = test ? (Self.argument("-ledger-clock-ahead").flatMap(Double.init) ?? 0) * 3600 : 0
        let settle = test ? Self.argument("-ledger-settle").flatMap(Double.init) ?? 600 : 600
        let witness = witness, authors = authors
        let s = LedgerServer(node: n, keys: keys, folder: ArchiveLog.folder(base: Self.directory, network: network),
                             witness: { witness.withLock { $0 } }, authors: { authors.withLock { $0 } }, settle: settle,
                             clock: { Date().timeIntervalSince1970 + ahead })
        server = s
        n.onEvent = { e in s.take(e) }
        print("[ledger] keeping the ledger for \(network) as \(n.identity.publicKey.hex)")
        let keys = keys, extra = extraTrust
        gallery?.cancel()
        gallery = Task { [weak self] in
            while !Task.isCancelled {
                if let g = await GalleryFeed.fetch() {
                    keys.trust = TallyTrust(maintainers: ModerationBook.maintainerKeys, tallies: g.tallies + extra)
                    authors.withLock { $0 = GalleryFeed.authors(g) }
                    self?.mapNames = GalleryFeed.names(g)
                }
                try? await Task.sleep(for: .seconds(3600))
            }
        }
    }

    /// The relay stopped (or keeps no ledger).
    func detach() {
        gallery?.cancel()
        gallery = nil
        server = nil
        node = nil
        running = false
        archive = ArchiveStatus()
        tally = LedgerServer.Status()
    }

    /// Every few seconds, with the relay's state: the tally's turn, and what the pane shows.
    func refresh() {
        guard let node, let server else { return }
        server.tick()
        archive = node.archiveStatus
        tally = server.status
        survey = server.survey
    }

    /// What the server has seen of riders' identities, which weighs them in the tally as it weighs ratings.
    func see(_ w: RatingWitness) { witness.withLock { $0 = w } }

    // MARK: For the pane

    /// This Mac's key, short and in full (for the gallery's `tallies`).
    var key: Data? { node?.identity.publicKey }

    /// The latest totals, map by map: Bikar's own maps in their order (their courses named as the app names them),
    /// then map files by the gallery's names.
    var totals: RiddenSummary? {
        guard let survey else { return nil }
        let names = mapNames
        var s = RiddenSummary(survey, mapName: { id in MapGroups.builtIn.first { $0.id == id }?.name ?? names[id] ?? (CustomMapNet.isMapID(id) ? "Map file \(id.prefix(8))" : nil) },
                              courseName: { map, course in MapGroups.builtIn.first { $0.id == map }?.courses.first { $0.id == course }?.name })
        let order = Dictionary(MapGroups.builtIn.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
        s.maps.sort { (order[$0.id] ?? 1000, -$0.riders, $0.name) < (order[$1.id] ?? 1000, -$1.riders, $1.name) }
        return s
    }
}
