import Charts
import SwiftUI
import BikarCore
import BikarApp

/// A ride as training, on its results: its stress, time in each power zone, how closely its efforts were ridden, the
/// best efforts it set, and where it left your fitness, fatigue and form (and your week so far).
struct RideTrainingCard: View {
    @Environment(AppModel.self) private var app
    let record: RideRecord
    /// The ride's samples, once the results have read them.
    let samples: [RideSample]
    @State private var analysis: RideAnalysis?

    var body: some View {
        let saved = app.history.has(record.id)
        let stress = Self.stress(record, analysis: analysis, store: app.fitness)
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: tr("Training", comment: "Ride results: section title for the ride's training stress, zones and form. Under 24 characters."))
            stressRow(stress)
            if stress.source == .heart {
                Text("No power on this ride, so its stress is worked out from your heart rate.",
                     comment: "Ride results: the ride's training stress came from heart rate.")
                    .font(Theme.body(11, .medium)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
            }
            if let a = analysis, a.hasPower { zones(a) }
            if let accuracy = IntervalAccuracy.of(record.intervals ?? []) { EffortAccuracyView(accuracy: accuracy) }
            if let a = analysis {
                let bests = app.fitness.newBests(record, bests: a.bests)
                if !bests.isEmpty { newBests(bests) }
            }
            if saved { form }
        }
        .neonCard(Theme.lime, padding: 14)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("rideTraining")
        .task(id: samples.count) {
            if let kept = app.fitness.analysis(for: record.id) {
                analysis = kept
            } else if !samples.isEmpty {
                analysis = FitnessStore.analysis(samples, ftp: record.ftp, maxHR: app.profile.maxHR)
            }
        }
    }

    /// The ride's stress: from its record, or (a ride without power that isn't kept, or isn't analysed yet) its analysis.
    static func stress(_ record: RideRecord, analysis: RideAnalysis?, store: FitnessStore) -> RideStress {
        let kept = store.stress(record)
        if kept.source == .none, let a = analysis, a.stress.source != .none { return a.stress }
        return kept
    }

    private func stressRow(_ s: RideStress) -> some View {
        HStack(spacing: 6) {
            tile("TSS", Format.number(s.tss, decimals: 0))
            tile(tr("Intensity", comment: "Ride results: the intensity factor (normalised power over threshold). Under 10 characters."),
                 Format.number(s.intensity, decimals: 2))
            if s.source == .power {
                tile(tr("Norm. power", comment: "Ride results: normalised power, in watts. Under 11 characters."), "\(Format.number(s.normalizedPower, decimals: 0)) W")
                tile(tr("Work", comment: "Ride results: the work done, in kilojoules. Under 10 characters."), "\(Format.number(s.kilojoules, decimals: 0)) kJ")
            }
        }
    }

    private func tile(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title.inCapitals).font(Theme.mono(8, .bold)).labelTracking(1).foregroundStyle(Theme.dim).lineLimit(1).minimumScaleFactor(0.7)
            Text(value).font(Theme.mono(16, .black)).monospacedDigit().foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.faint))
        .accessibilityElement(children: .combine)
    }

    // MARK: Zones

    private func zones(_ a: RideAnalysis) -> some View {
        let total = max(a.powerZones.reduce(0, +), 1)
        return VStack(alignment: .leading, spacing: 6) {
            Text(tr("Time in power zones (at \(Format.number(a.ftp, decimals: 0)) W)", comment: "Ride results: heading of the time in each power zone. %@ is the threshold the ride was ridden at."))
                .font(Theme.mono(10, .heavy)).foregroundStyle(.white)
            ZoneBar(seconds: a.powerZones, colors: Zone.allCases.map(\.color))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6, alignment: .leading), count: 4), alignment: .leading, spacing: 4) {
                ForEach(PowerZone.allCases) { z in
                    let s = a.powerZones[z.rawValue - 1]
                    if s > 0 {
                        HStack(spacing: 4) {
                            RoundedRectangle(cornerRadius: 1.5).fill(Zone(rawValue: z.rawValue)?.color ?? .white).frame(width: 3, height: 14)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(verbatim: "Z\(z.rawValue) · \(Format.integer(Int((s / total * 100).rounded())))%")
                                    .font(Theme.mono(9, .heavy)).foregroundStyle(Theme.dim).lineLimit(1).minimumScaleFactor(0.7)
                                Text(Format.clock(s)).font(Theme.mono(11, .heavy)).monospacedDigit().foregroundStyle(.white)
                            }
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("\(z.title) \(Format.clock(s))")
                    }
                }
            }
        }
    }

    // MARK: Bests

    private func newBests(_ bests: [FitnessStore.NewBest]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("New best efforts", comment: "Ride results: heading of the best efforts this ride set.").font(Theme.mono(10, .heavy)).foregroundStyle(.white)
            ForEach(bests) { b in
                HStack(spacing: 8) {
                    Image(systemName: b.allTime ? "trophy.fill" : "arrow.up.right").font(.system(size: 11, weight: .bold))
                        .foregroundStyle(b.allTime ? Theme.yellow : Theme.lime).frame(width: 16)
                    Text(PowerCurve.label(b.duration)).font(Theme.mono(12, .heavy)).foregroundStyle(.white).frame(width: 52, alignment: .leading)
                    Text(verbatim: "\(Format.number(b.watts, decimals: 0)) W").font(Theme.mono(13, .black)).monospacedDigit().foregroundStyle(.white)
                    Spacer(minLength: 4)
                    Text(Self.bestNote(b)).font(Theme.body(11, .medium)).foregroundStyle(Theme.dim).lineLimit(1).minimumScaleFactor(0.7)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("newBests")
    }

    private static func bestNote(_ b: FitnessStore.NewBest) -> String {
        let was = b.previous.map { Format.number($0, decimals: 0) }
        switch (b.allTime, was) {
        case (true, let w?): return tr("Best ever, was \(w) W", comment: "Ride results, a new best effort: the best ever at this length. %@ is the old best in watts.")
        case (true, nil): return tr("First at this length", comment: "Ride results, a new best effort: the first ride long enough for it.")
        case (false, let w?): return tr("Best in 90 days, was \(w) W", comment: "Ride results, a new best effort: the best in the last 90 days. %@ is the old best in watts.")
        case (false, nil): return tr("Best in 90 days", comment: "Ride results, a new best effort: the best in the last 90 days.")
        }
    }

    // MARK: Form

    private var form: some View {
        let model = app.fitness.model
        let before = model.morning(record.date), after = model.day(record.date)
        let week = WeekSummary.week(of: record.date, model: model, through: record.date)
        let state = FormState.of(after.form)
        return VStack(alignment: .leading, spacing: 6) {
            Text("Fitness and form after the day's riding", comment: "Ride results: heading of where the ride left fitness, fatigue and form.")
                .font(Theme.mono(10, .heavy)).foregroundStyle(.white)
            HStack(spacing: 6) {
                change(tr("Fitness", comment: "Fitness page: chronic training load (CTL), a big number. Under 10 characters."), before.fitness, after.fitness, Theme.cyan)
                change(tr("Fatigue", comment: "Fitness page: acute training load (ATL), a big number. Under 10 characters."), before.fatigue, after.fatigue, Theme.magenta)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 1.5).fill(Theme.yellow).frame(width: 10, height: 3)
                        Text(tr("Form", comment: "Fitness page: training stress balance (TSB = fitness less fatigue), a big number. Under 10 characters.").inCapitals)
                            .font(Theme.mono(8, .bold)).labelTracking(1).foregroundStyle(Theme.dim).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    Text(FitnessFormat.signed(after.form, decimals: 0)).font(Theme.mono(16, .black)).monospacedDigit().foregroundStyle(.white)
                    Text(state.title).font(Theme.mono(9, .bold)).foregroundStyle(Theme.yellow).lineLimit(1).minimumScaleFactor(0.7)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8).padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 10).fill(Theme.faint))
            }
            Text(tr("Week so far: rides \(Format.integer(week.rides)) · \(FitnessFormat.duration(minutes: week.minutes)) · \(Format.number(week.tss, decimals: 0)) TSS · fitness \(FitnessFormat.signed(week.fitnessChange, decimals: 1))",
                    comment: "Ride results: the ride's week so far (Monday to the ride). The %@s are the number of rides, the time ridden, the training stress and the change in fitness (\"+2.1\")."))
                .font(Theme.body(11, .medium)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("rideForm")
    }

    private func change(_ title: String, _ from: Double, _ to: Double, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                RoundedRectangle(cornerRadius: 1.5).fill(color).frame(width: 10, height: 3)
                Text(title.inCapitals).font(Theme.mono(8, .bold)).labelTracking(1).foregroundStyle(Theme.dim).lineLimit(1).minimumScaleFactor(0.7)
            }
            Text(Format.number(to, decimals: 0)).font(Theme.mono(16, .black)).monospacedDigit().foregroundStyle(.white)
            Text(FitnessFormat.signed(to - from, decimals: 1)).font(Theme.mono(9, .bold)).foregroundStyle(Theme.dim)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.faint))
        .accessibilityElement(children: .combine)
    }
}

/// How closely a workout's efforts were ridden: on average, and each effort's power against its target as a bar
/// above (over) or below (under) the line.
struct EffortAccuracyView: View {
    let accuracy: IntervalAccuracy

    private struct Bar: Identifiable {
        let id: Int
        let percent: Double
    }

    var body: some View {
        let bars = accuracy.efforts.compactMap { e in e.deviation.map { Bar(id: e.rep, percent: $0 * 100) } }
        let top = max(10, (bars.map { abs($0.percent) }.max() ?? 0).rounded(.up) + 2)
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("How closely you rode your efforts", comment: "Ride results: heading of how close each effort's power was to its target.")
                    .font(Theme.mono(10, .heavy)).foregroundStyle(.white)
                Spacer(minLength: 4)
                Text(accuracy.verdict.title.inCapitals).font(Theme.mono(10, .black)).foregroundStyle(.black)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Capsule().fill(accuracy.verdict == .off ? Theme.orange : Theme.lime))
                    .lineLimit(1).fixedSize()
            }
            Text(tr("\(Format.number(accuracy.meanDeviation * 100, decimals: 1))% off target on average, and \(Format.integer(Int((accuracy.onTarget * 100).rounded())))% of the time within 5%.",
                    comment: "Ride results: how close the efforts were. The first %@ is the average percentage off target, the second the share of time within 5%."))
                .font(Theme.body(11, .medium)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
            Chart(bars) { b in
                BarMark(x: .value("Effort", String(b.id)), y: .value("Off", b.percent), width: .ratio(0.6))
                    .foregroundStyle(abs(b.percent) <= 3 ? Theme.lime : (b.percent < 0 ? Theme.cyan : Theme.magenta))
                    .cornerRadius(2)
                RuleMark(y: .value("Target", 0)).foregroundStyle(Color.white.opacity(0.5)).lineStyle(StrokeStyle(lineWidth: 1))
            }
            .chartYScale(domain: -top...top)
            .chartYAxis {
                AxisMarks(position: .leading, values: [-top, 0, top].map { ($0 / 5).rounded() * 5 }) { value in
                    AxisGridLine().foregroundStyle(Color.white.opacity(0.08))
                    AxisValueLabel { if let v = value.as(Double.self) { Text(verbatim: "\(FitnessFormat.signed(v, decimals: 0))%").font(Theme.mono(9, .bold)).foregroundStyle(Theme.dim) } }
                }
            }
            .chartXAxis {
                AxisMarks { value in
                    AxisValueLabel { if let n = value.as(String.self) { Text(n).font(Theme.mono(9, .bold)).foregroundStyle(Theme.dim) } }
                }
            }
            .frame(height: 110)
            .accessibilityIdentifier("effortAccuracy")
            Text("Each effort's average power against its target: above the line is over, below is under; green is within 3%.",
                 comment: "Ride results: how to read the efforts' accuracy chart.")
                .font(Theme.body(10)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// The twenty-minute test's result (`FTPTest`), with the button that makes it your threshold: up or down, as a test
/// can say either.
struct TwentyMinuteTestCard: View {
    @Environment(AppModel.self) private var app
    let record: RideRecord
    let estimate: Double

    var body: some View {
        let current = app.profile.ftp
        let effort = FTPTest.effort(workoutID: record.workoutID, intervals: record.intervals)
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: tr("20-minute test result", comment: "Ride results: section title after the twenty-minute FTP test. Under 24 characters."))
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(Format.number(estimate, decimals: 0)).font(Theme.mono(52, .black)).monospacedDigit().foregroundStyle(.white)
                    .shadow(color: Theme.yellow.opacity(0.6), radius: 12)
                Text("W THRESHOLD", comment: "Ride results: the unit after a test's result. Under 14 characters.").font(Theme.mono(14, .heavy)).foregroundStyle(Theme.yellow)
            }
            if let effort {
                Text(tr("95% of your twenty minutes' average, \(Format.number(effort, decimals: 0)) W. You rode the test at \(Format.number(record.ftp, decimals: 0)) W.",
                        comment: "Ride results, twenty-minute test: where the result comes from. The first %@ is the effort's average watts, the second the threshold it was ridden at."))
                    .font(Theme.body(12, .medium)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
            }
            if !app.history.has(record.id) {
                Text("Ridden on the demo bike, so it can't set your threshold.", comment: "Ride results: a test ridden on the demo bike.")
                    .font(Theme.body(12, .semibold)).foregroundStyle(Theme.orange)
            } else if abs(current - estimate) < 0.5 {
                Label { Text("This is your threshold now", comment: "Ride results: the test's result is already the rider's threshold.") } icon: { Image(systemName: "checkmark.seal.fill") }
                    .font(Theme.mono(13, .heavy)).foregroundStyle(Theme.lime)
            } else {
                Button { withAnimation(.snappy) { app.setFTP(estimate, source: .test) } } label: {
                    Text("MAKE \(Format.number(estimate, decimals: 0)) W MY THRESHOLD", comment: "Ride results: makes the test's result the rider's threshold. %@ is watts.")
                        .font(Theme.mono(15, .black))
                        .frame(maxWidth: .infinity).padding(.vertical, 14)
                        .foregroundStyle(.black)
                        .background(Capsule().fill(Theme.sunset))
                }
                .buttonStyle(PressScale())
                .accessibilityIdentifier("useTwentyMinuteResult")
                Text(tr("It's \(Format.number(current, decimals: 0)) W now. Every target, rival and workout follows your threshold.",
                        comment: "Ride results, under a test's button. %@ is the threshold now, in watts."))
                    .font(Theme.body(11, .medium)).foregroundStyle(Theme.dim)
            }
        }
        .neonCard(Theme.yellow, padding: 14)
    }
}
