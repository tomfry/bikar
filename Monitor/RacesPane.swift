import SwiftUI
import BikarCore

/// Races by event: each calendar race runs one race per category on the same road, so each event shows its
/// categories side by side, A first, each with its own standings.
struct RacesPane: View {
    @Environment(MonitorModel.self) private var model

    var body: some View {
        let groups = model.raceGroups
        ScrollView {
            if groups.isEmpty {
                ContentUnavailableView("No races on now", systemImage: "flag.checkered", description: Text("The calendar puts one on every hour. Riders show up here when they join."))
                    .padding(.top, 120)
            }
            VStack(alignment: .leading, spacing: 22) {
                ForEach(groups, id: \.id) { g in
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(g.title).font(.title3.bold())
                            Text(MapGroups.onMap(g.subtitle, MapGroups.course(of: g.races[0]))).foregroundStyle(.secondary)
                            Spacer()
                            let n = g.races.reduce(0) { $0 + $1.riders.count }
                            Text("\(n) rider\(n == 1 ? "" : "s")" + (g.races.count > 1 ? " in \(g.races.count) categories" : "")).foregroundStyle(.secondary)
                            if let t = g.raceTime { Text(t < 0 ? "starts in \(Format.clock(-t))" : Format.clock(t)).monospacedDigit().foregroundStyle(.yellow) }
                        }
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 330), spacing: 14, alignment: .top)], alignment: .leading, spacing: 14) {
                            ForEach(g.races) { r in RaceBox(race: r) }
                        }
                    }
                }
            }
            .padding(20)
        }
    }
}

/// One race: its category, riders and standings.
struct RaceBox: View {
    let race: RaceView

    var body: some View {
        let r = race
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                if let c = r.category {
                    Text("CAT \(c.rawValue)").font(.system(size: 13, weight: .heavy, design: .monospaced)).foregroundStyle(.black)
                        .padding(.horizontal, 7).padding(.vertical, 2).background(RoundedRectangle(cornerRadius: 5).fill(Self.color(c)))
                } else {
                    Text(r.event == nil ? r.title : "OPEN").font(.system(size: 13, weight: .heavy, design: .monospaced))
                }
                Spacer()
                let bots = r.riders.filter(\.isBot).count
                Text("\(r.riders.count - bots) people · \(bots) bots").font(.caption).foregroundStyle(.secondary)
            }
            if r.event == nil { Text(MapGroups.onMap(r.subtitle, MapGroups.course(of: r))).font(.caption).foregroundStyle(.secondary) }
            if r.standings.isEmpty {
                ForEach(r.riders) { x in Text("\(x.flag) \(x.name) \(x.category) · lap \(x.lap + 1) · \(x.power) W") }
            } else {
                ForEach(r.standings.prefix(15)) { s in
                    HStack {
                        Text("\(s.position)").monospacedDigit().frame(width: 24, alignment: .trailing)
                        Text("\(s.flag) \(s.name)").lineLimit(1)
                        if s.isBot { Image(systemName: "cpu").foregroundStyle(.secondary).accessibilityLabel("Bot") }
                        // Riders racing up wear their own category's letter.
                        if s.category != r.category?.rawValue { Text(s.category).font(.caption).foregroundStyle(.cyan) }
                        Spacer()
                        if r.event?.mode.scoresPoints == true { Text("\(s.points) pts").foregroundStyle(.green) }
                        Text(s.time.map(Format.clock) ?? (s.eliminatedOnLap.map { "out lap \($0)" } ?? String(format: "%.1f km", s.progress / 1000)))
                            .monospacedDigit().foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 12).fill(.white.opacity(0.05)))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(r.category.map { Self.color($0).opacity(0.5) } ?? .clear))
    }

    static func color(_ c: RiderCategory) -> Color {
        switch c {
        case .a: .pink
        case .b: .orange
        case .c: .cyan
        case .d: .green
        }
    }
}
