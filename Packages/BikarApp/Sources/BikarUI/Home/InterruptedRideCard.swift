import SwiftUI
import BikarCore
import BikarApp

/// A ride the app closed during (a crash, the app being closed, a flat battery), from its last
/// checkpoint: save it as if you'd pressed "End and save", or discard it.
struct InterruptedRideCard: View {
    @Environment(AppModel.self) private var app
    let checkpoint: RideCheckpoint
    /// Info and buttons side by side, for the full-width iPad layout.
    var wide = false
    /// Asks before discarding: the home screen shows the dialog, over the whole screen rather than the card.
    let onDiscard: () -> Void

    var body: some View {
        let layout = wide ? AnyLayout(HStackLayout(alignment: .center, spacing: 16))
                          : AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
        layout {
            info
            if wide { Spacer(minLength: 8) }
            buttons
        }
        .neonCard(Theme.yellow, padding: 14)
    }

    private var info: some View {
        let r = checkpoint.record
        let units = app.settings.units
        return HStack(alignment: .top, spacing: 12) {
            ZStack {
                Circle().fill(Theme.yellow.opacity(0.18)).frame(width: 44, height: 44)
                Image(systemName: "arrow.counterclockwise").font(.system(size: 19, weight: .bold)).foregroundStyle(Theme.yellow)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text("UNSAVED RIDE").font(Theme.mono(10, .bold)).labelTracking(2).foregroundStyle(Theme.yellow)
                Text(r.courseName.uppercased()).font(Theme.mono(15, .heavy)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.8)
                Text(verbatim: "\(Format.date(r.date, date: .abbreviated, time: .shortened)) · \(Format.clock(r.movingTime)) · \(Format.distance(r.distance, units)) \(Format.distanceUnit(units))")
                    .font(Theme.body(13, .medium)).foregroundStyle(.white.opacity(0.85))
                Text("The app closed before this ride was saved.")
                    .font(Theme.body(12, .medium)).foregroundStyle(Theme.dim)
            }
        }
    }

    private var buttons: some View {
        HStack(spacing: 10) {
            Button { app.saveInterrupted(checkpoint) } label: {
                Text("SAVE RIDE").font(Theme.mono(14, .black)).lineLimit(1).minimumScaleFactor(0.7)
                    .frame(maxWidth: wide ? nil : .infinity)
                    .padding(.vertical, 12).padding(.horizontal, 18)
                    .foregroundStyle(.black)
                    .background(Capsule().fill(Theme.yellow))
            }
            .accessibilityIdentifier("saveInterruptedRide")
            Button(action: onDiscard) {
                Text("DISCARD").font(Theme.mono(14, .heavy)).lineLimit(1).minimumScaleFactor(0.7)
                    .frame(maxWidth: wide ? nil : .infinity)
                    .padding(.vertical, 12).padding(.horizontal, 18)
                    .foregroundStyle(.white)
                    .background(Capsule().strokeBorder(Theme.yellow.opacity(0.5)))
            }
            .accessibilityIdentifier("discardInterruptedRide")
        }
        .buttonStyle(PressScale())
    }
}
