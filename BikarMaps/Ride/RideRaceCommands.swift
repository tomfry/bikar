import SwiftUI
import BikarCore

/// The Ride menu: test rides, their speed, and the way to a private race and to signing.
@MainActor struct RideRaceCommands: Commands {
    let studio: Studio

    var body: some Commands {
        CommandMenu("Ride") {
            let ride = TestRide.shared
            Button("Start Test Ride") {
                guard let project = studio.project else { return }
                studio.mode = .ride
                RideTab.show(.ride)
                ride.start(project, routeID: studio.routeID)
            }
            .keyboardShortcut("r", modifiers: [.command])
            .disabled(studio.project?.report?.ok != true || ride.isRiding || ride.isPreparing)
            Button("End Test Ride") { ride.end() }
                .keyboardShortcut(".", modifiers: [.command])
                .disabled(!ride.isRiding)
            Divider()
            ForEach(Array(TestRideOptions.speeds.enumerated()), id: \.offset) { i, s in
                Toggle("Speed \(Int(s))×", isOn: Binding(get: { ride.options.speed == s }, set: { if $0 { ride.options.speed = s } }))
                    .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: [.command, .option])
            }
            Button("Skip Ahead 500 m") { ride.skipAhead(500) }
                .keyboardShortcut("]", modifiers: [.command])
                .disabled(!ride.isRiding)
            Divider()
            Button("Make a Private Race…") {
                studio.mode = .ride
                RideTab.show(.race)
            }
            .disabled(studio.project == nil || ride.isRiding)
            Button("Sign and Share…") {
                studio.mode = .ride
                RideTab.show(.share)
            }
            .disabled(studio.project == nil || ride.isRiding)
        }
    }
}
