import SwiftUI
import BikarCore
import BikarTrainers
import BikarApp

// MARK: - You

/// The left-hand panel, you: your zone and what's connected along the top; your power, the biggest thing on the screen;
/// the target under it and the lamps between them; then cadence, heart rate and your place (or lap, or how much of the
/// workout is done). Every line keeps its height, so nothing moves as what's in it comes and goes.
struct YouPanel: View {
    let read: @MainActor () -> RideNumbers
    let size: DashSize
    let level: HUDLevel
    let sensors: SensorIcons

    var body: some View {
        WithRideNumbers(read: read, key: [size.side, CGFloat(level.rank)], name: "you") { panel($0) }
    }

    private func panel(_ n: RideNumbers) -> some View {
        VStack(spacing: 0) {
            header(n).frame(height: 18 * Theme.textScale)
            Spacer(minLength: 0)
            power(n)
            PowerLamps(power: Double(n.power), target: Double(n.target), color: n.zone.color).frame(height: 13 * Theme.textScale)
            target(n).padding(.top, 2)
            if level != .simple {
                Spacer(minLength: 4)
                HStack(spacing: 4) {
                    figure(n.figures[0])
                    figure(n.figures[1])
                    DashFigure(value: n.place.value, label: n.place.label, size: size.figure, color: n.place.leads ? Theme.yellow : .white)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, 7)
        .padding(.bottom, 7)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .dash(.trailing, name: "you")
    }

    private func figure(_ f: RideFigure) -> some View {
        DashFigure(value: f.value, label: f.label, size: size.figure, color: f.color, labelColor: f.labelColor)
    }

    /// Your zone, and what's connected, which gives its place to the slipstream's saving or an attack. An ERG easing off
    /// the target says so over them all.
    private func header(_ n: RideNumbers) -> some View {
        HStack(spacing: 5) {
            if let note = n.note {
                Text(note).font(Theme.mono(11, .heavy)).foregroundStyle(Theme.yellow).lineLimit(1).minimumScaleFactor(0.6)
                Spacer(minLength: 0)
            } else {
                Text("Z\(n.zone.rawValue) \(n.zone.name.inCapitals)", comment: "Ride screen: the power zone, Z for zone, then its name (Z3 TEMPO). Short.")
                    .font(Theme.mono(10, .heavy)).foregroundStyle(.black).lineLimit(1).minimumScaleFactor(0.6)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 3).fill(n.zone.color))
                Spacer(minLength: 0)
                if n.draft > 0 || n.attacking { DraftChip(saving: n.draft, attacking: n.attacking) } else { sensors }
            }
        }
    }

    private func power(_ n: RideNumbers) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(Format.integer(n.power)).font(Theme.mono(size.power, .black)).monospacedDigit().foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.5)
            Text("W", comment: "Unit: watts, after your power. Very short.").font(Theme.mono(size.power * 0.36, .heavy)).foregroundStyle(n.zone.color)
        }
        .steadyDigits()
        // The face's own room over and under its digits, taken back.
        .padding(.vertical, -size.power * Theme.textScale * 0.11)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("topPower")
    }

    /// TARGET and its watts (AIM FOR on a free step, with nothing holding you).
    private func target(_ n: RideNumbers) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(n.free ? "AIM FOR" : "TARGET").font(Theme.mono(11, .bold)).foregroundStyle(Theme.glassLabel).lineLimit(1).minimumScaleFactor(0.6)
            Text("\(n.target) W", comment: "Ride screen: the power target in watts. Very short.").font(Theme.mono(size.figure * 0.8, .heavy)).monospacedDigit()
                .foregroundStyle(n.free ? Theme.yellow : n.zone.color).lineLimit(1).fixedSize().steadyDigits()
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(n.free ? "freeRide" : "target")
    }
}

// MARK: - The road

/// The right-hand panel, the road: the map with the gradient under your wheels on it, and joined to it what's next. With
/// the least data (Simple), what's next alone.
struct RoadPanel: View {
    let source: RoadSource
    let size: DashSize
    let level: HUDLevel
    @State private var held = HeldRoad()

    var body: some View {
        let next = held.show(source.ahead(), at: ProcessInfo.processInfo.systemUptime)
        VStack(spacing: 0) {
            if level != .simple {
                RideMap(source: source)
                    .frame(minHeight: size.side * 0.36, maxHeight: .infinity)
                    .overlay(alignment: .topLeading) { WithRideNumbers(read: source.numbers, name: "grade") { gradient($0) } }
                Rectangle().fill(Theme.neon.opacity(0.75)).frame(height: 1.2)
            }
            RoadAheadCard(road: next, size: size, alone: level == .simple).equatable()
                .padding(.leading, 12)
                .padding(.trailing, 10)
                .padding(.vertical, 7)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .dash(.leading, name: "road")
    }

    /// How steep it is here, white on the flat and in the climb's or the descent's colour.
    private func gradient(_ n: RideNumbers) -> some View {
        Text(n.grade).font(Theme.mono(size.figure * 0.92, .heavy)).monospacedDigit().foregroundStyle(n.gradeColor).lineLimit(1).steadyDigits()
            .padding(.horizontal, 8).padding(.vertical, 2)
            .background(UnevenRoundedRectangle(topLeadingRadius: DashShape.corner, bottomTrailingRadius: 8).fill(Color.black.opacity(0.72)))
            .accessibilityLabel(tr("GRADE", comment: "Ride screen: the label over the road's gradient. Short."))
            .accessibilityValue(n.grade)
    }
}

/// Where the road's panel reads the ride: one of your own, or one with others.
@MainActor struct RoadSource {
    let numbers: @MainActor () -> RideNumbers
    let ahead: @MainActor () -> RoadAhead
    let map: @MainActor () -> RideMap.Picture

    init(_ engine: RideEngine) {
        numbers = { RideNumbers(engine) }
        ahead = { RoadAhead(engine) }
        map = { RideMap.picture(engine) }
    }

    init(_ session: MultiplayerSession) {
        numbers = { RideNumbers(session) }
        ahead = { RoadAhead(session) }
        map = { RideMap.picture(session) }
    }
}

// MARK: - The ride

/// The ride in one slim strip along the top: the time, your speed, the distance and the time left. With the least data,
/// the one of the ride's figures that matters most now: your place in a race, your cadence in a workout, how steep a climb
/// is, otherwise your speed.
struct RideSummaryStrip: View {
    let read: @MainActor () -> RideNumbers
    let size: DashSize
    let level: HUDLevel
    /// A button at its start (a phone held upright).
    var pause: PauseButton?

    var body: some View {
        WithRideNumbers(read: read, key: [size.side, CGFloat(level.rank)], name: "strip") { n in
            SteadyFit(levels: 4, same: [size.side, CGFloat(level.rank)], words: [n.time.count, n.distance.count, n.last.value.count]) { fit in
                row(n, size.strip * [1, 0.88, 0.76, 0.64][fit])
            }
        }
    }

    private func row(_ n: RideNumbers, _ figure: CGFloat) -> some View {
        HStack(spacing: figure * 0.75) {
            if let pause {
                pause
                Spacer(minLength: 0)
            }
            if level == .simple {
                matters(n, figure * 1.25)
            } else {
                TimeRidden(numbers: n, size: figure)
                metric(n.figures[2].value, n.figures[2].label, 4, figure)
                metric(n.distance, n.distanceUnit, 4, figure)
                metric(n.last.value, n.last.label, n.last.value.count > 3 ? 4 : 2, figure)
            }
            if pause != nil { Spacer(minLength: 0) }
        }
        .padding(.leading, pause == nil ? 22 : 8)
        .padding(.trailing, 22)
        .padding(.vertical, 5)
        .dash(.both, name: "ride")
    }

    @ViewBuilder private func matters(_ n: RideNumbers, _ figure: CGFloat) -> some View {
        switch n.matters {
        case .place: HUDMetric(value: n.place.value, label: n.place.label, size: figure, color: n.place.leads ? Theme.yellow : .white)
        case .grade: HUDMetric(value: n.grade, label: tr("GRADE", comment: "Ride screen: the label over the road's gradient. Short."), size: figure, color: n.gradeColor)
        case .cadence: HUDMetric(value: n.figures[0].value, label: n.figures[0].label, size: figure, color: n.figures[0].color).frame(minWidth: figure * 1.9 * Theme.textScale)
        case .speed: metric(n.figures[2].value, n.figures[2].label, 4, figure)
        }
    }

    /// At least as wide as it usually runs, so the strip doesn't shift as it changes.
    private func metric(_ value: String, _ label: String, _ chars: CGFloat, _ figure: CGFloat) -> some View {
        HUDMetric(value: value, label: label, size: figure).frame(minWidth: figure * 0.61 * chars * Theme.textScale)
    }
}

// MARK: - Everything

/// The ride's averages and totals, for a rider who wants the lot: six figures, in two rows under your panel or one across
/// a phone held upright. All of them the engine's own; the kilocalories are the work done in kilojoules, which a body's
/// efficiency makes about the same number.
struct ExtraFigures: View {
    struct Item: Equatable {
        var value: String
        var label: String
    }
    let items: @MainActor () -> [Item]
    let size: DashSize
    var wide = false
    @State private var held = Held<[Item]>()

    var body: some View { Shown(items: held.show(items()), size: size, wide: wide).equatable() }

    @MainActor static func of(_ engine: RideEngine) -> [Item] {
        var items = common(engine.stats, power: engine.power3s, weight: engine.profile.weightKg, climbed: engine.ascent, units: engine.settings.units)
        // The lap's with your own figures on a free ride, so the slipstream's here; in an effort, how much of it you've held.
        if let held = engine.repOnTarget {
            items.append(Item(value: "\(Format.integer(Int((held * 100).rounded())))%", label: tr("ON TARGET", comment: "Ride screen: under how much of the effort you've ridden at the target power, in percent. Very short, in capitals.")))
        } else if engine.isRace || engine.workout != nil {
            let lap = engine.lap ?? 1
            items.append(Item(value: engine.lapCount.map { "\(Format.integer(min(lap, $0)))/\(Format.integer($0))" } ?? Format.integer(lap),
                              label: tr("LAP", comment: "Ride screen badge: under the lap you're on. Very short.")))
        } else {
            items.append(draft(engine.draftSaving))
        }
        return items
    }

    @MainActor static func of(_ session: MultiplayerSession) -> [Item] {
        common(session.stats, power: session.power3s, weight: session.profile.weightKg, climbed: session.ascent, units: session.settings.units)
            + [session.botsOnMap > 0 ? Item(value: Format.integer(session.botsOnMap), label: tr("BOTS")) : draft(session.draftSaving)]
    }

    private static func draft(_ saving: Double) -> Item {
        Item(value: "\(saving > 0.005 ? "−" : "")\(Format.integer(Int((saving * 100).rounded())))%", label: tr("DRAFT", comment: "Ride screen: the gauge of how much the slipstream saves you. Very short, in capitals."))
    }

    private static func common(_ s: RideStats, power: Double, weight: Double, climbed: Double, units: Units) -> [Item] {
        [Item(value: Format.integer(Int(s.avgPower.rounded())), label: tr("AVG POWER", comment: "Ride results: average power, in watts. Short.")),
         Item(value: Format.integer(Int(s.normalizedPower.rounded())), label: tr("NORM POWER", comment: "Ride results: normalised power, in watts. Short.")),
         Item(value: Format.number(power / max(weight, 30), decimals: 1), label: tr("W/KG", comment: "Ride screen: under your power for each kilogram you weigh. Very short, in capitals.")),
         Item(value: Format.elevation(climbed, units), label: tr("CLIMBED", comment: "Ride results: the total climbing. Short.")),
         Item(value: Format.integer(Int(s.kilojoules.rounded())), label: tr("KCAL", comment: "Ride screen: under the energy burnt so far, in kilocalories. Very short, in capitals."))]
    }

    private struct Shown: View, Equatable {
        let items: [Item], size: DashSize, wide: Bool
        nonisolated static func == (a: Shown, b: Shown) -> Bool { a.items == b.items && a.size == b.size && a.wide == b.wide }

        var body: some View {
            let _ = HUDDraws.count("extras")
            VStack(spacing: 4) {
                if wide {
                    HStack(spacing: 4) { cell(0); cell(1); cell(2); cell(3); cell(4); cell(5) }
                } else {
                    HStack(spacing: 4) { cell(0); cell(1); cell(2) }
                    HStack(spacing: 4) { cell(3); cell(4); cell(5) }
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .dash(.none, name: "extras")
        }

        private func cell(_ i: Int) -> some View { DashFigure(value: items[i].value, label: items[i].label, size: size.figure * (wide ? 0.72 : 0.74)) }
    }
}

// MARK: - Rivals

/// The riders round you in a race, under the road's panel: as many whole rows as there's room for (`most` at the most),
/// yours among them, the leader first when there's room.
struct RivalRows: View {
    let engine: RideEngine
    let most: Int
    /// In a row across a phone held upright, `most` of them.
    var across = false

    static var rowHeight: CGFloat { 23 * Theme.textScale }
    static let pad: CGFloat = 5

    /// How many whole rows fit a height.
    static func fits(_ height: CGFloat) -> Int { max(Int(((height - 2 * pad) / rowHeight).rounded(.down)), 0) }

    /// Which of `count` riders to show in `rows` when you're `you`th (from 0): those round you, and the leader first where
    /// there are more than three.
    static func shown(count: Int, you: Int, rows: Int) -> [Int] {
        guard rows > 0, count > 0 else { return [] }
        guard rows < count else { return Array(0..<count) }
        func window(_ n: Int, from least: Int) -> [Int] {
            let first = min(max(you - n / 2, least), count - n)
            return Array(first..<(first + n))
        }
        guard rows > 3, you >= rows - 1 else { return window(rows, from: 0) }
        return [0] + window(rows - 1, from: 1)
    }

    struct Row: Equatable, Identifiable {
        var id: String
        var place: Int
        var emoji: String
        var name: String
        var you: Bool
        var gap: String
        var ahead: Bool
        var out: Bool
        var mark: BotRider.Mode?
        var jersey: JerseyPattern?

        @MainActor init(_ s: RideEngine.Standing) {
            (id, place, emoji, you, out, mark, jersey) = (s.id, s.position, s.emoji, s.isUser, s.out, s.mode, s.jersey)
            name = s.isUser ? tr("YOU", comment: "Leaderboard: your own row. Very short.") : s.name.uppercased()
            gap = s.out ? tr("OUT", comment: "Leaderboard: a rider out of an elimination race. Very short.")
                : s.points.map { tr("\($0) PTS", comment: "Ride screen badge: your points in a points race. Very short.") }
                ?? (s.isUser ? "" : s.gap.map(Format.gap) ?? "·")
            ahead = (s.gap ?? 0) > 0
        }
    }

    var body: some View {
        if across {
            list(most)
        } else {
            GeometryReader { geo in list(min(Self.fits(geo.size.height), most)) }
        }
    }

    @ViewBuilder private func list(_ rows: Int) -> some View {
        let all = engine.standings
        let shown = Self.shown(count: all.count, you: all.firstIndex(where: \.isUser) ?? 0, rows: rows)
        if !shown.isEmpty { RivalList(rows: shown.map { Row(all[$0]) }, across: across).equatable() }
    }
}

private struct RivalList: View, Equatable {
    let rows: [RivalRows.Row]
    let across: Bool

    nonisolated static func == (a: RivalList, b: RivalList) -> Bool { a.rows == b.rows && a.across == b.across }

    var body: some View {
        let _ = HUDDraws.count("rivals")
        let layout = across ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
        layout { ForEach(rows) { row($0) } }
            .padding(RivalRows.pad)
            .dash(.none, name: "rivals")
            .accessibilityElement(children: .contain)
    }

    private func row(_ r: RivalRows.Row) -> some View {
        HStack(spacing: 5) {
            Text(Format.integer(r.place)).font(Theme.mono(12, .black)).foregroundStyle(r.place == 1 ? Theme.yellow : .white)
                .lineLimit(1).fixedSize().frame(minWidth: 16 * Theme.textScale, alignment: .trailing)
            if !r.you { Text(r.emoji).font(.system(size: 12 * Theme.textScale)) }
            Text(r.name).font(Theme.mono(11, r.you ? .black : .bold)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.6)
            if let j = r.jersey { JerseyBadge(jersey: j, size: 10) }
            if let m = r.mark, let symbol = Leaderboard.modeMark(m)?.0 {
                Image(systemName: symbol).font(.system(size: 9 * Theme.textScale, weight: .black)).foregroundStyle(Theme.glassLabel)
            }
            Spacer(minLength: 0)
            Text(r.gap).font(Theme.mono(11, .bold)).monospacedDigit().lineLimit(1).fixedSize().foregroundStyle(r.ahead ? .white : Theme.glassLabel)
        }
        .opacity(r.out ? 0.5 : 1)
        .padding(.horizontal, 5)
        .frame(maxWidth: .infinity)
        .frame(height: RivalRows.rowHeight)
        .background { if r.you { RoundedRectangle(cornerRadius: 5).fill(Color.white.opacity(0.2)) } }
        .accessibilityElement(children: .combine)
    }
}
