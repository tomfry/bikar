import Foundation
import SceneKit
import simd
import BikarCore
import BikarModelKit

/// Streams the roadside (RouteDressing's chunks) the way the terrain is streamed: chunks within reach of the
/// camera are built off the main thread, uploaded to the GPU, and swapped into the scene one per frame; chunks
/// left far behind are dropped. On a big map (Velora, with every road of the island) only the nearby country
/// is ever resident; on a small one everything near the loop simply stays.
@MainActor
final class DressingStreamer: ViewReach {
    struct Info: Sendable {
        let centre: SIMD3<Float>
        let lamps: [SIMD3<Float>]
        let crowd: [SIMD3<Float>]
        /// The lights that streak the road; a lamp nothing gave a colour of its own is in the sky's lamp colour.
        let smears: [NightSmear]

        init(_ c: RouteDressing.Chunk) {
            (centre, lamps, crowd) = (c.centre, c.lamps, c.crowd)
            let own = c.smears
            smears = own + c.lamps.filter { l in !own.contains { simd_distance_squared($0.at, l) < 1 } }.map { NightSmear(at: $0, colour: .zero, half: 0.3, pull: 0.6) }
        }
    }

    let root = SCNNode()
    /// The view, for uploading geometry before it's shown.
    weak var view: SCNView?

    private let world: WorldModel
    private let units: Units
    /// What the ride races for (`RouteDressing.Race`; nil, a free ride): its finish, start and flamme rouge, or the line's
    /// neutral arch.
    private let race: RouteDressing.Race?
    private let jobs: [RouteDressing.Job]
    private let makeNode: (RouteDressing.Chunk) -> SCNNode
    private var nodes: [Int: SCNNode] = [:]
    private var infos: [Int: Info] = [:]
    private var inFlight = Set<Int>()
    private var ready: [(Int, RouteDressing.Chunk)] = []
    private var queue: [Int] = []
    private var wanted = Set<Int>()
    private var lastPlan: Double = 0

    /// Chunks within `keep` of the camera are shown; beyond `drop` they go.
    private var keep: Float
    private var drop: Float
    /// The graphics level's own, which the shorter view (`ViewReach`) draws in.
    private let own: (keep: Float, drop: Float)
    func setReach(_ share: Float) { (keep, drop) = (own.keep * share, own.drop * share) }
    /// Chunks built at once: two on a phone, up to four with cores to spare (a Mac, a Pro iPad).
    static let maxJobs = max(2, min(4, (ProcessInfo.processInfo.activeProcessorCount - 2) / 2))
    /// Many cores: build at the same priority as the ride's own work, not in the background.
    static let roomy = ProcessInfo.processInfo.activeProcessorCount >= 10

    /// `keep`: how far (metres) chunks are kept, from the graphics level. `reach` instead for the setup screen's map,
    /// which streams a tighter circle and drops chunks sooner. `race`: what the ride races for (nil, a ride without a
    /// finish; the map table's is `RouteDressing.Race.preview`).
    init(world: WorldModel, units: Units, race: RouteDressing.Race?, keep: Float = 1500, reach: Float? = nil,
         makeNode: @escaping (RouteDressing.Chunk) -> SCNNode) {
        self.world = world
        self.units = units
        self.race = race
        self.makeNode = makeNode
        jobs = RouteDressing.jobs(world)
        self.keep = reach ?? keep
        drop = self.keep + (reach == nil ? 450 : 200)
        own = (self.keep, drop)
    }

    /// Drops every chunk (the map zoomed back out).
    func clear() {
        for (_, n) in nodes { n.removeFromParentNode() }
        nodes.removeAll()
        infos.removeAll()
        wanted.removeAll()
        queue.removeAll()
        ready.removeAll()
    }

    /// What's in the scene, for the lamp and crowd picking.
    var loaded: [Info] { Array(infos.values) }
    var count: Int { nodes.count }

    /// Builds everything within reach of the start before the ride is revealed.
    func preload(camera: SIMD3<Float>) async {
        let all = self.jobs
        let near = all.indices.filter { Self.reach(all[$0], camera) < keep }
        wanted = Set(near)
        let world = self.world, units = self.units, race = self.race
        let built = await withTaskGroup(of: (Int, RouteDressing.Chunk).self) { group in
            for i in near { group.addTask { (i, RouteDressing.buildChunk(world, all[i], units: units, race: race)) } }
            var all: [(Int, RouteDressing.Chunk)] = []
            for await c in group { all.append(c) }
            return all
        }
        for (i, c) in built { install(i, c, prepared: false) }
    }

    func update(camera: SIMD3<Float>, now: Double) {
        if now - lastPlan > 0.5 {
            lastPlan = now
            var next = Set<Int>()
            for (i, j) in jobs.enumerated() {
                let d = Self.reach(j, camera)
                if d < keep || (d < drop && nodes[i] != nil) { next.insert(i) }
            }
            for (i, n) in nodes where !next.contains(i) {
                n.removeFromParentNode()
                nodes[i] = nil
                infos[i] = nil
            }
            wanted = next
            // Not what's built and waiting to go in (asking again built every waiting chunk twice).
            let waiting = Set(ready.map(\.0))
            queue = next.filter { nodes[$0] == nil && !inFlight.contains($0) && !waiting.contains($0) }
                .sorted { simd_distance(jobs[$0].centre, camera) < simd_distance(jobs[$1].centre, camera) }
        }
        // Up to two a frame (installing is cheap; SceneKit uploads on its own queue), more with a backlog.
        var budget = ready.count > 4 ? 4 : 2
        while budget > 0, let (i, c) = ready.first {
            ready.removeFirst()
            if wanted.contains(i) { install(i, c, prepared: true) }
            budget -= 1
        }
        pump()
    }

    private func pump() {
        while inFlight.count < Self.maxJobs, !queue.isEmpty {
            let i = queue.removeFirst()
            if inFlight.contains(i) || nodes[i] != nil { continue }
            inFlight.insert(i)
            let world = self.world, units = self.units, race = self.race, job = jobs[i]
            // Below the render and main threads on a phone (older ones have only two fast cores); with cores to spare,
            // as soon as possible.
            Task.detached(priority: Self.roomy ? .userInitiated : .utility) { [weak self] in
                let chunk = RouteDressing.buildChunk(world, job, units: units, race: race)
                await self?.enqueue(i, chunk)
            }
        }
    }

    /// How far the camera is from a chunk: from its nearest end rather than its middle (a chunk is ~400 m of road), so
    /// the road ahead is there out to `keep`, not `keep` less half a chunk.
    private static func reach(_ j: RouteDressing.Job, _ camera: SIMD3<Float>) -> Float {
        max(simd_distance(j.centre, camera) - Float(j.b - j.a) * 0.5, 0)
    }

    private func enqueue(_ i: Int, _ chunk: RouteDressing.Chunk) {
        inFlight.remove(i)
        ready.append((i, chunk))
    }

    private func install(_ i: Int, _ c: RouteDressing.Chunk, prepared: Bool) {
        inFlight.remove(i)
        let node = makeNode(c)
        nodes[i]?.removeFromParentNode()
        nodes[i] = node
        infos[i] = Info(c)
        guard prepared, let view else {
            root.addChildNode(node)
            return
        }
        // Upload buffers off the main thread, then add the chunk: no hitch on first sight.
        let box = NodeBox(node: node)
        view.prepareKeepingAlive([node]) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.nodes[i] === box.node else { return }
                self.root.addChildNode(box.node)
            }
        }
    }
}
