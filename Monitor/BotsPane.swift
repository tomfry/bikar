import SwiftUI
import BikarCore

/// Your bots: set up a fleet (how many, on which courses, how strong, how they ride, which network), put it on the
/// road, and watch each bot live.
struct BotsPane: View {
    @Environment(MonitorModel.self) private var model

    var body: some View {
        HSplitView {
            FleetForm()
                .frame(minWidth: 330, idealWidth: 360, maxWidth: 420)
            VStack(alignment: .leading, spacing: 0) {
                BotsHeader()
                    .padding(.horizontal, 16).padding(.vertical, 12)
                Divider()
                if model.myBots.isEmpty {
                    BotsEmpty()
                } else {
                    MyBotsTable(rows: model.myBots)
                }
            }
            .frame(minWidth: 560)
        }
    }
}

/// What the fleet is doing right now, and the button that starts or stops it.
struct BotsHeader: View {
    @Environment(MonitorModel.self) private var model

    var body: some View {
        let bots = model.myBots
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Your bots").font(.title2.bold())
                Text(stateLine).foregroundStyle(.secondary)
            }
            Spacer()
            if !bots.isEmpty {
                ForEach([BotActivity.freeRide, .group, .pen, .racing, .finished], id: \.self) { a in
                    let n = bots.filter { $0.activity == a }.count
                    if n > 0 {
                        VStack(spacing: 0) {
                            Text("\(n)").font(.system(size: 20, weight: .heavy, design: .monospaced)).foregroundStyle(color(a))
                            Text(a.rawValue.lowercased()).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            if model.botsRunning {
                Button(role: .destructive) { model.stopBots() } label: { Label("Stop", systemImage: "stop.fill") }
                    .controlSize(.large)
            } else {
                Button { model.deployBots() } label: { Label("Deploy", systemImage: "play.fill") }
                    .controlSize(.large).buttonStyle(.borderedProminent)
            }
        }
    }

    private var stateLine: String {
        switch model.botState {
        case .stopped: "Not running. Set up a fleet on the left and deploy it."
        case .preparing(let what): what + "…"
        case .running: "\(model.myBots.count) riding on the \(model.network == BikarNetwork.main ? "main" : "test") network as operator \(model.operatorID)"
        case .failed(let why): "Couldn't start: \(why)"
        }
    }

    private func color(_ a: BotActivity) -> Color {
        switch a {
        case .freeRide: .green
        case .group: .cyan
        case .pen: .orange
        case .racing: .yellow
        case .finished: .purple
        }
    }
}

struct BotsEmpty: View {
    @Environment(MonitorModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Bots keep the roads busy while the network is small.").font(.headline)
            Text("Each bot is a real rider on the network, with its own ID, name and kit, run from this Mac. Phones draw them as robots and mark them as bots, so nobody mistakes one for a person. They ride laps, draft, join group rides and, if you let them, race the calendar's events.")
                .foregroundStyle(.secondary)
            Text("Bots run while this app is open. Closing it, or pressing Stop, takes them off the road.")
                .foregroundStyle(.secondary)
            if !model.botLog.isEmpty {
                Divider().padding(.vertical, 6)
                ForEach(model.botLog.prefix(8)) { l in
                    Text("\(l.at.formatted(date: .omitted, time: .standard))  \(l.text)").font(.caption.monospaced()).foregroundStyle(.secondary)
                }
            }
            Spacer()
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Every bot you run, live.
struct MyBotsTable: View {
    let rows: [BotStatus]
    @State private var selection: String?

    var body: some View {
        Table(rows, selection: $selection) {
            Group {
                TableColumn("Bot") { (b: BotStatus) in
                    HStack(spacing: 4) {
                        Text(FlagChoice.emoji(b.flag))
                        Text(b.name)
                        Text(b.shortID).font(.caption2.monospaced()).foregroundStyle(.secondary)
                    }
                }
                .width(min: 150, ideal: 180)
                TableColumn("Style") { (b: BotStatus) in Label(b.style.title, systemImage: b.style.symbol) }.width(min: 100, ideal: 120)
                TableColumn("W/kg") { (b: BotStatus) in Text(String(format: "%.1f", b.wkg)).monospacedDigit() }.width(42)
                TableColumn("Cat") { (b: BotStatus) in Text(b.category) }.width(30)
                // For the age rankings: what its card says.
                TableColumn("Age") { (b: BotStatus) in Text(b.ageBand?.title ?? "—").monospacedDigit() }.width(44)
                // Where it rides: the map, and the course on it.
                TableColumn("Map") { (b: BotStatus) in Text(MapLibrary.find(b.mapID).map { MapGroups.mapName(of: $0) } ?? "") }.width(min: 60, ideal: 80)
                TableColumn("Course") { (b: BotStatus) in Text(b.mapName) }.width(min: 90, ideal: 110)
                TableColumn("Doing") { (b: BotStatus) in
                    VStack(alignment: .leading, spacing: 0) {
                        Text((b.fill ? "Fill · " : "") + (b.tactic?.title ?? b.activity.rawValue) + (b.place.map { " · P\($0)" } ?? ""))
                        if let e = b.event, e != b.activity.rawValue { Text(e).font(.caption2).foregroundStyle(.secondary) }
                    }
                    .help(b.archetype.map { "\($0.title): \($0.blurb)" } ?? "")
                }
                .width(min: 110, ideal: 150)
            }
            Group {
                TableColumn("km/h") { (b: BotStatus) in Text(String(format: "%.1f", b.speedKph)).monospacedDigit() }.width(48)
                TableColumn("W") { (b: BotStatus) in Text("\(b.power)").monospacedDigit() }.width(42)
                TableColumn("Lap") { (b: BotStatus) in Text("\(max(b.lap + 1, 1))").monospacedDigit() }.width(34)
                TableColumn("Matches") { (b: BotStatus) in ProgressView(value: b.matches).tint(b.matches < 0.25 ? .pink : .yellow) }.width(60)
                TableColumn("Links") { (b: BotStatus) in Text("\(b.links)").monospacedDigit().foregroundStyle(b.links > 0 ? .green : .secondary) }.width(40)
            }
        }
    }
}

/// How the fleet spreads over the categories: the bots each category gets (on each course too), and, while they're
/// out, how many of each are riding and racing.
struct CategorySpread: View {
    let fleet: FleetSettings
    let preview: [RiderCategory: Int]
    let live: [BotStatus]

    var body: some View {
        let most = max(preview.values.max() ?? 1, 1)
        let courses = fleet.mapIDs
        VStack(alignment: .leading, spacing: 5) {
            ForEach(RiderCategory.allCases, id: \.self) { c in
                let n = preview[c] ?? 0
                let mine = live.filter { $0.category == c.rawValue }
                let racing = mine.filter { $0.activity == .racing || $0.activity == .pen }.count
                HStack(spacing: 8) {
                    Text("CAT \(c.rawValue)").font(.system(size: 11, weight: .heavy, design: .monospaced)).foregroundStyle(.black)
                        .padding(.horizontal, 5).padding(.vertical, 1).background(RoundedRectangle(cornerRadius: 4).fill(RaceBox.color(c)))
                    GeometryReader { g in
                        Capsule().fill(RaceBox.color(c).opacity(n > 0 ? 0.8 : 0.15))
                            .frame(width: max(4, g.size.width * Double(n) / Double(most)))
                    }
                    .frame(height: 8)
                    Text("\(n)").monospacedDigit().bold().frame(width: 28, alignment: .trailing)
                }
                .help(MapGroups.grouped(ids: courses).map { g in
                    "\(g.map.name): " + g.courses.map { "\($0.name) \(fleet.categoryPreview(map: $0.id)[c] ?? 0)" }.joined(separator: ", ")
                }.joined(separator: " · "))
                if !mine.isEmpty {
                    Text("\(mine.count) out now" + (racing > 0 ? " · \(racing) in a Cat \(c.rawValue) race" : ""))
                        .font(.caption2).foregroundStyle(.secondary).padding(.leading, 52)
                }
            }
            if courses.count > 1 {
                // Course by course, under the map each is on.
                ForEach(MapGroups.grouped(ids: courses), id: \.map.id) { g in
                    Text("\(g.map.name): " + g.courses.map { d in
                        let p = fleet.categoryPreview(map: d.id)
                        return "\(d.name) " + RiderCategory.allCases.map { "\($0.rawValue) \(p[$0] ?? 0)" }.joined(separator: " ")
                    }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                }
            }
            let empty = RiderCategory.allCases.filter { (preview[$0] ?? 0) == 0 }
            if !empty.isEmpty {
                Text("No bots in " + empty.map { "Cat \($0.rawValue)" }.joined(separator: ", ") + ": those races will have only people in them. " + hint(empty))
                    .font(.caption).foregroundStyle(.orange)
            }
        }
        .padding(.vertical, 2)
    }

    private func hint(_ empty: [RiderCategory]) -> String {
        if empty.contains(.a) && empty.contains(.d) { return "Widen the range (2.0 to 4.6 W/kg reaches all four)." }
        if empty.contains(.a) { return "Raise Strongest above 4.0 W/kg." }
        if empty.contains(.d) { return "Lower Weakest below 2.5 W/kg." }
        return fleet.count < 4 ? "Add bots." : "Share them evenly between categories."
    }
}

/// How many bots fall in each age band (about, from the range), and while they're out, how many are in each.
struct AgeSpread: View {
    let preview: [AgeBand: Int]
    let live: [BotStatus]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                ForEach(AgeBand.allCases, id: \.self) { b in
                    let n = preview[b] ?? 0
                    VStack(spacing: 1) {
                        Text("\(n)").font(.system(size: 13, weight: .heavy, design: .monospaced)).foregroundStyle(n > 0 ? .primary : .secondary)
                        Text(b.title).font(.caption2).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            if !live.isEmpty {
                Text("Out now: " + AgeBand.allCases.map { b in "\(b.title) \(live.filter { $0.ageBand == b }.count)" }.joined(separator: " "))
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}

/// The fleet's settings. Changes take effect the next time you deploy.
struct FleetForm: View {
    @Environment(MonitorModel.self) private var model

    var body: some View {
        @Bindable var model = model
        let preview = model.fleet.categoryPreview()
        let styles = model.fleet.styles()
        Form {
            Section {
                Stepper(value: $model.fleet.count, in: 1...FleetSettings.maxBots) {
                    HStack {
                        Text("Bots")
                        Spacer()
                        TextField("", value: Binding(get: { model.fleet.count }, set: { model.fleet.count = $0.clamped(1, FleetSettings.maxBots) }),
                                  format: .number).frame(width: 52).multilineTextAlignment(.trailing)
                    }
                }
                // The courses to fill, under the map each is on. A map's box ticks or clears all its courses.
                ForEach(MapGroups.builtIn) { m in
                    let ticks = m.courses.map(tick)
                    Toggle(sources: ticks, isOn: \.self) {
                        HStack {
                            Text(m.name).bold()
                            Spacer()
                            Text("\(m.courses.filter { model.fleet.maps.contains($0.id) }.count) of \(courseCount(m.courses.count))")
                                .monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                    .toggleStyle(.checkbox)
                    ForEach(m.courses) { d in
                        Toggle(d.name, isOn: tick(d))
                            .toggleStyle(.checkbox)
                            .padding(.leading, 22)
                    }
                }
            } header: { Text("Fleet") } footer: {
                Text("Bots fill the courses you tick, \(firstCourses) first, as many as the fleet can give a full field in every category. Each bot is a full peer that signs and checks every packet: 20 bots use about a fifth of one processor core, 200 about four.")
            }

            Section {
                LabeledContent("Weakest") {
                    HStack {
                        Slider(value: $model.fleet.wkgLow, in: 1.5...6, step: 0.1)
                        Text(String(format: "%.1f W/kg", model.fleet.wkgLow)).monospacedDigit().frame(width: 70, alignment: .trailing)
                    }
                }
                LabeledContent("Strongest") {
                    HStack {
                        Slider(value: $model.fleet.wkgHigh, in: 1.5...6, step: 0.1)
                        Text(String(format: "%.1f W/kg", model.fleet.wkgHigh)).monospacedDigit().frame(width: 70, alignment: .trailing)
                    }
                }
                Toggle("Share them evenly between categories", isOn: Binding(get: { model.fleet.spreadsCategories },
                                                                               set: { model.fleet.evenCategories = $0 }))
                CategorySpread(fleet: model.fleet, preview: preview, live: model.myBots)
                Button {
                    model.fleet.wkgLow = FleetSettings.everyCategory.low
                    model.fleet.wkgHigh = FleetSettings.everyCategory.high
                    model.fleet.evenCategories = true
                } label: { Label("Fill every category, A to D", systemImage: "square.grid.2x2.fill") }
                .disabled(model.fleet.spreadsCategories && model.fleet.wkgLow <= 2.0 && model.fleet.wkgHigh >= 4.6)
            } header: { Text("Ability and categories") } footer: {
                Text("Each calendar race runs one race per category, and a bot rides its own category's (from its W/kg: D under 2.5, C to 3.2, B to 4.0, A above). Each bot's threshold sits somewhere in the range, and keeps its place in it if you move the range. Shared evenly, every category the range reaches gets the same number of bots on each course.")
            }

            Section {
                let women = model.fleet.women().filter { $0 }.count
                LabeledContent("Women") {
                    HStack {
                        Slider(value: Binding(get: { model.fleet.womenFraction }, set: { model.fleet.womenShare = ($0 * 20).rounded() / 20 }), in: 0...1, step: 0.05)
                        Text("\(Int((model.fleet.womenFraction * 100).rounded()))% · \(women)").monospacedDigit().frame(width: 76, alignment: .trailing)
                    }
                }
                LabeledContent("Youngest") {
                    HStack {
                        Slider(value: Binding(get: { Double(model.fleet.ageLow ?? FleetSettings.defaultAges.lowerBound) }, set: { model.fleet.ageLow = Int($0.rounded()) }),
                               in: Double(FleetSettings.ages.lowerBound)...Double(FleetSettings.ages.upperBound), step: 1)
                        Text("\(model.fleet.ageLow ?? FleetSettings.defaultAges.lowerBound)").monospacedDigit().frame(width: 76, alignment: .trailing)
                    }
                }
                LabeledContent("Oldest") {
                    HStack {
                        Slider(value: Binding(get: { Double(model.fleet.ageHigh ?? FleetSettings.defaultAges.upperBound) }, set: { model.fleet.ageHigh = Int($0.rounded()) }),
                               in: Double(FleetSettings.ages.lowerBound)...Double(FleetSettings.ages.upperBound), step: 1)
                        Text("\(model.fleet.ageHigh ?? FleetSettings.defaultAges.upperBound)").monospacedDigit().frame(width: 76, alignment: .trailing)
                    }
                }
                AgeSpread(preview: model.fleet.agePreview(), live: model.myBots)
            } header: { Text("Names, builds and ages") } footer: {
                Text("Races don't rank by gender: the women's share only sets bots' names and builds, for a fleet that looks like a real bunch. A bot keeps its name for good, so changing the share swaps bots in and out. Every race also ranks each age band (U30, 30–39 … 70+) within it; a bot's age sits somewhere in the range, fixed by its ID.")
            }

            Section {
                ForEach(BotStyle.allCases) { s in
                    let n = styles.filter { $0 == s }.count
                    LabeledContent {
                        HStack {
                            Slider(value: Binding(get: { model.fleet.weight(s) }, set: { model.fleet.mix[s.rawValue] = $0.rounded() }), in: 0...5, step: 1)
                            Text("\(n)").monospacedDigit().frame(width: 30, alignment: .trailing).foregroundStyle(n > 0 ? .primary : .secondary)
                        }
                    } label: {
                        Label(s.title, systemImage: s.symbol).help(s.blurb)
                    }
                }
            } header: { Text("Riding styles") } footer: { Text("Slide a style up for more of them. The number is how many of your bots ride that way.") }

            Section {
                Picker("Bots", selection: $model.fleet.racing) {
                    Text("Ride only").tag(false)
                    Text("Ride and race").tag(true)
                }
                .pickerStyle(.segmented)
                LabeledContent("Turnout") {
                    HStack {
                        Slider(value: $model.fleet.turnout, in: 0.1...1, step: 0.1)
                        Text("\(Int((model.fleet.turnout * 100).rounded()))%").monospacedDigit().frame(width: 40, alignment: .trailing)
                    }
                }
            } header: { Text("What they do") } footer: {
                Text("Bots ride laps of their course, and the turnout share of them joins each group ride and workout there. With racing on, they also line up for the calendar's races, then go back to riding laps.")
            }

            Section {
                Toggle("Fill races", isOn: Binding(get: { model.fleet.fills }, set: { model.fleet.fillRaces = $0 }))
                Stepper(value: Binding(get: { model.fleet.fillLimit }, set: { model.fleet.fillMax = $0 }), in: 1...FleetSettings.maxFill) {
                    LabeledContent("At most", value: "\(model.fleet.fillLimit) fill bots at once")
                }
                .disabled(!model.fleet.fills)
            } header: { Text("Fill races") } footer: {
                Text("When someone is waiting in a race's pen, this Mac makes bots for that race to fill it to \(FieldFill.serverField) riders (\(FieldFill.openField) in the chase), from three minutes before the start. They're the race's own cast at the strengths the race sets, so every rider can check them, and they go home after the finish. Servers fill first; riders' own devices only fill what servers leave, to \(FieldFill.deviceField). A full race takes \(FieldFill.serverField - 1) bots, so allow for the races you'd fill at once.")
            }

            Section {
                Picker("Network", selection: Binding(get: { model.network }, set: { model.choose(network: $0) })) {
                    Text("Test network").tag(BikarNetwork.test)
                    Text("Main network").tag(BikarNetwork.main)
                }
                Toggle("Find riders on this Wi-Fi (Bonjour)", isOn: $model.fleet.useLAN)
                Toggle("Find riders over the internet (DHT)", isOn: $model.fleet.useDHT)
            } header: { Text("Network") } footer: {
                Text(model.network == BikarNetwork.main
                     ? "On the main network real riders see your bots (as bots). This server watches the same network."
                     : "The test network keeps bots away from real riders: use it with the app's test launch option. This server watches the same network.")
            }

            Section {
                HStack {
                    if model.botsRunning {
                        Button("Deploy again with these settings") { model.deployBots() }
                        Spacer()
                        Button("Stop", role: .destructive) { model.stopBots() }
                    } else {
                        Spacer()
                        Button { model.deployBots() } label: { Label("Deploy \(model.fleet.count) bot\(model.fleet.count == 1 ? "" : "s")", systemImage: "play.fill") }
                            .buttonStyle(.borderedProminent)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    /// Whether the fleet fills a course: ticking adds it, clearing takes it off (but the last course stays).
    private func tick(_ d: RouteDesign) -> Binding<Bool> {
        Binding(
            get: { model.fleet.maps.contains(d.id) },
            set: { on in
                var m = model.fleet.maps.filter { $0 != d.id }
                if on { m.append(d.id) }
                // Keep at least one course.
                if !m.isEmpty { model.fleet.maps = MapLibrary.multiplayerIDs.filter(m.contains) }
            })
    }

    /// "the London Loop and Lakeside Loop": the calendar's busiest courses, which the bots fill first.
    private var firstCourses: String {
        let names = EventCalendar.homeMaps.compactMap { MapLibrary.find($0)?.name }
        guard !names.isEmpty else { return "the calendar's busiest" }
        return "the " + (names.count == 1 ? names[0] : names.dropLast().joined(separator: ", ") + " and " + names[names.count - 1])
    }
}
