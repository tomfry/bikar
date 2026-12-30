import SwiftUI
import simd
import BikarCore
import BikarApp

/// Bikar's own maps on the map screen (`MapScreen`): pick the world you ride in (the worlds the packs' index,
/// `Maps/maps.json`, groups Bikar's maps into, or the maps bikar.app has sent), then the course on it. A world with Auto
/// (`auto` in the index) offers one picked to suit the road. Maps riders add themselves are the screen's own section
/// ("Your maps").
struct MapPicker: View {
    @Environment(AppModel.self) private var app
    @Environment(\.horizontalSizeClass) private var width
    /// A phone's width: the worlds side by side have room for a picture and a name each.
    private var compact: Bool { width == .compact }

    /// A world on the picker: one of the index's (`BuiltInPacks.World`), or the maps bikar.app has sent.
    struct World: Hashable, Identifiable {
        let id: String
        let title: String
        let blurb: String
        let symbol: String
        /// The packs whose courses are this world's; empty for the maps bikar.app has sent.
        let packs: [String]
        let auto: Bool
        /// The tile's chart draws every course (`all`) or its first (`first`).
        let thumbnail: String

        init(_ w: BuiltInPacks.World) {
            id = w.id; title = w.name; blurb = w.blurb; symbol = w.symbol; packs = w.packs; auto = w.auto; thumbnail = w.thumbnail
        }
        private init(id: String, title: String, blurb: String, symbol: String) {
            self.id = id; self.title = title; self.blurb = blurb; self.symbol = symbol; packs = []; auto = false; thumbnail = "all"
        }

        /// A world is its id: its title and blurb are words in the rider's language, which can change.
        static func == (a: World, b: World) -> Bool { a.id == b.id }
        func hash(into h: inout Hasher) { h.combine(id) }

        static var downloaded: World {
            World(id: "downloaded", title: tr("New maps", comment: "The map screen: the world tile for maps downloaded from bikar.app. Short."),
                  blurb: tr("Maps from bikar.app, checked and signed by Bikar's maintainers.", comment: "The map screen: under the New maps tile."),
                  symbol: "square.and.arrow.down.fill")
        }
        /// The title in capitals: a world's is a name, the downloaded maps' is words.
        var capitals: String { isDownloaded ? title.inCapitals : title.uppercased() }
        var isDownloaded: Bool { id == "downloaded" }
        /// Bikar's own worlds, as the index groups them.
        static var builtIn: [World] { BuiltInPacks.index.worlds.map(World.init) }

        /// The world a course belongs to: downloaded maps (bikar.app's) apart from the built-in worlds; nil for a map a
        /// rider added (those are "Your maps").
        static func of(_ d: RouteDesign) -> World? {
            if MapLibrary.isCustom(d.id) { return nil }
            if MapLibrary.isDownloaded(d.id) { return .downloaded }
            return builtIn.first { w in d.dataFile.map(w.packs.contains) ?? false }
        }
        func contains(_ d: RouteDesign) -> Bool { World.of(d) == self }
        var courses: [RouteDesign] { MapLibrary.everything.filter(contains) }
        /// The worlds to offer: New maps only once there are some.
        static var shown: [World] { builtIn + (MapLibrary.downloaded.isEmpty ? [] : [.downloaded]) }
    }

    var body: some View {
        @Bindable var app = app
        let chosen = app.setup.request.mapID
        let resolved = app.design
        // Downloaded maps arrive in the background; this redraws the picker when they do.
        let _ = app.mapDownloads.installed.count
        // The world follows the chosen course: any of a world's courses keeps it selected. With a map of your own chosen,
        // the first world's courses are on show and no world is lit.
        let mine = chosen != "auto" && MapLibrary.isCustom(chosen)
        let shown = World.shown
        let world: World = MapLibrary.find(chosen).flatMap(World.of) ?? shown[0]
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: tr("Bikar's maps", comment: "The map screen: the heading over the maps that come with Bikar."), trailing: mine ? nil : world.capitals)
            HStack(alignment: .top, spacing: compact ? 6 : 10) {
                ForEach(shown) { w in
                    WorldTile(world: w, selected: !mine && w == world, stacked: compact) {
                        // A world with Auto chooses it; any other its first course.
                        withAnimation(.snappy) { app.setup.request.mapID = w.auto ? "auto" : (w.courses.first?.id ?? "auto") }
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            // A phone's tiles have no room for what each world is: the one on show says it under them.
            if compact {
                Text(world.blurb).font(Theme.body(12, .medium)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
            }
            SectionHeader(title: tr("Choose your course", comment: "The map screen: the heading over the courses on the chosen map."), trailing: nil)
                .padding(.top, 4)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 165), spacing: 10)], spacing: 10) {
                if world.auto {
                    // An empty count keeps its line, so Auto's tile is as tall as the courses'.
                    MapTile(design: nil, selected: chosen == "auto", dimmed: false, resolvedName: chosen == "auto" ? resolved.name : nil, count: CourseCount(), fills: true) {
                        withAnimation(.snappy) { app.setup.request.mapID = "auto" }
                    }
                    .id("auto")
                }
                ForEach(world.courses) { d in
                    MapTile(design: d, selected: chosen == d.id, dimmed: false, resolvedName: nil, count: app.courseCount(d), fills: true) {
                        withAnimation(.snappy) { app.setup.request.mapID = d.id }
                    }
                    .id(d.id)
                }
            }
            .padding(.vertical, 2)
            // Everyone's totals for these courses come from the ledger's tallies, fetched while riding with others.
            .task(id: world.id) { app.tallies.want(world.courses) }
            if !mine { CourseCountLine(count: app.courseCount(resolved)) }
            if mine {
                EmptyView()
            } else if !world.isDownloaded, !resolved.followRegions {
                // A course on a map whose country doesn't follow its regions (a city): what it is, and its lap.
                Text("\(resolved.blurb) \(Format.distance(MapLap.of(resolved).length, app.settings.units)) \(Format.distanceUnit(app.settings.units)) a lap.")
                    .font(Theme.body(11, .medium)).foregroundStyle(Theme.dim)
            } else if let scenery = resolved.sceneryTitle {
                Text("\(resolved.name) runs through \(scenery.inSentence): the scenery follows the course.")
                    .font(Theme.body(11, .medium)).foregroundStyle(Theme.dim)
            } else {
                Text(resolved.blurb).font(Theme.body(11, .medium)).foregroundStyle(Theme.dim)
            }
        }
    }
}

/// One of the worlds, with a little chart of it.
struct WorldTile: View {
    let world: MapPicker.World
    let selected: Bool
    /// The picture over the name, for a phone.
    var stacked = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Group {
                if stacked { tall } else { wide }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: stacked ? .top : .leading)
            .neonCard(selected ? Theme.yellow : Theme.violet.opacity(0.5), padding: 10)
            .scaleEffect(selected ? 1.0 : 0.97)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(world.title) map")
        .accessibilityIdentifier("world_\(world.id)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var courses: some View {
        Text("\(world.courses.count) COURSES", comment: "The map screen: how many courses a map has. Very short, in capitals.")
            .font(Theme.mono(10, .heavy)).foregroundStyle(selected ? Theme.yellow : Theme.lime).lineLimit(1).minimumScaleFactor(0.6)
    }

    private var tall: some View {
        VStack(spacing: 5) {
            WorldThumbnail(world: world, color: selected ? Theme.yellow : Theme.cyan).frame(width: 64, height: 64)
            Text(world.capitals).font(Theme.mono(12, .black)).foregroundStyle(.white).lineLimit(2).minimumScaleFactor(0.6)
                .multilineTextAlignment(.center)
            Spacer(minLength: 0)
            courses
        }
    }

    private var wide: some View {
        HStack(spacing: 10) {
            WorldThumbnail(world: world, color: selected ? Theme.yellow : Theme.cyan)
                .frame(width: 64, height: 64)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Image(systemName: world.symbol).font(.system(size: 11, weight: .bold)).foregroundStyle(selected ? Theme.yellow : Theme.cyan)
                    Text(world.capitals).font(Theme.mono(13, .black)).foregroundStyle(.white)
                }
                Text(world.blurb).font(Theme.body(11, .medium)).foregroundStyle(Theme.dim)
                    .lineLimit(4).fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
                courses
            }
            Spacer(minLength: 0)
        }
    }
}

/// A world's little chart, from its packs: their coasts and lakes, its first course's river, and its courses' roads
/// (every course thin, or its first bright, as the index says).
struct WorldThumbnail: View {
    let world: MapPicker.World
    let color: Color

    var body: some View {
        Canvas { ctx, size in
            func map(_ p: SIMD2<Double>) -> CGPoint { CGPoint(x: 3 + (size.width - 6) * p.x, y: 3 + (size.height - 6) * p.y) }
            let courses = world.courses
            // The packs' own worlds: their coasts and lakes, each in its pack's box (a course's unit box).
            for pack in world.packs.compactMap(BuiltInPacks.pack) {
                let box = pack.file.world.box
                for ring in pack.file.world.terrain?.coasts ?? [] {
                    var path = Path()
                    for (i, p) in ring.enumerated() { let q = map(box.unit(p)); i == 0 ? path.move(to: q) : path.addLine(to: q) }
                    path.closeSubpath()
                    ctx.fill(path, with: .color(color.opacity(0.28)))
                    ctx.stroke(path, with: .color(color), lineWidth: 1.2)
                }
                for lake in pack.file.world.terrain?.lakes ?? [] {
                    var path = Path()
                    for (i, p) in lake.points.enumerated() { let q = map(box.unit(p)); i == 0 ? path.move(to: q) : path.addLine(to: q) }
                    path.closeSubpath()
                    ctx.fill(path, with: .color(Color(hex: 0x3A8FD0)))
                }
            }
            if let first = courses.first, first.river.count > 1 {
                var river = Path()
                for (i, p) in first.catmullRomOpen(first.river).enumerated() { i == 0 ? river.move(to: map(p)) : river.addLine(to: map(p)) }
                ctx.stroke(river, with: .color(Color(hex: 0x3A8FD0)), style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
            }
            if world.isDownloaded {
                for d in courses.prefix(6) {
                    let line = d.polyline(samples: 200)
                    var path = Path()
                    for (i, p) in line.pts.enumerated() { i == 0 ? path.move(to: map(p)) : path.addLine(to: map(p)) }
                    ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
                }
            } else if world.thumbnail == "all" {
                for d in courses {
                    let line = d.polyline(samples: 200)
                    var path = Path()
                    for (i, p) in line.pts.enumerated() { i == 0 ? path.move(to: map(p)) : path.addLine(to: map(p)) }
                    ctx.stroke(path, with: .color(.white.opacity(0.55)), lineWidth: 0.7)
                }
            } else if let d = courses.first {
                let line = d.polyline(samples: 300)
                var path = Path()
                for (i, p) in line.pts.enumerated() { i == 0 ? path.move(to: map(p)) : path.addLine(to: map(p)) }
                ctx.stroke(path, with: .color(color.opacity(0.3)), style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
            }
        }
        .keepsLeftToRight()
    }
}

struct MapTile: View {
    let design: RouteDesign?
    let selected: Bool
    let dimmed: Bool
    let resolvedName: String?
    /// A line of its own under the name (a map you added: its length and climbing), instead of its country.
    var detail: String? = nil
    /// How much it's ridden (`CourseCount`): a line of numbers under the rest.
    var count: CourseCount? = nil
    /// As wide as its column in a grid; its own width in a row that scrolls sideways.
    var fills = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                ZStack {
                    if let design {
                        MapThumbnail(design: design, color: selected ? Theme.yellow : Theme.cyan)
                    } else {
                        VStack(spacing: 2) {
                            Image(systemName: "sparkles").font(.system(size: 22, weight: .bold)).foregroundStyle(selected ? Theme.yellow : Theme.cyan)
                            Text("PICKS ONE\nTO SUIT").font(Theme.mono(10, .heavy)).multilineTextAlignment(.center).foregroundStyle(Theme.dim)
                        }
                    }
                }
                .frame(maxWidth: fills ? .infinity : 150).frame(height: 104)
                HStack(spacing: 4) {
                    if let design, design.index > 0 { Text(verbatim: "#\(Format.integer(design.index))").font(Theme.mono(10, .black)).foregroundStyle(selected ? Theme.yellow : Theme.dim) }
                    Text(design?.name.uppercased() ?? tr("Auto", comment: "The map screen: the tile that lets Bikar pick a course for you. Very short.").inCapitals).font(Theme.mono(11, .black)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7)
                }
                HStack(spacing: 4) {
                    if let detail {
                        Text(detail).font(Theme.mono(10, .heavy)).foregroundStyle(Theme.lime).lineLimit(1).minimumScaleFactor(0.7)
                    } else if let design {
                        if let scenery = design.sceneryTitle {
                            // The course's own country, as a plain fact: no padlock ("Alps and Countryside").
                            Text(scenery.inCapitals).font(Theme.mono(10, .heavy)).foregroundStyle(Theme.cyan).lineLimit(1).minimumScaleFactor(0.7)
                        } else {
                            Text("ANY COUNTRY").font(Theme.mono(10, .heavy)).foregroundStyle(Theme.lime)
                        }
                        if !design.splits.isEmpty {
                            Label(Format.integer(design.splits.count), systemImage: "arrow.triangle.branch").font(Theme.mono(10, .heavy)).foregroundStyle(Theme.yellow)
                        }
                    } else if let resolvedName {
                        Text("NOW: \(resolvedName.uppercased())").font(Theme.mono(10, .heavy)).foregroundStyle(Theme.lime).lineLimit(1).minimumScaleFactor(0.7)
                    } else {
                        // Nothing to say keeps the line too, so Auto's tile is as tall as the courses'.
                        Text(verbatim: " ").font(Theme.mono(10, .heavy)).accessibilityHidden(true)
                    }
                }
                if let count { CourseCountBadges(count: count) }
            }
            .frame(minWidth: fills ? nil : 150, maxWidth: fills ? .infinity : 150)
            .neonCard(selected ? Theme.yellow : Theme.violet.opacity(0.5), padding: 10)
            .opacity(dimmed ? 0.45 : 1)
            .scaleEffect(selected ? 1.0 : 0.96)
        }
        .buttonStyle(.plain)
        .accessibilityLabel((design.map { $0.index > 0 ? tr("Map \($0.index), \($0.name)", comment: "The map screen, VoiceOver: a course's number and name.")
                                                      : tr("Map \($0.name)", comment: "The map screen, VoiceOver: a course's name.") }
                             ?? tr("Auto map", comment: "The map screen, VoiceOver: the tile that lets Bikar pick a course for you."))
                            + (count?.sentence.map { ". \($0)" } ?? ""))
        .accessibilityIdentifier("map_\(design?.id ?? "auto")")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// The route's shape, with its splits dashed and the start marked.
struct MapThumbnail: View {
    let design: RouteDesign
    let color: Color

    var body: some View {
        Canvas { ctx, size in
            let main = design.polyline(samples: 400)
            let branches = design.splits.map { design.branch($0, main: main) }
            // Fit the route itself (not the whole world it sits in) to the tile, keeping its shape: on Velora
            // every route is a small part of one big island.
            var lo = main.pts.first ?? .zero, hi = lo
            for p in main.pts + branches.flatMap({ $0 }) { lo = simd_min(lo, p); hi = simd_max(hi, p) }
            let span = max(hi.x - lo.x, hi.y - lo.y, 1e-6)
            let pad = 8.0
            let scale = min((size.width - 2 * pad) / max(hi.x - lo.x, span * 0.2), (size.height - 2 * pad) / max(hi.y - lo.y, span * 0.2))
            let mid = (lo + hi) / 2
            func map(_ p: SIMD2<Double>) -> CGPoint {
                CGPoint(x: size.width / 2 + (p.x - mid.x) * scale, y: size.height / 2 + (p.y - mid.y) * scale)
            }
            var path = Path()
            for (i, p) in main.pts.enumerated() { i == 0 ? path.move(to: map(p)) : path.addLine(to: map(p)) }
            ctx.stroke(path, with: .color(color.opacity(0.25)), style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
            ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
            for b in branches {
                var bp = Path()
                for (i, p) in b.enumerated() { i == 0 ? bp.move(to: map(p)) : bp.addLine(to: map(p)) }
                ctx.stroke(bp, with: .color(.white.opacity(0.85)), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, dash: [3, 3]))
            }
            if let start = main.pts.first {
                let p = map(start)
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - 3.5, y: p.y - 3.5, width: 7, height: 7)), with: .color(Theme.yellow))
            }
            if !design.isLoop, let end = main.pts.last {
                let p = map(end)
                ctx.fill(Path(CGRect(x: p.x - 3, y: p.y - 3, width: 6, height: 6)), with: .color(Theme.magenta))
            }
        }
        .keepsLeftToRight()
    }
}
