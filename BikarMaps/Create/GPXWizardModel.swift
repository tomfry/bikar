import Foundation
import Observation
import simd
import BikarCore

/// The New Map from GPX wizard's state: the track read, the maker's choices, the way back by the roads (found as soon
/// as it's chosen, to show on the map), and the making itself, with its progress and a way to stop it.
@MainActor @Observable
final class GPXWizardModel {
    enum Phase: Equatable {
        /// No track yet: drop one or choose one.
        case choose
        /// Reading the file.
        case reading
        /// The track's read: the choices.
        case options
        /// Making the map.
        case making
        /// It didn't work: why, and the choices to go back to.
        case failed(String)
        /// Made, with things worth knowing.
        case done(URL, [String])
    }

    /// The way back by the roads, found for the preview.
    enum RoadsState: Equatable {
        case idle, finding, found(Double), failed(String)
    }

    var phase: Phase = .choose
    var fileName = ""
    var loadError: String?
    private(set) var track: GPXTrack?
    private(set) var analysis: TrackAnalysis?
    /// Worth knowing about the file: a track it's lost the end of, or more tracks than the one used.
    var trackNotes: [String] { track?.notes ?? [] }

    // The choices.
    var name = ""
    var wayBack: WayBack = .asRecorded { didSet { if wayBack == .byRoads { findRoadsBack() } } }
    var heights: MapMaker.HeightSource = .terrain
    var layers: Set<String> = Set(OSMBridge.layers.map(\.id))
    var nameRoads = true
    var look: LookPreset = LookPreset.named("riders-choice") ?? LookPreset.all[0] {
        didSet { if case .string(let t)? = look.theme["time"] { time = t } }
    }
    /// The time of day: any (the rider's choice), sunrise, day, sunset or night.
    var time = "any"

    // Making.
    /// The map just made.
    private(set) var made: MapMaker.Result?
    var progress = 0.0
    var step = ""
    private var task: Task<Void, Never>?
    private var working: Task<Result<MapMaker.Result, Error>, Never>?
    var roadsBack: [SIMD2<Double>]?
    var roadsState: RoadsState = .idle
    /// The way back by the roads is the track's own road: it'll be ridden back the same way.
    private(set) var roadsBackIsTheTrack = false
    private var roadsTask: Task<Void, Never>?
    /// When OpenStreetMap's data for the way back, and for the map being made, was OpenStreetMap's own.
    var roadsDate: Date?
    var osmDate: Date?

    /// Where downloads are kept: the app's own caches.
    static let cache: URL = {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("MapMaker", isDirectory: true)
    }()

    static let times: [(id: String, title: String)] = [("any", "Rider's choice"), ("sunrise", "Sunrise"), ("day", "Day"), ("sunset", "Sunset"), ("night", "Night")]

    // MARK: Reading

    /// Reads a GPX file (off the main thread), and sets the choices that suit it.
    func load(_ url: URL) {
        // The last track's way back isn't this one's.
        roadsTask?.cancel()
        roadsBack = nil
        roadsState = .idle
        phase = .reading
        loadError = nil
        fileName = url.lastPathComponent
        let access = url.startAccessingSecurityScopedResource()
        let data = try? Data(contentsOf: url)
        if access { url.stopAccessingSecurityScopedResource() }
        guard let data else {
            loadError = "\(url.lastPathComponent) couldn't be read. Choose it again with Choose GPX File…"
            phase = .choose
            return
        }
        let fallbackName = url.deletingPathExtension().lastPathComponent.replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: "-", with: " ")
        Task {
            let result = await Task.detached(priority: .userInitiated) { () -> Result<(GPXTrack, TrackAnalysis), Error> in
                do {
                    let t = try GPXTrack(data: data)
                    return .success((t, try TrackAnalysis(t)))
                } catch {
                    return .failure(error)
                }
            }.value
            switch result {
            case .success(let (t, a)):
                self.track = t
                self.analysis = a
                self.name = Self.suggestedName(t.name ?? fallbackName)
                self.heights = .terrain
                self.roadsBack = nil
                self.roadsState = .idle
                self.wayBack = a.recommended
                self.phase = .options
            case .failure(let e):
                self.loadError = "\(e)"
                self.phase = .choose
            }
        }
    }

    /// A name from the track's: cut to 40 characters and to what a map's name may hold.
    static func suggestedName(_ raw: String) -> String {
        var s = raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        if let c = RoadNames.clean(s) { s = c }
        if s.count > 40 { s = String(s.prefix(40)).trimmingCharacters(in: .whitespaces) }
        return MapText.problem(s, .title) == nil ? s : "My GPX Map"
    }

    var nameProblem: String? {
        let t = name.trimmingCharacters(in: .whitespaces)
        if t.isEmpty { return "Give the map a name." }
        return MapText.problem(t, .title).map { "The name \($0)." }
    }

    /// Why the map can't be made with these choices, or nil.
    var blocker: String? {
        if let nameProblem { return nameProblem }
        if heights == .gpx, track?.points.contains(where: { $0.ele != nil }) != true { return "This file has no heights: choose From the terrain." }
        if wayBack == .byRoads, case .failed(let why) = roadsState { return why }
        if let lap = estimatedLap, lap < 2000 { return String(format: "The lap would be only %.1f km: a lap is at least 2 km. Try Back the same way.", lap / 1000) }
        return nil
    }

    /// The lap's length, roughly, before the map is made.
    var estimatedLap: Double? {
        guard let a = analysis else { return nil }
        switch wayBack {
        case .asRecorded: return a.length + a.gap
        case .sameWay: return a.shape == .outAndBack ? a.length : 2 * a.length
        case .straight: return a.length + a.gap
        case .byRoads:
            guard let r = roadsBack else { return a.length + a.gap }
            return a.length + TrackAnalysis.pathLength(r)
        }
    }

    // MARK: The way back by the roads

    private func findRoadsBack() {
        guard let a = analysis, roadsBack == nil, roadsState != .finding else { return }
        roadsState = .finding
        roadsDate = nil
        roadsTask?.cancel()
        let osm = OSMBridge(cache: Self.cache)
        let end = a.path[a.path.count - 1], start = a.path[0], frame = a.frame
        roadsTask = Task {
            let search = Task.detached(priority: .userInitiated) { () -> Result<[SIMD2<Double>], Error> in
                do {
                    let apart = simd_distance(end, start)
                    guard apart < 60_000 else { throw MapMakerError("The ends are too far apart to find a way back by the roads.") }
                    let margin = max(1500, apart * 0.4)
                    let nw = frame.latLon(simd_min(end, start) - margin), se = frame.latLon(simd_max(end, start) + margin)
                    let ways = try await osm.roads(south: se.x, west: nw.y, north: nw.x, east: se.y, frame: frame)
                    guard let r = RoadRouter.route(from: end, to: start, ways: ways) else {
                        throw MapMakerError("No roads join the track's end back to its start. Choose another way back.")
                    }
                    return .success(r)
                } catch {
                    return .failure(error)
                }
            }
            // Cancelling this reaches the search too, so it stops asking the servers.
            let result = await withTaskCancellationHandler { await search.value } onCancel: { search.cancel() }
            guard !Task.isCancelled else { return }
            switch result {
            case .success(let r):
                self.roadsBack = r
                self.roadsDate = osm.dataDate
                self.roadsBackIsTheTrack = LoopPath.retraces(r, a.path)
                self.roadsState = .found(TrackAnalysis.pathLength(r))
            case .failure(let e):
                self.roadsState = .failed("\(e)")
            }
        }
    }

    // MARK: Making

    /// Makes the map in a folder of its own out of the way, moves it into the library when it's whole, then hands it to
    /// `onCreate`. Stopped, or if it doesn't work, only that folder is cleared away: never anything in the library.
    func make(library: Library, author: String, onCreate: @escaping (URL, MapMaker.Result) -> Void) {
        guard let a = analysis, blocker == nil else { return }
        let title = name.trimmingCharacters(in: .whitespaces)
        let id = library.newFolder(for: title).lastPathComponent
        var o = MapMaker.Options(name: title)
        o.id = MapText.isIdentifier(id) ? id : nil
        o.author = author
        o.wayBack = wayBack
        o.heights = heights
        o.layers = layers
        o.nameRoads = nameRoads
        var theme = look.applied(to: nil)
        if case .object(var t) = theme { t["time"] = .string(time); theme = .object(t) }
        o.theme = theme
        o.cache = Self.cache
        let options = o
        let making = FileManager.default.temporaryDirectory.appendingPathComponent("New Map \(UUID().uuidString)", isDirectory: true)
        phase = .making
        progress = 0
        step = "Starting…"
        osmDate = nil
        let osm = OSMBridge(cache: Self.cache)
        // The work runs detached (off the main thread); Stop cancels it directly, as cancelling the task that waits for
        // it wouldn't reach it.
        let work = Task.detached(priority: .userInitiated) { () -> Result<MapMaker.Result, Error> in
            do {
                let r = try await MapMaker.make(a, options: options, osm: osm) { f, s in
                    Task { @MainActor in
                        self.progress = max(self.progress, f)
                        self.step = s
                        self.osmDate = osm.dataDate
                    }
                }
                try MapMaker.write(r.files, to: making)
                return .success(r)
            } catch {
                return .failure(error)
            }
        }
        working = work
        task = Task {
            let result = await work.value
            if work.isCancelled || Task.isCancelled || { if case .failure(let e) = result { return e is CancellationError } else { return false } }() {
                try? FileManager.default.removeItem(at: making)
                self.phase = .options
                return
            }
            switch result {
            case .success(let r):
                let folder: URL
                do {
                    folder = try library.takeIn(making, name: title)
                } catch {
                    try? FileManager.default.removeItem(at: making)
                    self.phase = .failed("The map was made, but it couldn't be put in your maps: \(error.localizedDescription)")
                    return
                }
                self.made = r
                self.osmDate = r.osmDate
                if r.notes.isEmpty {
                    onCreate(folder, r)
                } else {
                    self.phase = .done(folder, r.notes)
                }
            case .failure(let e):
                try? FileManager.default.removeItem(at: making)
                self.phase = .failed("\(e)")
            }
        }
    }

    func cancel() {
        working?.cancel()
        task?.cancel()
        working = nil
        roadsTask?.cancel()
        if roadsState == .finding { roadsState = .idle }
    }

    func back() {
        phase = analysis == nil ? .choose : .options
    }

    func startOver() {
        cancel()
        roadsTask?.cancel()
        track = nil
        analysis = nil
        roadsBack = nil
        roadsState = .idle
        phase = .choose
    }

    // MARK: For the preview

    /// The track's points to draw (at most about 2,500), latitude and longitude.
    var trackLine: [SIMD2<Double>] {
        guard let t = track else { return [] }
        let every = max(t.points.count / 2500, 1)
        var out = stride(from: 0, to: t.points.count, by: every).map { SIMD2(t.points[$0].lat, t.points[$0].lon) }
        if let last = t.points.last { out.append(SIMD2(last.lat, last.lon)) }
        return out
    }

    /// The way back to draw, latitude and longitude (empty for the same road back).
    var wayBackLine: [SIMD2<Double>] {
        guard let a = analysis, let t = track, let first = t.points.first, let last = t.points.last else { return [] }
        switch wayBack {
        case .sameWay: return []
        case .asRecorded, .straight:
            return a.gap > 5 ? [SIMD2(last.lat, last.lon), SIMD2(first.lat, first.lon)] : []
        case .byRoads:
            guard let r = roadsBack else { return [] }
            return [SIMD2(last.lat, last.lon)] + r.map { a.frame.latLon($0) } + [SIMD2(first.lat, first.lon)]
        }
    }

    /// The GPX's heights against distance (km, m), smoothed, about 400 points; empty without heights.
    var profile: [(km: Double, m: Double)] {
        guard let a = analysis, a.ele.contains(where: { $0 != nil }) else { return [] }
        let h = ProfileFitter.smooth(MapMaker.fillHeights(a.ele, a.path), sigma: 40 / TrackAnalysis.step, circular: false)
        let every = max(h.count / 400, 1)
        return stride(from: 0, to: h.count, by: every).map { (Double($0) * TrackAnalysis.step / 1000, h[$0]) }
    }
}
