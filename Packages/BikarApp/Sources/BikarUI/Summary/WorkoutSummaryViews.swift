import SwiftUI
import BikarCore
import BikarApp

/// A workout's efforts, one row each: what was asked, what you rode, your cadence and heart rate, and its stars.
struct WorkoutIntervalsCard: View {
    let intervals: [IntervalScore]
    /// Beats your heart rate fell in the minute after each effort, by effort number.
    var recovery: [Int: Double] = [:]

    var body: some View {
        let total = intervals.reduce(0) { $0 + $1.stars }
        let seconds = intervals.reduce(0.0) { $0 + ($1.seconds ?? 0) }
        let held = intervals.filter { $0.free != true }
        let onTarget = held.reduce(0.0) { $0 + $1.onTarget * ($1.seconds ?? 1) } / max(held.reduce(0.0) { $0 + ($1.seconds ?? 1) }, 1)
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: tr("Your efforts", comment: "Workout results: the heading over each effort you rode. Short."),
                          trailing: "\(Format.integer(total))/\(Format.integer(intervals.count * 3)) ★")
            if !held.isEmpty {
                Text("\(Int((onTarget * 100).rounded()))% of \(Format.clock(seconds)) of work on target")
                    .font(Theme.mono(12, .heavy)).foregroundStyle(Theme.lime)
            }
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 6) {
                GridRow {
                    head(tr("EFFORT", comment: "Workout results, a column: which effort. Very short."))
                    head(tr("TARGET", comment: "Workout results, a column: the power asked for, in watts. Very short."))
                    head(tr("RODE", comment: "Workout results, a column: the power you rode, in watts. Very short."))
                    head(tr("RPM", comment: "Unit: pedal turns a minute (cadence). Very short."))
                    head(tr("BPM", comment: "Unit: heartbeats a minute. Very short."))
                    if !recovery.isEmpty { head(tr("1 MIN ON", comment: "Workout results, a column: how far your heart rate fell in the minute after the effort. Very short.")) }
                    head("")
                }
                ForEach(intervals) { i in
                    GridRow {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(verbatim: "\(Format.integer(i.rep)) · \(i.label?.uppercased() ?? tr("Effort", comment: "Workout results: an effort with no name of its own. Short.").inCapitals)").font(Theme.mono(11, .heavy)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7)
                            Text(i.free == true ? tr("\(Format.clock(i.seconds ?? 0)) · free", comment: "Workout results: how long the effort was, and that it was free (no power target).")
                                 : Format.clock(i.seconds ?? 0)).font(Theme.mono(9, .bold)).foregroundStyle(Theme.dim)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        cell(i.target.map { Format.integer(Int($0.rounded())) } ?? "–", Theme.dim)
                        VStack(alignment: .leading, spacing: 0) {
                            cell(i.avgPower.map { Format.integer(Int($0.rounded())) } ?? "–", rodeColor(i))
                            if i.free == true, let peak = i.peakPower {
                                Text("peak \(Int(peak.rounded()))").font(Theme.mono(9, .bold)).foregroundStyle(Theme.yellow)
                            }
                        }
                        VStack(alignment: .leading, spacing: 0) {
                            cell(i.avgCadence.map { Format.integer(Int($0.rounded())) } ?? "–", cadenceColor(i))
                            if let want = i.cadenceTarget { Text("of \(want)").font(Theme.mono(9, .bold)).foregroundStyle(Theme.dim) }
                        }
                        cell(i.avgHR.map { Format.integer(Int($0.rounded())) } ?? "–", Theme.magenta)
                        if !recovery.isEmpty {
                            // A heart rate that drops fast after an effort is a sign you've recovered from it.
                            cell(recovery[i.rep].map { $0 >= 0 ? "−" + Format.integer(Int($0.rounded())) : "+" + Format.integer(Int((-$0).rounded())) } ?? "–",
                                 (recovery[i.rep] ?? 0) >= 20 ? Theme.lime : .white)
                        }
                        Stars(count: i.stars, size: 10)
                    }
                    .padding(.vertical, 2)
                }
            }
            Text(tr("Stars are for the share of each effort within 5% of its target (45%, 72% and 90%). A free sprint is scored on its average power against the power to aim for.")
                 + (recovery.isEmpty ? "" : " " + tr("\"1 min on\" is how many beats your heart rate fell in the minute after the effort.", comment: "Workout results: explains the 1 MIN ON column; use the same words as that column.")))
                .font(Theme.body(11)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
        }
        .neonCard(Theme.cyan, padding: 14)
    }

    private func head(_ t: String) -> some View { Text(t).font(Theme.mono(9, .bold)).labelTracking(1).foregroundStyle(Theme.dim).lineLimit(1).minimumScaleFactor(0.6) }
    private func cell(_ t: String, _ color: Color) -> some View { Text(t).font(Theme.mono(13, .heavy)).monospacedDigit().foregroundStyle(color) }

    private func rodeColor(_ i: IntervalScore) -> Color {
        guard let avg = i.avgPower, let target = i.target, target > 0 else { return .white }
        let ratio = avg / target
        return abs(ratio - 1) <= 0.05 ? Theme.lime : (ratio < 1 ? Theme.cyan : Theme.magenta)
    }

    private func cadenceColor(_ i: IntervalScore) -> Color {
        guard let on = i.cadenceOn else { return .white }
        return on >= 0.7 ? Theme.lime : Theme.orange
    }
}

/// A ramp test's result, with the button that makes it your threshold.
struct RampResultCard: View {
    @Environment(AppModel.self) private var app
    let record: RideRecord
    let estimate: Double

    var body: some View {
        let current = app.profile.ftp
        let saved = app.history.has(record.id)
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: tr("Ramp test result", comment: "Workout results: the heading over the ramp test's threshold. Short."))
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(Format.integer(Int(estimate))).font(Theme.mono(52, .black)).monospacedDigit().foregroundStyle(.white)
                    .shadow(color: Theme.yellow.opacity(0.6), radius: 12)
                Text("W THRESHOLD").font(Theme.mono(14, .heavy)).foregroundStyle(Theme.yellow)
            }
            if let best = record.powerBests?[60] {
                Text("\(Int(Workout.rampFactor * 100))% of your best minute, \(Int(best.rounded())) W. You rode the test at \(Int(record.ftp)) W.")
                    .font(Theme.body(12, .medium)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
            }
            if !saved {
                Text("Ridden on the demo bike, so it can't set your threshold.").font(Theme.body(12, .semibold)).foregroundStyle(Theme.orange)
            } else if abs(current - estimate) < 0.5 {
                Label("This is your threshold now", systemImage: "checkmark.seal.fill").font(Theme.mono(13, .heavy)).foregroundStyle(Theme.lime)
            } else {
                Button { withAnimation(.snappy) { app.setFTP(estimate, source: .test) } } label: {
                    Text("MAKE \(Int(estimate)) W MY THRESHOLD").font(Theme.mono(15, .black))
                        .frame(maxWidth: .infinity).padding(.vertical, 14)
                        .foregroundStyle(.black)
                        .background(Capsule().fill(Theme.sunset))
                }
                .buttonStyle(PressScale())
                .accessibilityIdentifier("useRampResult")
                Text("It's \(Int(current)) W now. Every target, rival and workout follows your threshold.")
                    .font(Theme.body(11, .medium)).foregroundStyle(Theme.dim)
            }
        }
        .neonCard(Theme.yellow, padding: 14)
    }
}
