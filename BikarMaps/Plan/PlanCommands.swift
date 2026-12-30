import SwiftUI
import BikarCore

/// The Plan menu: adding things, zooming, the panels and the profile's fixes, for the map open in Plan.
@MainActor struct PlanCommands: Commands {
    let studio: Studio

    var body: some Commands {
        CommandMenu("Plan") {
            PlanMenu(studio: studio)
        }
    }
}

private struct PlanMenu: View {
    let studio: Studio
    @AppStorage("plan-inspector") private var showInspector = true
    @AppStorage("plan-profile") private var showProfile = true

    var body: some View {
        let state = studio.mode == .plan ? studio.project.flatMap(PlanState.existing) : nil
        let edit = state?.editable ?? false
        Group {
            Menu("Add") {
                Button("Model…") { state?.pickModelAt = state?.lookingAt }
                    .keyboardShortcut("m", modifiers: [.command, .shift])
                Divider()
                Button("Region") { arm(state, .region) }
                Button("Hill") { arm(state, .hill) }
                Button("Lake") { arm(state, .lake) }
                Button("Village") { arm(state, .village) }
                Button("Zone") { arm(state, .zone) }
                Divider()
                Button("Route") { arm(state, .route) }
            }
            .disabled(!edit)
            Button("Delete Selection") { if let s = state?.selection { state?.delete(s) } }
                .disabled(!edit || state?.selection == nil)
            Button("Show in Street View") {
                guard let state else { return }
                if let s = state.selection { state.showInStreetView(s) } else { state.showInStreetView(route: state.active, lap: 0) }
            }
            .disabled(state == nil)
            Divider()
            Button("Show the Whole Map") { state?.fitSerial += 1 }
                .keyboardShortcut("0", modifiers: .command)
                .disabled(state == nil)
            Button("Zoom In") { state?.zoom(1.6) }
                .keyboardShortcut("=", modifiers: .command)
                .disabled(state == nil)
            Button("Zoom Out") { state?.zoom(1 / 1.6) }
                .keyboardShortcut("-", modifiers: .command)
                .disabled(state == nil)
            Divider()
            Toggle("Show the Profile", isOn: $showProfile)
                .keyboardShortcut("p", modifiers: [.command, .option])
            Toggle("Show the Inspector", isOn: $showInspector)
                .keyboardShortcut("i", modifiers: [.command, .option])
            Divider()
            Button("Fit Legs to the Drawn Length") { state.map { $0.setLegs(LegsMath.fit($0.legs, to: $0.legsTarget), action: "Fit Legs") } }
                .disabled(!edit)
            Button("Balance Climbing") {
                guard let s = state else { return }
                // A fork's other road matches the main road's climb instead.
                if let main = s.profileFork.flatMap({ s.mainRise(fork: $0) }) {
                    s.setLegs(LegsMath.match(s.legs, rise: main), action: "Match the Main Road")
                } else {
                    s.setLegs(LegsMath.balance(s.legs), action: "Balance Climbing")
                }
            }
                .disabled(!edit)
            Button("Keep Under 20%") {
                guard let s = state else { return }
                s.setLegs(LegsMath.keepUnder(s.legs, rise: s.profileFork.flatMap { s.mainRise(fork: $0) }), action: "Keep Under 20%")
            }
                .disabled(!edit)
        }
    }

    private func arm(_ state: PlanState?, _ t: PlanAdd) {
        state?.tool = t
        state?.note = t.prompt + " Esc to stop."
    }
}

extension PlanState {
    /// Plan's state for a map if Plan has it open (the menu acts on it), without making one.
    static func existing(_ project: MapProject) -> PlanState? { cachedState(project) }

    /// Zooms the map in (or out, below 1) about its middle.
    func zoom(_ factor: Double) {
        zoomRequest = (factor, (zoomRequest?.serial ?? 0) + 1)
    }

    /// The middle of what the map shows, for "Model…" from the menu.
    var lookingAt: SIMD2<Double>? { savedCamera?.centre }
}
