import SwiftUI
import BikarCore

// MARK: - Snapshots (for checking the monitor without looking: `open BikarMonitor.app --args -snapshot <png>`)
//
//   -snapshot <png>          after a while, save a summary picture (of the bots with -pane bots); for a picture of the
//                            window itself, use `screencapture -o -l <window id>`
//   -snapshot-delay <s>      how long to wait first (default 25 s); -snapshot-every <s> to keep taking them
//   -pane bots|overview|live|riders|races|records|network|ledger|activity|settings    the pane to show (live, records and ledger
//                            snapshot as they look)
//   -ledger-trust <hex,…> -ledger-clock-ahead <hours> -ledger-settle <s>    test network only: more tally keys, a clock
//                            moved on so a day can be added up now, and how long the tally waits to catch up first
//   -bots <n> -deploy-bots   put n bots on the road at launch (with the saved fleet settings)
//   -monitor.network bikar-test-2                        watch (and run bots on) the test network

/// A non-scrolling summary the monitor can render to an image: the numbers, every map with its courses and their
/// riders, and the races.
struct MonitorSnapshotView: View {
    let model: MonitorModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("BIKAR SERVER · \(model.snap.network) · \(Date().formatted(date: .omitted, time: .standard))")
                .font(.system(size: 16, weight: .heavy, design: .monospaced)).foregroundStyle(.cyan)
            Text("\(model.people.count) people · \(model.bots.count) bots (\(model.myBots.count) mine) · \(courseCount(model.coursesInUse)) on \(model.mapsInUse) map\(model.mapsInUse == 1 ? "" : "s") · \(model.races.count) races · \(model.snap.connected) peers linked · \(model.snap.peers.count) known · \(model.snap.probes) trying · DHT \(model.snap.dht.bootstrapped ? "\(model.snap.dht.nodes) nodes" : "joining") · " +
                 String(format: "%.1f KB/s in", Double(model.snap.bytesInPerSec) / 1024))
                .font(.system(size: 13, weight: .bold, design: .monospaced)).foregroundStyle(.white)
            Text("By age band: " + groupsLine(model.ageGroups))
                .font(.system(size: 12, weight: .semibold, design: .monospaced)).foregroundStyle(.pink)
            ForEach(MapGroups.all(riders: model.riders)) { m in
                VStack(alignment: .leading, spacing: 8) {
                    Text("\(m.name.uppercased()) · \(m.courses.isEmpty ? "not on this server" : courseCount(m.courses.count)) · \(peopleAndBots(m.riders(model.riders)))")
                        .font(.system(size: 14, weight: .heavy, design: .monospaced)).foregroundStyle(.yellow)
                    Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                        ForEach(Array(stride(from: 0, to: m.courses.count, by: 4)), id: \.self) { i in
                            GridRow {
                                ForEach(m.courses[i..<min(i + 4, m.courses.count)]) { d in
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text("\(d.name) · \(model.riders(onCourse: d.index).count)").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                                        // A course whose map says so (its `labels`) names its landmarks and riders; the rest are
                                        // too small for names.
                                        CourseCanvas(design: d, riders: model.riders(onCourse: d.index), selected: nil, labels: d.labels)
                                            .frame(width: 300, height: 190)
                                    }
                                    .padding(8)
                                    .background(RoundedRectangle(cornerRadius: 8).fill(.white.opacity(0.05)))
                                }
                            }
                        }
                    }
                }
            }
            ForEach(model.riders.prefix(12)) { r in
                Text("\(r.flag) \(r.name.padding(toLength: 16, withPad: " ", startingAt: 0)) \(MapGroups.mapName(ofCourse: r.mapIndex).padding(toLength: 14, withPad: " ", startingAt: 0)) \(MapGroups.courseName(r.mapIndex).padding(toLength: 18, withPad: " ", startingAt: 0)) \(r.mode.title.padding(toLength: 14, withPad: " ", startingAt: 0)) lap \(r.lap + 1)  \(String(format: "%5.1f km/h %4d W  %@", r.speedKph, r.power, r.status))")
                    .font(.system(size: 11, design: .monospaced)).foregroundStyle(.white)
            }
            ForEach(model.races) { race in
                Text("🏁 \(race.title) · \(MapGroups.onMap(race.subtitle, MapGroups.course(of: race))) · \(race.riders.count) riders · " + race.standings.prefix(3).map { "\($0.position). \($0.name) \($0.category)" }.joined(separator: "  "))
                    .font(.system(size: 11, weight: .semibold, design: .monospaced)).foregroundStyle(.yellow)
            }
        }
        .padding(20)
        .background(Color(red: 0.04, green: 0.02, blue: 0.09))
    }
}

/// The Bots pane as a picture: the fleet's settings and every bot, live.
struct BotsSnapshotView: View {
    let model: MonitorModel

    var body: some View {
        let f = model.fleet
        VStack(alignment: .leading, spacing: 10) {
            Text("BIKAR SERVER · YOUR BOTS · \(model.network) · operator \(model.operatorID) · \(Date().formatted(date: .omitted, time: .standard))")
                .font(.system(size: 16, weight: .heavy, design: .monospaced)).foregroundStyle(.purple)
            Text("Fleet: \(f.count) bots on \(courseCount(f.mapIDs.count)) (\(MapGroups.summary(ids: f.mapIDs))) · " +
                 String(format: "%.1f–%.1f W/kg · ", f.wkgLow, f.wkgHigh) + (f.racing ? "ride and race" : "ride only") +
                 " · turnout \(Int(f.turnout * 100))% · " + BotStyle.allCases.map { "\($0.title) \(Int(f.weight($0)))" }.joined(separator: ", "))
                .font(.system(size: 12, weight: .semibold, design: .monospaced)).foregroundStyle(.white)
            let ages = f.agePreview()
            Text("Ages \(f.youngest)–\(f.oldest): "
                 + AgeBand.allCases.map { "\($0.title) \(ages[$0] ?? 0)" }.joined(separator: " · "))
                .font(.system(size: 12, weight: .semibold, design: .monospaced)).foregroundStyle(.pink)
            let spread = f.categoryPreview()
            Text("Categories" + (f.spreadsCategories ? " (shared evenly)" : "") + ": " + RiderCategory.allCases.map { c in
                let out = model.myBots.filter { $0.category == c.rawValue }
                return "Cat \(c.rawValue) \(spread[c] ?? 0)" + (out.isEmpty ? "" : " (\(out.filter { $0.activity == .racing || $0.activity == .pen }.count) racing)")
            }.joined(separator: " · "))
                .font(.system(size: 12, weight: .semibold, design: .monospaced)).foregroundStyle(.yellow)
            Text("Network: \(model.people.count) people · \(model.bots.count) bots · " + model.botsByOperator.map { "\($0.id)\($0.mine ? " (you)" : ""): \($0.count)" }.joined(separator: ", "))
                .font(.system(size: 12, weight: .semibold, design: .monospaced)).foregroundStyle(.cyan)
            ForEach(model.myBots) { b in
                Text("\(FlagChoice.emoji(b.flag)) \(b.name.padding(toLength: 14, withPad: " ", startingAt: 0)) \(b.style.title.padding(toLength: 13, withPad: " ", startingAt: 0)) " +
                     String(format: "%.1f W/kg %@  ", b.wkg, b.category) +
                     "\((b.ageBand?.title ?? "-").padding(toLength: 6, withPad: " ", startingAt: 0)) " +
                     "\((MapLibrary.find(b.mapID).map { MapGroups.place($0) } ?? b.mapName).padding(toLength: 30, withPad: " ", startingAt: 0)) " +
                     "\((b.activity.rawValue + (b.place.map { " P\($0)" } ?? "")).padding(toLength: 14, withPad: " ", startingAt: 0)) " +
                     String(format: "%5.1f km/h %4d W  lap %d  %d links", b.speedKph, b.power, max(b.lap + 1, 1), b.links))
                    .font(.system(size: 11, design: .monospaced)).foregroundStyle(.white)
            }
        }
        .padding(20)
        .background(Color(red: 0.04, green: 0.02, blue: 0.09))
    }
}

@MainActor
enum MonitorSnapshot {
    static func scheduleIfAsked(_ model: MonitorModel) {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "-snapshot"), i + 1 < args.count else { return }
        let path = args[i + 1]
        let delay = args.firstIndex(of: "-snapshot-delay").flatMap { $0 + 1 < args.count ? Double(args[$0 + 1]) : nil } ?? 25
        // `-snapshot-every <s>`: keep taking them (each overwrites the last), to watch a race unfold.
        let every = args.firstIndex(of: "-snapshot-every").flatMap { $0 + 1 < args.count ? Double(args[$0 + 1]) : nil }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(delay))
            repeat {
                save(model, model.pane, to: path)
                // With the live pane, the records too (next to it, "-records" added to its name); with the map, its busiest
                // course ("-course").
                if model.pane == .live { save(model, .records, to: path.replacingOccurrences(of: ".png", with: "-records.png")) }
                if model.pane == .map { saveMap(model, course: true, to: path.replacingOccurrences(of: ".png", with: "-course.png")) }
                guard let every else { break }
                try? await Task.sleep(for: .seconds(every))
            } while true
        }
    }

    private static func save(_ model: MonitorModel, _ pane: Pane?, to path: String) {
        if pane == .map { return saveMap(model, course: false, to: path) }
        let night = Color(red: 0.04, green: 0.02, blue: 0.09)
        let content: AnyView = switch pane {
        case .bots: AnyView(BotsSnapshotView(model: model))
        case .live: AnyView(BroadcastBoard(model: model).padding(24).frame(width: 1500).background(night).environment(\.colorScheme, .dark))
        case .records: AnyView(VStack(alignment: .leading, spacing: 20) { ServerCard(); RecordsBoard(book: model.book) }
            .padding(24).frame(width: 1300).background(night).environment(model).environment(\.colorScheme, .dark))
        case .ledger: AnyView(VStack(alignment: .leading, spacing: 14) {
                Text("BIKAR SERVER · LEDGER · \(model.ledger.network) · \(Date().formatted(date: .omitted, time: .standard))")
                    .font(.system(size: 16, weight: .heavy, design: .monospaced)).foregroundStyle(.cyan)
                LedgerBoard(ledger: model.ledger, on: model.ledgerEnabled && model.relayEnabled)
            }
            .padding(24).frame(width: 1300).background(night).environment(\.colorScheme, .dark))
        default: AnyView(MonitorSnapshotView(model: model))
        }
        write(content, to: path)
    }

    /// The network map as it is now: the overview, or its busiest course.
    private static func saveMap(_ model: MonitorModel, course: Bool, to path: String) {
        let size = CGSize(width: 1300, height: 900)
        let peers = model.snap.peers + model.relaySnap.peers, mine = model.ownKeys
        let busiest = Dictionary(grouping: NetworkGraph.merge(peers, mine: mine).filter { $0.card?.role == .rider && ($0.state?.map ?? 0) != 0 }) { Int($0.state!.map) }
            .max { $0.value.count < $1.value.count }?.key
        let graph = course ? (busiest.map { NetworkGraph.course($0, peers: peers, mine: mine, size: size) } ?? NetworkGraph())
            : NetworkGraph.overview(peers: peers, mine: mine, size: size)
        write(AnyView(VStack(alignment: .leading, spacing: 10) {
            Text("BIKAR SERVER · NETWORK MAP · \(model.snap.network) · \(Date().formatted(date: .omitted, time: .standard))")
                .font(.system(size: 16, weight: .heavy, design: .monospaced)).foregroundStyle(.cyan)
            Text(graph.summary).foregroundStyle(.secondary)
            NetworkMapCanvas(graph: graph).frame(width: size.width, height: size.height)
        }
        .padding(24).background(Color(red: 0.04, green: 0.02, blue: 0.09)).environment(\.colorScheme, .dark)), to: path)
    }

    private static func write(_ content: AnyView, to path: String) {
        let r = ImageRenderer(content: content)
        r.scale = 1.5
        if let img = r.nsImage, let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: path))
        }
    }
}
