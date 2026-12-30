import SwiftUI
import BikarCore
import BikarTrainers
import BikarApp

/// Bike and sensors, feature by feature: where your power, resistance control, cadence, heart rate and shifting come
/// from, each with its live reading. Tap a feature to see the devices that can provide it. Works with any smart
/// trainer or smart bike that speaks Bluetooth FTMS (and older ones on their makers' own controls), trainers on the
/// network (Direct Connect), any Bluetooth heart-rate sensor or power meter, and handlebar shifters. Hints at the top
/// say what's in the way when something is (`PairingHint`).
struct DevicesView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var showLog = false
    @State private var picking: Feature?

    enum Feature: String, CaseIterable, Identifiable {
        case power, resistance, cadence, heartRate, shifters
        var id: String { rawValue }
        var title: String {
            switch self {
            case .power: tr("Power")
            case .resistance: tr("Resistance", comment: "Bike & sensors: the trainer's resistance (what makes pedalling harder).")
            case .cadence: tr("Cadence", comment: "Pedalling speed, in revolutions a minute.")
            case .heartRate: tr("Heart rate")
            case .shifters: tr("Shifters", comment: "Bike & sensors: handlebar buttons that change Bikar's gears.")
            }
        }
        var symbol: String {
            switch self {
            case .power: "bolt.fill"
            case .resistance: "dial.medium.fill"
            case .cadence: "arrow.triangle.2.circlepath"
            case .heartRate: "heart.fill"
            case .shifters: "plusminus.circle.fill"
            }
        }
        /// Power, resistance and cadence all come from the trainer; heart rate and shifting from their own devices.
        var usesTrainer: Bool { self != .heartRate && self != .shifters }
    }

    var body: some View {
        @Bindable var app = app
        let hub = app.hub, ble = hub.ble, dc = hub.dc, shifters = hub.shifters
        let trainer = hub.trainer
        @Bindable var bleBinding = ble
        let feature = picking ?? (app.hub.isConnected || app.settings.demoBike ? .heartRate : .power)
        List {
            let hints = hub.pairingHints
            if !hints.isEmpty {
                Section {
                    ForEach(hints, id: \.self) { h in
                        VStack(alignment: .leading, spacing: 10) {
                            Label { Text(hintText(h)).font(Theme.body(13, .regular)) } icon: {
                                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.orange)
                            }
                            // Not allowed: straight to the switch.
                            if h.isPermission, let settings = Self.permissions(h) {
                                Button { openURL(settings) } label: {
                                    Label(tr("Open Settings", comment: "Bike & sensors: the button that opens Bikar's page in the device's own Settings app, to allow Bluetooth or the local network. Short."),
                                          systemImage: "gearshape.fill")
                                        .font(Theme.mono(13, .heavy)).foregroundStyle(.black)
                                        .padding(.horizontal, 16).frame(minHeight: 44)
                                        .background(Capsule().fill(Theme.cyan))
                                }
                                .buttonStyle(PressScale())
                                .accessibilityIdentifier("openSettings")
                            }
                        }
                    }
                }
                .listRowBackground(Theme.panel)
            }

            Section {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    ForEach(Feature.allCases) { f in
                        FeatureTile(feature: f, reading: tileState(f), selected: f == feature) {
                            withAnimation(.snappy) { picking = f }
                        }
                    }
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
            } footer: {
                Text("Tap a feature to choose where it comes from.")
            }

            if feature.usesTrainer && !app.settings.demoBike {
                Section {
                    linkRow(name: trainer.trainerName ?? tr("No trainer paired"), link: trainer.trainerLink,
                            detail: controlText(trainer.control) + (trainer === dc ? " · " + tr("on your network", comment: "Bike & sensors: the trainer is connected over Wi-Fi or Ethernet, not Bluetooth.") : "")
                                + (trainer.makerName != nil ? " · " + tr("its own control", comment: "Bike & sensors: an older trainer driven by its maker's own commands, not the standard (FTMS).") : ""),
                            onForget: trainer.trainerName != nil ? { trainer === dc ? dc.forgetTrainer() : ble.forgetTrainer() } : nil)
                    if let r = trainer.powerRange {
                        LabeledContent("ERG range", value: tr("\(Format.integer(Int(r.lowerBound)))–\(Format.integer(Int(r.upperBound))) W", comment: "Bike & sensors: the trainer's range of ERG power: from %1$@ to %2$@ watts."))
                    }
                    ForEach(ble.devices.filter { $0.isTrainer && !(trainer === ble && $0.id == ble.trainerID) && $0.id != ble.meterID }) { d in
                        deviceRow(d, symbol: "bicycle", color: Theme.cyan) { hub.connectBluetoothTrainer(d.id) }
                    }
                    ForEach(dc.devices.filter { !(trainer === dc && $0.name == dc.trainerName) }) { d in
                        Button { hub.connectNetworkTrainer(d) } label: {
                            HStack {
                                Image(systemName: "wifi").foregroundStyle(Theme.cyan).frame(width: 26)
                                VStack(alignment: .leading) {
                                    Text(d.name).font(Theme.body(15)).foregroundStyle(.white)
                                    Text(tr("On your network · tap to connect", comment: "Bike & sensors: a trainer found on Wi-Fi or Ethernet."))
                                        .font(Theme.body(11, .regular)).foregroundStyle(Theme.dim)
                                }
                                Spacer()
                            }
                        }
                    }
                } header: {
                    scanningHeader(tr("Smart trainers"))
                } footer: {
                    Text("Any smart trainer or smart bike that supports Bluetooth FTMS works, with ERG, and many older ones too. It gives Bikar your power and cadence and lets it set the resistance. Wake it by pedalling, and close other training apps first: only one app can control the resistance at a time. A trainer with Wi-Fi or Ethernet shows up here as well, and stays connected from across the room. If your trainer has its own gear shifters, Bikar follows the target they set.")
                }
                .listRowBackground(Theme.panel)
            } else if feature.usesTrainer {
                Section {
                    Text("The demo bike provides power, resistance and cadence. Turn it off to pair a real trainer.")
                        .font(Theme.body(13, .regular)).foregroundStyle(Theme.dim)
                }
                .listRowBackground(Theme.panel)
            }

            if feature == .power && !app.settings.demoBike {
                Section {
                    linkRow(name: ble.meterName ?? tr("No power meter", comment: "Bike & sensors: no separate power meter (pedals, a crank) is paired."), link: ble.meterLink,
                            detail: hub.powerFromMeter && app.settings.prefersPowerMeter ? tr("Your ride's power", comment: "Bike & sensors: the ride uses the power meter's watts rather than the trainer's.")
                                : hub.powerFromMeter ? tr("Standing in for the trainer", comment: "Bike & sensors: the power meter's readings are used because the trainer has gone quiet.")
                                : tr("Optional, and separate from the trainer", comment: "Bike & sensors: a power meter or heart-rate sensor isn't needed."),
                            onForget: ble.meterName != nil ? { ble.forgetMeter() } : nil)
                    if ble.meterName != nil {
                        Toggle(isOn: $app.settings.prefersPowerMeter) {
                            Text(tr("Use its power, not the trainer's", comment: "Bike & sensors: a switch under a paired power meter: ride on its watts rather than the trainer's."))
                                .font(Theme.body(15, .medium)).foregroundStyle(.white)
                        }
                        .tint(Theme.cyan)
                    }
                    ForEach(ble.devices.filter { $0.hasPower && !$0.hasFTMS && $0.id != ble.trainerID && $0.id != ble.meterID }) { d in
                        deviceRow(d, symbol: "bolt.circle", color: Theme.yellow) { ble.connectMeter(d.id) }
                    }
                } header: {
                    scanningHeader(tr("Power meter", comment: "Bike & sensors: a section for a separate power meter (pedals, a crank)."))
                } footer: {
                    Text("Pedals or a crank that measure power. Bikar uses them whenever the trainer stops sending power, so a dropout doesn't stop your ride.")
                        + Text(verbatim: " ") + Text("Use their power for the whole ride if that's what you train with elsewhere, so your watts match.")
                }
                .listRowBackground(Theme.panel)
            }

            if feature == .shifters {
                Section {
                    ForEach(shifters.connected.keys.sorted(), id: \.self) { id in
                        let link = shifters.connected[id]
                        HStack {
                            Circle().fill(link == .ready ? Theme.lime : (link == .quiet ? Theme.orange : Theme.yellow)).frame(width: 10, height: 10)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(shifters.names[id] ?? tr("Shifter")).font(Theme.body(15))
                                Text(link == .ready ? tr("Shifts Bikar's gears", comment: "Bike & sensors: a connected handlebar shifter.")
                                     : link == .quiet ? tr("Connected, but sends nothing", comment: "Bike & sensors: a shifter that's connected but silent.")
                                     : tr("Connecting…")).font(Theme.body(12, .regular)).foregroundStyle(Theme.dim)
                            }
                            Spacer()
                            Button("Forget", role: .destructive) { shifters.forget(id) }.font(Theme.body(13)).buttonStyle(.borderless)
                        }
                    }
                    ForEach(shifters.devices.filter { shifters.connected[$0.id] == nil }) { d in
                        Button { shifters.connect(d) } label: {
                            HStack {
                                Image(systemName: d.onNetwork ? "wifi" : "plusminus.circle").foregroundStyle(Theme.cyan).frame(width: 26)
                                VStack(alignment: .leading) {
                                    Text(d.name).font(Theme.body(15)).foregroundStyle(.white)
                                    Text(d.onNetwork ? tr("Shifter on your network · tap to connect") : tr("Shifter · tap to connect"))
                                        .font(Theme.body(11, .regular)).foregroundStyle(Theme.dim)
                                }
                                Spacer()
                            }
                        }
                    }
                } header: {
                    ListHeading(tr("Shifters", comment: "Bike & sensors: handlebar buttons that change Bikar's gears."), busy: shifters.isScanning)
                } footer: {
                    Text("Handlebar buttons that change Bikar's gears: a press shifts one gear, harder on the right, easier on the left. Up to two at once. Any controller that speaks OpenBikeControl works, over Bluetooth or your network, and so do several makers' own.")
                }
                .listRowBackground(Theme.panel)
            }

            if feature == .heartRate {
                Section {
                    linkRow(name: ble.hrName ?? tr("No heart-rate sensor"), link: ble.hrLink,
                            detail: ble.hrReady ? (app.hub.heartRate.map { tr("\(Format.integer(Int($0))) bpm", comment: "A heart rate: %@ is beats a minute.") } ?? tr("Waiting for a reading…"))
                                // Chosen but away: Bikar keeps connecting it until it's back or forgotten.
                                : ble.hrName != nil && ble.hrLink != .idle ? tr("Connecting…") : tr("Optional, and separate from the trainer"),
                            onForget: ble.hrName != nil ? { ble.forgetHR() } : nil)
                    ForEach(ble.devices.filter { $0.hasHR && !$0.isTrainer && $0.id != ble.hrID }) { d in
                        deviceRow(d, symbol: "heart.fill", color: Theme.magenta) { ble.connectHR(d.id) }
                    }
                } header: {
                    scanningHeader(tr("Heart-rate sensors"))
                } footer: {
                    Text("Any Bluetooth heart-rate strap or armband works. Wake it (put it on, or press its button) and it appears here. It can stay paired with your watch at the same time. A separate sensor always wins over heart rate relayed by the trainer.")
                }
                .listRowBackground(Theme.panel)
            }

            // After the real thing: pairing is what the page is for.
            Section {
                Toggle(isOn: $app.settings.demoBike) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Demo bike").font(Theme.body(16))
                        Text("A pretend smart trainer. Handy for trying the app without riding; its rides are never saved and earn no XP.")
                            .font(Theme.body(12, .regular)).foregroundStyle(Theme.dim)
                    }
                }
                .tint(Theme.yellow)
                if app.settings.demoBike {
                    Toggle(isOn: $app.settings.demoFollowsTargets) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Follows the course's targets").font(Theme.body(15))
                            Text(app.settings.demoFollowsTargets ? "Rides each stretch at its ERG target, like a real trainer." : "Holds its own power all ride.")
                                .font(Theme.body(12, .regular)).foregroundStyle(Theme.dim)
                        }
                    }
                    .tint(Theme.yellow)
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(app.settings.demoFollowsTargets ? "Power when there's no target" : "Demo bike power").font(Theme.body(15))
                            Spacer()
                            Text("\(Format.integer(Int(app.settings.demoPower))) W", comment: "A power in watts: %@ is the number.").font(Theme.mono(15, .heavy)).foregroundStyle(Theme.yellow)
                        }
                        Slider(value: $app.settings.demoPower, in: 60...500, step: 5).tint(Theme.yellow)
                            .accessibilityLabel(app.settings.demoFollowsTargets ? "Power when there's no target" : "Demo bike power")
                            .accessibilityValue(Text("\(Format.integer(Int(app.settings.demoPower))) W", comment: "A power in watts: %@ is the number."))
                    }
                }
            }
            .listRowBackground(Theme.panel)

            Section {
                // Off, not allowed or missing are the hints' (at the top); here, only while it's starting.
                if ble.bluetooth == .starting {
                    Text(stateText(ble.bluetooth)).foregroundStyle(Theme.orange)
                }
                Toggle("Show all Bluetooth devices", isOn: $bleBinding.showAllDevices).font(Theme.body(14))
                if bleBinding.showAllDevices {
                    ForEach(ble.devices.filter { !$0.isTrainer && !$0.hasHR }) { d in
                        deviceRow(d, symbol: "antenna.radiowaves.left.and.right", color: Theme.dim) { ble.connectTrainer(d.id) }
                    }
                }
                DisclosureGroup("Connection log", isExpanded: $showLog) {
                    ForEach(Array(ble.log.enumerated().reversed()), id: \.offset) { _, line in
                        Text(line).font(Theme.mono(11, .regular)).foregroundStyle(Theme.dim)
                    }
                }
            }
            .listRowBackground(Theme.panel)
        }
        .scrollContentBackground(.hidden)
        .neonTitle(tr("Bike & sensors"))
        .toolbar { ToolbarItem(placement: .confirmationAction) { BarDone { dismiss() } } }
        .onAppear {
            ble.startScan()
            dc.startBrowsing()
            shifters.startScan()
        }
        .onDisappear {
            ble.stopScan()
            shifters.stopScan()
            if !dc.hasSavedTrainer { dc.stopBrowsing() }
        }
    }

    /// Where the permission a hint asks for is given: Bikar's own page of the device's Settings, or the Mac's privacy pages.
    private static func permissions(_ h: PairingHint) -> URL? {
        guard MacApp.isMac else { return URL(string: UIApplication.openSettingsURLString) }
        return URL(string: "x-apple.systempreferences:com.apple.preference.security?" + (h == .localNetworkDenied ? "Privacy_LocalNetwork" : "Privacy_Bluetooth"))
    }

    // MARK: Tiles

    private func tileState(_ f: Feature) -> FeatureTile.Reading {
        let hub = app.hub, ble = hub.ble, source = hub.trainer
        let demo = app.settings.demoBike
        let trainer = demo ? tr("Demo bike") : source.trainerName
        let trainerStatus: FeatureTile.Status = demo || source.trainerLink == .ready ? .connected
            : (source.trainerLink == .idle ? .search : .connecting)
        let live = hub.isConnected
        let watts = tr("W", comment: "Unit: watts, under a power figure. Very short.")
        let wattsTarget = tr("W target", comment: "Bike & sensors: under the trainer's ERG target power, in watts. Very short.")
        let bpmUnit = tr("bpm", comment: "Unit: heartbeats a minute, under a heart rate. Very short.")
        switch f {
        case .power:
            if hub.powerFromMeter, let meter = ble.meterName {
                return .init(value: Format.integer(Int(hub.power.rounded())), unit: watts, source: meter, status: .connected)
            }
            return .init(value: live ? Format.integer(Int(hub.power.rounded())) : nil, unit: watts, source: trainer, status: trainerStatus)
        case .resistance:
            if demo { return .init(value: hub.targetWatts.map(Format.integer) ?? "ERG", unit: hub.targetWatts == nil ? nil : wattsTarget, source: trainer, status: .connected) }
            let status: FeatureTile.Status = switch source.control {
            case .granted: .connected
            case .requesting: .connecting
            case .unsupported: .unavailable(tr("NO ERG", comment: "Bike & sensors: the trainer can't do ERG (set the resistance). A label in capitals, very short."))
            case .denied: .unavailable(tr("REFUSED", comment: "Bike & sensors: the trainer refused ERG control. A label in capitals, very short."))
            case .none: trainerStatus == .connected ? .connecting : trainerStatus
            }
            let value = source.control == .granted ? (source.lastSentTarget.map(Format.integer) ?? "ERG") : nil
            return .init(value: value, unit: source.lastSentTarget == nil ? nil : wattsTarget, source: trainer, status: status)
        case .cadence:
            return .init(value: live ? Format.integer(Int(hub.cadence.rounded())) : nil, unit: tr("rpm", comment: "Unit: pedal revolutions a minute. Very short."), source: trainer, status: trainerStatus)
        case .heartRate:
            let bpm = hub.heartRate.map { Format.integer(Int($0.rounded())) }
            if ble.hrReady { return .init(value: bpm, unit: bpmUnit, source: ble.hrName, status: .connected) }
            if ble.hrName != nil && ble.hrLink != .idle { return .init(value: nil, unit: nil, source: ble.hrName, status: .connecting) }
            if live, let bpm { return .init(value: bpm, unit: bpmUnit, source: demo ? tr("Demo bike") : (trainer.map { tr("Relayed by \($0)", comment: "Bike & sensors: heart rate passed on by the trainer: %@ is the trainer's name.") } ?? tr("Relayed by the trainer")), status: .connected) }
            return .init(value: nil, unit: nil, source: ble.hrName, status: .search)
        case .shifters:
            let on = hub.shifters.connected.values
            let ready = on.filter { $0 == .ready }.count
            let first = hub.shifters.connected.keys.sorted().first.flatMap { hub.shifters.names[$0] }
            if ready > 0 { return .init(value: Format.integer(ready), unit: nil, source: first, status: .connected) }
            if on.contains(.quiet) { return .init(value: nil, unit: nil, source: first, status: .unavailable(tr("SILENT", comment: "Bike & sensors: a shifter that's connected but sends nothing. A label in capitals, very short."))) }
            if !on.isEmpty { return .init(value: nil, unit: nil, source: first, status: .connecting) }
            return .init(value: nil, unit: nil, source: nil, status: .search)
        }
    }

    private func scanningHeader(_ title: String) -> some View {
        ListHeading(title, busy: app.hub.ble.isScanning)
    }

    private func deviceRow(_ d: BLEManager.Device, symbol: String, color: Color, connect: @escaping () -> Void) -> some View {
        Button(action: connect) {
            HStack {
                Image(systemName: symbol).foregroundStyle(color).frame(width: 26)
                VStack(alignment: .leading) {
                    Text(d.name).font(Theme.body(15)).foregroundStyle(.white)
                    Text(([d.hasFTMS ? tr("Power · cadence · ERG") : nil, !d.hasFTMS && d.hasPower ? tr("Power") : nil, d.hasHR ? tr("Heart rate") : nil]
                        .compactMap { $0 } + [tr("tap to connect")]).joined(separator: " · "))
                        .font(Theme.body(11, .regular)).foregroundStyle(Theme.dim)
                }
                Spacer()
                // How near it is, for telling yours from the next bike's: full from about 50 dBm down, nearly none at 90.
                if d.rssi != 0 {
                    Image(systemName: "cellularbars", variableValue: min(max(Double(d.rssi + 95) / 45, 0.1), 1))
                        .font(.system(size: 14, weight: .bold)).foregroundStyle(Theme.dim)
                        .accessibilityHidden(true)
                }
            }
        }
    }

    private func linkRow(name: String, link: BLEManager.Link, detail: String, onForget: (() -> Void)?) -> some View {
        HStack {
            Circle().fill(color(link)).frame(width: 10, height: 10).shadow(color: color(link), radius: 4)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(Theme.body(15))
                Text(detail).font(Theme.body(12, .regular)).foregroundStyle(Theme.dim)
            }
            Spacer()
            if let onForget { Button("Forget", role: .destructive, action: onForget).font(Theme.body(13)).buttonStyle(.borderless) }
        }
    }

    private func color(_ l: BLEManager.Link) -> Color {
        switch l {
        case .ready: Theme.lime
        case .connected, .connecting: Theme.yellow
        case .idle: Color.gray
        }
    }

    private func controlText(_ c: BLEManager.Control) -> String {
        switch c {
        case .none: tr("Not controlling", comment: "Bike & sensors: Bikar isn't setting the trainer's resistance.")
        case .requesting: tr("Asking for ERG control…")
        case .granted: tr("ERG control granted")
        case .unsupported: tr("This device doesn't offer ERG control")
        case .denied(let why): tr("ERG refused: \(why)", comment: "Bike & sensors: %@ is the trainer's reason, in English.")
        }
    }

    private func hintText(_ h: PairingHint) -> String {
        switch h {
        case .bluetoothOff: tr("Bluetooth is off. Turn it on in Control Centre or Settings to find your trainer and sensors.")
        case .bluetoothDenied: tr("Bikar isn't allowed to use Bluetooth. Turn it on in Settings › Privacy & Security › Bluetooth.")
        case .noBluetooth: tr("This device has no Bluetooth LE. A trainer on your network still works, or use the demo bike.")
        case .nothingFound: tr("No trainer found yet. Pedal for a few seconds to wake it, and close other training apps: a trainer connected to another app stops showing up. If it's paired in Settings › Bluetooth, forget it there.")
        case .controlElsewhere: tr("Another app is controlling the resistance. Close it (only one app can at a time) and Bikar takes over by itself.")
        case .powerOnly: tr("This device only reports power, so Bikar can't set its resistance. You can still ride, without ERG.")
        case .quiet(let s): tr("Nothing from the trainer for \(Format.integer(s)) s. Check it's on and pedal: in a ride, Bikar reconnects it after a minute.", comment: "Bike & sensors: %@ is a number of seconds.")
        case .localNetworkDenied: tr("Bikar can't look at your network, so trainers and shifters on Wi-Fi can't be found. Allow it in Settings › Privacy & Security › Local Network.")
        case .shifterSilent(let name): tr("\(name) is connected but sends nothing. Some newer controllers only talk to their maker's own app; an app that passes them on as OpenBikeControl gets round that.", comment: "Bike & sensors: %@ is the shifter's name.")
        }
    }

    private func stateText(_ s: BLEManager.Bluetooth) -> String {
        switch s {
        case .off: tr("Bluetooth is off.")
        case .notAllowed: tr("Bluetooth permission is off for Bikar. Turn it on in Settings.")
        case .unsupported: tr("This device has no Bluetooth LE (the simulator doesn't). Use the demo bike.")
        default: tr("Starting Bluetooth…")
        }
    }
}

extension View {
    /// Bike & sensors over the whole window: for a page that needs a bike connected before it can go on.
    func bikeAndSensors(isPresented: Binding<Bool>, app: AppModel) -> some View {
        fullScreenCover(isPresented: isPresented) {
            NavigationStack { DevicesView() }
                .environment(app)
                .macScaled()
                .riderLanguage()
                .presentationBackground(Theme.bg)
        }
        // The home screen's map and backdrop rest under it, and it closes for a link or a file (`OpenPages`).
        .onChange(of: isPresented.wrappedValue) { _, open in OpenPages.shared.sheet = open }
        .onChange(of: OpenPages.shared.closings) { isPresented.wrappedValue = false }
    }
}

/// One feature of your setup: its icon, live reading, where it comes from, and whether it's connected.
struct FeatureTile: View {
    enum Status: Equatable {
        case connected, connecting, search
        case unavailable(String)
    }

    struct Reading {
        var value: String?
        var unit: String?
        var source: String?
        var status: Status
    }

    let feature: DevicesView.Feature
    let reading: Reading
    let selected: Bool
    let action: () -> Void

    var body: some View {
        let on = reading.status == .connected
        let tint = on ? Theme.cyan : (reading.status == .connecting ? Theme.yellow : Theme.orange)
        Button(action: action) {
            VStack(spacing: 0) {
                VStack(spacing: 6) {
                    Text(feature.title.inCapitals).font(Theme.mono(12, .black)).labelTracking(1.5).foregroundStyle(.white)
                    HStack(alignment: .center, spacing: 10) {
                        Image(systemName: feature.symbol).font(.system(size: 30, weight: .bold)).foregroundStyle(tint)
                            .symbolEffect(.pulse, isActive: reading.status == .connecting)
                        if let v = reading.value {
                            VStack(alignment: .leading, spacing: 0) {
                                Text(v).font(Theme.mono(22, .black)).monospacedDigit().foregroundStyle(.white)
                                    .lineLimit(1).minimumScaleFactor(0.6)
                                if let u = reading.unit { Text(u).font(Theme.mono(9, .bold)).foregroundStyle(Theme.dim) }
                            }
                        }
                    }
                    .frame(height: 44)
                    Text(reading.source ?? (reading.status == .search ? tr("Tap to search") : " "))
                        .font(Theme.body(11, .semibold)).foregroundStyle(Theme.dim).lineLimit(1).minimumScaleFactor(0.8)
                }
                .padding(.horizontal, 8).padding(.top, 10).padding(.bottom, 8)
                .frame(maxWidth: .infinity)
                HStack(spacing: 5) {
                    Image(systemName: statusSymbol).font(.system(size: 10, weight: .black))
                    Text(statusText).font(Theme.mono(10, .black))
                }
                .foregroundStyle(on ? Theme.lime : tint)
                .frame(maxWidth: .infinity).padding(.vertical, 6)
                .background(Color.black.opacity(0.45))
            }
            .background(RoundedRectangle(cornerRadius: 14).fill(tint.opacity(on ? 0.14 : 0.1)))
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(selected ? .white : tint.opacity(0.5), lineWidth: selected ? 2 : 1))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: "\(feature.title): \(statusText.lowercased(with: Localizer.shared.locale))\(reading.value.map { ", \($0) \(reading.unit ?? "")" } ?? "")\(reading.source.map { ", \($0)" } ?? "")"))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var statusText: String {
        switch reading.status {
        case .connected: tr("CONNECTED")
        case .connecting: tr("CONNECTING")
        case .search: tr("SEARCH", comment: "Bike & sensors: a feature with nothing connected yet: tap to search. A label in capitals, very short.")
        case .unavailable(let why): why
        }
    }

    private var statusSymbol: String {
        switch reading.status {
        case .connected: "checkmark"
        case .connecting: "ellipsis"
        case .search: "magnifyingglass"
        case .unavailable: "exclamationmark.triangle.fill"
        }
    }
}

struct ProfileView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    /// The Kit page, over the whole window (as from the home screen's T-shirt button).
    @State private var kitOpen = false

    var body: some View {
        @Bindable var app = app
        Form {
            Section {
                TextField("Name", text: $app.profile.name)
            } header: { ListHeading(tr("Name")) } footer: { Text("The opponents use it when they talk to you.") }
            .listRowBackground(Theme.panel)
            Section {
                Stepper(value: $app.profile.ftp, in: 80...600, step: 5) {
                    LabeledContent("FTP", value: tr("\(Format.integer(Int(app.profile.ftp))) W", comment: "A power in watts: %@ is the number."))
                }
                Stepper(value: $app.profile.weightKg, in: 35...160, step: 0.5) {
                    LabeledContent("Weight", value: tr("\(Format.number(app.profile.weightKg, decimals: 1)) kg", comment: "A weight in kilograms: %@ is the number."))
                }
                // FTP over weight: what puts you in your racing category, and what you're compared on.
                LabeledContent("Watts per kilo") {
                    Text(tr("\(Format.number(app.profile.wattsPerKg, decimals: 2)) W/kg", comment: "Power to weight: %@ is the number (3.21), W/kg watts per kilogram.")).font(Theme.mono(16, .black)).foregroundStyle(Theme.cyan)
                }
                .accessibilityIdentifier("profileWkg")
                Stepper(value: $app.profile.maxHR, in: 120...220, step: 1) {
                    LabeledContent("Max heart rate", value: tr("\(Format.integer(Int(app.profile.maxHR))) bpm", comment: "A heart rate: %@ is beats a minute."))
                }
            } header: { ListHeading(tr("Physiology")) } footer: {
                Text("Every target is a percentage of FTP. Weight sets your virtual speed on climbs, and FTP over weight (W/kg) sets your racing category.")
            }
            .listRowBackground(Theme.panel)
            Section {
                Picker("Year of birth", selection: $app.profile.birthYear) {
                    Text("Not given").tag(Int?.none)
                    ForEach(Array(RiderProfile.birthYears().reversed()), id: \.self) { y in Text(verbatim: String(y)).tag(Int?.some(y)) }
                }
                .pickerStyle(.navigationLink)
                if let age = app.profile.racingAge(), let band = app.profile.ageBand() {
                    LabeledContent("Age band", value: tr("\(band.title) (\(age) this year)", comment: "Rider: %1$@ is the age band (40–49), %2$lld the age you turn this year."))
                }
            } header: { ListHeading(tr("Age")) } footer: {
                Text("Optional, for the age rankings in races. Other riders see only your age band, never your year of birth.")
            }
            .listRowBackground(Theme.panel)
            Section {
                Button { kitOpen = true } label: {
                    HStack {
                        Label("Customise your kit", systemImage: "tshirt.fill").foregroundStyle(.primary)
                        Spacer()
                        Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .accessibilityIdentifier("customiseKit")
            } header: { ListHeading(tr("Kit")) } footer: {
                Text("Jersey, shorts, helmet, socks, shoes, bike and skin tone. Riders you meet see it too.")
            }
            .listRowBackground(Theme.panel)
        }
        .scrollContentBackground(.hidden)
        .neonTitle(tr("Rider"))
        .toolbar { ToolbarItem(placement: .confirmationAction) { BarDone { dismiss() } } }
        .fullScreenCover(isPresented: $kitOpen) {
            NavigationStack { KitView() }
                .environment(app)
                .macScaled()
                .presentationBackground(Theme.bg)
        }
    }
}
