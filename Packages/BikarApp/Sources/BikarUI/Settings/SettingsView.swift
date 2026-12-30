import AuthenticationServices
import AVFoundation
import SwiftUI
import BikarCore
import BikarEngine
import BikarApp

struct SettingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    /// How much data the ride screen shows: its own button changes it too.
    @AppStorage(HUDLevel.key) private var hudLevel = HUDLevel.first

    private var voiceSummary: String {
        let k = KokoroVoices.shared
        switch k.state {
        case .ready: return tr("Kokoro · ready", comment: "Settings › Banter: the voices' state. Kokoro is the voice model's name. Short.")
        case .downloading: return k.markDownloaded ? tr("Kokoro · loading") : tr("Kokoro · downloading")
        case .failed: return tr("Kokoro · couldn't load")
        case .notDownloaded: return k.markDownloaded ? tr("Kokoro · loads at ride start") : tr("Kokoro · not downloaded")
        }
    }

    var body: some View {
        @Bindable var app = app
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                SettingsGroup(tr("Rider", comment: "Settings: the heading of the rider's card (you)."), glow: Theme.magenta,
                              footer: tr("Every target, rival and workout is set from your threshold (FTP): the most power you could hold for about an hour.")) {
                    ThresholdRow()
                    if app.ftpSuggestion != nil { FTPSuggestionCard().padding(.horizontal, 10).padding(.bottom, 8) }
                    if app.health.weightOffer(profileKg: app.profile.weightKg) != nil { HealthWeightCard().padding(.horizontal, 10).padding(.bottom, 8) }
                    LinkRow(tr("Name, weight & heart rate"), value: tr("\(Format.number(app.profile.weightKg)) kg", comment: "A weight in kilograms: %@ is the number."), symbol: "person.crop.circle") { ProfileView() }
                    LinkRow(tr("Bike & sensors"), value: app.settings.demoBike ? tr("Demo bike") : app.hub.trainer.trainerReady ? app.hub.sourceName : tr("Not connected", comment: "Settings › Sharing: a service's row when it isn't connected. Short."),
                            symbol: "dot.radiowaves.left.and.right") { DevicesView() }
                        .accessibilityIdentifier("devicesRow")
                }

                SettingsGroup(tr("Language", comment: "Settings: the heading of the language card. Short.") + " · " + tr("Units", comment: "Settings: the heading of the units card (metric or imperial)."),
                              glow: Theme.cyan) {
                    LinkRow(tr("Language", comment: "Settings: the row that opens the list of languages. Short."),
                            value: Localizer.shared.language.nativeName, symbol: "globe") { LanguageSettingsView() }
                        .accessibilityIdentifier("languageRow")
                    ChoiceRow(tr("Distance"), options: Units.allCases.map { ($0, $0.title) }, selection: $app.settings.units)
                }

                SettingsGroup(tr("Riding", comment: "Settings: the heading of the card about how rides look and behave."), glow: Theme.yellow) {
                    ChoiceRow(tr("Harder / Easier step", comment: "Settings › Riding: how much each tap of Harder or Easier changes the effort."), options: [(0.01, "1%"), (0.02, "2%"), (0.05, "5%")], selection: $app.settings.biasStep, color: Theme.yellow)
                    ToggleRow(tr("Auto-pause when you stop pedalling"), isOn: $app.settings.autoPause, color: Theme.yellow)
                    ChoiceRow(tr("Time of day"), options: [(true, tr("Changes as you ride")), (false, tr("Fixed", comment: "Settings › Riding › Time of day: the time of day doesn't change. Short."))], selection: $app.settings.dayCycle, color: Theme.yellow)
                    ToggleRow(tr("Ride in the map's kit"), isOn: $app.settings.mapKit, color: Theme.yellow)
                    ToggleRow(tr("Camera moves with your speed", comment: "Settings › Riding: the camera behind you drifts back a little as you speed up and closes in as you slow. Short."), isOn: $app.settings.cameraDrift, color: Theme.yellow)
                    ChoiceRow(tr("Data on screen", comment: "Settings › Riding, and the ride screen's button for VoiceOver: how much data rides show (Simple, Standard, Everything). Short."),
                              options: HUDLevel.allCases.map { ($0, $0.title) }, selection: $hudLevel, color: Theme.yellow)
                }

                SettingsGroup(tr("Graphics"), glow: Theme.yellow,
                              footer: tr("Automatic: \(GraphicsQuality.recommended.title), the level for \(GraphicsQuality.deviceDescription). \(GraphicsQuality.recommendationReason) It starts a level lower in Low Power Mode or when the device is hot, and lowers the resolution while frames are slow. A level you choose stays exactly as chosen.",
                                         comment: "Settings › Riding › Graphics: what Automatic does. Placeholder 1 is a graphics level's name, 2 the device (this iPad (Apple M1)), 3 a sentence saying why.")
                                + "\n" + GraphicsQuality.offered.map { "\($0.title): \($0.facts)." }.joined(separator: "\n")) {
                    // Automatic (nil) or a level, which then stays exactly as chosen.
                    ChoiceRow(tr("Detail", comment: "Settings › Graphics: how much detail rides are drawn in (Automatic, Detailed, Moderate, Basic). Short."),
                              options: [(nil as GraphicsQuality?, tr("Automatic", comment: "Settings › Graphics: the level chosen for the device, lowered when it's hot or slow. Short."))]
                                + GraphicsQuality.offered.map { (Optional($0), $0.title) },
                              selection: Binding(get: { app.settings.graphicsAutomatic ? nil : app.settings.graphics },
                                                 set: { choice in
                                                     if let choice { app.settings.graphics = choice }
                                                     app.settings.graphicsAutomatic = choice == nil
                                                 }),
                              color: Theme.yellow)
                }

                SettingsGroup(tr("Music"), glow: Theme.magenta, footer: app.settings.music == .spotify
                              ? tr("Control Spotify from the ride screen without leaving the ride. Riders' voices dip Spotify while they talk.")
                              : tr("The soundtrack is composed live on the phone. Drums, bass and arpeggios build as the effort rises, and the music dips when a rider talks.")) {
                    ChoiceRow(tr("During rides"), options: MusicSource.allCases.map { ($0, $0.title) }, selection: $app.settings.music, color: Theme.magenta)
                    if app.settings.music == .spotify {
                        LinkRow("Spotify", value: app.spotify.isConnected
                                ? tr("Connected", comment: "Settings › Sharing: a service's row when it's connected. Short.")
                                : tr("Set up", comment: "Settings › Music: Spotify's row before it's connected (tap to set it up). Short."),
                                symbol: "music.note") { SpotifySettingsView() }
                    }
                    if app.settings.music == .soundtrack {
                        SliderRow(tr("Volume"), value: $app.settings.musicVolume, in: 0.1...1, color: Theme.magenta)
                        ToggleRow(tr("Tempo follows your cadence"), isOn: $app.settings.tempoFollowsCadence, color: Theme.magenta)
                        LinkRow(tr("Listen to the soundtrack"), value: nil, symbol: "waveform") { SoundtrackPreview() }
                    }
                }

                SettingsGroup(tr("Banter", comment: "Settings: the heading of the card about the riders' chat and voices."), glow: Theme.violet, footer: BanterEngine.aiAvailable
                              ? tr("Apple Intelligence writes new lines in each rider's personality. Nothing leaves the phone. Voices are Kokoro, natural neural voices that run on the phone: turning them on downloads them once (a few hundred MB, best on Wi-Fi). Off, nothing is downloaded and the riders' lines show in the chat.")
                              : tr("On-device AI isn't available on this phone, so riders use their written lines. Voices are Kokoro, natural neural voices that run on the phone: turning them on downloads them once (a few hundred MB, best on Wi-Fi). Off, nothing is downloaded and the riders' lines show in the chat.")) {
                    ToggleRow(tr("Riders speak out loud"), isOn: $app.settings.voiceEnabled, color: Theme.violet)
                        .onChange(of: app.settings.voiceEnabled) { _, on in
                            // Turning voices on is the moment to fetch them, not before.
                            if on, !KokoroVoices.shared.isReady { Task { await KokoroVoices.shared.prepare() } }
                        }
                    if app.settings.voiceEnabled {
                        LinkRow(tr("Rider voices"), value: voiceSummary, symbol: "person.wave.2.fill") { VoiceSettingsView() }
                        SliderRow(tr("Voice volume"), value: $app.settings.voiceVolume, in: 0.2...1, color: Theme.violet)
                    }
                    ChoiceRow(tr("Chat", comment: "Settings › Banter: how often the riders' lines show in the chat. Short."), options: ChatFrequency.allCases.map { ($0, $0.title) }, selection: $app.settings.chat, color: Theme.violet)
                    ToggleRow(tr("Fresh lines from on-device AI"), isOn: $app.settings.aiBanter, color: Theme.violet)
                        .disabled(!BanterEngine.aiAvailable)
                        .opacity(BanterEngine.aiAvailable ? 1 : 0.5)
                }

                SettingsGroup(tr("Sharing", comment: "Settings: the heading of the card about sending rides to other services."), glow: Theme.orange,
                              footer: tr("Strava and intervals.icu take your rides straight from Bikar, and Apple Health keeps them on this device. For anything else, Export ride on a ride's results shares it as a .fit file, which Garmin Connect, TrainingPeaks and most training apps import.",
                                         comment: "Settings: the note under the Sharing card. Garmin Connect, TrainingPeaks, Strava and intervals.icu are names.")) {
                    LinkRow("Strava", value: app.strava.isConnected
                            ? tr("Connected", comment: "Settings › Sharing: a service's row when it's connected. Short.")
                            : tr("Not connected", comment: "Settings › Sharing: a service's row when it isn't connected. Short."),
                            symbol: "figure.outdoor.cycle") { StravaSettingsView() }
                    LinkRow("intervals.icu",
                            value: app.intervals.isConnected
                                ? tr("Connected", comment: "Settings › Sharing: a service's row when it's connected. Short.")
                                : tr("Not connected", comment: "Settings › Sharing: a service's row when it isn't connected. Short."),
                            symbol: "chart.xyaxis.line") { IntervalsSettingsView() }
                        .accessibilityIdentifier("intervalsRow")
                    // Offered while the status file names Bikar's TrainingPeaks sign-in helper; otherwise it says so.
                    LinkRow("TrainingPeaks",
                            value: !app.trainingPeaks.isAvailable
                                ? tr("Not available yet", comment: "TrainingPeaks: what Bikar says while it can't connect to TrainingPeaks yet (the Sharing row's value and the page's heading). Short.")
                                : app.trainingPeaks.isConnected
                                    ? tr("Connected", comment: "Settings › Sharing: a service's row when it's connected. Short.")
                                    : tr("Not connected", comment: "Settings › Sharing: a service's row when it isn't connected. Short."),
                            symbol: "calendar.badge.checkmark") { TrainingPeaksSettingsView() }
                        .accessibilityIdentifier("trainingPeaksRow")
                    if app.health.isAvailable {
                        LinkRow(tr("Apple Health", comment: "Settings › Sharing: the row for Apple Health (Apple's name for it in your language)."),
                                value: app.health.canSave
                                    ? tr("On", comment: "Settings › Sharing: Apple Health's row when Bikar may save rides. Short.")
                                    : tr("Off", comment: "Settings › Sharing: Apple Health's row before it's connected. Short."),
                                symbol: "heart.fill") { HealthSettingsView() }
                            .accessibilityIdentifier("healthRow")
                    }
                    ValueRow(app.trainingPeaks.isAvailable
                             ? tr("Garmin Connect", comment: "Settings › Sharing: the row for Garmin Connect, which imports a file (a name).")
                             : tr("Garmin Connect, TrainingPeaks", comment: "Settings › Sharing: the row for services that import a file (names)."),
                             value: tr("Export ride", comment: "Settings › Sharing: how rides get to Garmin Connect and TrainingPeaks (the results page's Export ride). Short."),
                             symbol: "square.and.arrow.up")
                }

                // What leaves the phone about your riding (docs/ledger.md, "Privacy"): Count my rides.
                SettingsGroup(tr("Privacy", comment: "Settings: the heading of the card about what Bikar shares about your riding. Short."), glow: Theme.cyan,
                              footer: tr("When you ride with others, Bikar shares how many times you've ridden each course, so everyone can see how often each one is ridden. Off, it isn't shared. Your own counts show either way.",
                                         comment: "Settings › Privacy: the note under Count my rides.")) {
                    ToggleRow(tr("Count my rides", comment: "Settings › Privacy: whether your rides on each course count towards everyone's totals. Short."),
                              isOn: Binding(get: { app.mp.countsRides }, set: { app.setCountRides($0) }), color: Theme.cyan)
                        .accessibilityIdentifier("countMyRides")
                }

                // Maps the rider hid (Hide this map, on the map screen): Bikar doesn't offer them again until they're back.
                if !app.customMaps.hidden.isEmpty {
                    SettingsGroup(tr("Hidden maps"), glow: Theme.violet,
                                  footer: tr("Maps you've hidden aren't in your maps, and Bikar won't offer them again: not from a file, a race's link or anywhere else. Unhide one to have it back.")) {
                        ForEach(app.customMaps.hidden) { m in HiddenMapRow(map: m) }
                    }
                }

                SettingsGroup(tr("Progress", comment: "Settings: the heading of the card about your XP and records syncing."), glow: Theme.lime, footer: cloudFooter) {
                    ValueRow("iCloud", value: app.progress.cloudStatus == .syncing
                             ? tr("Syncing", comment: "Settings › Progress: iCloud is keeping your progress in sync. Short.")
                             : tr("Off", comment: "Settings › Progress: iCloud isn't syncing. Short."), symbol: "icloud.fill")
                }

                SettingsGroup(tr("About", comment: "Settings: the heading of the card about Bikar itself."), glow: Theme.cyan, footer: tr("Bikar is free and open source. The credits list the map data, voices and code it's built on.")) {
                    LinkRow(tr("Credits"), value: nil, symbol: "info.circle") { CreditsView() }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 40)
        }
        .background(Theme.bg.ignoresSafeArea())
        .neonTitle(tr("Settings"))
        .toolbar { ToolbarItem(placement: .confirmationAction) { BarDone { dismiss() } } }
        // Whether Health may be written to, and a newer weight in it to offer the profile.
        .task { await app.refreshLinks() }
    }

    private var cloudFooter: String {
        switch app.progress.cloudStatus {
        case .syncing: tr("Your XP, level, badges, records and kit are the same on every device signed in to your iCloud account.")
        case .signedOut: tr("Sign in to iCloud to share your progress between devices. Until then it stays on this device.")
        case .unavailable: tr("This version can't use iCloud, so your progress stays on this device.")
        }
    }
}

/// Your threshold, with a step either way, and your W/kg: the first thing in Settings.
struct ThresholdRow: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("THRESHOLD").font(Theme.mono(10, .bold)).labelTracking(2).foregroundStyle(Theme.dim)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(verbatim: Format.integer(Int(app.profile.ftp))).font(Theme.mono(40, .black)).monospacedDigit().foregroundStyle(.white)
                        .contentTransition(.numericText(value: app.profile.ftp))
                    Text("W FTP", comment: "Settings: after your threshold power (250 W FTP). W is watts, FTP functional threshold power. Very short.").font(Theme.mono(13, .heavy)).foregroundStyle(Theme.magenta)
                }
                // "Sam · 78 kg · 3.21 W/kg", the W/kg (FTP over weight) picked out: it's what you're compared on.
                (Text(tr("\(app.profile.name.isEmpty ? tr("You") : app.profile.name) · \(Format.number(app.profile.weightKg)) kg · ",
                         comment: "Settings: the rider card's line before the W/kg: %1$@ is the rider's name, %2$@ their weight in kg."))
                    + Text(tr("\(Format.number(app.profile.wattsPerKg, decimals: 2)) W/kg", comment: "Power to weight: %@ is the number (3.21), W/kg watts per kilogram.")).font(Theme.mono(14, .black)).foregroundStyle(Theme.cyan))
                    .font(Theme.body(13, .medium)).foregroundStyle(Theme.dim)
                    .accessibilityIdentifier("riderCardWkg")
            }
            Spacer()
            HStack(spacing: 8) {
                step("minus", tr("Lower threshold")) { app.profile.ftp = max(app.profile.ftp - 5, 80) }
                step("plus", tr("Raise threshold")) { app.profile.ftp = min(app.profile.ftp + 5, 600) }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .animation(.snappy, value: app.profile.ftp)
    }

    private func step(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 16, weight: .black))
                .frame(width: 42, height: 42)
                .background(Circle().fill(Theme.faint))
                .overlay(Circle().strokeBorder(Theme.magenta.opacity(0.5)))
        }
        .buttonStyle(PressScale())
        .foregroundStyle(.white)
        .accessibilityLabel(label)
    }
}

// MARK: - Settings furniture: the app's own look for a settings page (headers, cards, rows), not the system form.

/// A titled card of rows, with an optional note under it.
struct SettingsGroup<Content: View>: View {
    let title: String
    var glow: Color = Theme.violet
    var footer: String?
    @ViewBuilder let content: Content

    init(_ title: String, glow: Color = Theme.violet, footer: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.glow = glow
        self.footer = footer
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: title)
            VStack(alignment: .leading, spacing: 0) {
                _VariadicRows(content: content)
            }
            .neonCard(glow.opacity(0.7), padding: 4)
            if let footer {
                Text(footer).font(Theme.body(11, .medium)).foregroundStyle(Theme.dim).padding(.horizontal, 4)
            }
        }
    }
}

/// Lays the group's rows out with a hairline between them.
private struct _VariadicRows<Content: View>: View {
    let content: Content
    var body: some View {
        _VariadicView.Tree(_RowsLayout()) { content }
    }
}

private struct _RowsLayout: _VariadicView_MultiViewRoot {
    @ViewBuilder func body(children: _VariadicView.Children) -> some View {
        let last = children.last?.id
        ForEach(children) { child in
            child
            if child.id != last { Rectangle().fill(Theme.faint).frame(height: 1).padding(.leading, 14) }
        }
    }
}

private struct RowTitle: View {
    let title: String
    var symbol: String?
    var body: some View {
        HStack(spacing: 10) {
            if let symbol { Image(systemName: symbol).font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.dim).frame(width: 18) }
            Text(title).font(Theme.body(15)).foregroundStyle(.white)
        }
    }
}

/// A row's title with its value at the end of the line, or under it where the two don't fit side by side (a long language,
/// large text).
private struct TitleAndValue: View {
    let title: String
    let value: String?
    var symbol: String?

    var body: some View {
        if let value {
            let words = Text(value).font(Theme.mono(12, .bold)).foregroundStyle(Theme.dim)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    RowTitle(title: title, symbol: symbol).lineLimit(1)
                    Spacer(minLength: 0)
                    words.lineLimit(1)
                }
                VStack(alignment: .leading, spacing: 3) {
                    RowTitle(title: title, symbol: symbol)
                    words.padding(.leading, symbol == nil ? 0 : 28)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            RowTitle(title: title, symbol: symbol).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// A row of chips to pick one of a few values.
struct ChoiceRow<T: Hashable>: View {
    let title: String
    let options: [(T, String)]
    @Binding var selection: T
    var color: Color = Theme.cyan

    init(_ title: String, options: [(T, String)], selection: Binding<T>, color: Color = Theme.cyan) {
        self.title = title
        self.options = options
        self._selection = selection
        self.color = color
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            RowTitle(title: title)
            // Onto another line when they don't fit: a choice off the end of a scrolling row would never be seen.
            WrappingRow(spacing: 8) {
                ForEach(Array(options.enumerated()), id: \.offset) { _, o in
                    Chip(title: o.1.inCapitals, selected: selection == o.0, color: color) {
                        withAnimation(.snappy) { selection = o.0 }
                    }
                }
            }
            .padding(.vertical, 2)
        }
        // "Distance, Kilometres": VoiceOver says what the chips choose as it comes to them.
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }
}

/// Its views in a line, and on into another where the width runs out.
struct WrappingRow: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let r = arrange(subviews, width: proposal.width ?? .infinity)
        return CGSize(width: r.width, height: r.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, frame) in zip(subviews, arrange(subviews, width: bounds.width).frames) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
        }
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> (frames: [CGRect], width: CGFloat, height: CGFloat) {
        var frames: [CGRect] = [], x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            var size = view.sizeThatFits(.unspecified)
            size.width = min(size.width, width)
            if x > 0, x + size.width > width {
                x = 0
                y += line + spacing
                line = 0
            }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + spacing
            line = max(line, size.height)
            widest = max(widest, x - spacing)
        }
        return (frames, widest, y + line)
    }
}

struct ToggleRow: View {
    let title: String
    @Binding var isOn: Bool
    var color: Color = Theme.cyan

    init(_ title: String, isOn: Binding<Bool>, color: Color = Theme.cyan) {
        self.title = title
        self._isOn = isOn
        self.color = color
    }

    var body: some View {
        Toggle(isOn: $isOn) { RowTitle(title: title) }
            .tint(color)
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
    }
}

struct SliderRow: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var color: Color = Theme.cyan

    init(_ title: String, value: Binding<Double>, in range: ClosedRange<Double>, color: Color = Theme.cyan) {
        self.title = title
        self._value = value
        self.range = range
        self.color = color
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                RowTitle(title: title)
                Spacer()
                Text("\(Int((value * 100).rounded()))%").font(Theme.mono(13, .heavy)).foregroundStyle(color)
            }
            HStack(spacing: 10) {
                Image(systemName: "speaker.fill").font(.system(size: 11)).foregroundStyle(Theme.dim)
                Slider(value: $value, in: range).tint(color).accessibilityLabel(title)
                    .accessibilityValue(Text("\(Int((value * 100).rounded()))%"))
                Image(systemName: "speaker.wave.3.fill").font(.system(size: 11)).foregroundStyle(Theme.dim)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }
}

/// A row that opens another page.
struct LinkRow<Destination: View>: View {
    let title: String
    let value: String?
    let symbol: String
    @ViewBuilder let destination: () -> Destination

    init(_ title: String, value: String?, symbol: String, @ViewBuilder destination: @escaping () -> Destination) {
        self.title = title
        self.value = value
        self.symbol = symbol
        self.destination = destination
    }

    var body: some View {
        NavigationLink(destination: destination) {
            HStack {
                TitleAndValue(title: title, value: value, symbol: symbol)
                Image(systemName: "chevron.forward").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.dim)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 13)
            // The whole row is the button, not only the line of words in it.
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct ValueRow: View {
    let title: String
    let value: String
    var symbol: String?

    init(_ title: String, value: String, symbol: String? = nil) {
        self.title = title
        self.value = value
        self.symbol = symbol
    }

    var body: some View {
        TitleAndValue(title: title, value: value, symbol: symbol)
            .padding(.horizontal, 14)
            .padding(.vertical, 13)
            .accessibilityElement(children: .combine)
    }
}

/// The system form, in the app's colours, for the pages that need its text fields and pickers.
extension View {
    func themedForm() -> some View {
        self.scrollContentBackground(.hidden)
            .background(Theme.bg.ignoresSafeArea())
            .tint(Theme.cyan)
            .fontDesign(.rounded)
    }
}

// MARK: - Soundtrack preview

struct SoundtrackPreview: View {
    @Environment(AppModel.self) private var app
    @State private var player = Soundtrack()
    @State private var intensity = 0.5
    @State private var cadence = 92.0
    @State private var seed: UInt64 = 7

    var body: some View {
        VStack(spacing: 28) {
            Text(label).font(Theme.mono(18, .heavy)).foregroundStyle(Theme.sunset)
            VStack(alignment: .leading) {
                Text("EFFORT").font(Theme.mono(11, .bold)).foregroundStyle(Theme.dim)
                Slider(value: $intensity, in: 0...1).accessibilityLabel("EFFORT")
                Text("Pads → bell → bass → kick → hats → snare → arpeggio → lead").font(Theme.body(11)).foregroundStyle(Theme.dim)
            }
            VStack(alignment: .leading) {
                Text("CADENCE \(Format.integer(Int(cadence))) RPM", comment: "Settings › Soundtrack: %@ is pedal revolutions a minute. A label in capitals.").font(Theme.mono(11, .bold)).foregroundStyle(Theme.dim)
                Slider(value: $cadence, in: 70...115).accessibilityLabel("CADENCE").accessibilityValue(Format.integer(Int(cadence)))
            }
            Button {
                player.stop()
                seed = UInt64.random(in: 1...999)
                player = Soundtrack()
                player.start(seed: seed, volume: app.settings.musicVolume)
            } label: {
                Label("NEW TUNE", systemImage: "shuffle").font(Theme.mono(14, .heavy))
            }
            Spacer()
        }
        .padding(24)
        .background(Theme.bg)
        .neonTitle(tr("Soundtrack"))
        .onAppear { player.start(seed: seed, volume: app.settings.musicVolume); push() }
        .onDisappear { player.stop() }
        .onChange(of: intensity) { push() }
        .onChange(of: cadence) { push() }
    }

    private var label: String {
        switch intensity {
        case ..<0.2: tr("PAUSED")
        case ..<0.38: tr("ROLL-OUT", comment: "Settings › Soundtrack: the music for the easy start of a ride. A label in capitals.")
        case ..<0.55: tr("ENDURANCE", comment: "Settings › Soundtrack: the music for steady riding (power zone 2). A label in capitals.")
        case ..<0.78: tr("TEMPO", comment: "Settings › Soundtrack: the music for tempo riding (power zone 3). A label in capitals.")
        case ..<0.85: tr("THRESHOLD", comment: "Settings › Soundtrack: the music at threshold (power zone 4). A label in capitals.")
        default: tr("ALL OUT", comment: "Settings › Soundtrack: the music for a flat-out effort. A label in capitals.")
        }
    }

    private func push() { player.update(intensity: intensity, cadence: cadence) }
}

// MARK: - Voices

struct VoiceSettingsView: View {
    @Environment(AppModel.self) private var app
    @State private var preview = VoiceBox()

    var body: some View {
        Form {
            Section {
                let k = KokoroVoices.shared
                switch k.state {
                case .notDownloaded:
                    Button(k.markDownloaded ? "Load voices" : "Download voices") { Task { await k.prepare() } }
                    if k.markDownloaded { Text("Downloaded · \(Format.integer(Int(KokoroVoices.modelsMB))) MB on the phone").font(Theme.body(12)).foregroundStyle(Theme.dim) }
                case .downloading:
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(k.markDownloaded ? "Loading the voices…" : "Downloading and compiling the voices… this takes a few minutes the first time.")
                            .font(Theme.body(13)).foregroundStyle(Theme.dim)
                    }
                case .ready:
                    LabeledContent("Status", value: k.lastLatencyMs > 0
                                   ? tr("Ready · last line \(Format.integer(k.lastLatencyMs)) ms", comment: "Settings › Rider voices: %@ is how long the last line took to make, in milliseconds.")
                                   : tr("Ready", comment: "Settings › Rider voices: the voices are ready. Short."))
                    LabeledContent("On the phone", value: tr("\(Format.integer(Int(KokoroVoices.modelsMB))) MB", comment: "A size in megabytes: %@ is the number."))
                    Button("Clear generated lines (\(Format.number(k.cacheMB, decimals: 1)) MB)", role: .destructive) { k.clearCache() }
                case .failed(let why):
                    Text(why).font(Theme.body(12)).foregroundStyle(Theme.orange)
                    Button("Try again") { Task { await k.prepare() } }
                }
                if k.markDownloaded || k.isReady {
                    Button("Remove downloaded voices", role: .destructive) {
                        Task {
                            await k.removeModels()
                            app.settings.voiceEnabled = false
                        }
                    }
                }
            } header: {
                ListHeading("Kokoro")
            } footer: {
                Text("Kokoro is an open-source neural voice model (Apache-2.0) that runs on the phone's Neural Engine: natural, free, and nothing leaves the phone. It downloads once (a few hundred megabytes, best on Wi-Fi). Each line is generated the first time it's said and kept, so repeats are instant. Until the voices are ready, or if a line isn't ready in time, it shows in the chat without being said.")
            }
            .listRowBackground(Theme.panel)

            Section(header: ListHeading(tr("Riders"))) {
                ForEach(BotProfile.roster) { bot in
                    HStack(spacing: 10) {
                        Avatar(emoji: bot.emoji, hex: bot.colorHex, size: 34)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(bot.short).font(Theme.body(15))
                            Text(voiceDescription(bot)).font(Theme.body(11)).foregroundStyle(Theme.dim).lineLimit(3)
                        }
                        Spacer()
                        Button { play(bot) } label: { Image(systemName: "play.circle.fill").font(.system(size: 26)) }
                            .buttonStyle(.borderless)
                            .disabled(!KokoroVoices.shared.isReady)
                    }
                }
            }
            .listRowBackground(Theme.panel)
        }
        .themedForm()
        .neonTitle(tr("Rider voices"))
    }

    private func voiceDescription(_ bot: BotProfile) -> String {
        let british = bot.kokoroVoice.hasPrefix("b")
        let female = bot.kokoroVoice.dropFirst().hasPrefix("f")
        let kind = british ? (female ? tr("British female", comment: "Settings › Rider voices: the kind of voice (an English accent).") : tr("British male"))
            : (female ? tr("American female") : tr("American male"))
        let name = bot.kokoroVoice.split(separator: "_").last.map(String.init)?.capitalized ?? bot.kokoroVoice
        return "\(name) · \(kind)" + (KokoroVoices.shared.isReady ? "" : " · " + tr("download the voices above to hear it"))
    }

    private func play(_ bot: BotProfile) {
        preview.stop()
        preview.settings = app.settings
        preview.volume = Float(app.settings.voiceVolume)
        let line = bot.signature.randomElement() ?? "Hello!"
        preview.speak(line.replacingOccurrences(of: "{user}", with: app.profile.name.isEmpty ? "mate" : app.profile.name), as: bot)
    }
}

// MARK: - Connecting another service

/// The header of a page that connects another service (Strava, Spotify): its mark in its own colour, and whether it's
/// connected.
struct ServiceHeader: View {
    let name: String
    let subtitle: String
    let symbol: String
    let color: Color
    let connected: Bool

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 24, weight: .bold)).foregroundStyle(.white)
                .frame(width: 54, height: 54)
                .background(Circle().fill(color))
                .shadow(color: color.opacity(0.6), radius: 12)
            VStack(alignment: .leading, spacing: 3) {
                // One line, smaller if it must: a long name ("TRAININGPEAKS") mustn't break mid-word beside the badge.
                Text(name.uppercased()).font(Theme.mono(20, .black)).labelTracking(2).foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.6)
                Text(subtitle).font(Theme.body(13, .medium)).foregroundStyle(Theme.dim)
            }
            Spacer(minLength: 0)
            Text(connected ? "CONNECTED" : "NOT CONNECTED")
                .font(Theme.mono(10, .black)).labelTracking(1).lineLimit(1).minimumScaleFactor(0.7)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .foregroundStyle(connected ? Color.black : Theme.dim)
                .background(Capsule().fill(connected ? AnyShapeStyle(Theme.lime) : AnyShapeStyle(Theme.faint)))
        }
        .neonCard(color)
        .accessibilityElement(children: .combine)
    }
}

/// The big button that starts a sign-in, in the service's own colour.
struct ServiceButton: View {
    let title: String
    let busyTitle: String
    let symbol: String
    let color: Color
    let busy: Bool
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if busy { ProgressView().tint(.white) } else { Image(systemName: symbol).font(.system(size: 15, weight: .bold)) }
                Text(busy ? busyTitle : title).font(Theme.mono(15, .black)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 15)
            .foregroundStyle(.white)
            .background(Capsule().fill(color.opacity(enabled ? 1 : 0.35)))
            .shadow(color: color.opacity(enabled ? 0.5 : 0), radius: 12)
            .contentShape(Capsule())
        }
        .buttonStyle(PressScale())
        .disabled(busy || !enabled)
    }
}

/// Disconnecting: an outlined button in the warning colour.
struct ServiceDisconnect: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(role: .destructive, action: action) {
            Text(title).font(Theme.mono(13, .heavy)).frame(maxWidth: .infinity).padding(.vertical, 12)
                .foregroundStyle(Theme.magenta)
                .overlay(Capsule().strokeBorder(Theme.magenta.opacity(0.6)))
                .contentShape(Capsule())
        }
        .buttonStyle(PressScale())
    }
}

/// Why the last try didn't work, in a card of its own that can be dismissed.
struct ServiceError: View {
    @Binding var message: String?

    var body: some View {
        if let message {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.orange)
                Text(message).font(Theme.body(13, .medium)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                CloseX(label: tr("Dismiss")) { withAnimation(.snappy) { self.message = nil } }
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.orange.opacity(0.12)))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.orange.opacity(0.55)))
            .transition(.opacity)
            .accessibilityIdentifier("serviceError")
        }
    }
}

/// A numbered step in setting a service up.
struct ServiceStep<Content: View>: View {
    let n: Int
    let content: Content

    init(_ n: Int, @ViewBuilder _ content: () -> Content) {
        self.n = n
        self.content = content()
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(verbatim: Format.integer(n)).font(Theme.mono(12, .black)).foregroundStyle(.black)
                .frame(width: 22, height: 22).background(Circle().fill(Theme.cyan))
            content.font(Theme.body(13, .medium)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// A text field on a service page.
struct ServiceField<Content: View>: View {
    let content: Content

    init(@ViewBuilder _ content: () -> Content) { self.content = content() }

    var body: some View {
        content
            .font(Theme.body(15, .medium)).foregroundStyle(.white)
            .padding(.horizontal, 14).padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.faint))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.violet.opacity(0.4)))
    }
}

/// One thing a service does for you, with its icon.
struct ServiceBullet: View {
    let symbol: String
    let text: String
    let color: Color

    init(_ symbol: String, _ text: String, color: Color) {
        self.symbol = symbol
        self.text = text
        self.color = color
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol).font(.system(size: 12, weight: .bold)).foregroundStyle(color).frame(width: 18)
            Text(text).font(Theme.body(13, .medium)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Spotify

struct SpotifySettingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.webAuthenticationSession) private var webAuth
    @State private var clientID = ""
    @State private var busy = false
    @State private var message: String?

    @State private var copied = false

    private static let spotifyGreen = Color(hex: 0x1DB954)

    var body: some View {
        let spotify = app.spotify
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ServiceHeader(name: "Spotify", subtitle: spotify.isConnected ? tr("Your music, controlled from the ride") : tr("Play your own music as you ride"),
                              symbol: "music.note", color: Self.spotifyGreen, connected: spotify.isConnected)
                if spotify.isConnected {
                    VStack(alignment: .leading, spacing: 14) {
                        Label("Spotify connected", systemImage: "checkmark.seal.fill").font(Theme.body(16, .bold)).foregroundStyle(Theme.lime)
                        SpotifyMiniPlayer(compact: false)
                        Text("Playback control needs Spotify Premium. Bikar controls the Spotify app on your phone; start Spotify once so it's the active player.")
                            .font(Theme.body(12, .medium)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                        ServiceDisconnect(title: tr("Disconnect Spotify")) { spotify.disconnect() }
                    }
                    .neonCard(Theme.lime)
                } else {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("YOUR SPOTIFY APP").font(Theme.mono(12, .black)).labelTracking(2).foregroundStyle(Theme.neon)
                        Text("You need Spotify Premium. Spotify asks each rider to make a small app of their own on its website, once. Or skip this: play music in any app, and it carries on while you ride.")
                            .font(Theme.body(14, .medium)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
                        ServiceStep(1) { Link("Open developer.spotify.com/dashboard", destination: URL(string: "https://developer.spotify.com/dashboard")!).foregroundStyle(Theme.cyan) }
                        ServiceStep(2) { Text("Sign in and choose **Create app**. Any name and description will do.", comment: "Spotify set-up: 'Create app' is a button on Spotify's website (in English).") }
                        ServiceStep(3) {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Paste this as the Redirect URI. If it asks which APIs you'll use, choose **Web API**. Then save.", comment: "Spotify set-up: 'Redirect URI' and 'Web API' are on Spotify's website (in English).")
                                Button {
                                    UIPasteboard.general.string = SpotifyService.redirectURI
                                    copied = true
                                } label: {
                                    Label { Text(verbatim: SpotifyService.redirectURI) } icon: { Image(systemName: copied ? "checkmark" : "doc.on.doc") }
                                        .font(Theme.mono(12, .bold)).foregroundStyle(copied ? Theme.lime : Theme.cyan)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(tr("Copy the Redirect URI", comment: "Spotify set-up: the button that copies the address to paste on Spotify's website."))
                            }
                        }
                        ServiceStep(4) { Text("Open the app's **Settings** on Spotify's website, copy its Client ID, paste it here and connect. No secret is needed.") }
                        ServiceField { TextField("Client ID", text: $clientID).textInputAutocapitalization(.never).autocorrectionDisabled() }
                        ServiceButton(title: tr("Connect Spotify"), busyTitle: tr("Opening Spotify…"), symbol: "link", color: Self.spotifyGreen,
                                      busy: busy, enabled: !clientID.isEmpty) { Task { await connect() } }
                        ServiceError(message: $message)
                    }
                    .neonCard(Self.spotifyGreen)
                }
            }
            .padding(16)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.bg.ignoresSafeArea())
        .fontDesign(.rounded)
        .neonTitle(tr("Spotify"))
        .onAppear { clientID = spotify.clientID; spotify.startPolling() }
        .onDisappear { spotify.stopPolling() }
    }

    private func connect() async {
        let spotify = app.spotify
        spotify.clientID = clientID
        guard let url = spotify.makeAuthorizeURL() else { return }
        busy = true
        defer { busy = false }
        do {
            // The browser's own session, as for Strava: sign-in popups (Google, Apple, Facebook) hang in a private one.
            let callback = try await webAuth.authenticate(using: url, callbackURLScheme: SpotifyService.callbackScheme,
                                                          preferredBrowserSession: .shared)
            try await spotify.completeAuthorization(callback)
            message = nil
            // The screen's own onAppear already counted it: start the poll for that, not as another screen
            // (which no onDisappear would ever stop).
            spotify.resumePolling()
        } catch let e as ASWebAuthenticationSessionError where e.code == .canceledLogin {
            message = nil
        } catch {
            message = error.localizedDescription
        }
    }
}

// MARK: - Strava

struct StravaSettingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.webAuthenticationSession) private var webAuth
    @State private var clientID = ""
    @State private var secret = ""
    @State private var busy = false
    @State private var message: String?
    /// Showing the bring-your-own-app form rather than the one-tap button.
    @State private var ownApp = false

    /// Strava's own orange, for its button (as Strava's brand guidelines ask).
    private static let stravaOrange = Color(hex: 0xFC4C02)

    var body: some View {
        @Bindable var app = app
        let strava = app.strava
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ServiceHeader(name: "Strava", subtitle: strava.isConnected ? tr("Your rides go to Strava") : tr("Send your rides to Strava"),
                              symbol: "figure.outdoor.cycle", color: Self.stravaOrange, connected: strava.isConnected)
                if strava.isConnected {
                    VStack(alignment: .leading, spacing: 14) {
                        Label("Connected as \(strava.athleteName ?? tr("you", comment: "Strava settings: Connected as you, when Strava gave no name."))", systemImage: "checkmark.seal.fill")
                            .font(Theme.body(16, .bold)).foregroundStyle(Theme.lime)
                        Toggle(isOn: $app.settings.stravaAutoUpload) {
                            Text("Upload every ride automatically").font(Theme.body(15, .semibold)).foregroundStyle(.white)
                        }
                        .tint(Self.stravaOrange)
                        Text(app.settings.stravaAutoUpload
                             ? "Every ride you save goes up as soon as it ends."
                             : "Off: Bikar asks after each ride you save whether it goes to Strava.")
                            .font(Theme.body(12)).foregroundStyle(Theme.dim)
                        VStack(alignment: .leading, spacing: 7) {
                            ServiceBullet("map", tr("Uploaded as a Virtual Ride, with the map you rode and its climbing", comment: "Strava settings: Virtual Ride is Strava's name for the activity type (use Strava's own word in your language)."), color: Self.stravaOrange)
                            ServiceBullet("bolt.heart.fill", tr("Power, cadence and heart rate, and the race result in the description"), color: Self.stravaOrange)
                            ServiceBullet("building.columns.fill", tr("London rides drawn on London's streets; Velora sits out in the Atlantic", comment: "Strava settings: Velora is the name of Bikar's island map."), color: Self.stravaOrange)
                            ServiceBullet("arrow.up.doc.fill", tr("Upload any ride by hand from its results page, too"), color: Self.stravaOrange)
                        }
                        ServiceDisconnect(title: tr("Disconnect Strava")) { strava.disconnect() }
                    }
                    .neonCard(Theme.lime)
                } else if !ownApp {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Connect once and Bikar can upload your rides. It only adds rides to your Strava; it never reads your activities.")
                            .font(Theme.body(14, .medium)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
                        ServiceButton(title: tr("Connect with Strava"), busyTitle: tr("Opening Strava…"), symbol: "link", color: Self.stravaOrange,
                                      busy: busy, enabled: true) { Task { await connect() } }
                            .accessibilityIdentifier("stravaConnect")
                        ServiceError(message: $message)
                        Text("Strava limits how many riders can connect to Bikar for now. If it says the limit is reached, you can still put a ride on Strava: tap .FIT under Export ride on its results, then upload the file at strava.com/upload.",
                             comment: "Strava settings: under Connect with Strava. 'Export ride' and .FIT are on a ride's results.")
                            .font(Theme.body(12, .medium)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                        Text("Strava opens so you can sign in and say yes. Bikar's sign-in helper on bikar.app finishes the sign-in; your rides themselves go straight to Strava.")
                            .font(Theme.body(12, .medium)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                        Button { ownApp = true; message = nil } label: {
                            Label("Use your own Strava API app instead", systemImage: "key.fill").font(Theme.mono(12, .bold)).foregroundStyle(Theme.cyan)
                        }
                        .buttonStyle(.plain)
                    }
                    .neonCard(Self.stravaOrange)
                } else {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("YOUR OWN STRAVA APP").font(Theme.mono(12, .black)).labelTracking(2).foregroundStyle(Theme.neon)
                        Text("For riders with a paid Strava subscription: Strava asks for one before it lets you make an API app. You only set it up once.")
                            .font(Theme.body(14, .medium)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
                        ServiceStep(1) { Link("Open strava.com/settings/api", destination: URL(string: "https://www.strava.com/settings/api")!).foregroundStyle(Theme.cyan) }
                        ServiceStep(2) { Text("Create an app: any name and website, and set **Authorization Callback Domain** to `localhost`.") }
                        ServiceStep(3) { Text("Copy its Client ID and Client Secret here, then connect.") }
                        ServiceField { TextField("Client ID", text: $clientID).keyboardType(.numberPad) }
                        ServiceField {
                            SecureField(strava.usesOwnApp ? "Client Secret (saved)" : "Client Secret", text: $secret)
                                .textInputAutocapitalization(.never).autocorrectionDisabled()
                        }
                        ServiceButton(title: tr("Connect Strava"), busyTitle: tr("Opening Strava…"), symbol: "link", color: Self.stravaOrange,
                                      busy: busy, enabled: !(clientID.isEmpty && !strava.usesOwnApp)) { Task { await connect() } }
                        ServiceError(message: $message)
                        Button {
                            strava.forgetOwnApp()
                            clientID = ""; secret = ""; message = nil
                            ownApp = false
                        } label: {
                            Label("Use Bikar's Strava app", systemImage: "arrow.uturn.backward").font(Theme.mono(12, .bold)).foregroundStyle(Theme.cyan)
                        }
                        .buttonStyle(.plain)
                    }
                    .neonCard(Theme.violet)
                }
                // Screenshots to Photos (Strava only lets its partners add photos for you).
                VStack(alignment: .leading, spacing: 10) {
                    Toggle(isOn: $app.settings.saveRideShots) {
                        Label("Save ride screenshots to Photos", systemImage: "photo.on.rectangle.angled")
                            .font(Theme.body(15, .semibold)).foregroundStyle(.white)
                    }
                    .tint(Theme.cyan)
                    Text("Bikar takes three screenshots of each ride (early on, halfway and at the end) and adds them to Photos, so you can put them on the activity in Strava's app. Strava only lets its partners add photos for you.")
                        .font(Theme.body(12, .medium)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                }
                .neonCard(Theme.cyan)
            }
            .padding(16)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.bg.ignoresSafeArea())
        .fontDesign(.rounded)
        .neonTitle(tr("Strava"))
        .onAppear {
            clientID = strava.clientID
            ownApp = strava.usesOwnApp
        }
    }

    private func connect() async {
        let strava = app.strava
        if ownApp {
            if !clientID.isEmpty { strava.clientID = clientID }
            if !secret.isEmpty { strava.clientSecret = secret }
            guard strava.usesOwnApp else { message = tr("Add your Client ID and Secret first."); return }
        }
        busy = true
        defer { busy = false }
        do {
            let url = try await strava.authorizeURL()
            // The browser's own session, not a private one: a rider already signed in to Strava goes straight to
            // Authorize, and "Sign in with Google" (a popup) hangs on a blank accounts.google.com page in a private one.
            let callback = try await webAuth.authenticate(using: url, callbackURLScheme: StravaService.callbackScheme,
                                                          preferredBrowserSession: .shared)
            try await strava.completeAuthorization(callback)
            message = nil
            secret = ""
        } catch let e as ASWebAuthenticationSessionError where e.code == .canceledLogin {
            message = nil
        } catch {
            message = error.localizedDescription
        }
    }
}
