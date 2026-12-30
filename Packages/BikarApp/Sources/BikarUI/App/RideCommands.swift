import SwiftUI
import BikarApp

/// The Ride menu, in the Mac's menu bar (and an iPad's, with a keyboard). The ride screens take the same
/// controls from the keyboard: space pauses, ↑ and ↓ are harder and easier.
public struct RideCommands: Commands {
    /// Nil for the moment the app is starting (`Startup`), when there's no ride to control.
    let app: AppModel?

    public init(app: AppModel?) {
        self.app = app
    }

    public var body: some Commands {
        CommandMenu("Ride") {
            Button("Pause or Resume") {
                if let ride = app?.ride {
                    ride.togglePause()
                } else if let s = app?.mpRide {
                    withAnimation(.snappy) { MultiplayerRideView.toggleSpace(s) }
                }
            }
            Button("Harder") {
                if let ride = app?.ride { ride.harder() } else { app?.mpRide?.harder() }
            }
            Button("Easier") {
                if let ride = app?.ride { ride.easier() } else { app?.mpRide?.easier() }
            }
        }
    }
}
