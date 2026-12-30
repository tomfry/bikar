import AppKit
import SwiftUI
import BikarCore

/// The live race, as television would show it: the busiest race on now (or the one picked), its groups and the gaps
/// between them, where they are on the road and on the climb, who's putting out the most power, the standings and a
/// running commentary. With no race on, the busiest course's riders out on the road. TV fills the screen with it, for a
/// club's or a gym's screen.
struct LivePane: View {
    @Environment(MonitorModel.self) private var model

    var body: some View {
        @Bindable var model = model
        let races = model.races.filter { !$0.riders.isEmpty }
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Picker("Follow", selection: $model.broadcastRace) {
                    Text("The busiest race").tag(UInt64?.none)
                    ForEach(races) { r in
                        Text(r.event.map { "\($0.title) · \($0.design.map { MapGroups.place($0) } ?? $0.mapID)" } ?? r.title).tag(UInt64?.some(r.id))
                    }
                }
                .frame(maxWidth: 420)
                Spacer()
                Button {
                    model.tvMode.toggle()
                } label: {
                    Label(model.tvMode ? "Leave TV" : "TV", systemImage: model.tvMode ? "arrow.down.right.and.arrow.up.left" : "tv")
                }
                .help("Fill the screen with the race, for a club's or a gym's TV")
                .keyboardShortcut("t", modifiers: [.command, .shift])
            }
            .padding(.horizontal, 20).padding(.vertical, 8)
            ScrollView {
                BroadcastBoard(model: model).padding(20)
            }
        }
    }
}

/// Everything on the live race, without controls (it's also what `-pane live -snapshot` draws).
struct BroadcastBoard: View {
    let model: MonitorModel

    /// The race to show: the one picked if it's still on, otherwise the one with the most people in it (then riders).
    private var race: RaceView? {
        let races = model.races.filter { !$0.riders.isEmpty }
        if let id = model.broadcastRace, let r = races.first(where: { $0.id == id }) { return r }
        return races.max { (peopleIn($0), $0.riders.count) < (peopleIn($1), $1.riders.count) }
    }

    private func peopleIn(_ r: RaceView) -> Int { r.riders.filter { !$0.isBot }.count }

    var body: some View {
        if let race, let design = race.event?.design ?? MapLibrary.find(index: race.riders.first?.mapIndex ?? -1) {
            raceBoard(race, MapLap.of(design))
        } else if let busiest = busiestCourse {
            freeRideBoard(busiest)
        } else {
            VStack(spacing: 8) {
                Image(systemName: "tv").font(.system(size: 40)).foregroundStyle(.secondary)
                Text("Nobody's riding just now.").font(.title3)
                if let next = EventCalendar.events(around: Date(), before: 0, after: 4).first(where: { $0.mode.isRace && $0.start > Date() }) {
                    Text("Next race: \(next.title) on \(next.design.map { MapGroups.place($0) } ?? next.mapID) at \(next.start.formatted(date: .omitted, time: .shortened))")
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 300)
        }
    }

    /// The course with the most riders on it, of those the server can draw.
    private var busiestCourse: RouteDesign? {
        let counts = Dictionary(grouping: model.riders.filter { MapLibrary.find(index: $0.mapIndex) != nil }, by: \.mapIndex)
        guard let best = counts.max(by: { $0.value.count < $1.value.count }) else { return nil }
        return MapLibrary.find(index: best.key)
    }

    // MARK: A race

    private func raceBoard(_ race: RaceView, _ lap: MapLap) -> some View {
        let groups = RoadGroups.make(race.riders, circular: nil)
        let laps = race.event?.laps ?? 0
        // A race by time (a crit: so many minutes, then the lap that's on) has no set distance: the strip covers the
        // laps ridden so far and the one they're on.
        let length = race.event?.distanceKm.map { $0 * 1000 } ?? max(((groups.first?.front ?? 0) / lap.length).rounded(.up), 1) * lap.length
        let shownLaps = laps > 0 ? laps : max(Int((length / lap.length).rounded()), 1)
        let minutes = laps == 0 ? (race.event?.minutes ?? 0) : 0
        let leadLap = (groups.first?.riders.first?.lap ?? 0) + 1
        let finished = race.riders.filter { $0.flags.contains(.finished) }.count
        return VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text("LIVE").font(.system(size: 14, weight: .heavy, design: .monospaced)).foregroundStyle(.white)
                    .padding(.horizontal, 8).padding(.vertical, 3).background(Capsule().fill(.red))
                Text(race.event?.open.title ?? race.title).font(.system(size: 28, weight: .heavy))
                if let c = race.category {
                    Text("CAT \(c.rawValue)").font(.system(size: 14, weight: .heavy, design: .monospaced)).foregroundStyle(.black)
                        .padding(.horizontal, 7).padding(.vertical, 2).background(RoundedRectangle(cornerRadius: 5).fill(RaceBox.color(c)))
                }
                Text(MapGroups.onMap(race.subtitle, lap.design)).font(.title3).foregroundStyle(.secondary)
                Spacer()
                if laps > 1 { Text("LAP \(min(leadLap, laps)) OF \(laps)").font(.system(size: 16, weight: .heavy, design: .monospaced)).foregroundStyle(.cyan) }
                if laps == 0, race.raceTime.map({ $0 > 0 }) == true { Text("LAP \(leadLap)").font(.system(size: 16, weight: .heavy, design: .monospaced)).foregroundStyle(.cyan) }
                if let t = race.raceTime {
                    // Counting down to the start; then the race clock, or for a race by time what's left of it.
                    let left = Double(minutes * 60) - t
                    Text(t < 0 ? "STARTS IN \(Format.clock(-t))" : (minutes > 0 ? (left > 0 ? "\(Format.clock(left)) LEFT" : "LAST LAP") : Format.clock(t)))
                        .font(.system(size: 28, weight: .heavy, design: .monospaced)).monospacedDigit().foregroundStyle(.yellow)
                }
            }
            Text(peopleAndBots(race.riders) + (finished > 0 ? " · \(finished) finished" : "")).foregroundStyle(.secondary)
            RaceStrip(groups: groups, length: length, lapLength: lap.length, laps: shownLaps, segments: lap.segments, circular: false)
                .frame(height: 74)
            // Riders who've finished (riding on past the line) or been eliminated are out of it: off the profile.
            ProfileCard(lap: lap, riders: race.riders.filter { !$0.flags.contains(.finished) && !$0.flags.contains(.eliminated) },
                        selected: groups.first?.riders.first?.key).frame(height: 190)
            HStack(alignment: .top, spacing: 16) {
                GroupsColumn(groups: groups, winnerHome: finished > 0)
                VStack(alignment: .leading, spacing: 16) {
                    TopPower(riders: race.riders)
                    StandingsCard(race: race)
                    CommentaryCard(lines: model.commentary[race.id] ?? [])
                }
                .frame(width: 340)
            }
        }
    }

    // MARK: No race: the busiest course

    private func freeRideBoard(_ design: RouteDesign) -> some View {
        let lap = MapLap.of(design)
        let rows = model.riders(onCourse: design.index)
        let groups = RoadGroups.make(rows, circular: lap.length)
        return VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text("ON THE ROAD").font(.system(size: 14, weight: .heavy, design: .monospaced)).foregroundStyle(.black)
                    .padding(.horizontal, 8).padding(.vertical, 3).background(Capsule().fill(.green))
                // The course, after the map it's on.
                Text(MapGroups.mapName(of: design) + " ›").font(.system(size: 28, weight: .heavy)).foregroundStyle(.secondary)
                Text(design.name).font(.system(size: 28, weight: .heavy))
                Text(peopleAndBots(rows)).font(.title3).foregroundStyle(.secondary)
                Spacer()
                if let next = EventCalendar.events(around: Date(), before: 0, after: 4).first(where: { $0.mode.isRace && $0.start > Date() }) {
                    Text("Next race \(next.start.formatted(date: .omitted, time: .shortened)): \(next.title), \(next.design.map { MapGroups.place($0) } ?? next.mapID)")
                        .foregroundStyle(.yellow)
                }
            }
            RaceStrip(groups: groups, length: lap.length, lapLength: lap.length, laps: 1, segments: lap.segments, circular: true)
                .frame(height: 74)
            ProfileCard(lap: lap, riders: rows).frame(height: 190)
            HStack(alignment: .top, spacing: 16) {
                // Riding round and round, there's no front: groups without gaps, and riders on their own in one card.
                GroupsColumn(groups: groups.filter { $0.riders.count > 1 }, race: false,
                             alone: groups.filter { $0.riders.count == 1 }.flatMap(\.riders))
                TopPower(riders: rows).frame(width: 340)
            }
        }
    }
}

/// The race laid out along a line, start to finish: the laps, the summits (pink) and sprints (green) on each, and
/// each group as a bar over the road it covers, with how many are in it.
struct RaceStrip: View {
    let groups: [RoadGroup]
    let length: Double
    let lapLength: Double
    let laps: Int
    let segments: [RaceSegment]
    /// Free riding: the strip is one lap, and riders' places wrap round it.
    let circular: Bool

    var body: some View {
        Canvas { g, size in
            let L = max(length, 1)
            let x0: CGFloat = 10, x1 = size.width - 26
            func x(_ m: Double) -> CGFloat {
                let m = circular ? m.truncatingRemainder(dividingBy: L) : m
                return x0 + (x1 - x0) * CGFloat((m / L).clamped(0, 1))
            }
            // Low enough for three rows of labels over it, high enough for the laps' under it.
            let mid = min(size.height - 21, max(size.height * 0.62, 52))
            var road = Path()
            road.move(to: CGPoint(x: x0, y: mid)); road.addLine(to: CGPoint(x: x1, y: mid))
            g.stroke(road, with: .color(.white.opacity(0.25)), style: StrokeStyle(lineWidth: 6, lineCap: .round))
            // Laps and banners.
            for k in 0..<laps {
                let base = Double(k) * lapLength
                if k > 0 {
                    g.fill(Path(CGRect(x: x(base) - 0.5, y: mid - 10, width: 1, height: 20)), with: .color(.white.opacity(0.5)))
                    g.draw(Text("L\(k + 1)").font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary), at: CGPoint(x: x(base) + 9, y: mid + 14))
                }
                for s in segments {
                    let at = x(base + s.end)
                    g.fill(Path(ellipseIn: CGRect(x: at - 3, y: mid - 3, width: 6, height: 6)), with: .color(s.kind == .kom ? .pink : .green))
                }
            }
            g.draw(Text("🏁").font(.system(size: 16)), at: CGPoint(x: x1 + 14, y: mid))
            // The groups: a bar over the road each covers, and above it how many and (racing) how far behind. Labels
            // go in up to three rows and are left out where there's no room; free riders on their own get a dot.
            var rowEnds: [CGFloat] = [-1e9, -1e9, -1e9]
            for (i, gr) in groups.enumerated() {
                let front = x(gr.front)
                let back = x(gr.riders.last.map { circular ? $0.lapPos : $0.progressKm * 1000 } ?? gr.front)
                let a = min(back, front), b = max(back, front)
                let color: Color = gr.isBreak ? .yellow : (gr.name == "Peloton" || gr.name == "Front group" || gr.name == "All together" || gr.name == "The bunch" ? .white : .cyan)
                if circular, gr.riders.count == 1 {
                    g.fill(Path(ellipseIn: CGRect(x: front - 3, y: mid - 3, width: 6, height: 6)), with: .color(.cyan.opacity(0.8)))
                    continue
                }
                var bar = CGRect(x: a - 4, y: mid - 7, width: max(b - a + 8, 8), height: 14)
                if circular, back > front {
                    // Across the line: its back is still coming up to it and its front is past it. Two pieces, one each end.
                    let tail = CGRect(x: back - 4, y: mid - 7, width: max(x1 - back + 4, 8), height: 14)
                    let head = CGRect(x: x0, y: mid - 7, width: max(front - x0 + 4, 8), height: 14)
                    g.fill(Path(roundedRect: tail, cornerRadius: 7), with: .color(color.opacity(0.9)))
                    bar = head.width >= tail.width ? head : tail
                    g.fill(Path(roundedRect: head, cornerRadius: 7), with: .color(color.opacity(0.9)))
                } else {
                    g.fill(Path(roundedRect: bar, cornerRadius: 7), with: .color(color.opacity(0.9)))
                }
                let label = "\(gr.riders.count)" + (circular || i == 0 || gr.behind == nil ? "" : " · +\(Format.clock(gr.behindLeaders))")
                let width = CGFloat(label.count) * 7 + 10
                guard let row = rowEnds.indices.first(where: { bar.midX - width / 2 > rowEnds[$0] }) else { continue }
                rowEnds[row] = bar.midX + width / 2
                g.draw(Text(label).font(.system(size: 11, weight: .heavy).monospacedDigit()).foregroundStyle(color),
                       at: CGPoint(x: bar.midX, y: mid - 18 - CGFloat(row) * 13))
            }
        }
    }
}

/// The groups, front first: who's in each, how far behind, how fast and how hard.
struct GroupsColumn: View {
    let groups: [RoadGroup]
    /// A race (gaps behind the leaders), or free riding (no front, so no gaps).
    var race = true
    /// Free riders on their own, shown together.
    var alone: [RiderRow] = []
    /// Someone has already won: the first group still on the road isn't leading anything.
    var winnerHome = false

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 12, alignment: .top)], alignment: .leading, spacing: 12) {
            ForEach(groups) { g in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(g.name.uppercased()).font(.system(size: 13, weight: .heavy)).foregroundStyle(g.isBreak ? .yellow : .primary)
                        Spacer()
                        if race, !(winnerHome && g.behind == nil) {
                            Text(g.behind == nil ? "LEAD" : "+\(Format.clock(g.behindLeaders))")
                                .font(.system(size: 15, weight: .heavy, design: .monospaced)).monospacedDigit().foregroundStyle(g.behind == nil ? .green : .orange)
                        }
                    }
                    Text("\(g.riders.count) rider\(g.riders.count == 1 ? "" : "s") · \(String(format: "%.1f km/h · %.1f W/kg", g.speedKph, g.wkg))")
                        .font(.caption).foregroundStyle(.secondary)
                    ForEach(g.riders.prefix(8)) { r in
                        HStack(spacing: 4) {
                            Text("\(r.flag) \(r.name)").lineLimit(1)
                            if r.isBot { Image(systemName: "cpu").font(.caption2).foregroundStyle(.secondary) }
                            Text(r.category).font(.caption2).foregroundStyle(.secondary)
                            Spacer()
                            Text(String(format: "%.1f", r.wkg)).monospacedDigit().foregroundStyle(r.wkg >= 5 ? .pink : .primary)
                        }
                        .font(.callout)
                    }
                    if g.riders.count > 8 { Text("and \(g.riders.count - 8) more").font(.caption).foregroundStyle(.secondary) }
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 12).fill(.white.opacity(g.isBreak ? 0.09 : 0.05)))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(g.isBreak ? Color.yellow.opacity(0.5) : .clear))
            }
            if !alone.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("RIDING ALONE").font(.system(size: 13, weight: .heavy))
                    Text("\(alone.count) rider\(alone.count == 1 ? "" : "s")").font(.caption).foregroundStyle(.secondary)
                    ForEach(alone.sorted { $0.wkg > $1.wkg }.prefix(12)) { r in
                        HStack(spacing: 4) {
                            Text("\(r.flag) \(r.name)").lineLimit(1)
                            if r.isBot { Image(systemName: "cpu").font(.caption2).foregroundStyle(.secondary) }
                            Text(r.category).font(.caption2).foregroundStyle(.secondary)
                            Spacer()
                            Text(String(format: "%.0f km/h", r.speedKph)).monospacedDigit().foregroundStyle(.secondary)
                            Text(String(format: "%.1f", r.wkg)).monospacedDigit()
                        }
                        .font(.callout)
                    }
                    if alone.count > 12 { Text("and \(alone.count - 12) more").font(.caption).foregroundStyle(.secondary) }
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 12).fill(.white.opacity(0.05)))
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

/// The five riders putting out the most watts per kilo now.
struct TopPower: View {
    let riders: [RiderRow]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("MOST POWER NOW").font(.caption2.weight(.bold)).foregroundStyle(.secondary)
            ForEach(riders.filter { !$0.flags.contains(.finished) }.sorted { $0.wkg > $1.wkg }.prefix(5)) { r in
                HStack(spacing: 4) {
                    Text("\(r.flag) \(r.name)").lineLimit(1)
                    if r.isBot { Image(systemName: "cpu").font(.caption2).foregroundStyle(.secondary) }
                    Spacer()
                    Text("\(r.power) W").monospacedDigit().foregroundStyle(.secondary)
                    Text(String(format: "%.1f W/kg", r.wkg)).monospacedDigit().bold().foregroundStyle(.pink)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(.white.opacity(0.05)))
    }
}

/// The race's standings, top ten.
struct StandingsCard: View {
    let race: RaceView

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            // Before the start everyone's on the line: list who's in, without places or distances.
            let waiting = (race.raceTime ?? 0) < 0
            Text(waiting ? "ON THE GRID" : "STANDINGS").font(.caption2.weight(.bold)).foregroundStyle(.secondary)
            if race.standings.isEmpty { Text("None yet").foregroundStyle(.secondary) }
            ForEach(race.standings.prefix(10)) { s in
                HStack(spacing: 6) {
                    Text(waiting ? "·" : "\(s.position)").monospacedDigit().frame(width: 22, alignment: .trailing).foregroundStyle(s.position <= 3 && !waiting ? .yellow : .secondary)
                    Text("\(s.flag) \(s.name)").lineLimit(1)
                    if s.isBot { Image(systemName: "cpu").font(.caption2).foregroundStyle(.secondary) }
                    Spacer()
                    if race.event?.mode.scoresPoints == true, !waiting { Text("\(s.points) pts").foregroundStyle(.green) }
                    if !waiting { Text(s.time.map(Format.clock) ?? (s.eliminatedOnLap.map { "out lap \($0)" } ?? String(format: "%.1f km", s.progress / 1000)))
                        .monospacedDigit().foregroundStyle(.secondary) }
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(.white.opacity(0.05)))
    }
}

/// What the commentator has said, newest first.
struct CommentaryCard: View {
    let lines: [LogLine]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("COMMENTARY").font(.caption2.weight(.bold)).foregroundStyle(.secondary)
            if lines.isEmpty { Text("Quiet so far.").foregroundStyle(.secondary) }
            ForEach(lines.prefix(8)) { l in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(l.at.formatted(date: .omitted, time: .shortened)).font(.caption).monospacedDigit().foregroundStyle(.secondary)
                    Image(systemName: l.symbol).foregroundStyle(.yellow).frame(width: 16)
                    Text(l.text)
                }
                .opacity(l.id == lines.first?.id ? 1 : 0.8)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(.white.opacity(0.05)))
    }
}
