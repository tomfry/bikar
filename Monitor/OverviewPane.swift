import SwiftUI
import BikarCore

struct OverviewPane: View {
    @Environment(MonitorModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                ServerCard()
                HStack(spacing: 14) {
                    stat("\(model.people.count)", "people online", .green)
                    stat("\(model.bots.count)", "bots online", .purple)
                    stat("\(model.races.count)", "races", .yellow)
                    stat("\(model.snap.connected)", "peers linked", .cyan)
                    stat(model.snap.dht.bootstrapped ? "\(model.snap.dht.nodes)" : "…", "DHT nodes", .orange)
                }
                HStack(alignment: .top, spacing: 14) {
                    Sparkline(points: model.history.map { Double($0.1) }).frame(height: 60)
                        .accessibilityElement()
                        .accessibilityLabel("Riders online, last 30 minutes")
                        .accessibilityValue("\(model.history.last?.1 ?? 0) now, \(model.history.map(\.1).max() ?? 0) at most")
                        .overlay(alignment: .topLeading) { Text("Riders online (people and bots), last 30 min").font(.caption).foregroundStyle(.secondary) }
                    OperatorsCard().frame(width: 300)
                }
                RiderGroupsCard()
                // Map by map: its riders in all, then each of its courses drawn with its own.
                ForEach(MapGroups.all(riders: model.riders)) { m in
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Image(systemName: m.kind == .builtIn ? "map" : "doc").foregroundStyle(.secondary)
                            Text(m.name).font(.title2.bold())
                            if !m.courses.isEmpty { Text(courseCount(m.courses.count)).foregroundStyle(.secondary) }
                            Spacer()
                            Text(peopleAndBots(m.riders(model.riders))).foregroundStyle(.secondary)
                        }
                        if m.courses.isEmpty {
                            Text(m.kind == .file ? "A map file a rider added. This server hasn't got it, so it can't draw its courses."
                                 : "Courses this server doesn't know, so it can't draw them.")
                                .foregroundStyle(.secondary)
                        }
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 14)], spacing: 14) {
                            ForEach(m.courses) { d in
                                let rs = model.riders(onCourse: d.index)
                                Button { model.pane = .course(d.index) } label: { CourseCard(design: d, riders: rs) }
                                    .buttonStyle(.plain)
                                    .help("Open \(d.name)")
                                    .accessibilityLabel("\(d.name), \(peopleAndBots(rs))")
                            }
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Coming up").font(.headline)
                    ForEach(EventCalendar.events(around: Date(), before: 0, after: 5)) { e in
                        HStack {
                            Image(systemName: e.mode.symbol).frame(width: 22)
                            Text(e.start.formatted(date: .omitted, time: .shortened)).monospacedDigit().frame(width: 70, alignment: .leading)
                            Text(e.title).frame(width: 260, alignment: .leading)
                            Text(MapGroups.onMap(e.subtitle, e.design)).foregroundStyle(.secondary)
                            Spacer()
                            let ids = Set(e.categoryRaces.map(\.race64))
                            let rs = model.riders.filter { ids.contains($0.race) }
                            Text(rs.isEmpty ? "" : peopleAndBots(rs) + " in").monospacedDigit()
                        }
                    }
                }
            }
            .padding(20)
        }
    }

    private func stat(_ v: String, _ label: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(v).font(.system(size: 34, weight: .heavy, design: .monospaced)).foregroundStyle(color)
            Text(label.uppercased()).font(.caption2.weight(.bold)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12).fill(.white.opacity(0.05)))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(v) \(label)")
    }
}

/// A course on the overview: its drawing, its profile and its riders. A click opens it.
struct CourseCard: View {
    let design: RouteDesign
    let riders: [RiderRow]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(design.name).font(.headline)
                Spacer()
                Text(peopleAndBots(riders)).foregroundStyle(.secondary)
            }
            CourseCanvas(design: design, riders: riders, selected: nil, labels: false).frame(height: 170)
            ProfileView(lap: MapLap.of(design), riders: riders, compact: true).frame(height: 34)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(.white.opacity(0.04)))
        .contentShape(.rect)
    }
}

/// Bots on the network by who runs them (their operator's short ID); this Mac's marked.
struct OperatorsCard: View {
    @Environment(MonitorModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("BOTS BY OPERATOR").font(.caption2.weight(.bold)).foregroundStyle(.secondary)
            let ops = model.botsByOperator
            if ops.isEmpty {
                Text(model.botsRunning ? "Your bots are on their way…" : "No bots out. Run some from Your bots.").font(.callout).foregroundStyle(.secondary)
            }
            ForEach(ops.prefix(5), id: \.id) { o in
                HStack {
                    Image(systemName: "cpu").foregroundStyle(o.mine ? .purple : .secondary)
                    Text(o.id).monospaced()
                    if o.mine { Text("you").font(.caption.bold()).padding(.horizontal, 5).background(Capsule().fill(.purple.opacity(0.35))) }
                    Spacer()
                    Text("\(o.count)").monospacedDigit().bold()
                }
            }
            if ops.count > 5 { Text("and \(ops.count - 5) more").font(.caption).foregroundStyle(.secondary) }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(.white.opacity(0.05)))
    }
}

/// Who's riding, by age band, people and bots apart, from what riders' cards say (for the age rankings in races).
struct RiderGroupsCard: View {
    @Environment(MonitorModel.self) private var model

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            table("BY AGE BAND", model.ageGroups)
        }
    }

    private func table(_ title: String, _ rows: [(label: String, people: Int, bots: Int)]) -> some View {
        let most = max(rows.map { $0.people + $0.bots }.max() ?? 1, 1)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(title).foregroundStyle(.secondary)
                Spacer()
                Text("PEOPLE").foregroundStyle(.green).frame(width: 56, alignment: .trailing)
                Text("BOTS").foregroundStyle(.purple).frame(width: 44, alignment: .trailing)
            }
            .font(.caption2.weight(.bold))
            ForEach(rows, id: \.label) { r in
                HStack(spacing: 8) {
                    Text(r.label).foregroundStyle(r.label == "Not given" ? .secondary : .primary).frame(width: 76, alignment: .leading)
                    GeometryReader { geo in
                        HStack(spacing: 0) {
                            Rectangle().fill(Color.green.opacity(0.8)).frame(width: geo.size.width * CGFloat(r.people) / CGFloat(most))
                            Rectangle().fill(Color.purple.opacity(0.8)).frame(width: geo.size.width * CGFloat(r.bots) / CGFloat(most))
                        }
                        .clipShape(Capsule())
                    }
                    .frame(height: 8)
                    Text("\(r.people)").monospacedDigit().frame(width: 56, alignment: .trailing)
                    Text("\(r.bots)").monospacedDigit().frame(width: 44, alignment: .trailing)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(.white.opacity(0.05)))
    }
}

/// "U30 2p+14b · 30–39 …": the same breakdown on one line, for snapshots.
func groupsLine(_ rows: [(label: String, people: Int, bots: Int)]) -> String {
    rows.map { "\($0.label) \($0.people)p+\($0.bots)b" }.joined(separator: " · ")
}

/// "1 person · 18 bots".
func peopleAndBots(_ rs: [RiderRow]) -> String {
    let p = rs.filter { !$0.isBot }.count, b = rs.count - p
    return "\(p) \(p == 1 ? "person" : "people") · \(b) bot\(b == 1 ? "" : "s")"
}

struct Sparkline: View {
    let points: [Double]

    var body: some View {
        Canvas { ctx, size in
            guard points.count > 1 else { return }
            let hi = max(points.max() ?? 1, 1)
            var p = Path()
            for (i, v) in points.enumerated() {
                let x = size.width * CGFloat(i) / CGFloat(points.count - 1)
                let y = size.height - size.height * CGFloat(v / hi) * 0.9
                i == 0 ? p.move(to: CGPoint(x: x, y: y)) : p.addLine(to: CGPoint(x: x, y: y))
            }
            ctx.stroke(p, with: .color(.green), lineWidth: 1.5)
        }
    }
}
