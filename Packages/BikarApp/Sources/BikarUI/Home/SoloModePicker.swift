import SwiftUI
import BikarCore
import BikarApp

/// Just ride, Race or Workout: what you'll do on the route you've picked. The route sets the road (its hills,
/// its length); this sets how you ride it.
struct SoloModePicker: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let mode = app.solo.mode
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: tr("What kind of ride", comment: "Home screen: the heading over Just ride, Race and Workout."))
            HStack(spacing: 10) {
                ForEach(SoloMode.allCases) { m in
                    Button { withAnimation(.snappy) { app.solo.mode = m } } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            Image(systemName: m.symbol).font(.system(size: 22, weight: .bold))
                                .foregroundStyle(mode == m ? Theme.yellow : Theme.cyan)
                            Text(m.title.inCapitals).font(Theme.mono(14, .black)).foregroundStyle(.white)
                                .lineLimit(1).minimumScaleFactor(0.5)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .neonCard(mode == m ? Theme.yellow : Theme.violet.opacity(0.5), padding: 12)
                        .scaleEffect(mode == m ? 1 : 0.97)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("mode_\(m.rawValue)")
                    .accessibilityAddTraits(mode == m ? .isSelected : [])
                }
            }
            Text(mode.blurb).font(Theme.body(12, .medium)).foregroundStyle(Theme.dim)
            switch mode {
            case .justRide: RideLengthPicker()
            case .race: RaceOptions()
            case .workout: WorkoutHomeSection().id("workouts")
            }
        }
    }
}

/// Just ride: how long. The ride ends on the clock; you can end it sooner from the pause screen.
struct RideLengthPicker: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: tr("How long", comment: "Home screen, Just ride: the heading over the ride lengths."),
                          trailing: tr("\(app.solo.rideMinutes) MIN", comment: "Home screen, Just ride: the length chosen, in minutes. Very short, in capitals."))
            // Every length on one row in every language: the chips share the width (a longer word for hours, as in
            // Ukrainian or Urdu, shrinks rather than push the last chip off the end).
            HStack(spacing: 6) {
                ForEach(SoloPlan.rideLengths, id: \.self) { m in
                    Chip(title: m >= 60 && m % 60 == 0 ? tr("\(m / 60) H", comment: "Home screen, Just ride: a ride length in hours on a small chip (1 H, 2 H). Very short.") : Format.integer(m), selected: app.solo.rideMinutes == m, color: Theme.yellow, fill: true) {
                        app.solo.rideMinutes = m
                    }
                }
            }
        }
    }
}

/// Race: how many laps, how it's won, and power-ups. Rivals and their strength are in the peloton below.
struct RaceOptions: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let lap = MapLap.of(app.design).length
        let units = app.settings.units
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: tr("Race length", comment: "Home screen, Race: the heading over the lap counts."), trailing: Format.distance(lap * Double(app.solo.raceLaps), units) + " " + Format.distanceUnit(units).inCapitals)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Self.lapChoices(lap), id: \.self) { n in
                        Chip(title: SoloPlan.laps(n), selected: app.solo.raceLaps == n, color: Theme.yellow) {
                            app.solo.raceLaps = n
                        }
                    }
                }
            }
            SectionHeader(title: tr("Race format", comment: "Home screen, Race: the heading over how the race is won."))
            // The three side by side, and what the chosen one means under them.
            HStack(spacing: Space.tight) {
                ForEach(RaceFormat.allCases) { f in
                    let on = app.solo.raceFormat == f
                    Button { withAnimation(.snappy) { app.solo.raceFormat = f } } label: {
                        VStack(spacing: 5) {
                            Image(systemName: f.symbol).font(.system(size: 17, weight: .bold)).foregroundStyle(on ? .black : Theme.magenta)
                                .frame(height: 20)
                            Text(f.title.inCapitals).font(Theme.mono(11, .heavy)).foregroundStyle(on ? .black : .white)
                                .lineLimit(1).minimumScaleFactor(0.6)
                        }
                        .padding(.horizontal, 6).padding(.vertical, 10)
                        .frame(maxWidth: .infinity)
                        .background(RoundedRectangle(cornerRadius: 12).fill(on ? AnyShapeStyle(Theme.magenta) : AnyShapeStyle(Theme.faint)))
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.magenta.opacity(on ? 0 : 0.3)))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("format_\(f.rawValue)")
                    .accessibilityHint(f.blurb)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            Text(app.solo.raceFormat.blurb).font(Theme.body(12, .medium)).foregroundStyle(Theme.dim)
                .fixedSize(horizontal: false, vertical: true)
            Toggle(isOn: Binding(get: { app.solo.powerUps }, set: { app.solo.powerUps = $0 })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("POWER-UPS").font(Theme.mono(13, .heavy)).foregroundStyle(.white)
                    Text("Gates on the road hand out boosts: aero, feather, slipstream, nitro.").font(Theme.body(11, .medium)).foregroundStyle(Theme.dim)
                }
            }
            .tint(Theme.cyan)
            if app.solo.raceFormat == .elimination && app.setup.opponentIDs.count < 2 {
                Text("Elimination needs at least two rivals: pick them in the peloton below.")
                    .font(Theme.body(12, .semibold)).foregroundStyle(Theme.orange)
            }
        }
    }

    /// Lap counts that make races of about 3 km up to about 120 km.
    static func lapChoices(_ lap: Double) -> [Int] {
        let all = [1, 2, 3, 4, 5, 6, 8, 10, 12, 15, 20]
        let fits = all.filter { Double($0) * lap <= 120_000 && (Double($0) * lap >= 3000 || $0 == 1) }
        return fits.isEmpty ? [1] : fits
    }
}
