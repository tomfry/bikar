import SwiftUI
import BikarCore

struct NetworkPane: View {
    @Environment(MonitorModel.self) private var model

    var body: some View {
        let s = model.snap
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 6) {
                    row("Network", s.network)
                    row("This window", "UDP \(s.localPort)" + (s.publicEndpoint.map { " · seen from outside as \($0)" } ?? ""))
                    row("Connection", s.health.headline + " · " + s.health.facts)
                    row("Relay", model.relayStatus + (model.relayEnabled ? " · \(model.relaySeats) · \(model.relaySnap.connected) linked · \(Format.bytes(Int64(model.relaySnap.relayedBytes))) relayed" : ""))
                    row("Servers", model.otherNodesText)
                    row("Router", model.portState.text)
                    row("Mainline DHT", s.dht.bootstrapped ? "\(s.dht.nodes) nodes · \(s.dht.lookupsDone) lookups · \(s.dht.peersFound) peers found · \(s.dht.responses) responses" : "joining…")
                    row("Peers", "\(s.connected) linked · \(s.peers.count) known · \(s.probes) addresses being tried")
                    row("Links", "\(s.peers.filter { $0.connected && $0.onLAN }.count) on this network · \(s.peers.filter { $0.connected && $0.viaRelay }.count) relayed · \(s.peers.filter { $0.connected && !$0.onLAN && !$0.viaRelay }.count) direct over the internet")
                    row("Traffic", String(format: "%.1f KB/s in · %.1f KB/s out · %d/%d packets/s", Double(s.bytesInPerSec) / 1024, Double(s.bytesOutPerSec) / 1024, s.packetsInPerSec, s.packetsOutPerSec))
                    row("Clock", String(format: "%+.0f ms against the network's median", s.clockOffset * 1000))
                    row("Moderation", (model.hideListVersion.map { "Hide list v\($0) seen" } ?? "No hide list seen") + " · \(model.reports.count) reports in the last day")
                }
                Text("Peers").font(.headline).padding(.top, 8)
                Table(s.peers) {
                    TableColumn("ID") { Text(Identity.shortID($0.key)).monospaced() }.width(50)
                    TableColumn("Name") { Text($0.card.map { "\(FlagChoice.emoji($0.flag)) \(NameRules.tidy($0.name))" } ?? "?") }
                    TableColumn("Role") { Text($0.card?.role.rawValue ?? "?") }.width(60)
                    TableColumn("Address") { Text($0.endpoint?.description ?? "—").monospaced() }.width(min: 130, ideal: 150)
                    TableColumn("Link") { Text($0.connected ? ($0.viaRelay ? "relay" : ($0.onLAN ? "Wi-Fi" : "direct")) : "—") }.width(60)
                    TableColumn("Found via") { Text($0.source) }.width(80)
                    TableColumn("RTT") { Text($0.rtt.map { "\(Int($0 * 1000)) ms" } ?? "—") }.width(60)
                    TableColumn("Clock") { Text($0.clockOffset.map { String(format: "%+.0f ms", $0 * 1000) } ?? "—") }.width(70)
                    TableColumn("Heard") { Text(String(format: "%.0f s ago", $0.lastHeardAge)) }.width(70)
                }
                .frame(minHeight: 300)
            }
            .padding(20)
        }
    }

    private func row(_ k: String, _ v: String) -> some View {
        GridRow {
            Text(k).foregroundStyle(.secondary)
            Text(v).textSelection(.enabled)
        }
    }
}
