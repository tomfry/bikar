import Charts
import SwiftUI
import BikarCore
import BikarApp

/// The ride as one chart: the target as blocks, your power as a line, and your heart rate as a second line on a
/// scale of its own (the right-hand axis). Drag across it to read the time, watts and heart rate at any point.
struct RideTraceChart: View {
    let samples: [RideSample]
    let ftp: Double
    let maxHR: Double
    @State private var selected: Double?

    private struct Point: Identifiable {
        let id: Int
        let minute: Double
        let power: Double
        let target: Double
        let heart: Double?
    }

    /// About 400 points across the ride, each the average of the seconds around it.
    private var points: [Point] {
        let step = max(samples.count / 400, 1)
        return stride(from: 0, to: samples.count, by: step).map { i in
            let window = samples[max(0, i - 4)...min(samples.count - 1, i + 4)]
            let p = Double(window.reduce(0) { $0 + $1.p }) / Double(window.count)
            let beats = window.compactMap(\.hr).filter { $0 > 0 }
            let hr = beats.isEmpty ? nil : Double(beats.reduce(0, +)) / Double(beats.count)
            return Point(id: i, minute: samples[i].t / 60, power: p, target: Double(samples[i].tw), heart: hr)
        }
    }

    var body: some View {
        let pts = points
        let hasHeart = pts.contains { $0.heart != nil }
        // The power axis, and the heart rate mapped onto it: `low` bpm at the bottom, `high` at the top.
        let top = max((pts.map { max($0.power, $0.target) }.max() ?? ftp) * 1.08, ftp * 1.15)
        let high = max(maxHR, pts.compactMap(\.heart).max() ?? 0)
        let low = min(maxHR * 0.5, (pts.compactMap(\.heart).min() ?? maxHR * 0.5) - 5)
        func onPowerAxis(_ bpm: Double) -> Double { (bpm - low) / max(high - low, 1) * top }
        let picked = selected.flatMap { m in pts.min { abs($0.minute - m) < abs($1.minute - m) } }
        return VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: hasHeart ? tr("Power and heart rate", comment: "Ride results: the heading over the chart of your power and heart rate. Short.")
                                          : tr("Power vs target", comment: "Ride results: the heading over the chart of your power against the target. Short."))
            HStack(spacing: 14) {
                if let p = picked {
                    Text(Format.clock(p.minute * 60)).font(Theme.mono(13, .heavy)).monospacedDigit().foregroundStyle(.white)
                    Text("\(Int(p.power.rounded())) W").font(Theme.mono(13, .heavy)).monospacedDigit().foregroundStyle(Theme.cyan)
                    Text("target \(Int(p.target))").font(Theme.mono(11, .bold)).monospacedDigit().foregroundStyle(Theme.violet)
                    if let h = p.heart { Text("\(Int(h.rounded())) bpm").font(Theme.mono(13, .heavy)).monospacedDigit().foregroundStyle(Theme.magenta) }
                } else {
                    legend(tr("Power", comment: "Ride results chart: the key for your power line. Short."), Theme.cyan)
                    legend(tr("Target", comment: "Ride results chart: the key for the target blocks. Short."), Theme.violet)
                    if hasHeart { legend(tr("Heart rate", comment: "Ride results chart: the key for your heart-rate line. Short."), Theme.magenta) }
                    Spacer(minLength: 0)
                    Text("DRAG TO READ").font(Theme.mono(9, .bold)).foregroundStyle(Theme.dim)
                }
            }
            .frame(height: 18)
            Chart {
                ForEach(pts) { p in
                    AreaMark(x: .value("Min", p.minute), y: .value("Target", p.target))
                        .foregroundStyle(LinearGradient(colors: [Theme.violet.opacity(0.45), Theme.violet.opacity(0.05)], startPoint: .top, endPoint: .bottom))
                        .interpolationMethod(.stepEnd)
                }
                ForEach(pts) { p in
                    if let h = p.heart {
                        LineMark(x: .value("Min", p.minute), y: .value("W", onPowerAxis(h)), series: .value("Line", "Heart rate"))
                            .foregroundStyle(Theme.magenta)
                            .lineStyle(StrokeStyle(lineWidth: 1.4))
                    }
                }
                ForEach(pts) { p in
                    LineMark(x: .value("Min", p.minute), y: .value("W", p.power), series: .value("Line", "Power"))
                        .foregroundStyle(Theme.cyan)
                        .lineStyle(StrokeStyle(lineWidth: 1.6))
                }
                RuleMark(y: .value("FTP", ftp))
                    .foregroundStyle(.white.opacity(0.45))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .annotation(position: .top, alignment: .leading) { Text("FTP").font(Theme.mono(9, .bold)).foregroundStyle(Theme.dim) }
                if let p = picked {
                    RuleMark(x: .value("Min", p.minute)).foregroundStyle(.white.opacity(0.8)).lineStyle(StrokeStyle(lineWidth: 1))
                }
            }
            .chartYScale(domain: 0...top)
            // Nothing is drawn outside the plot (a first sample's step could run up past the top of it).
            .chartPlotStyle { $0.clipped() }
            .chartXSelection(value: $selected)
            .chartYAxis {
                AxisMarks(position: .leading) { value in
                    AxisGridLine().foregroundStyle(Color.white.opacity(0.08))
                    AxisValueLabel { if let w = value.as(Double.self) { Text(Format.integer(Int(w))).font(Theme.mono(9, .bold)).foregroundStyle(Theme.cyan) } }
                }
                if hasHeart {
                    // The heart rate's own scale, in beats, down the right-hand side.
                    let beats = stride(from: (low / 10).rounded(.up) * 10, through: high, by: 20).map { $0 }
                    AxisMarks(position: .trailing, values: beats.map(onPowerAxis)) { value in
                        AxisValueLabel {
                            if let y = value.as(Double.self) {
                                Text(Format.integer(Int((y / top * (high - low) + low).rounded()))).font(Theme.mono(9, .bold)).foregroundStyle(Theme.magenta)
                            }
                        }
                    }
                }
            }
            .chartXAxis {
                AxisMarks { value in
                    AxisGridLine().foregroundStyle(Color.white.opacity(0.08))
                    AxisValueLabel { if let m = value.as(Double.self) { Text(Format.integer(Int(m)) + "′").font(Theme.mono(9, .bold)).foregroundStyle(Theme.dim) } }
                }
            }
            .frame(height: 230)
            .keepsLeftToRight()
            .accessibilityIdentifier("rideTraceChart")
            if hasHeart {
                Text("Watts on the left, beats per minute on the right.").font(Theme.body(11)).foregroundStyle(Theme.dim)
            }
        }
        .neonCard(Theme.cyan, padding: 14)
    }

    private func legend(_ title: String, _ color: Color) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 1.5).fill(color).frame(width: 14, height: 3)
            Text(title.inCapitals).font(Theme.mono(9, .heavy)).foregroundStyle(color)
        }
    }
}

/// What the heart-rate trace says: time in each zone as one bar, and (on a steady ride) how far your heart rate
/// drifted up against the same power.
struct HeartSummaryCard: View {
    let samples: [RideSample]
    let record: RideRecord
    let maxHR: Double

    private static var names: [String] {
        (1...5).map { tr("Z\($0)", comment: "Ride screen: the power zone's number, Z for zone (Z3). Two or three characters.") }
    }
    private static let colors: [Color] = [Zone.z1.color, Zone.z2.color, Zone.z3.color, Zone.z5.color, Zone.z6.color]

    var body: some View {
        let zones = HeartTrace.zoneSeconds(samples.map(\.hr), maxHR: maxHR)
        let total = zones.reduce(0, +)
        if total >= 60 {
            let drift = HeartTrace.isSteady(avgPower: record.avgPower, normalizedPower: record.normalizedPower)
                ? HeartTrace.drift(power: samples.map(\.p), heart: samples.map(\.hr)) : nil
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(title: tr("Heart rate", comment: "Ride results: the heading over your heart-rate zones. Short."),
                              trailing: tr("MAX \(Int(maxHR)) BPM", comment: "Ride results: your maximum heart rate, in beats a minute. Short."))
                GeometryReader { geo in
                    HStack(spacing: 2) {
                        ForEach(0..<5, id: \.self) { z in
                            if zones[z] > 0 {
                                Rectangle().fill(Self.colors[z])
                                    .frame(width: max(geo.size.width * zones[z] / total - 2, 2))
                            }
                        }
                    }
                    .clipShape(Capsule())
                }
                .frame(height: 14)
                HStack(spacing: 0) {
                    ForEach(0..<5, id: \.self) { z in
                        VStack(spacing: 1) {
                            Text(Format.clock(zones[z])).font(Theme.mono(13, .heavy)).monospacedDigit().foregroundStyle(zones[z] > 0 ? .white : Theme.dim)
                            Text(verbatim: "\(Self.names[z]) · \(Self.range(z))").font(Theme.mono(8, .bold)).foregroundStyle(Self.colors[z])
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                if let drift {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text((drift >= 0 ? "+" : "") + Format.number(drift, decimals: 1) + "%").font(Theme.mono(22, .black)).monospacedDigit()
                            .foregroundStyle(drift < 5 ? Theme.lime : Theme.orange)
                        Text("DRIFT", comment: "Ride results: how much your heart rate rose against the same power over the ride. Short.").font(Theme.mono(10, .heavy)).labelTracking(1.5).foregroundStyle(Theme.dim)
                    }
                    .accessibilityIdentifier("heartDrift")
                    Text(drift < 5 ? "Your heart rate held steady against your power from the first half to the second: an aerobic effort."
                         : "Your heart rate climbed against the same power in the second half. Riding a little easier, or eating and drinking more, should bring this under 5%.")
                        .font(Theme.body(11)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                }
            }
            .neonCard(Theme.magenta, padding: 14)
        }
    }

    /// "60–70%".
    private static func range(_ z: Int) -> String {
        let floors = HeartTrace.zoneFloors
        if z == 0 { return "<" + Format.integer(Int(floors[1] * 100)) + "%" }
        if z == 4 { return Format.integer(Int(floors[4] * 100)) + "%+" }
        return Format.integer(Int(floors[z] * 100)) + "–" + Format.integer(Int(floors[z + 1] * 100)) + "%"
    }
}
