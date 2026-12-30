import Charts
import SwiftUI
import BikarCore
import BikarApp

/// The Fitness page: fitness, fatigue and form now and over time, this week and last, your power curve, your threshold
/// and its history, and your zones. All of it from your rides (`FitnessStore`, BikarCore's Training folder).
struct FitnessView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let store = app.fitness
        let model = store.model
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if model.days.isEmpty {
                        emptyCard
                    } else {
                        FormNowCard(model: model)
                        FormChartCard(model: model).id("form")
                        WeeksCard(weeks: WeekSummary.recent(2, model: model), units: app.settings.units,
                                  plan: { app.planProgress(weekStarting: $0) }).id("weeks")
                    }
                    PowerCurveCard(allTime: store.curve(), recent: store.curve(days: 90), weightKg: app.profile.weightKg).id("curve")
                    ThresholdCard(history: model.ftpHistory, ftp: app.profile.ftp, weightKg: app.profile.weightKg).id("threshold")
                    ZonesCard(ftp: app.profile.ftp, maxHR: app.profile.maxHR, recent: recentZones).id("zones")
                    aboutCard
                }
                .padding(16)
            }
            .task {
                // Screenshots: `-bikar-scroll curve` (or weeks, threshold, zones) opens the page at that card.
                guard let target = LaunchFlags.scrollTo else { return }
                try? await Task.sleep(for: .milliseconds(500))
                proxy.scrollTo(target, anchor: .top)
            }
        }
        .background(Theme.bg)
        .neonTitle(tr("Fitness", comment: "The Fitness page's title: fitness, fatigue, form, power curve and threshold."))
        .toolbar { ToolbarItem(placement: .confirmationAction) { BarDone { dismiss() } } }
        .task { store.catchUp() }
        .accessibilityIdentifier("fitnessPage")
    }

    /// Seconds in each power and heart-rate zone over the last four weeks, from the rides' analyses.
    private var recentZones: ZoneTotals {
        let since = Date().addingTimeInterval(-28 * 86_400)
        var t = ZoneTotals()
        for r in app.history.rides where r.date >= since {
            guard let a = app.fitness.analysis(for: r.id) else { continue }
            for i in a.powerZones.indices where i < t.power.count { t.power[i] += a.powerZones[i] }
            for i in a.heartZones.indices where i < t.heart.count { t.heart[i] += a.heartZones[i] }
        }
        return t
    }

    private var emptyCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: tr("Fitness and form", comment: "Fitness page: section title. Under 24 characters."))
            Text("Ride a few times and your fitness, fatigue and form show here, worked out from every ride's training stress.",
                 comment: "Fitness page, before the rider has any rides.")
                .font(Theme.body(13, .medium)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
        }
        .neonCard(Theme.cyan, padding: 14)
    }

    private var aboutCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionHeader(title: tr("How it's worked out", comment: "Fitness page: section title for the explanation. Under 24 characters."))
            Text("Each ride's training stress (TSS) is an hour at your threshold for 100: from your power, or from your heart rate on a ride without power. Fitness is the 42-day average of your daily stress, fatigue the 7-day average, and form is fitness less fatigue.",
                 comment: "Fitness page: how fitness, fatigue and form are worked out.")
            Text("A rise in threshold is spotted from your best 20 minutes (95% of it) or your best hour, ridden since your threshold was last set, and only ever used when you say so.",
                 comment: "Fitness page: how a rise in threshold is spotted.")
        }
        .font(Theme.body(11, .medium)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 4)
    }
}

/// Seconds in each zone: seven power zones, five heart-rate zones.
struct ZoneTotals {
    var power = [Double](repeating: 0, count: 7)
    var heart = [Double](repeating: 0, count: 5)
}

// MARK: - Now

/// Fitness, fatigue and form today, how they've moved in a week, and what the form means.
struct FormNowCard: View {
    let model: FitnessModel

    var body: some View {
        let today = model.today
        let weekAgo = model.day(Calendar.current.date(byAdding: .day, value: -7, to: model.now) ?? model.now)
        let state = FormState.of(today.form)
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: tr("Today", comment: "Fitness page: section title for today's fitness, fatigue and form. Under 24 characters."))
            HStack(spacing: 8) {
                LoadFigure(title: tr("Fitness", comment: "Fitness page: chronic training load (CTL), a big number. Under 10 characters."),
                           value: today.fitness, change: today.fitness - weekAgo.fitness, color: Theme.cyan)
                LoadFigure(title: tr("Fatigue", comment: "Fitness page: acute training load (ATL), a big number. Under 10 characters."),
                           value: today.fatigue, change: today.fatigue - weekAgo.fatigue, color: Theme.magenta)
                LoadFigure(title: tr("Form", comment: "Fitness page: training stress balance (TSB = fitness less fatigue), a big number. Under 10 characters."),
                           value: today.form, change: today.form - weekAgo.form, color: Theme.yellow, signed: true)
            }
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(state.title.inCapitals).font(Theme.mono(11, .black)).foregroundStyle(.black)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Capsule().fill(Theme.yellow))
                    .lineLimit(1).fixedSize()
                    .accessibilityIdentifier("formState")
                Text(state.advice).font(Theme.body(12, .medium)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
            }
            if !model.isSettled(on: model.now) {
                Text("These numbers settle after a couple of weeks of riding: until then they say more about how recently you started.",
                     comment: "Fitness page: shown in the rider's first two weeks.")
                    .font(Theme.body(11, .medium)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
            }
        }
        .neonCard(Theme.cyan, padding: 14)
    }
}

/// One of fitness, fatigue and form: its name beside a swatch of its line's colour, the number, and its change in a week.
struct LoadFigure: View {
    let title: String
    let value: Double
    let change: Double
    let color: Color
    var signed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                RoundedRectangle(cornerRadius: 1.5).fill(color).frame(width: 12, height: 3)
                Text(title.inCapitals).font(Theme.mono(9, .heavy)).labelTracking(1).foregroundStyle(Theme.dim).lineLimit(1).minimumScaleFactor(0.7)
            }
            Text(signed ? FitnessFormat.signed(value, decimals: 0) : Format.number(value, decimals: 0))
                .font(Theme.mono(30, .black)).monospacedDigit().foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.6)
            Text(tr("\(FitnessFormat.signed(change, decimals: 1)) in 7 days", comment: "Fitness page: how much a number moved in a week. %@ is the change, with its sign (\"+2.4\")."))
                .font(Theme.mono(9, .bold)).foregroundStyle(Theme.dim).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.faint))
        .accessibilityElement(children: .combine)
    }
}

/// Numbers with a sign, hours and minutes.
enum FitnessFormat {
    /// "+2.4", "−3", "0".
    static func signed(_ x: Double, decimals: Int) -> String {
        let shown = Format.number(abs(x), decimals: decimals)
        let zero = Format.number(0, decimals: decimals)
        if shown == zero { return shown }
        return (x > 0 ? "+" : "−") + shown
    }

    /// "4 h 20 min", "45 min".
    static func duration(minutes: Int) -> String {
        let h = minutes / 60, m = minutes % 60
        if h == 0 { return tr("\(m) min", comment: "A length of time in minutes (\"45 min\"). %lld is the minutes.") }
        return tr("\(h) h \(m) min", comment: "A length of time in hours and minutes (\"4 h 20 min\"). The first %lld is hours, the second minutes.")
    }
}

// MARK: - The form chart

/// Fitness, fatigue and form day by day, over six weeks, three months or a year, with each day's stress as a bar.
/// Drag across it to read a day.
struct FormChartCard: View {
    let model: FitnessModel
    @State private var span: Span = .threeMonths
    @State private var selected: Date?

    enum Span: Int, CaseIterable, Identifiable {
        case sixWeeks = 42, threeMonths = 91, year = 365
        var id: Int { rawValue }
        var title: String {
            switch self {
            case .sixWeeks: tr("6 weeks", comment: "Fitness page: the form chart's span. Under 10 characters.")
            case .threeMonths: tr("3 months", comment: "Fitness page: the form chart's span. Under 10 characters.")
            case .year: tr("1 year", comment: "Fitness page: the form chart's span. Under 10 characters.")
            }
        }
    }

    var body: some View {
        let cal = Calendar.current
        let from = cal.date(byAdding: .day, value: -(span.rawValue - 1), to: model.now) ?? model.now
        let days = model.days(from: from, through: model.now)
        let picked = selected.flatMap { s in days.min { abs($0.date.timeIntervalSince(s)) < abs($1.date.timeIntervalSince(s)) } }
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: tr("Fitness and form", comment: "Fitness page: section title. Under 24 characters."))
            Picker(selection: $span) {
                ForEach(Span.allCases) { Text($0.title).tag($0) }
            } label: {
                Text("Span", comment: "Fitness page: the label of the form chart's span picker (not shown).")
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("formSpan")
            HStack(spacing: 12) {
                if let d = picked {
                    Text(Format.date(d.date, .dateTime.day().month())).font(Theme.mono(12, .heavy)).foregroundStyle(.white)
                    reading(tr("Fitness", comment: "Fitness page: chronic training load (CTL), a big number. Under 10 characters."), Format.number(d.fitness, decimals: 0), Theme.cyan)
                    reading(tr("Fatigue", comment: "Fitness page: acute training load (ATL), a big number. Under 10 characters."), Format.number(d.fatigue, decimals: 0), Theme.magenta)
                    reading(tr("Form", comment: "Fitness page: training stress balance (TSB = fitness less fatigue), a big number. Under 10 characters."), FitnessFormat.signed(d.form, decimals: 0), Theme.yellow)
                    reading("TSS", Format.number(d.tss, decimals: 0), Color.white.opacity(0.4))
                } else {
                    legend(tr("Fitness", comment: "Fitness page: chronic training load (CTL), a big number. Under 10 characters."), Theme.cyan)
                    legend(tr("Fatigue", comment: "Fitness page: acute training load (ATL), a big number. Under 10 characters."), Theme.magenta)
                    legend(tr("Form", comment: "Fitness page: training stress balance (TSB = fitness less fatigue), a big number. Under 10 characters."), Theme.yellow)
                    legend(tr("Daily TSS", comment: "Fitness page, form chart legend: each day's training stress, as bars. Under 12 characters."), Color.white.opacity(0.4))
                    Spacer(minLength: 0)
                }
            }
            .frame(height: 18)
            Chart {
                ForEach(days) { d in
                    BarMark(x: .value("Day", d.date, unit: .day), y: .value("Stress", d.tss))
                        .foregroundStyle(Color.white.opacity(0.16))
                }
                RuleMark(y: .value("Zero", 0)).foregroundStyle(Color.white.opacity(0.3)).lineStyle(StrokeStyle(lineWidth: 1))
                ForEach(days) { d in
                    LineMark(x: .value("Day", d.date, unit: .day), y: .value("Load", d.fitness), series: .value("Line", "fitness"))
                        .foregroundStyle(Theme.cyan).lineStyle(StrokeStyle(lineWidth: 2))
                }
                ForEach(days) { d in
                    LineMark(x: .value("Day", d.date, unit: .day), y: .value("Load", d.fatigue), series: .value("Line", "fatigue"))
                        .foregroundStyle(Theme.magenta).lineStyle(StrokeStyle(lineWidth: 1.5))
                }
                ForEach(days) { d in
                    LineMark(x: .value("Day", d.date, unit: .day), y: .value("Load", d.form), series: .value("Line", "form"))
                        .foregroundStyle(Theme.yellow).lineStyle(StrokeStyle(lineWidth: 2))
                }
                if let d = picked {
                    RuleMark(x: .value("Day", d.date, unit: .day)).foregroundStyle(.white.opacity(0.8)).lineStyle(StrokeStyle(lineWidth: 1))
                }
            }
            .chartXSelection(value: $selected)
            .chartPlotStyle { $0.clipped() }
            .chartYAxis {
                AxisMarks(position: .leading) { value in
                    AxisGridLine().foregroundStyle(Color.white.opacity(0.08))
                    AxisValueLabel { if let v = value.as(Double.self) { Text(Format.number(v, decimals: 0)).font(Theme.mono(9, .bold)).foregroundStyle(Theme.dim) } }
                }
            }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { value in
                    AxisGridLine().foregroundStyle(Color.white.opacity(0.06))
                    AxisValueLabel {
                        if let d = value.as(Date.self) { Text(Format.date(d, .dateTime.day().month())).font(Theme.mono(9, .bold)).foregroundStyle(Theme.dim) }
                    }
                }
            }
            .frame(height: 220)
            .accessibilityIdentifier("formChart")
            Text("Form above zero is fresh; between −10 and −30 is the tiredness that builds fitness; below −30, rest.",
                 comment: "Fitness page, under the form chart: how to read form.")
                .font(Theme.body(11)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
        }
        .neonCard(Theme.violet, padding: 14)
    }

    private func legend(_ title: String, _ color: Color) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 1.5).fill(color).frame(width: 12, height: 3)
            Text(title.inCapitals).font(Theme.mono(9, .heavy)).foregroundStyle(Theme.dim).lineLimit(1).minimumScaleFactor(0.7)
        }
    }

    private func reading(_ title: String, _ value: String, _ color: Color) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 1.5).fill(color).frame(width: 8, height: 3)
            Text(value).font(Theme.mono(12, .heavy)).monospacedDigit().foregroundStyle(.white)
        }
        .accessibilityLabel("\(title) \(value)")
    }
}

// MARK: - The weeks

/// This week and last: time, stress, rides, distance and how fitness moved (and a plan's progress, once there's one).
struct WeeksCard: View {
    let weeks: [WeekSummary]
    let units: Units
    /// The training plan's progress in the week starting on a Monday, if there's a plan then (PlanWords.swift).
    var plan: (Date) -> PlanProgress? = { _ in nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: tr("Your weeks", comment: "Fitness page: section title for this week and last week's summaries. Under 24 characters."))
            HStack(alignment: .top, spacing: 10) {
                ForEach(weeks) { WeekColumn(week: $0, units: units, plan: plan($0.start)) }
            }
        }
        .neonCard(Theme.lime, padding: 14)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("weeksCard")
    }
}

/// One week's summary.
struct WeekColumn: View {
    let week: WeekSummary
    let units: Units
    var plan: PlanProgress? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(week.isCurrent ? tr("This week", comment: "Weekly summary: the week under way. Under 14 characters.")
                 : tr("Last week", comment: "Weekly summary: the week before this one. Under 14 characters."))
                .font(Theme.mono(11, .heavy)).foregroundStyle(Theme.lime)
            Text(Format.date(week.start, .dateTime.day().month()))
                .font(Theme.mono(9, .bold)).foregroundStyle(Theme.dim)
            row(tr("Time", comment: "Weekly summary: time ridden. Under 10 characters."), FitnessFormat.duration(minutes: week.minutes))
            row(tr("Stress", comment: "Weekly summary: total training stress (TSS). Under 10 characters."), "\(Format.number(week.tss, decimals: 0)) TSS")
            row(tr("Rides", comment: "Weekly summary: number of rides. Under 10 characters."), Format.integer(week.rides))
            row(tr("Distance", comment: "Weekly summary: distance ridden. Under 10 characters."), "\(Format.distance(week.distance, units, decimals: 0)) \(Format.distanceUnit(units))")
            row(tr("Fitness", comment: "Weekly summary: how fitness moved over the week. Under 10 characters."),
                "\(Format.number(week.fitnessBefore, decimals: 0)) → \(Format.number(week.fitnessAfter, decimals: 0))",
                note: FitnessFormat.signed(week.fitnessChange, decimals: 1))
            row(tr("Form", comment: "Weekly summary: form at the end of the week. Under 10 characters."), FitnessFormat.signed(week.formAfter, decimals: 0),
                note: FormState.of(week.formAfter).title)
            if let plan { planRow(plan) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.faint))
        .accessibilityElement(children: .combine)
    }

    /// The plan's week: which week of how many, sessions ridden of those planned, and its stress against the plan's.
    private func planRow(_ p: PlanProgress) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(trData(p.planName).inCapitals).font(Theme.mono(8, .bold)).labelTracking(1).foregroundStyle(Theme.lime).lineLimit(1).minimumScaleFactor(0.7)
            Text(tr("Week \(p.week) of \(p.weeks) · sessions \(p.sessionsDone) of \(p.sessionsPlanned)",
                    comment: "Weekly summary, a training plan's week: the week's number, the plan's length, sessions ridden and sessions planned."))
                .font(Theme.mono(10, .heavy)).foregroundStyle(.white).lineLimit(2).minimumScaleFactor(0.7)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.faint)
                    Capsule().fill(Theme.lime).frame(width: max(geo.size.width * min(p.stressDone / max(p.stressPlanned, 1), 1), 4))
                }
            }
            .frame(height: 5)
            Text(tr("\(Format.number(p.stressDone, decimals: 0)) of \(Format.number(p.stressPlanned, decimals: 0)) TSS planned",
                    comment: "Weekly summary, a training plan's week: stress ridden against the stress planned. The %@s are numbers."))
                .font(Theme.mono(8, .bold)).foregroundStyle(Theme.dim).lineLimit(1).minimumScaleFactor(0.7)
        }
        .padding(.top, 2)
        .accessibilityElement(children: .combine)
    }

    private func row(_ title: String, _ value: String, note: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title.inCapitals).font(Theme.mono(8, .bold)).labelTracking(1).foregroundStyle(Theme.dim).lineLimit(1).minimumScaleFactor(0.7)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value).font(Theme.mono(14, .heavy)).monospacedDigit().foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.6)
                if let note { Text(note).font(Theme.mono(9, .bold)).foregroundStyle(Theme.dim).lineLimit(1).minimumScaleFactor(0.7) }
            }
        }
    }
}

// MARK: - The power curve

/// Your best power for every length of effort from a second to two hours: of all time, and over the last 90 days.
/// Drag across it to read a length.
struct PowerCurveCard: View {
    let allTime: [Int: PowerCurve.Point]
    let recent: [Int: PowerCurve.Point]
    let weightKg: Double
    @State private var selected: Double?

    private struct Mark: Identifiable {
        let id: String
        let seconds: Double
        let watts: Double
        let series: String
    }

    var body: some View {
        let ever = tr("All time", comment: "Power curve: the line of the rider's best ever efforts. Under 12 characters.")
        let ninety = tr("90 days", comment: "Power curve: the line of the rider's best efforts in the last 90 days. Under 12 characters.")
        let marks = PowerCurve.durations.compactMap { d in allTime[d].map { Mark(id: "a\(d)", seconds: Double(d), watts: $0.watts, series: "all") } }
            + PowerCurve.durations.compactMap { d in recent[d].map { Mark(id: "r\(d)", seconds: Double(d), watts: $0.watts, series: "recent") } }
        let picked = selected.flatMap { s in PowerCurve.durations.filter { allTime[$0] != nil }.min { abs(log(Double($0)) - log(s)) < abs(log(Double($1)) - log(s)) } }
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: tr("Power curve", comment: "Fitness page: section title for the best power at each length of effort. Under 24 characters."))
            if marks.isEmpty {
                Text("Your best efforts show here once you've ridden with power.", comment: "Power curve, before any ride with power.")
                    .font(Theme.body(12, .medium)).foregroundStyle(Theme.dim)
            } else {
                HStack(spacing: 12) {
                    if let d = picked {
                        Text(PowerCurve.label(d)).font(Theme.mono(12, .heavy)).foregroundStyle(.white)
                        swatch(Theme.cyan, allTime[d].map { "\(Format.number($0.watts, decimals: 0)) W" } ?? "–")
                        swatch(Theme.violet, recent[d].map { "\(Format.number($0.watts, decimals: 0)) W" } ?? "–")
                        if let p = allTime[d] { Text(Format.date(p.date, .dateTime.day().month().year(.twoDigits))).font(Theme.mono(9, .bold)).foregroundStyle(Theme.dim) }
                    } else {
                        swatch(Theme.cyan, ever.inCapitals, small: true)
                        swatch(Theme.violet, ninety.inCapitals, small: true)
                        Spacer(minLength: 0)
                    }
                }
                .frame(height: 18)
                Chart(marks) { m in
                    // The 90 days' line is dashed over the all-time one, so where they're the same both show.
                    LineMark(x: .value("Seconds", m.seconds), y: .value("Watts", m.watts), series: .value("Line", m.series))
                        .foregroundStyle(m.series == "all" ? Theme.cyan : Theme.violet)
                        .lineStyle(m.series == "all" ? StrokeStyle(lineWidth: 2) : StrokeStyle(lineWidth: 2, dash: [5, 4]))
                        .interpolationMethod(.monotone)
                    if PowerCurve.headline.contains(Int(m.seconds)) {
                        PointMark(x: .value("Seconds", m.seconds), y: .value("Watts", m.watts))
                            .foregroundStyle(m.series == "all" ? Theme.cyan : Theme.violet)
                            .symbolSize(30)
                    }
                    if let d = picked, Int(m.seconds) == d, m.series == "all" {
                        RuleMark(x: .value("Seconds", m.seconds)).foregroundStyle(.white.opacity(0.8)).lineStyle(StrokeStyle(lineWidth: 1))
                    }
                }
                .chartXScale(domain: Double(1)...7200, type: .log)
                .chartXSelection(value: $selected)
                .chartXAxis {
                    AxisMarks(values: [1, 5, 60, 300, 1200, 3600, 7200].map(Double.init)) { value in
                        AxisGridLine().foregroundStyle(Color.white.opacity(0.08))
                        AxisValueLabel { if let s = value.as(Double.self) { Text(PowerCurve.label(Int(s))).font(Theme.mono(9, .bold)).foregroundStyle(Theme.dim) } }
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading) { value in
                        AxisGridLine().foregroundStyle(Color.white.opacity(0.08))
                        AxisValueLabel { if let w = value.as(Double.self) { Text(Format.number(w, decimals: 0)).font(Theme.mono(9, .bold)).foregroundStyle(Theme.dim) } }
                    }
                }
                .frame(height: 200)
                .accessibilityIdentifier("powerCurve")
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 5), spacing: 6) {
                    ForEach(PowerCurve.headline, id: \.self) { d in tile(d) }
                }
                Text("Watts on the left; the top figure is your best ever, the lower your best in the last 90 days.",
                     comment: "Power curve: how to read the five figures under the chart.")
                    .font(Theme.body(11)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
            }
        }
        .neonCard(Theme.cyan, padding: 14)
    }

    private func tile(_ d: Int) -> some View {
        VStack(spacing: 1) {
            Text(PowerCurve.label(d).inCapitals).font(Theme.mono(8, .bold)).foregroundStyle(Theme.dim).lineLimit(1).minimumScaleFactor(0.7)
            Text(allTime[d].map { Format.number($0.watts, decimals: 0) } ?? "–")
                .font(Theme.mono(15, .black)).monospacedDigit().foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.6)
            Text(verbatim: allTime[d].map { tr("\(Format.number($0.watts / max(weightKg, 1), decimals: 1)) W/kg", comment: "Fitness: power for weight, %@ is the number. Short.") } ?? " ")
                .font(Theme.mono(8, .bold)).foregroundStyle(Theme.dim).lineLimit(1).minimumScaleFactor(0.6)
            Text(recent[d].map { Format.number($0.watts, decimals: 0) } ?? "–")
                .font(Theme.mono(11, .heavy)).monospacedDigit().foregroundStyle(Theme.dim).lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.faint))
        .accessibilityElement(children: .combine)
    }

    private func swatch(_ color: Color, _ text: String, small: Bool = false) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 1.5).fill(color).frame(width: 12, height: 3)
            Text(text).font(Theme.mono(small ? 9 : 12, .heavy)).monospacedDigit().foregroundStyle(small ? Theme.dim : .white).lineLimit(1)
        }
    }
}

// MARK: - The threshold

/// Your threshold now, a rise to confirm, and its history: how it's moved, and where each change came from.
struct ThresholdCard: View {
    let history: FTPHistory
    let ftp: Double
    let weightKg: Double

    var body: some View {
        let changes = history.changes
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: tr("Your threshold", comment: "Fitness page: section title for FTP and its history. Under 24 characters."))
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(Format.number(ftp, decimals: 0)).font(Theme.mono(40, .black)).monospacedDigit().foregroundStyle(.white)
                Text("W FTP", comment: "Fitness page: the unit after the threshold's big number. Under 8 characters.").font(Theme.mono(13, .heavy)).foregroundStyle(Theme.yellow)
                Text(verbatim: tr("\(Format.number(ftp / max(weightKg, 1), decimals: 2)) W/kg", comment: "Fitness: power for weight, %@ is the number. Short.")).font(Theme.mono(13, .heavy)).foregroundStyle(Theme.dim)
                Spacer(minLength: 0)
            }
            if let last = history.lastSet {
                Text(tr("\(last.source.title) on \(Format.date(last.date, .dateTime.day().month().year()))",
                        comment: "Fitness page: where the threshold last came from and when (\"Ramp test on 3 Nov 2026\"). The first %@ is the source, the second the date."))
                    .font(Theme.body(12, .medium)).foregroundStyle(Theme.dim)
            }
            FTPSuggestionCard()
            if changes.count >= 2 {
                let line = changes.map { (date: $0.date, watts: $0.watts) } + [(date: Date(), watts: changes.last?.watts ?? ftp)]
                Chart {
                    ForEach(Array(line.enumerated()), id: \.offset) { _, p in
                        LineMark(x: .value("Date", p.date), y: .value("Watts", p.watts))
                            .interpolationMethod(.stepEnd)
                            .foregroundStyle(Theme.yellow).lineStyle(StrokeStyle(lineWidth: 2))
                    }
                    ForEach(changes) { c in
                        PointMark(x: .value("Date", c.date), y: .value("Watts", c.watts)).foregroundStyle(Theme.yellow).symbolSize(30)
                    }
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .chartYAxis {
                    AxisMarks(position: .leading) { value in
                        AxisGridLine().foregroundStyle(Color.white.opacity(0.08))
                        AxisValueLabel { if let w = value.as(Double.self) { Text(Format.number(w, decimals: 0)).font(Theme.mono(9, .bold)).foregroundStyle(Theme.dim) } }
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 4)) { value in
                        AxisValueLabel { if let d = value.as(Date.self) { Text(Format.date(d, .dateTime.day().month())).font(Theme.mono(9, .bold)).foregroundStyle(Theme.dim) } }
                    }
                }
                .frame(height: 120)
                .accessibilityIdentifier("ftpHistoryChart")
            }
            ForEach(Array(changes.reversed().prefix(6))) { c in
                HStack(spacing: 10) {
                    Text(Format.date(c.date, .dateTime.day().month().year(.twoDigits))).font(Theme.mono(11, .bold)).foregroundStyle(Theme.dim)
                        .frame(width: 84, alignment: .leading)
                    Text(verbatim: "\(Format.number(c.watts, decimals: 0)) W").font(Theme.mono(13, .heavy)).monospacedDigit().foregroundStyle(.white)
                    Spacer(minLength: 4)
                    Text(c.source.title).font(Theme.body(11, .semibold)).foregroundStyle(c.source == .ridden ? Theme.dim : Theme.yellow).lineLimit(1)
                }
            }
            if changes.isEmpty {
                Text("Your threshold's changes show here: ramp tests, rises Bikar spots in your riding, and changes you make yourself.",
                     comment: "Fitness page: the threshold history before there is any.")
                    .font(Theme.body(12, .medium)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
            }
        }
        .neonCard(Theme.yellow, padding: 14)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("thresholdCard")
    }
}

// MARK: - Zones

/// Your power and heart-rate zones, in watts and beats, with the time you spent in each over the last four weeks.
struct ZonesCard: View {
    let ftp: Double
    let maxHR: Double
    let recent: ZoneTotals

    private static let heartColors: [Color] = [Zone.z1.color, Zone.z2.color, Zone.z3.color, Zone.z5.color, Zone.z6.color]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: tr("Zones", comment: "Fitness page: section title for power and heart-rate zones. Under 24 characters."),
                          trailing: tr("LAST 4 WEEKS", comment: "Fitness page, zones: the time column covers the last four weeks. Under 14 characters."))
            Text("Power", comment: "Fitness page, zones: the power zones' heading.").font(Theme.mono(11, .heavy)).foregroundStyle(.white)
            ZoneBar(seconds: recent.power, colors: Zone.allCases.map(\.color))
            ForEach(PowerZone.allCases) { z in
                let w = z.watts(ftp: ftp)
                zoneRow(number: z.rawValue, title: z.title, color: Zone(rawValue: z.rawValue)?.color ?? .white,
                        range: w.high.map { "\(Format.integer(w.low))–\(Format.integer($0)) W" } ?? "\(Format.integer(w.low))+ W",
                        seconds: recent.power[z.rawValue - 1])
            }
            Divider().overlay(Theme.faint)
            Text("Heart rate", comment: "Fitness page, zones: the heart-rate zones' heading.").font(Theme.mono(11, .heavy)).foregroundStyle(.white)
            ZoneBar(seconds: recent.heart, colors: Self.heartColors)
            ForEach(HeartZone.allCases) { z in
                let b = z.bpm(maxHR: maxHR)
                zoneRow(number: z.rawValue, title: z.title, color: Self.heartColors[z.rawValue - 1],
                        range: "\(Format.integer(b.lowerBound))–\(Format.integer(b.upperBound)) bpm", seconds: recent.heart[z.rawValue - 1])
            }
            Text("Power zones are shares of your threshold; heart-rate zones, of your maximum heart rate (\(Format.integer(Int(maxHR))) bpm, in Settings).",
                 comment: "Fitness page, under the zones. %@ is the rider's maximum heart rate.")
                .font(Theme.body(11)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
        }
        .neonCard(Theme.magenta, padding: 14)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("zonesCard")
    }

    private func zoneRow(number: Int, title: String, color: Color, range: String, seconds: Double) -> some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 4, height: 18)
            Text(verbatim: "Z\(number)").font(Theme.mono(11, .black)).foregroundStyle(.white).frame(width: 24, alignment: .leading)
            Text(title).font(Theme.body(12, .semibold)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7)
            Spacer(minLength: 4)
            Text(range).font(Theme.mono(11, .bold)).monospacedDigit().foregroundStyle(Theme.dim).lineLimit(1)
            Text(seconds > 0 ? Format.clock(seconds) : "–").font(Theme.mono(11, .heavy)).monospacedDigit().foregroundStyle(.white)
                .frame(width: 62, alignment: .trailing)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Time in each zone as one bar, a segment a zone (zones with no time left out), with a gap between segments.
struct ZoneBar: View {
    let seconds: [Double]
    let colors: [Color]

    var body: some View {
        let total = seconds.reduce(0, +)
        GeometryReader { geo in
            HStack(spacing: 2) {
                if total > 0 {
                    ForEach(seconds.indices, id: \.self) { i in
                        if seconds[i] > 0 {
                            Rectangle().fill(i < colors.count ? colors[i] : .white)
                                .frame(width: max((geo.size.width - 2 * CGFloat(seconds.filter { $0 > 0 }.count - 1)) * seconds[i] / total, 2))
                        }
                    }
                } else {
                    Rectangle().fill(Theme.faint)
                }
            }
            .clipShape(Capsule())
        }
        .frame(height: 12)
        .accessibilityHidden(true)
    }
}

// MARK: - On the home screen

/// Fitness and form today, and the week's stress so far, in a line on the home screen's progress card. Opens the
/// Fitness page. Not shown before the first ride.
struct FitnessStrip: View {
    @Environment(AppModel.self) private var app
    let action: () -> Void

    var body: some View {
        let model = app.fitness.model
        if !model.days.isEmpty {
            let today = model.today
            let week = WeekSummary.week(of: model.now, model: model)
            Button(action: action) {
                HStack(spacing: 8) {
                    Image(systemName: "chart.line.uptrend.xyaxis").foregroundStyle(Theme.cyan).frame(width: 20)
                    figure(tr("Fitness", comment: "Fitness page: chronic training load (CTL), a big number. Under 10 characters."), Format.number(today.fitness, decimals: 0))
                    figure(tr("Form", comment: "Fitness page: training stress balance (TSB = fitness less fatigue), a big number. Under 10 characters."),
                           FitnessFormat.signed(today.form, decimals: 0))
                    Text(FormState.of(today.form).title).font(Theme.body(12, .semibold)).foregroundStyle(Theme.yellow).lineLimit(1).minimumScaleFactor(0.7)
                    Spacer(minLength: 0)
                    Text(tr("\(Format.number(week.tss, decimals: 0)) TSS this week", comment: "Home: the training stress ridden since Monday. %@ is the number."))
                        .font(Theme.mono(10, .heavy)).foregroundStyle(Theme.dim).lineLimit(1).minimumScaleFactor(0.7)
                    Image(systemName: "chevron.forward").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.dim)
                }
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 10).fill(Theme.faint))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("fitnessStrip")
        }
    }

    private func figure(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(title.inCapitals).font(Theme.mono(9, .heavy)).labelTracking(1).foregroundStyle(Theme.dim).lineLimit(1).minimumScaleFactor(0.7)
            Text(value).font(Theme.mono(14, .black)).monospacedDigit().foregroundStyle(.white).lineLimit(1)
        }
    }
}
