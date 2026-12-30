import SwiftUI
import UIKit
import BikarCore
import BikarApp
import BikarUI

/// A test ride under way: Bikar's own ride screen, with a panel beside it for the frame rate, the speed-up and the
/// simulated rider's power.
struct LiveTestRide: View {
    let project: MapProject
    @Bindable var ride: TestRide
    let app: AppModel
    let engine: RideEngine

    var body: some View {
        HStack(spacing: 0) {
            RideView(engine: engine)
                .environment(app)
                .environment(\.colorScheme, .dark)
                .id(engine.id)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            RideInspector(ride: ride, app: app, engine: engine)
                .frame(width: 290)
        }
    }
}

/// The panel beside a test ride.
struct RideInspector: View {
    @Bindable var ride: TestRide
    let app: AppModel
    let engine: RideEngine

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 2) {
                    Text(ride.ridingName).font(.headline)
                    Text("Test ride · \(ride.routeName)").foregroundStyle(.secondary)
                }
            } footer: {
                Text("The map as it was when the ride started. Edits come in on the next ride.")
            }
            frameSection
            Section("Speed") {
                Picker("Speed", selection: $ride.options.speed) {
                    ForEach(TestRideOptions.speeds, id: \.self) { s in Text("\(Int(s))×").tag(s) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                HStack {
                    Button("Skip 500 m") { ride.skipAhead(500) }
                    Button("Skip 2 km") { ride.skipAhead(2000) }
                }
                .help("Ride on to further round the lap at once, the bots with you")
            }
            powerSection
            rideSection
            Section {
                Button(role: .destructive) { ride.end() } label: {
                    Label("End Test Ride", systemImage: "stop.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .controlSize(.large)
                .help("End the ride without saving it (⌘.)")
            }
        }
        .formStyle(.grouped)
    }

    private var frameSection: some View {
        Section("3D view") {
            if let m = ride.meter {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(m.fps)").font(.system(size: 34, weight: .semibold, design: .rounded)).monospacedDigit()
                        .foregroundStyle(m.fps >= 55 ? Color.green : m.fps >= 30 ? Color.orange : Color.red)
                    Text("fps").foregroundStyle(.secondary)
                    Spacer()
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(String(format: "%.1f ms a frame", m.meanMs)).monospacedDigit()
                        Text(String(format: "%.0f ms longest", m.worstMs)).monospacedDigit().foregroundStyle(m.worstMs > 50 ? .orange : .secondary)
                    }
                    .font(.callout)
                }
                .help("Frames drawn in the last second, the average time between them, and the longest gap")
            } else {
                Label("Building the world…", systemImage: "hourglass").foregroundStyle(.secondary)
            }
            if !ride.frames.isEmpty {
                LabeledContent("So far", value: "\(Int(ride.frames.averageFPS.rounded())) fps on average, \(ride.frames.lowestFPS) at worst")
                    .font(.callout)
            }
            Toggle("SceneKit statistics", isOn: $ride.showsStatistics)
                .help("SceneKit's own counters over the 3D view: frame time, draw calls, triangles")
        }
    }

    @ViewBuilder private var powerSection: some View {
        Section("Power") {
            switch ride.options.power {
            case .simulated where ride.options.style == .steady:
                HStack {
                    Text("Steady")
                    Spacer()
                    Button { ride.nudgeWatts(false) } label: { Image(systemName: "minus").accessibilityLabel("10 W less") }
                        .help("10 W less (↓)")
                    Text("\(Int(ride.options.watts)) W").monospacedDigit().frame(minWidth: 56)
                    Button { ride.nudgeWatts(true) } label: { Image(systemName: "plus").accessibilityLabel("10 W more") }
                        .help("10 W more (↑)")
                }
                Text("↑ and ↓ change it by 10 W.").font(.callout).foregroundStyle(.secondary)
            case .simulated:
                LabeledContent("Autopilot", value: "\(Int(ride.options.threshold)) W threshold")
                harderEasier
            case .trainer:
                LabeledContent("Trainer", value: app.hub.sourceName)
                harderEasier
            }
            Picker("Rider", selection: $ride.options.style) {
                ForEach(TestRideOptions.Style.allCases) { s in Text(s.title).tag(s) }
            }
            .disabled(ride.options.power != .simulated)
        }
    }

    private var harderEasier: some View {
        HStack {
            Button { ride.harder(false) } label: { Label("Easier", systemImage: "minus") }
            Spacer()
            Button { ride.harder(true) } label: { Label("Harder", systemImage: "plus") }
        }
        .help("Bikar's own Harder and Easier (↑ and ↓)")
    }

    private var rideSection: some View {
        Section("Riding") {
            LabeledContent("Power", value: "\(Int(engine.power3s.rounded())) W")
            LabeledContent("Speed", value: String(format: "%.1f km/h", engine.speed * 3.6))
            LabeledContent("Distance", value: String(format: "%.2f km", engine.ridden / 1000))
            if let lap = engine.lap {
                LabeledContent("Lap", value: engine.lapCount.map { "\(min(lap, $0)) of \($0)" } ?? "\(lap)")
            }
            LabeledContent("Time", value: clock(engine.elapsed))
            if engine.isRace { LabeledContent("Place", value: "\(engine.position) of \(engine.fieldSize)") }
            LabeledContent("Gradient", value: String(format: "%+.1f%%", engine.grade))
        }
        .monospacedDigit()
    }

    private func clock(_ s: Double) -> String {
        let t = Int(s)
        return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, t / 60 % 60, t % 60) : String(format: "%d:%02d", t / 60, t % 60)
    }
}
