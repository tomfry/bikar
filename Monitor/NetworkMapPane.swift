import SwiftUI
import BikarCore

/// A map of the network as this server sees it: itself in the middle, the other always-on nodes (Bikar Servers,
/// bikar-relays) round it, and a bubble for each course's riders, with lines for how they're linked: straight to this
/// server, through a relay, and (from the watcher's crawl, `PeerSnapshot.reaches`) the servers' own links to them. Open
/// a course to see its riders round the lap where they are, and the links between them.
///
/// It's drawn from what the watcher and the relay already hear, so it costs the network nothing. It's worked out off
/// the main thread once a second, and only while the pane is open; however big the network, the overview is a few dozen
/// shapes, and a course shows at most `NetworkGraph.courseLimit` riders.
struct NetworkMapPane: View {
    @Environment(MonitorModel.self) private var model
    @State private var graph = NetworkGraph()
    @State private var focus: Int?
    @State private var size = CGSize(width: 900, height: 640)

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                if focus != nil { Button("All courses") { focus = nil } }
                Text(graph.summary).foregroundStyle(.secondary).lineLimit(2)
                Spacer()
                legend
            }
            GeometryReader { geo in
                NetworkMapCanvas(graph: graph)
                    .contentShape(Rectangle())
                    .gesture(SpatialTapGesture().onEnded { tap($0.location) })
                    .onAppear { size = geo.size }
                    .onChange(of: geo.size) { _, s in size = s }
            }
            if focus == nil {
                Text("Click a course to see its riders round the lap and who's linked to whom.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(20)
        .task(id: focus) {
            while !Task.isCancelled {
                let peers = model.snap.peers + model.relaySnap.peers, mine = model.ownKeys, focus = focus, size = size
                graph = await Task.detached(priority: .utility) {
                    if let focus { NetworkGraph.course(focus, peers: peers, mine: mine, size: size) }
                    else { NetworkGraph.overview(peers: peers, mine: mine, size: size) }
                }.value
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private var legend: some View {
        HStack(spacing: 10) {
            ForEach([NetworkGraph.Kind.server, .relay, .course, .rider, .bot], id: \.self) { k in
                HStack(spacing: 4) {
                    Circle().fill(k.color).frame(width: 8, height: 8)
                    Text(k.name).font(.caption).foregroundStyle(.secondary)
                }
            }
            ForEach([NetworkGraph.Style.direct, .relayed, .linked], id: \.self) { s in
                HStack(spacing: 4) {
                    Rectangle().fill(s.color).frame(width: 14, height: 2)
                    Text(s.name).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func tap(_ p: CGPoint) {
        guard focus == nil else { return }
        let hit = graph.nodes.filter { $0.course != nil }.min { hypot($0.at.x - p.x, $0.at.y - p.y) < hypot($1.at.x - p.x, $1.at.y - p.y) }
        if let hit, hypot(hit.at.x - p.x, hit.at.y - p.y) < hit.radius + 8 { focus = hit.course }
    }
}

/// The map's drawing of a graph: its links, then its nodes and their names.
struct NetworkMapCanvas: View {
    let graph: NetworkGraph

    var body: some View {
        Canvas { ctx, _ in Self.draw(graph, ctx) }
    }

    static func draw(_ g: NetworkGraph, _ ctx: GraphicsContext) {
        for e in g.edges {
            let a = g.nodes[e.a].at, b = g.nodes[e.b].at
            var p = Path()
            p.move(to: a)
            p.addLine(to: b)
            let width = e.style == .mesh ? 0.7 : min(1.2 + log2(Double(max(e.weight, 1))) * 1.2, 8)
            ctx.stroke(p, with: .color(e.style.color.opacity(e.style == .mesh ? 0.4 : 0.75)),
                       style: StrokeStyle(lineWidth: width, dash: e.style == .relayed ? [5, 4] : []))
            if e.weight > 1, e.style != .mesh {
                ctx.draw(Text("\(e.weight)").font(.system(size: 10, weight: .semibold)).foregroundStyle(e.style.color),
                         at: CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2 - 7))
            }
        }
        for n in g.nodes {
            let r = n.radius
            let circle = Path(ellipseIn: CGRect(x: n.at.x - r, y: n.at.y - r, width: 2 * r, height: 2 * r))
            ctx.fill(circle, with: .color(n.kind.color.opacity(n.kind == .course ? 0.3 : 0.9)))
            ctx.stroke(circle, with: .color(n.kind.color), lineWidth: n.kind == .course ? 2 : 1)
            guard n.showsLabel else { continue }
            ctx.draw(Text(n.label).font(.system(size: 11, weight: .semibold)), at: CGPoint(x: n.at.x, y: n.at.y + r + 3), anchor: .top)
            if !n.detail.isEmpty {
                ctx.draw(Text(n.detail).font(.system(size: 10)).foregroundStyle(.secondary), at: CGPoint(x: n.at.x, y: n.at.y + r + 17), anchor: .top)
            }
        }
    }

}

/// What the network map draws: nodes at their places and the links between them (`NetworkMapPane`).
struct NetworkGraph: Sendable {
    enum Kind: Hashable, Sendable {
        case me, server, relay, tool, node, course, rider, bot
        var color: Color {
            switch self {
            case .me: .white
            case .server: .yellow
            case .relay: .cyan
            case .tool, .node: .gray
            case .course: .purple
            case .rider: .green
            case .bot: .orange
            }
        }
        var name: String {
            switch self {
            case .me: "This server"
            case .server: "Bikar Server"
            case .relay: "bikar-relay"
            case .tool: "bikar tool"
            case .node: "Other node"
            case .course: "Course"
            case .rider: "Rider"
            case .bot: "Bot"
            }
        }
    }

    enum Style: Hashable, Sendable {
        /// Linked to this server straight, through a relay, a server's own links (from the crawl), riders' links.
        case direct, relayed, linked, mesh
        var color: Color {
            switch self {
            case .direct: .green
            case .relayed: .orange
            case .linked: .cyan
            case .mesh: .secondary
            }
        }
        var name: String {
            switch self {
            case .direct: "Direct"
            case .relayed: "Through a relay"
            case .linked: "A server's links"
            case .mesh: "Riders' links"
            }
        }
    }

    struct Node: Sendable {
        var kind: Kind
        var label: String
        var detail = ""
        var at: CGPoint
        var radius: CGFloat
        /// A course bubble's course (its network number).
        var course: Int?
        var showsLabel = true
    }

    struct Edge: Sendable {
        var a: Int
        var b: Int
        var weight: Int
        var style: Style
    }

    var nodes: [Node] = []
    var edges: [Edge] = []
    var summary = "Listening…"

    /// The most riders a course shows: past this the same ones each second (by key), so the picture holds still.
    static let courseLimit = 300

    // MARK: Building

    /// Every peer heard, once each: the watcher's view and the relay's merged, this server's own nodes left out.
    static func merge(_ peers: [PeerSnapshot], mine: Set<Data>) -> [PeerSnapshot] {
        var by: [Data: PeerSnapshot] = [:]
        for p in peers where p.card != nil && !mine.contains(p.key) {
            guard var q = by[p.key] else {
                by[p.key] = p
                continue
            }
            if q.state == nil { q.state = p.state }
            if q.reaches.count < p.reaches.count { q.reaches = p.reaches }
            if !q.connected, p.connected {
                q.connected = true
                q.relay = p.relay
                q.viaRelay = p.viaRelay
            }
            q.archives = q.archives || p.archives
            by[p.key] = q
        }
        return Array(by.values)
    }

    static func kind(_ c: PeerCard) -> Kind {
        switch c.nodeKind {
        case "server": .server
        case "relay": .relay
        case "tool": .tool
        default: .node
        }
    }

    private static func around(_ mid: CGPoint, _ angle: Double, _ r: CGFloat) -> CGPoint {
        CGPoint(x: mid.x + CGFloat(cos(angle)) * r, y: mid.y + CGFloat(sin(angle)) * r)
    }

    private static func plural(_ n: Int, _ one: String, _ many: String) -> String { "\(n) \(n == 1 ? one : many)" }

    /// The always-on nodes on a ring, in name order: each one's place in `nodes` by key.
    private static func ring(_ always: [PeerSnapshot], into g: inout NetworkGraph, mid: CGPoint, r: CGFloat) -> [Data: Int] {
        var index: [Data: Int] = [:]
        for (i, p) in always.enumerated() {
            let c = p.card!
            let at = around(mid, -.pi / 2 + Double(i) / Double(max(always.count, 1)) * 2 * .pi, r)
            g.nodes.append(Node(kind: kind(c), label: NameRules.tidy(c.name), detail: p.archives ? "keeps the ledger" : "", at: at, radius: 10))
            index[p.key] = g.nodes.count - 1
        }
        return index
    }

    /// The whole network: this server, the always-on nodes, and a bubble for each course's riders.
    static func overview(peers raw: [PeerSnapshot], mine: Set<Data>, size: CGSize) -> NetworkGraph {
        let peers = merge(raw, mine: mine)
        var g = NetworkGraph()
        let mid = CGPoint(x: size.width / 2, y: size.height / 2 - 10)
        let scale = max(min(size.width, size.height) / 2 - 50, 80)
        g.nodes.append(Node(kind: .me, label: "This server", at: mid, radius: 14))
        let always = peers.filter { $0.card?.role == .node }.sorted { ($0.card?.name ?? "") < ($1.card?.name ?? "") }
        let index = ring(always, into: &g, mid: mid, r: scale * 0.42)
        for p in always where p.connected { g.edges.append(Edge(a: 0, b: index[p.key]!, weight: 1, style: p.viaRelay ? .relayed : .direct)) }

        let riders = peers.filter { $0.card?.role == .rider }
        let groups = Dictionary(grouping: riders) { Int($0.state?.map ?? 0) }
        let order = groups.keys.sorted { (groups[$0]!.count, $1) > (groups[$1]!.count, $0) }
        var heard = 0
        for (k, course) in order.enumerated() {
            let list = groups[course]!
            let keys = Set(list.map(\.key))
            let bots = list.filter { $0.card?.isBot == true }.count
            // Links between them, each heard from either end.
            var pairs = Set<[Data]>()
            for r in list { for o in r.reaches where keys.contains(o) { pairs.insert(r.key.lexicographicallyPrecedes(o) ? [r.key, o] : [o, r.key]) } }
            heard += pairs.count
            var detail = [plural(list.count - bots, "rider", "riders"), bots > 0 ? plural(bots, "bot", "bots") : nil].compactMap { $0 }.joined(separator: " · ")
            if !pairs.isEmpty { detail += " · " + plural(pairs.count, "link", "links") }
            let name = course == 0 ? "Not on a course" : (MapLibrary.find(index: course)?.name ?? "Course \(course)")
            let at = around(mid, -.pi / 2 + 0.35 + Double(k) / Double(order.count) * 2 * .pi, scale * 0.86)
            g.nodes.append(Node(kind: .course, label: name, detail: detail, at: at, radius: min(10 + 3.5 * CGFloat(Double(list.count).squareRoot()), 44),
                                course: course))
            let ci = g.nodes.count - 1
            // How they reach this server: straight, or through a relay.
            let direct = list.filter { $0.connected && $0.relay == nil }.count
            if direct > 0 { g.edges.append(Edge(a: 0, b: ci, weight: direct, style: .direct)) }
            let carried = Dictionary(grouping: list.filter { $0.connected && $0.relay != nil }) { $0.relay! }
            for (relay, l) in carried {
                if let ni = index[relay] { g.edges.append(Edge(a: ni, b: ci, weight: l.count, style: .relayed)) }
                else { g.edges.append(Edge(a: 0, b: ci, weight: l.count, style: .relayed)) }
            }
            // The always-on nodes' own links to them (from the crawl).
            for p in always {
                let n = p.reaches.filter { keys.contains($0) }.count
                if n > 0, let ni = index[p.key] { g.edges.append(Edge(a: ni, b: ci, weight: n, style: .linked)) }
            }
        }
        let bots = riders.filter { $0.card?.isBot == true }.count
        g.summary = riders.isEmpty && always.isEmpty ? "Nobody else heard yet."
            : [plural(riders.count - bots, "rider", "riders") + (bots > 0 ? " and " + plural(bots, "bot", "bots") : ""),
               "on " + plural(order.filter { $0 != 0 }.count, "course", "courses"),
               plural(always.count, "other server or relay", "other servers and relays"),
               heard > 0 ? plural(heard, "link between riders", "links between riders") + " heard" : nil].compactMap { $0 }.joined(separator: " · ")
        return g
    }

    /// One course: its riders round a ring by where they are on the lap, the links between them, and the always-on
    /// nodes round the outside with the riders they reach or carry.
    static func course(_ course: Int, peers raw: [PeerSnapshot], mine: Set<Data>, size: CGSize) -> NetworkGraph {
        let peers = merge(raw, mine: mine)
        var g = NetworkGraph()
        let mid = CGPoint(x: size.width / 2, y: size.height / 2 - 10)
        let scale = max(min(size.width, size.height) / 2 - 50, 80)
        let name = course == 0 ? "Not on a course" : (MapLibrary.find(index: course)?.name ?? "Course \(course)")
        let all = peers.filter { $0.card?.role == .rider && Int($0.state?.map ?? 0) == course }
        let shown = all.count > courseLimit ? Array(all.sorted { $0.key.lexicographicallyPrecedes($1.key) }.prefix(courseLimit)) : all
        g.nodes.append(Node(kind: .course, label: name, at: mid, radius: 6))
        let lap = course == 0 ? 0 : MapLap.of(index: course)?.length ?? 0
        var index: [Data: Int] = [:]
        for r in shown {
            // Where on the lap (or, off a course, a place of its own).
            let f = lap > 0 ? (Double(r.state?.s ?? 0) / lap).truncatingRemainder(dividingBy: 1)
                : Double(r.key.prefix(2).reduce(0) { $0 * 256 + Int($1) }) / 65_536
            let bot = r.card?.isBot == true
            g.nodes.append(Node(kind: bot ? .bot : .rider, label: NameRules.tidy(r.card?.name ?? ""), at: around(mid, -.pi / 2 + f * 2 * .pi, scale * 0.66),
                                radius: bot ? 3.5 : 5, showsLabel: shown.count <= 40))
            index[r.key] = g.nodes.count - 1
        }
        var pairs = Set<[Int]>()
        for r in shown {
            guard let i = index[r.key] else { continue }
            for o in r.reaches { if let j = index[o], i != j { pairs.insert([min(i, j), max(i, j)]) } }
        }
        for p in pairs { g.edges.append(Edge(a: p[0], b: p[1], weight: 1, style: .mesh)) }
        let always = peers.filter { $0.card?.role == .node }.sorted { ($0.card?.name ?? "") < ($1.card?.name ?? "") }
        let ring = ring(always, into: &g, mid: mid, r: scale * 0.98)
        for p in always {
            guard let ni = ring[p.key] else { continue }
            for o in p.reaches { if let j = index[o] { g.edges.append(Edge(a: ni, b: j, weight: 1, style: .linked)) } }
        }
        for r in shown { if let rel = r.relay, let ni = ring[rel], let j = index[r.key] { g.edges.append(Edge(a: ni, b: j, weight: 1, style: .relayed)) } }
        let bots = all.filter { $0.card?.isBot == true }.count
        g.summary = "\(name): " + plural(all.count - bots, "rider", "riders") + (bots > 0 ? " and " + plural(bots, "bot", "bots") : "")
            + (all.count > shown.count ? " (showing \(shown.count))" : "") + " · " + plural(pairs.count, "link", "links") + " between them heard"
        return g
    }
}
