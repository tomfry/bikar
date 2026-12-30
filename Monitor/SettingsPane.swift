import SwiftUI
import BikarCore

/// How this Mac's server runs: its relay, its ledger, when it starts, and which network it's on.
struct SettingsPane: View {
    @Environment(MonitorModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Form {
            Section {
                Toggle("Relay for riders who can't link directly", isOn: $model.relayEnabled)
                Picker("Carry up to", selection: $model.relayMbps) {
                    ForEach(MonitorModel.relayChoices, id: \.self) { m in
                        Text("\(m < 1 ? String(format: "%.1f", m) : String(Int(m))) Mbit/s · \(Int(m * 125_000) / 8_000) riders").tag(m)
                    }
                }
                .disabled(!model.relayEnabled)
                Toggle("Ask the router to open the port", isOn: $model.opensPort)
                    .disabled(!model.relayEnabled)
                LabeledContent("Now", value: model.relayStatus)
                if model.relayEnabled, model.opensPort, model.portState != .off { LabeledContent("Router", value: model.portState.text) }
            } header: { Text("Relay") } footer: {
                Text("Riders whose networks stop them linking directly meet and talk through this Mac. Each carried rider gets the same small share (about 64 kbit/s each way), so the limit sets how many it carries at once.")
            }
            Section {
                Toggle("Keep the ledger", isOn: $model.ledgerEnabled)
                    .disabled(!model.relayEnabled)
            } header: { Text("Ledger") } footer: {
                Text("Riders' rides, results, best laps and map ratings, kept for good and copied between servers. It runs on the relay.")
            }
            Section {
                Toggle("Open at login", isOn: Binding(get: { model.opensAtLogin }, set: { model.setOpensAtLogin($0) }))
                if let error = model.loginError { Text(error).foregroundStyle(.orange) }
                Toggle("Start in the menu bar, with no window", isOn: $model.startInMenuBar)
                Toggle("Bring the bots back when Bikar Server opens", isOn: $model.botsComeBack)
                Toggle("Keep this Mac awake while it relays", isOn: $model.keepsMacAwake)
            } header: { Text("This Mac") } footer: {
                Text(model.keepsMacAwake ? "The Mac stays awake for as long as the relay or your bots run." : "The relay and your bots stop when this Mac sleeps.")
            }
            Section {
                Picker("Network", selection: Binding(get: { model.network }, set: { model.choose(network: $0) })) {
                    Text("Main network").tag(BikarNetwork.main)
                    Text("Test network").tag(BikarNetwork.test)
                }
                Picker("Watch up to", selection: $model.watchLimit) {
                    ForEach(MonitorModel.watchChoices, id: \.self) { Text("\($0) riders").tag($0) }
                }
            } header: { Text("Network") } footer: {
                Text("Real riders are on the main network. On a big one the window watches part of it, so its own traffic stays in hand; the relay links to anyone either way.")
            }
        }
        .formStyle(.grouped)
        .frame(maxWidth: 720)
        .frame(maxWidth: .infinity)
        .onAppear { model.readLoginItem() }
    }
}
