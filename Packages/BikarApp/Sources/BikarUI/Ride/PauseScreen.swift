import SwiftUI
import BikarCore
import BikarApp

/// Over the ride while it's paused: the ride so far, Resume, and End ride set well apart from it. Alone or with others.
struct PauseScreen: View {
    /// What pausing means here (riding with others, the race goes on).
    var note: String?
    let time: Double
    let distance: Double
    let averagePower: Int?
    let units: Units
    let resume: () -> Void
    let end: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.82).ignoresSafeArea()
            VStack(spacing: 16) {
                Text("PAUSED").font(Theme.display(44)).foregroundStyle(Theme.sunset).shadow(color: Theme.magenta, radius: 12)
                    .lineLimit(1).minimumScaleFactor(0.5)
                HStack(spacing: 28) {
                    HUDMetric(value: Format.clock(time), label: tr("TIME", comment: "Ride screen: the label under the time ridden. Very short."), size: 26)
                    HUDMetric(value: Format.distance(distance, units), label: Format.distanceUnit(units).inCapitals, size: 26, color: Theme.yellow)
                    if let averagePower {
                        HUDMetric(value: Format.integer(averagePower), label: tr("AVG POWER", comment: "Ride results: your average power. Short."), size: 26, color: Theme.cyan)
                    }
                }
                if let note {
                    Text(note).font(Theme.body(15)).foregroundStyle(Theme.glassLabel).multilineTextAlignment(.center).padding(.horizontal, 24)
                }
                Button(action: resume) {
                    Label("RESUME", systemImage: "play.fill").font(Theme.mono(20, .heavy)).lineLimit(1).minimumScaleFactor(0.6)
                        .frame(width: 260).padding(.vertical, 18)
                        .background(Capsule().fill(Theme.cyan)).foregroundStyle(.black)
                }
                // Space is the pause button's, which resumes too (one key, one button: two buttons on it would fight).
                .accessibilityIdentifier("resumeRide")
                Button(action: end) {
                    Label("END RIDE", systemImage: "flag.checkered").font(Theme.mono(16, .heavy)).lineLimit(1).minimumScaleFactor(0.6)
                        .frame(width: 220).padding(.vertical, 14)
                        .background(Capsule().fill(Theme.bg))
                        .overlay(Capsule().strokeBorder(Theme.magenta, lineWidth: 2))
                        .foregroundStyle(Theme.magenta)
                }
                .padding(.top, 8)
                .accessibilityIdentifier("endRide")
            }
            .buttonStyle(PressScale())
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .coversRide()
    }

    /// The average of a ride's power, nil before there's any.
    static func average(_ samples: [RideSample]) -> Int? {
        samples.isEmpty ? nil : Int((samples.reduce(0.0) { $0 + Double($1.p) } / Double(samples.count)).rounded())
    }
}

/// How a ride's ended, asked first: save it, ride on, or throw it away, which is asked about once more, so no one tap
/// from a sweaty hand loses a ride. A ride that's never kept (the demo bike's, one under a minute) has nothing to lose.
struct EndRideDialog: ViewModifier {
    @Binding var isPresented: Bool
    let demo: Bool
    let worthSaving: Bool
    /// Ends the ride, saving it or not.
    let close: (Bool) -> Void
    @State private var discarding = false

    func body(content: Content) -> some View {
        content
            .bikarDialog(tr("End this ride?"), isPresented: $isPresented,
                         message: demo ? tr("Rides on the demo bike are never saved.")
                            : worthSaving ? tr("Saving keeps it in your history and lets you upload it.") : tr("Rides under a minute aren't saved.")) {
                if demo || !worthSaving {
                    BikarDialogButton(tr("End ride", comment: "End-of-ride dialog: the button that ends the ride. Short."), role: .primary) { close(true) }
                    BikarDialogButton(tr("Keep riding", comment: "End-of-ride dialog: the button that goes back to the ride. Short."), role: .cancel) {}
                } else {
                    BikarDialogButton(tr("End and save", comment: "End-of-ride dialog: the button that ends the ride and saves it. Short."), role: .primary) { close(true) }
                    BikarDialogButton(tr("Keep riding"), role: .cancel) {}
                    BikarDialogButton(tr("Discard ride", comment: "A dialog's button that throws the ride away without saving it. Short."), role: .destructive) { discarding = true }
                }
            }
            .bikarDialog(tr("Discard this ride?"), isPresented: $discarding, message: tr("Its XP and records won't be saved.")) {
                BikarDialogButton(tr("Keep riding"), role: .cancel) {}
                BikarDialogButton(tr("Discard ride"), role: .destructive) { close(false) }
            }
    }
}
