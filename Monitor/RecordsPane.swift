import SwiftUI
import BikarCore

/// Today's winners (races, summits, sprints) and every course's fastest laps, map by map, as the server has seen them.
struct RecordsPane: View {
    @Environment(MonitorModel.self) private var model

    var body: some View {
        ScrollView { RecordsBoard(book: model.book, remove: model.remove).padding(20) }
    }
}

/// The records without controls (also what `-pane records -snapshot` draws).
struct RecordsBoard: View {
    let book: RaceBook
    /// Takes a lap out of the records (nil in a picture of them).
    var remove: ((RaceBook.Lap, String) -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Today's winners").font(.title2.bold())
                    Text("races, summits and sprints").foregroundStyle(.secondary)
                }
                let wins = book.day == RaceBook.today() ? book.wins : []
                if wins.isEmpty {
                    Text("No winners yet today. Races finish through the day; the server sees them while its window is open.")
                        .foregroundStyle(.secondary)
                } else {
                    Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
                        ForEach(wins.prefix(60)) { w in
                            GridRow {
                                Text(Date(timeIntervalSince1970: w.at).formatted(date: .omitted, time: .shortened)).monospacedDigit().foregroundStyle(.secondary)
                                Image(systemName: w.kind == .race ? "trophy.fill" : (w.kind == .kom ? "mountain.2.fill" : "bolt.fill"))
                                    .foregroundStyle(w.kind == .race ? .yellow : (w.kind == .kom ? .pink : .green))
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(w.kind == .race ? w.event : "\(w.place)" + (w.lap.map { " · lap \($0)" } ?? ""))
                                    if w.kind != .race { Text(w.event).font(.caption).foregroundStyle(.secondary) }
                                }
                                HStack(spacing: 4) {
                                    Text("\(w.flag) \(w.name)").bold()
                                    if w.bot == true { Image(systemName: "cpu").font(.caption).foregroundStyle(.secondary) }
                                    if !w.category.isEmpty { Text(w.category).font(.caption).foregroundStyle(.secondary) }
                                }
                                Text(w.kind == .race ? (w.time.map(Format.clock) ?? "") : "").monospacedDigit().foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Lap records").font(.title2.bold())
                    Text("the fastest laps of every course the server has seen, map by map").foregroundStyle(.secondary)
                }
                // Each map with the courses on it that have laps, in the maps' order.
                let maps = MapGroups.grouped(ids: MapLibrary.multiplayerIDs.filter { !(book.laps[$0] ?? []).isEmpty })
                if maps.isEmpty { Text("No laps seen yet.").foregroundStyle(.secondary) }
                ForEach(maps, id: \.map.id) { m in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Image(systemName: "map").foregroundStyle(.secondary)
                            Text(m.map.name).font(.title3.bold())
                            let n = m.courses.count, of = m.map.courses.count
                            Text(of == 1 ? "1 course" : "laps on \(n) of its \(of) courses").foregroundStyle(.secondary)
                        }
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 14, alignment: .top)], alignment: .leading, spacing: 14) {
                            ForEach(m.courses) { d in laps(d) }
                        }
                    }
                    .padding(.top, 6)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// One course's fastest five laps.
    private func laps(_ d: RouteDesign) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(d.name).font(.headline)
                Spacer()
                Text(String(format: "%.1f km", MapLap.of(d).length / 1000)).foregroundStyle(.secondary)
            }
            ForEach(Array((book.laps[d.id] ?? []).prefix(5).enumerated()), id: \.element.id) { i, l in
                HStack(spacing: 6) {
                    Text("\(i + 1)").monospacedDigit().frame(width: 16, alignment: .trailing).foregroundStyle(i == 0 ? .yellow : .secondary)
                    Text("\(l.flag) \(l.name)").lineLimit(1)
                    if l.bot == true { Image(systemName: "cpu").font(.caption2).foregroundStyle(.secondary) }
                    Text(l.category).font(.caption2).foregroundStyle(.secondary)
                    Spacer()
                    Text("\(l.avgPower) W").font(.caption).monospacedDigit().foregroundStyle(.secondary)
                    Text(Format.clock(l.time)).monospacedDigit().bold()
                }
                .contentShape(.rect)
                .contextMenu { if let remove { Button("Remove this lap", role: .destructive) { remove(l, d.id) } } }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(.white.opacity(0.05)))
    }
}

/// What this Mac's relay has done for the network: today and since it started keeping count.
struct ServerCard: View {
    @Environment(MonitorModel.self) private var model

    var body: some View {
        let s = model.stats
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("YOUR SERVER").font(.caption2.weight(.bold)).foregroundStyle(.secondary)
                Text(model.relayStatus).font(.callout).foregroundStyle(model.relayReachable ? .green : .orange)
                Spacer()
            }
            // What the router said, in full: under CGNAT it's the explanation of why the relay can't be reached.
            if model.opensPort, model.portState != .off {
                Text(model.portState.text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 14) {
                tally("Today", s.today, riders: s.ridersToday)
                tally("Since \(s.since.formatted(date: .abbreviated, time: .omitted))", s.all, riders: s.ridersEver)
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12).fill(LinearGradient(colors: [.purple.opacity(0.22), .cyan.opacity(0.10)], startPoint: .leading, endPoint: .trailing)))
    }

    private func tally(_ title: String, _ t: ServerStats.Tally, riders: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title.uppercased()).font(.caption2.weight(.bold)).foregroundStyle(.secondary)
            HStack(spacing: 18) {
                fact("\(riders)", "riders linked")
                fact(Format.span(t.riderSeconds), "of riding carried")
                fact(Format.bytes(t.bytes), "relayed")
                fact("\(t.peak)", "most at once")
                fact(Format.span(t.relaySeconds), "relaying")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func fact(_ v: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(v).font(.system(size: 22, weight: .heavy, design: .monospaced)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
    }
}
