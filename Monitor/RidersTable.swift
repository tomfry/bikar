import SwiftUI
import BikarCore

/// Everyone riding: found by name, course or key, people or bots.
struct RidersPane: View {
    @Environment(MonitorModel.self) private var model
    @State private var search = ""
    @State private var who = RiderFilter.Who.all

    var body: some View {
        let rows = RiderFilter(who: who, search: search).of(model.riders)
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                TextField("Find riders by name, course, category or ID", text: $search).textFieldStyle(.roundedBorder).frame(maxWidth: 340)
                Picker("Show", selection: $who) {
                    ForEach(RiderFilter.Who.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
                Spacer()
                Text(rows.count == model.riders.count ? peopleAndBots(rows) : "\(rows.count) of \(model.riders.count)").foregroundStyle(.secondary).monospacedDigit()
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
            RidersTable(rows: rows)
                .overlay {
                    if model.riders.isEmpty {
                        ContentUnavailableView("Nobody's riding", systemImage: "figure.outdoor.cycle", description: Text("Riders show up here as this server finds them."))
                    } else if rows.isEmpty {
                        ContentUnavailableView("No riders found", systemImage: "magnifyingglass", description: Text("Nobody riding now matches."))
                    }
                }
        }
    }
}

/// Which riders the table shows.
struct RiderFilter {
    enum Who: String, CaseIterable { case all = "Everyone", people = "People", bots = "Bots" }
    var who = Who.all
    /// Every word has to be somewhere in a rider's name, ID, course, map, category or ride.
    var search = ""

    func of(_ rows: [RiderRow]) -> [RiderRow] {
        let words = search.split(separator: " ")
        guard who != .all || !words.isEmpty else { return rows }
        return rows.filter { r in
            guard who == .all || r.isBot == (who == .bots) else { return false }
            guard !words.isEmpty else { return true }
            let text = [r.name, r.shortID, r.mapName, MapGroups.mapName(ofCourse: r.mapIndex), "cat \(r.category)", r.mode.title].joined(separator: " ")
            return words.allSatisfy { text.localizedStandardContains($0) }
        }
    }
}

struct RidersTable: View {
    let rows: [RiderRow]
    var selection: Binding<String?>? = nil
    @State private var local: String?
    /// A click on a column's title sorts by it; until then, map by map and the furthest round first.
    @State private var order: [KeyPathComparator<RiderRow>] = []

    var body: some View {
        Table(order.isEmpty ? rows : rows.sorted(using: order), selection: selection ?? $local, sortOrder: $order) {
            Group {
            TableColumn("Rider", value: \.name) { (r: RiderRow) in
                HStack(spacing: 4) {
                    Text(r.flag)
                    Text(r.name).italic(r.nameHidden)
                    if r.isBot { Image(systemName: "cpu").foregroundStyle(r.mine ? .purple : .secondary).help(r.mine ? "One of your bots" : "A bot").accessibilityLabel(r.mine ? "Your bot" : "Bot") }
                    Text(r.shortID).font(.caption2.monospaced()).foregroundStyle(.secondary)
                }
            }
            .width(min: 160, ideal: 210)
            TableColumn("Cat", value: \.category) { (r: RiderRow) in Text(r.category) }.width(34)
            // Where they are: the map, and the course on it.
            TableColumn("Map") { (r: RiderRow) in Text(MapGroups.mapName(ofCourse: r.mapIndex)) }.width(min: 70, ideal: 90)
            TableColumn("Course", value: \.mapName) { (r: RiderRow) in
                Text(MapGroups.courseName(r.mapIndex)).foregroundStyle(MapLibrary.find(index: r.mapIndex) == nil ? .secondary : .primary)
            }
            .width(min: 100, ideal: 120)
            TableColumn("Riding") { (r: RiderRow) in Text(r.mode.title).foregroundStyle(r.race != 0 ? .yellow : .primary) }.width(min: 90, ideal: 110)
            TableColumn("Lap") { (r: RiderRow) in Text("\(r.lap + 1)").monospacedDigit() }.width(36)
            TableColumn("km", value: \.progressKm) { (r: RiderRow) in Text(String(format: "%.1f", r.progressKm)).monospacedDigit() }.width(50)
            TableColumn("km/h", value: \.speedKph) { (r: RiderRow) in Text(String(format: "%.1f", r.speedKph)).monospacedDigit() }.width(50)
            TableColumn("W", value: \.power) { (r: RiderRow) in Text("\(r.power)").monospacedDigit() }.width(44)
            TableColumn("W/kg", value: \.wkg) { (r: RiderRow) in Text(String(format: "%.1f", r.wkg)).monospacedDigit() }.width(44)
            }
            Group {
            TableColumn("rpm", value: \.cadence) { (r: RiderRow) in Text("\(r.cadence)").monospacedDigit() }.width(38)
            // How steep the road is where they are.
            TableColumn("Grade", value: \.grade) { (r: RiderRow) in
                Text(String(format: "%+.1f%%", r.grade)).monospacedDigit().foregroundStyle(ProfileView.color(r.grade))
            }
            .width(52)
            TableColumn("Bot") { (r: RiderRow) in
                if r.isBot {
                    Text((r.botStyle?.title ?? "Bot") + " · " + (r.mine ? "yours" : "run by \(r.botOperator ?? "?")")).foregroundStyle(.secondary)
                } else {
                    Text("person").foregroundStyle(.green)
                }
            }
            .width(min: 90, ideal: 140)
            // What their card says for the age rankings ("—" if not given).
            TableColumn("Age") { (r: RiderRow) in
                Text(r.ageBand?.title ?? "—").foregroundStyle(r.ageBand == nil ? .secondary : .primary)
            }
            .width(min: 44, ideal: 56)
            TableColumn("Matches", value: \.matches) { (r: RiderRow) in ProgressView(value: r.matches.clamped(0, 1)).tint(r.matches < 0.25 ? .pink : .yellow).accessibilityLabel("\(Int(r.matches.clamped(0, 1) * 100))% left") }.width(64)
            TableColumn("Status") { (r: RiderRow) in Text(r.status).foregroundStyle(.secondary) }.width(min: 90, ideal: 120)
            TableColumn("Link") { (r: RiderRow) in
                Text(r.linked ? (r.viaRelay ? "relay" : (r.onLAN ? "Wi-Fi" : "direct")) : "via peers").foregroundStyle(r.linked ? .green : .secondary)
            }
            .width(64)
            TableColumn("RTT") { (r: RiderRow) in Text(r.rttMs.map { "\($0) ms" } ?? "—").monospacedDigit() }.width(56)
            TableColumn("Seen", value: \.seenAgo) { (r: RiderRow) in Text(String(format: "%.0f s", r.seenAgo)).monospacedDigit() }.width(44)
            TableColumn("App") { (r: RiderRow) in Text(r.app).font(.caption).foregroundStyle(.secondary) }.width(min: 80, ideal: 100)
            }
        }
    }
}
