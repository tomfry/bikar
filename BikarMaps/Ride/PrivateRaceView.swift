import SwiftUI
import UIKit
import BikarCore
import BikarApp
import BikarUI

/// A private race on the map: pick the route, the kind of race, the laps and the start, and make the race's code, link and
/// QR code, as Bikar's own Private race page does. Friends join from Bikar on their phones by scanning the QR code.
struct PrivateRaceView: View {
    let project: MapProject
    @Environment(Studio.self) private var studio

    @State private var maker = RaceMaker()
    @State private var startKind: StartKind = .ready
    @State private var riders = 4
    @State private var startTime = Date().addingTimeInterval(3600).roundedToQuarterHour
    @State private var downloadAddress = ""
    @State private var race: RaceMade?
    @State private var working = false
    @State private var problem: String?

    enum StartKind: String, CaseIterable, Identifiable {
        case ready, riders, time
        var id: String { rawValue }
        var title: String {
            switch self {
            case .ready: "When everyone is ready"
            case .riders: "When riders have joined"
            case .time: "At a set time"
            }
        }
    }

    /// A race made, with the map it's on as it was then.
    struct RaceMade: Equatable {
        let race: RaceMaker.Race
        let mapID: String?
        let mapName: String
        let routeName: String
        let lapLength: Double
        /// The map's file, to share with the race (nil on Bikar's own maps).
        var file: URL?
        let qr: UIImage?

        static func == (a: RaceMade, b: RaceMade) -> Bool { a.race == b.race && a.file == b.file }
    }

    private var report: MapReport? { project.report }
    private var routes: [MapRouteSummary] { report?.routes ?? [] }
    private var route: MapRouteSummary? { routes.first { $0.id == studio.routeID } ?? routes.first }
    private var isBuiltIn: Bool { if case .builtIn = project.source { true } else { false } }
    private var map: RaceMaker.Map? { report.flatMap { r in route.flatMap { RaceMaker.map(r, routeID: $0.id, builtIn: isBuiltIn) } } }
    private var start: RaceMaker.Start {
        switch startKind {
        case .ready: .ready
        case .riders: .riders(riders)
        case .time: .at(startTime)
        }
    }
    /// Everything the code is made from: change any of it, or the map, and the code made before no longer describes it.
    private var settings: String {
        "\(maker.mode.rawValue)|\(maker.laps)|\(startKind.rawValue)|\(riders)|\(startTime.timeIntervalSince1970)|\(route?.id ?? "")|\(downloadAddress)|\(report?.contentHash?.hex ?? "")"
    }

    var body: some View {
        Form {
            Section {
                Text("Race friends on this map. They join from Bikar on their phones: they scan the QR code with the camera, or open the link, or type the code into Private race.")
                    .foregroundStyle(.secondary)
            }
            if let reason = unavailable {
                Section { Label(reason, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
            }
            // The race made, at the top where it's seen; changing anything below makes way for a new code.
            if let race { RaceCard(made: race, project: project) }
            raceSection
            startSection
            if map?.mapID != nil { downloadSection }
            Section {
                HStack {
                    Button {
                        makeCode()
                    } label: {
                        Label(race == nil ? "Make the Code" : "Make a New Code", systemImage: "qrcode").frame(minWidth: 150)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(map == nil || working || RaceMaker.addressProblem(downloadAddress) != nil || !startIsValid)
                    .help("Make the race's code, link and QR code")
                    if working { ProgressView().controlSize(.small) }
                    Spacer()
                }
                if let problem { Text(problem).foregroundStyle(.red) }
            }
            PublicRaceSection(project: project)
        }
        .formStyle(.grouped)
        .readableWidth()
        .onChange(of: settings) { race = nil; problem = nil }
        // `-maps-race-make`: once the map's check is in.
        .task(id: report?.contentHash) {
            if RideLaunch.makesRace, !RideLaunch.raceMade, map != nil {
                RideLaunch.raceMade = true
                makeCode()
            }
        }
    }

    /// Why this map can't have a private race, if it can't.
    private var unavailable: String? {
        guard let report else { return nil }
        if !report.ok { return "The map has errors, so Bikar won't race on it. Fix them in Check first." }
        if routes.isEmpty { return "The map has no route to race on." }
        if map == nil, isBuiltIn { return "This route of Bikar's isn't one for riding with others. Pick another route." }
        if map == nil { return "This route can't have a private race." }
        return nil
    }

    private var raceSection: some View {
        Section("The race") {
            Picker("Route", selection: Binding(get: { route?.id ?? "" }, set: { studio.routeID = $0 })) {
                ForEach(routes, id: \.id) { r in Text(r.name).tag(r.id) }
            }
            Picker("Kind of race", selection: $maker.mode) {
                ForEach(RaceMaker.modes, id: \.self) { m in Label(m.title, systemImage: m.symbol).tag(m) }
            }
            Text(maker.mode.blurb).font(.callout).foregroundStyle(.secondary)
            if maker.mode.isRace {
                Stepper(value: $maker.laps, in: 1...RaceMaker.maxLaps) {
                    LabeledContent("Laps") {
                        Text("\(maker.laps)" + (route.map { " · " + GalleryCheck.km($0.lapLength * Double(maker.laps)) } ?? ""))
                    }
                }
            }
        }
    }

    private var startSection: some View {
        Section("The start") {
            Picker("Starts", selection: $startKind) {
                ForEach(StartKind.allCases) { k in Text(k.title).tag(k) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
            switch startKind {
            case .ready:
                Text("Everyone warms up in the pen and presses Ready. Ten seconds after the last one does, they're off.")
                    .font(.callout).foregroundStyle(.secondary)
            case .riders:
                Stepper(value: $riders, in: 2...RaceMaker.maxRiders) {
                    LabeledContent("Riders", value: "\(riders)")
                }
                Text("Starts once the \(Self.ordinal(riders)) rider is in the pen, or sooner if everyone there is ready.")
                    .font(.callout).foregroundStyle(.secondary)
            case .time:
                DatePicker("Start", selection: $startTime, in: Date()..., displayedComponents: [.date, .hourAndMinute])
                if !startIsValid { Text("Pick a time from now on.").font(.callout).foregroundStyle(.orange) }
                Text("The pen opens ten minutes before the start.").font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    private var startIsValid: Bool { startKind != .time || startTime > Date() }

    static func ordinal(_ n: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .ordinal
        f.locale = Locale(identifier: "en_GB")
        return f.string(from: NSNumber(value: n)) ?? "\(n)"
    }

    private var downloadSection: some View {
        Section {
            TextField("Download address", text: $downloadAddress, prompt: Text("https://… (optional)"))
                .textFieldStyle(.roundedBorder)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .help("Where you've put the map's .bikarwad on the web, so friends without it can download it")
            if let p = RaceMaker.addressProblem(downloadAddress) { Text(p).foregroundStyle(.orange).font(.callout) }
        } header: {
            Text("Where friends get the map")
        } footer: {
            Text("Friends who haven't got the map are offered it from this address when they join (Bikar checks it's this very map). Leave it empty and they'll need its file from you: Share sends it with the race, and AirDrop takes it to a phone nearby.")
        }
    }

    private func makeCode() {
        problem = nil
        guard let map, let route, let report else { return }
        guard let made = maker.with(start: start).make(on: map, download: RaceMaker.address(downloadAddress)) else {
            problem = "The code couldn't be made."
            return
        }
        guard RaceMaker.verify(made) else {
            problem = "The code didn't read back as this race. Try again."
            return
        }
        let qr = QRCode.image(made.appLink.absoluteString)
        let result = RaceMade(race: made, mapID: map.mapID, mapName: report.file?.name ?? project.name, routeName: route.name,
                              lapLength: route.lapLength, file: nil, qr: qr)
        race = result
        guard map.mapID != nil else { return }
        // The map's file as it is now, to go with the race: its ID is the one in the code.
        working = true
        let wad = project.wad
        let name = result.mapName
        Task {
            defer { working = false }
            do {
                let file = try await MapSharing.packedFile(wad, name: name)
                if race?.race == made { race?.file = file }
            } catch {
                problem = "The map's file couldn't be written: \(error.localizedDescription)"
            }
        }
    }
}

extension RaceMaker {
    func with(start: Start) -> RaceMaker {
        var m = self
        m.start = start
        return m
    }
}

extension Date {
    /// The next quarter of an hour from this time.
    var roundedToQuarterHour: Date {
        let q = 15 * 60.0
        return Date(timeIntervalSince1970: (timeIntervalSince1970 / q).rounded(.up) * q)
    }
}

/// The race made: its QR code, the code, the link, and ways to send it.
struct RaceCard: View {
    let made: PrivateRaceView.RaceMade
    let project: MapProject
    @State private var shareAnchor = AnchorHolder()
    @State private var fileAnchor = AnchorHolder()
    @State private var note: String?
    @State private var copied: String?

    private var race: RaceMaker.Race { made.race }

    var body: some View {
        Section("Your race") {
            HStack(alignment: .top, spacing: 20) {
                if let qr = made.qr {
                    Image(uiImage: qr).interpolation(.none).resizable().scaledToFit()
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 10).fill(.white))
                        .frame(width: 230, height: 230)
                        .contextMenu {
                            Button("Copy QR Code") { UIPasteboard.general.image = qr; flash("QR code copied") }
                        }
                        .accessibilityLabel("QR code for the race")
                        .help("Riders scan this with their phone's camera: it opens the race in Bikar")
                }
                VStack(alignment: .leading, spacing: 10) {
                    Text(race.code)
                        .font(.system(size: race.code.count > 14 ? 17 : 26, weight: .bold, design: .monospaced))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(title).font(.headline)
                    Label(RaceMaker.startText(race.start), systemImage: "flag.checkered")
                    Text(RaceMaker.lasts(race.start)).font(.callout).foregroundStyle(.secondary)
                    Text("Riders scan the QR code with their phone's camera, and it opens the race in Bikar.")
                        .font(.callout).foregroundStyle(.secondary)
                    if let copied { Label(copied, systemImage: "checkmark").foregroundStyle(.green).font(.callout) }
                }
            }
            .padding(.vertical, 6)

            LabeledContent("Link") {
                Text(race.webLink.absoluteString).lineLimit(1).truncationMode(.middle).textSelection(.enabled).foregroundStyle(.secondary)
            }
            HStack(spacing: 10) {
                Button {
                    MapSharing.share(shareItems, from: shareAnchor)
                } label: { Label("Share…", systemImage: "square.and.arrow.up") }
                    .background(ShareAnchor(holder: shareAnchor))
                    .help("Send the race: a message with the link and code, its QR code" + (made.mapID != nil ? ", and the map's file" : ""))
                Button("Copy Link") { UIPasteboard.general.url = race.webLink; UIPasteboard.general.string = race.webLink.absoluteString; flash("Link copied") }
                Button("Copy Code") { UIPasteboard.general.string = race.code; flash("Code copied") }
                Spacer()
            }
            if made.mapID != nil {
                HStack(spacing: 10) {
                    Button {
                        if let f = made.file { MapSharing.share([f], from: fileAnchor) }
                    } label: { Label("AirDrop the Map…", systemImage: "airplayaudio") }
                        .background(ShareAnchor(holder: fileAnchor))
                        .disabled(made.file == nil)
                        .help("Send just the map's .bikarwad (AirDrop it to a phone nearby, then they scan the code)")
                    Button("Open Map in Bikar") { openMap() }
                        .disabled(made.file == nil)
                        .help("Hand the map's file to Bikar on this Mac, to add it there")
                    Button("Open Race in Bikar") { openRace() }
                        .help("Open the race on Bikar's Private race page on this Mac")
                    Spacer()
                }
                Text(made.race.parts.download != nil
                     ? "Friends without \(made.mapName) get it from your download address when they join. AirDrop or Share sends its file too."
                     : "Friends without \(made.mapName) need its file: Share sends it with the race, and AirDrop takes it to a phone nearby, who then scans the code.")
                    .font(.callout).foregroundStyle(.secondary)
                Text("The code names this version of the map (ID \(made.mapID!.prefix(12))…). Change the map and it's a new map: make a new code and share the new file.")
                    .font(.callout).foregroundStyle(.secondary)
            } else {
                Button("Open Race in Bikar") { openRace() }
            }
            if let note { Text(note).foregroundStyle(.orange).font(.callout) }
        }
        // `-maps-race-share`: the share menu once the map's file is ready, for screenshots.
        .task(id: made.file) {
            if LaunchFlags.arguments.contains("-maps-race-share"), made.file != nil, !RideLaunch.shared {
                RideLaunch.shared = true
                try? await Task.sleep(for: .seconds(1))
                MapSharing.share(shareItems, from: shareAnchor)
            }
        }
    }

    private var title: String {
        race.laps > 0 ? "\(race.mode.title) · \(race.laps) lap\(race.laps == 1 ? "" : "s") of \(made.routeName) · \(GalleryCheck.km(made.lapLength * Double(race.laps)))"
            : "\(race.mode.title) · \(made.routeName)"
    }

    /// What Share sends: the message and the QR code everywhere, the map's file too (AirDrop takes only that), or on
    /// Bikar's own maps the link that opens the race.
    private var shareItems: [Any] {
        let message = RaceMaker.message(race, mapName: made.mapName, routeName: made.routeName)
        var items: [Any] = [RaceShareItem(.message(message), title: "Race me on Bikar: \(title)", icon: made.qr)]
        if let qr = made.qr { items.append(RaceShareItem(.qrCode(qr))) }
        if let f = made.file { items.append(RaceShareItem(.mapFile(f))) } else if made.mapID == nil { items.append(RaceShareItem(.appLink(race.appLink))) }
        return items
    }

    private func openMap() {
        guard let f = made.file else { return }
        Task {
            if !(await MapSharing.openInBikar(f)) { note = "Bikar didn't open it. Is Bikar installed on this Mac? You can still share the file to a phone." }
        }
    }

    private func openRace() {
        Task {
            if !(await MapSharing.openRaceInBikar(race.appLink)) { note = "Bikar didn't open the race. Is Bikar installed on this Mac?" }
        }
    }

    private func flash(_ s: String) {
        copied = s
        Task {
            try? await Task.sleep(for: .seconds(2))
            if copied == s { copied = nil }
        }
    }
}

/// The rule for public races, and where this map stands.
struct PublicRaceSection: View {
    let project: MapProject
    @State private var yourKey: Data?

    var body: some View {
        let isBuiltIn: Bool = { if case .builtIn = project.source { true } else { false } }()
        let sig = MapSignature.of(project.report, files: project.files, builtIn: isBuiltIn, yourKey: yourKey)
        Section("Public races") {
            Label {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Only maps checked by Bikar can be in public races.").font(.headline)
                    Text("Bikar's public calendar races on its own maps and on maps its maintainers have ridden and signed (Checked by Bikar). Any map that checks out can have private races, like the one here: they're never on the calendar and earn no category points.")
                        .foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: "globe").foregroundStyle(.secondary)
            }
            LabeledContent("This map") {
                Label(sig.title, systemImage: sig.symbol).foregroundStyle(sig.publicRaces ? .green : .secondary)
            }
            Text(sig.publicRaceText).font(.callout).foregroundStyle(.secondary)
        }
        .task { yourKey = (RideLaunch.testKey ?? AuthorKey.load())?.publicKey }
        .onReceive(NotificationCenter.default.publisher(for: AuthorKey.didChange)) { _ in yourKey = (RideLaunch.testKey ?? AuthorKey.load())?.publicKey }
    }
}
