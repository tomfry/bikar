import SwiftUI
import BikarCore

@main
struct BikarMonitorApp: App {
    @NSApplicationDelegateAdaptor(ServerDelegate.self) private var delegate
    @State private var model = MonitorModel()

    var body: some Scene {
        // One window. Closing it doesn't quit: the server carries on in the menu bar, relaying.
        Window("Bikar Server", id: ServerWindow.id) {
            MonitorView()
                .environment(model)
                .frame(minWidth: 1100, minHeight: 700)
                .preferredColorScheme(.dark)
                .onAppear {
                    NSApp.setActivationPolicy(.regular)
                    model.windowOpened()
                }
                .onDisappear {
                    model.windowClosed()
                    // No window: no Dock icon either, just the menu bar.
                    NSApp.setActivationPolicy(.accessory)
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1360, height: 860)
        .commands { ServerCommands(model: model) }
        .defaultLaunchBehavior(MonitorModel.startsHidden ? .suppressed : .presented)

        MenuBarExtra {
            ServerMenu().environment(model)
        } label: {
            // Bikar's sun and road: solid when riders anywhere can reach the relay, faint until then, struck through
            // when it's off or can't get out.
            Image(nsImage: MenuBarIcon.image(model.relayLook))
                .accessibilityLabel("Bikar Server")
        }
    }
}

final class ServerDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        if MonitorModel.startsHidden { NSApp.setActivationPolicy(.accessory) }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

/// The menu-bar menu: what the server is doing, and the way back to its window and its settings.
struct ServerMenu: View {
    @Environment(MonitorModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        @Bindable var model = model
        Text(model.relayStatus)
        if let notice = model.identityNotice { Text(notice) }
        if model.relayEnabled {
            let h = model.relaySnap.health
            Text(model.relaySeats)
            Text("\(model.relaySnap.connected) linked · \(model.relayRiders) rider\(model.relayRiders == 1 ? "" : "s") · \(Format.bytes(Int64(model.relaySnap.relayedBytes))) relayed")
            Text(model.otherNodesText)
            Text(h.facts)
            if model.opensPort, model.portState != .off { Text(model.portState.text) }
            let s = model.stats
            Text("Today: \(s.ridersToday) rider\(s.ridersToday == 1 ? "" : "s") linked · \(Format.span(s.today.riderSeconds)) of riding carried · \(Format.bytes(s.today.bytes)) relayed")
        }
        if model.botsRunning { Text("\(model.myBots.count) bots riding") }
        Text(model.network == BikarNetwork.main ? "Main network" : "Test network")
        Divider()
        Button("Open Bikar Server") { show(nil) }
        .keyboardShortcut("o")
        if model.botsRunning { Button("Stop the bots") { model.stopBots() } }
        Divider()
        Toggle("Relay for riders who can't link directly", isOn: $model.relayEnabled)
        if model.relayEnabled, !model.keepsMacAwake { Text("The relay stops when this Mac sleeps") }
        Button("Settings…") { show(.settings) }
            .keyboardShortcut(",")
        Divider()
        Button("Quit Bikar Server") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }

    /// The window, on a pane if one's given.
    private func show(_ pane: Pane?) {
        if let pane { model.pane = pane }
        NSApp.setActivationPolicy(.regular)
        openWindow(id: ServerWindow.id)
        NSApp.activate(ignoringOtherApps: true)
    }
}

/// The menu bar's commands: Settings, and a pane a line in View (⌘1 to ⌘9, and ⌘0).
struct ServerCommands: Commands {
    @Bindable var model: MonitorModel
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") { show(.settings) }.keyboardShortcut(",")
        }
        CommandGroup(before: .sidebar) {
            ForEach(Array(Pane.listed.enumerated()), id: \.element) { i, pane in
                Button(pane.title) { show(pane) }
                    .keyboardShortcut(KeyEquivalent(Character("\((i + 1) % 10)")))
            }
            Divider()
            Toggle("Pause", isOn: $model.paused).keyboardShortcut("p", modifiers: [.command, .option])
            Divider()
        }
    }

    private func show(_ pane: Pane) {
        model.pane = pane
        openWindow(id: ServerWindow.id)
    }
}
