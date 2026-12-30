import CoreImage.CIFilterBuiltins
import SwiftUI
import BikarCore
import BikarApp

// MARK: - Private races

/// A private race, full screen: make one and share it (a code, a link, a QR code), or join one from a code.
/// Private races are open to everyone, and start when everyone in the pen is ready, or once enough riders are in.
/// (Codes for a set time, made by older versions or `bikar code`, still join.)
///
/// Any map can have one: Bikar's own, or one you've added, whose code also carries the map's ID and whose link says
/// where friends can download it (AGENTS.md, "Sharing it"). Joining a race on a map you haven't got offers to download
/// it from there, checks it's the race's map, and asks (with the warning for a map Bikar hasn't checked) before adding
/// it and taking you to the pen.
struct PrivateRacePage: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    var incoming: String?
    /// The link the page was opened from, with its map's ID and download address.
    var link: RaceLink.Parts? = nil
    /// The route to make the race on, if the page was opened for one (the Map gallery's "Race friends on it").
    var initialMap: String? = nil

    enum Tab: String, CaseIterable, Identifiable {
        case make, join
        var id: String { rawValue }
        var title: String {
            self == .make ? tr("MAKE A RACE", comment: "Private race: the tab for making a race. Short, in capitals.")
                : tr("JOIN WITH A CODE", comment: "Private race: the tab for joining a friend's race. Short, in capitals.")
        }
        var symbol: String { self == .make ? "flag.checkered" : "qrcode.viewfinder" }
    }

    enum Start: String, CaseIterable, Identifiable {
        case ready, riders, organiser
        var id: String { rawValue }
    }

    @State private var tab: Tab = .make
    @State private var mode: RideMode = .scratch
    /// The map the race is on: the calendar's second home map to begin with (maps.json's `calendar.home`).
    @State private var mapID = EventCalendar.homeMaps.last ?? MapLibrary.multiplayerIDs.first ?? ""
    @State private var laps = 3
    @State private var start: Start = .ready
    @State private var riders = 4
    @State private var code: String?
    @State private var joinCode = ""
    /// Where friends can download the map, for a race on a map you've added: https, or empty.
    @State private var downloadAddress = ""
    /// The added map's file, ready to share with its race.
    @State private var mapFile: URL?
    @State private var fetch: Fetch = .idle
    /// The map's download, stopped if the page closes.
    @State private var fetching: Task<Void, Never>?
    /// Bike & sensors, opened from here: a race can't be joined without a bike.
    @State private var pairing = false

    /// Fetching a race's map from where its maker said.
    enum Fetch {
        case idle
        case downloading(host: String)
        case failed(String)
        /// Downloaded and checked: waiting for the rider's yes.
        case ready(RaceMapDownload.Fetched)
    }

    private static let madeRace = "madeRace"
    static let modes = RideMode.allCases.filter { $0 != .ghost && $0 != .freeRide }

    private var design: RouteDesign? { MapLibrary.find(mapID) }
    /// The maps a race can be set on: every one but those ridden and never raced (`RouteDesign.racing`: the Tour of Velora).
    private var racedMaps: [RouteDesign] { MapLibrary.multiplayer.filter(\.racing) }
    /// Whether a private race can be made on a map: one you've added (its code carries the map's ID), or one raced with others
    /// whose number fits in a code. A map downloaded from the status file is numbered past that: its code would name another.
    static func canRace(_ id: String) -> Bool {
        guard let d = MapLibrary.find(id), d.racing else { return false }
        return MapLibrary.isCustom(id) || (MapLibrary.isMultiplayer(id) && PrivateCode.carries(mapIndex: d.index))
    }
    /// The map you've added that the chosen route is on (nil on Bikar's own maps).
    private var addedMap: CustomMaps.Installed? { app.customMaps.map(for: mapID) }
    /// The download address given, if it's one.
    private var address: URL? { RaceLink.downloadAddress(downloadAddress) }
    private var addressProblem: String? {
        downloadAddress.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || address != nil ? nil
            : tr("A download address starts with https:// (or leave it empty).", comment: "Private race: the address typed isn't a web address. Keep https:// as it is.")
    }
    /// Everything the code is made from: change any of it and the code made before no longer describes the race.
    private var settings: String { "\(mode.rawValue)|\(mapID)|\(laps)|\(start.rawValue)|\(riders)" }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    tabs
                    if tab == .make { make } else { join }
                }
                .padding(16)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
            // The race made is at the foot of the page: up it comes.
            .onChange(of: code) { _, made in
                guard made != nil else { return }
                Task {
                    try? await Task.sleep(for: .milliseconds(120))
                    withAnimation(.snappy) { proxy.scrollTo(Self.madeRace, anchor: .top) }
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        // Always in reach: a race as it's set up when the page opens is one tap away.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if tab == .make, code == nil {
                BigButton(title: tr("MAKE THE CODE", comment: "Private race: the button that makes the race's code. Short, in capitals."), symbol: "qrcode") { makeCode() }
                    .accessibilityIdentifier("makeCode")
                    .frame(maxWidth: 728)
                    .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 4)
                    .frame(maxWidth: .infinity)
                    .background(LinearGradient(colors: [Theme.bg.opacity(0), Theme.bg], startPoint: .top, endPoint: .center).ignoresSafeArea())
            }
        }
        .bikeAndSensors(isPresented: $pairing, app: app)
        .background(Theme.bg)
        .navigationTitle("Private race")
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .top, spacing: 0) { PageHeader(title: tr("Private race", comment: "The private race page's title (also the name of its button)."), subtitle: tr("Race your friends", comment: "The private race page: under its title. Short.")) { dismiss() } }
        .onAppear {
            if let incoming {
                tab = .join
                joinCode = incoming
            }
            if let initialMap, MapLibrary.find(initialMap) != nil { mapID = initialMap }
            if !Self.canRace(mapID), let first = racedMaps.first { mapID = first.id }
        }
        .onChange(of: settings) { code = nil }
        // An added map: the address it came from, if it came from a race's link.
        .onChange(of: mapID) {
            downloadAddress = addedMap.flatMap { app.customMaps.origin(of: $0.id) }?.absoluteString ?? ""
            mapFile = nil
        }
        .onDisappear { fetching?.cancel() }
        .onChange(of: joinCode) { if case .downloading = fetch {} else { fetch = .idle } }
        // These dialogs close before they run the button tapped (`BikarDialog`), so closing one leaves what it asks about
        // to its buttons (a tap outside is Cancel).
        .bikarDialog(fetchedTitle, isPresented: Binding(get: { fetched != nil }, set: { _ in }), message: fetched.map(fetchedMessage)) {
            BikarDialogButton(tr("Add map and join", comment: "Private race: add the downloaded map, then join the race. A button."), role: .primary) { addFetched() }
            BikarDialogButton(tr("Cancel"), role: .cancel) { fetch = .idle }
        }
        // A map file opened while the page is up (a friend's, AirDropped while you wait to join their race) is asked
        // about here, as the map screen would.
        .bikarDialog(app.customMaps.pending.map { tr("Add \($0.name)?", comment: "Asks before adding a map file. %@ is the map's name.") } ?? "",
                     isPresented: Binding(get: { app.customMaps.pending != nil && !app.mapsOpen }, set: { _ in }),
                     message: app.customMaps.pending.map(pendingMessage)) {
            BikarDialogButton(tr("Add map", comment: "A button: add the map file to your maps."), role: .primary) { app.customMaps.confirm() }
            BikarDialogButton(tr("Cancel"), role: .cancel) { app.customMaps.pending = nil }
        }
        .bikarDialog(app.customMaps.failureIsSetAside ? tr("Hidden maps") : tr("Couldn't add this map"), isPresented: Binding(get: { app.customMaps.failure != nil && !app.mapsOpen }, set: { if !$0 { app.customMaps.failure = nil } }),
                     message: app.customMaps.failure) {
            BikarDialogButton(tr("OK"), role: .cancel) { app.customMaps.failure = nil }
        }
    }

    private var tabs: some View {
        HStack(spacing: 10) {
            ForEach(Tab.allCases) { t in
                let on = tab == t
                Button { withAnimation(.snappy) { tab = t } } label: {
                    VStack(spacing: 6) {
                        Image(systemName: t.symbol).font(.system(size: 18 * Theme.textScale, weight: .bold))
                        Text(t.title).font(Theme.mono(12, .heavy)).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                    .foregroundStyle(on ? .black : .white)
                    .background(RoundedRectangle(cornerRadius: 12).fill(on ? Theme.cyan : Theme.faint))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(on ? .clear : Theme.cyan.opacity(0.3)))
                }
                .buttonStyle(PressScale())
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier("privateTab_\(t.rawValue)")
            }
        }
    }

    // MARK: Make

    @ViewBuilder private var make: some View {
        SectionHeader(title: tr("The race", comment: "Private race: the heading over the kinds of race to choose from."))
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150 * Theme.textScale), spacing: 10)], spacing: 10) {
            ForEach(Self.modes) { m in ModeTile(mode: m, selected: mode == m) { withAnimation(.snappy) { mode = m } } }
        }
        Text(mode.blurb).font(Theme.body(13, .medium)).foregroundStyle(Theme.dim)

        SectionHeader(title: tr("The map", comment: "Private race: the heading over the maps to choose from."),
                      trailing: tr("\(racedMaps.count) TO CHOOSE FROM", comment: "Private race: beside The map, how many maps there are. Short, in capitals."))
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                // Lazy: each tile draws its route, and only the ones on screen need to.
                LazyHStack(spacing: 10) {
                    ForEach(racedMaps) { d in
                        MapTile(design: d, selected: mapID == d.id, dimmed: false, resolvedName: nil) { withAnimation(.snappy) { mapID = d.id } }
                            .id(d.id)
                    }
                }
                .padding(.vertical, 4)
            }
            .onAppear { proxy.scrollTo(mapID, anchor: .center) }
        }
        let added = app.customMaps.installed
        if !added.isEmpty {
            SectionHeader(title: tr("Your maps", comment: "Private race: the heading over the maps you've added."),
                          trailing: tr("\(added.count) MAPS", comment: "Private race: beside Your maps, how many you've added. Short, in capitals."))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(added) { m in
                        ForEach(m.routes) { r in
                            if let d = MapLibrary.find(r.id) {
                                MapTile(design: d, selected: mapID == d.id, dimmed: false, resolvedName: nil, detail: m.name.uppercased()) {
                                    withAnimation(.snappy) { mapID = d.id }
                                }
                            }
                        }
                    }
                }
                .padding(.vertical, 4)
            }
        }
        if let design { MapPreviewCard(design: design, laps: mode.isRace ? laps : 0) }
        if let m = addedMap { mapFileCard(m) }

        if mode.isRace {
            StepperCard(title: tr("LAPS", comment: "Private race: the number of laps, set with − and +. Short, in capitals."), value: Format.integer(laps), detail: design.map { lapsDetail($0) } ?? "",
                        canDown: laps > 1, canUp: laps < 40, down: { laps -= 1 }, up: { laps += 1 })
        }

        SectionHeader(title: tr("The start", comment: "Private race: the heading over the ways a race can start."))
        StartOption(symbol: "checkmark.circle.fill", title: tr("WHEN EVERYONE IS READY", comment: "Private race: a way to start. In capitals."), selected: start == .ready,
                    detail: tr("Everyone warms up in the pen and presses Ready. Ten seconds after the last one does, you're off.", comment: "Private race: how this start works. Ready is the button in the pen.")) {
            withAnimation(.snappy) { start = .ready }
        } stepper: { EmptyView() }
        StartOption(symbol: "person.3.fill", title: tr("WHEN RIDERS HAVE JOINED", comment: "Private race: a way to start. In capitals."), selected: start == .riders,
                    detail: tr("Starts once the \(Format.ordinal(riders)) rider is in the pen, or sooner if everyone there is ready.", comment: "Private race: how this start works. %@ is an ordinal: 4th.")) {
            withAnimation(.snappy) { start = .riders }
        } stepper: {
            StepperCard(title: tr("RIDERS", comment: "Private race: how many riders start it, set with − and +. Short, in capitals."), value: Format.integer(riders),
                        detail: riders == 2 ? tr("Just the two of you") : tr("You and \(riders - 1) more", comment: "Private race: you and this many other riders."),
                        canDown: riders > 2, canUp: riders < 40, down: { riders -= 1 }, up: { riders += 1 })
        }

        StartOption(symbol: "play.circle.fill", title: tr("WHEN I START IT", comment: "Private race: a way to start, by whoever made the race. In capitals."), selected: start == .organiser,
                    detail: tr("Everyone warms up in the pen and can press Ready, so you can see who's set. You start the race, and ten seconds later you're all off.")) {
            withAnimation(.snappy) { start = .organiser }
        } stepper: { EmptyView() }
            .accessibilityIdentifier("startOrganiser")

        if let code, case .race(let e) = PrivateCode.read(code) {
            let parts = RaceLink.Parts(code: code, mapID: e.mapWad, download: e.mapWad == nil ? nil : address)
            RaceCodeCard(code: code, event: e, parts: parts, mapName: addedMap?.name, mapFile: mapFile,
                         canJoin: joinProblem(e) == nil, problem: joinProblem(e), pair: app.hub.isConnected ? nil : { pairing = true }) { join(e) }
                .id(Self.madeRace)
                .transition(.calm(.scale(scale: 0.95).combined(with: .opacity)))
                .task(id: code) {
                    // The map's file, to go with the race when it's shared (AirDrop it to a friend nearby).
                    if let m = addedMap { mapFile = await app.customMaps.shareableFile(m.id) }
                }
        }
    }

    /// The map you've added: whether Bikar has checked it, and where friends who haven't got it can download it.
    private func mapFileCard(_ m: CustomMaps.Installed) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Label("YOUR MAP · \(m.name.uppercased())", systemImage: "map.fill").font(Theme.mono(11, .heavy)).foregroundStyle(Theme.yellow)
                    .lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 4)
                MapCheckBadge(map: m)
            }
            Text("Friends who haven't got \(m.name) are offered it when they join, from this address. Leave it empty and they'll need the file from you: Share sends it with the race, and AirDrop takes it to a friend nearby.")
                .font(Theme.body(12, .medium)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
            TextField(String(), text: $downloadAddress, prompt: Text("https://… (optional)", comment: "Private race page: the hint in the empty download-address field. Keep https:// as it is.").foregroundStyle(Theme.dim.opacity(0.6)))
                .font(Theme.mono(13, .bold))
                .foregroundStyle(Theme.cyan)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(.horizontal, 12).padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 12).fill(Theme.faint))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.cyan.opacity(0.4)))
                .accessibilityLabel("Where friends download the map")
                .accessibilityIdentifier("mapDownload")
            if let addressProblem { Text(addressProblem).font(Theme.body(12, .medium)).foregroundStyle(Theme.orange) }
        }
        .neonCard(Theme.yellow.opacity(0.5), padding: 14)
    }

    private func makeCode() {
        let map = design?.index ?? 1, raceLaps = mode.isRace ? laps : 0
        // A map you've added: its ID, and the route's place in it.
        let added = design.flatMap { d in
            MapLibrary.customMapID(of: d.id).map { id in (id: id, route: MapLibrary.customRoutes(map: id).firstIndex { $0.id == d.id } ?? 0) }
        }
        guard start == .organiser else {
            let waits = start == .riders ? riders : 0
            withAnimation(.snappy) {
                if let added {
                    code = PrivateCode.makeCustom(mode: mode, mapID: added.id, route: added.route, laps: raceLaps, start: Date(), waitFor: waits)
                } else {
                    code = PrivateCode.make(mode: mode, mapIndex: map, laps: raceLaps, start: Date(), waitFor: waits)
                }
            }
            return
        }
        // Yours to start: the code carries your rider key's mark, so only you can (your key is made now if it isn't yet).
        Task {
            await app.net.ensureIdentity()
            guard let key = app.net.identity?.publicKey else { return }
            withAnimation(.snappy) {
                if let added {
                    code = PrivateCode.makeCustomOrganiserStarts(mode: mode, mapID: added.id, route: added.route, laps: raceLaps, made: Date(), organiserKey: key)
                } else {
                    code = PrivateCode.makeOrganiserStarts(mode: mode, mapIndex: map, laps: raceLaps, made: Date(), organiserKey: key)
                }
            }
        }
    }

    private func lapsDetail(_ d: RouteDesign) -> String {
        laps == 1 ? tr("lap", comment: "Private race: the word under the number of laps when it's 1.") : tr("laps", comment: "Private race: the word under the number of laps.")
    }

    // MARK: Join

    @ViewBuilder private var join: some View {
        SectionHeader(title: tr("Join with a code", comment: "Private race: the heading over the box for a friend's code."))
        // A race on a map someone added has the longer code (31 letters): smaller, so it all shows.
        HStack(spacing: 10) {
            TextField(String(), text: $joinCode, prompt: Text(verbatim: "BK4Q-7MZ9-H2X").foregroundStyle(Theme.dim.opacity(0.6)))
                .font(Theme.mono(joinCode.count > 16 ? 14 : 24, .black))
                .foregroundStyle(Theme.cyan)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .submitLabel(.join)
                .onSubmit { if case .race(let e) = reading, joinProblem(e) == nil { join(e) } }
                .accessibilityLabel(tr("Join with a code", comment: "Private race: the heading over the box for a friend's code."))
                .accessibilityIdentifier("joinCode")
            // The code or the whole link, copied from a friend's message (the system's button, so iOS doesn't ask first).
            PasteButton(payloadType: String.self) { copied in
                guard let text = copied.first else { return }
                Task { @MainActor in joinCode = PrivateCode.found(in: text) }
            }
            .labelStyle(.iconOnly)
            .buttonBorderShape(.capsule)
            .tint(Theme.violet)
            .accessibilityIdentifier("pasteCode")
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.faint))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.cyan.opacity(0.5)))
        Label("Or scan a friend's QR code with your camera.", systemImage: "camera.viewfinder")
            .font(Theme.body(13, .medium)).foregroundStyle(Theme.dim)
        switch reading {
        case .race(let e):
            if let d = e.design { MapPreviewCard(design: d, laps: e.laps) }
            if let m = e.mapWad.flatMap({ id in app.customMaps.installed.first { $0.id == id } }) {
                HStack(spacing: 8) {
                    Text("ON \(m.name.uppercased()), BY \(m.author.uppercased())").font(Theme.mono(10, .heavy)).foregroundStyle(Theme.dim)
                        .lineLimit(1).minimumScaleFactor(0.7)
                    Spacer(minLength: 4)
                    MapCheckBadge(map: m)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(e.title.inCapitals).font(Theme.mono(15, .black)).foregroundStyle(.white)
                Text(e.subtitle).font(Theme.body(13, .medium)).foregroundStyle(Theme.dim)
                Label(PrivateRacePage.startText(e), systemImage: e.waitFor == nil ? "clock.fill" : "checkmark.circle.fill")
                    .font(Theme.mono(12, .heavy)).foregroundStyle(Theme.yellow)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .neonCard(Theme.violet.opacity(0.6), padding: 14)
            if !app.hub.isConnected, joinProblem(e, bike: false) == nil {
                // What's in the way is a bike: the way to connect one, then back here to join.
                BigButton(title: tr("CONNECT YOUR BIKE", comment: "Home screen: the big button when no trainer is connected. Short, in capitals."), symbol: "dot.radiowaves.left.and.right") { pairing = true }
                    .accessibilityIdentifier("joinConnect")
            } else {
                BigButton(title: tr("JOIN THE RACE", comment: "Private race: the button that joins a friend's race. Short, in capitals."), symbol: "flag.checkered") { join(e) }
                    .disabled(joinProblem(e) != nil)
                    .opacity(joinProblem(e) == nil ? 1 : 0.45)
                    .accessibilityIdentifier("joinRace")
            }
            if let p = joinProblem(e) { Text(p).font(Theme.body(13, .medium)).foregroundStyle(Theme.orange) }
        case .needsMap(let invite):
            mapNeeded(invite)
        case .needsNewerApp:
            Text("This race was made with a newer Bikar. Update Bikar to join this race.")
                .font(Theme.body(13, .medium)).foregroundStyle(Theme.orange)
                .accessibilityIdentifier("needsNewerBikar")
        case .invalid:
            if PrivateCode.isComplete(joinCode) || joinCode.contains("://") {
                Text("That code isn't right. Check it with whoever sent it.").font(Theme.body(13, .medium)).foregroundStyle(Theme.orange)
            }
        }
    }

    /// The code in the box, read: with its link's map ID and download address while it's the link's code (or a link
    /// pasted in whole). Read again when a map is added, so a race waiting for its map can be joined once it's here.
    private var reading: PrivateCode.Reading {
        _ = app.customMaps.installed.count
        let typed = joinCode.trimmingCharacters(in: .whitespacesAndNewlines)
        if typed.contains("://") {
            return URL(string: typed).flatMap(RaceLink.parse).map { PrivateCode.read(link: $0) } ?? .invalid
        }
        if let link, typed == link.code { return PrivateCode.read(link: link) }
        return PrivateCode.read(typed)
    }

    /// A race on a map you haven't got: where its maker put it (if they said), to download after you say so, or to ask
    /// them for its file.
    private func mapNeeded(_ invite: RaceInvite) -> some View {
        var race = EventSpec(mode: invite.mode, mapID: "", laps: invite.laps, start: invite.start, isPrivate: true, nonce: invite.nonce)
        race.waitFor = invite.waitFor
        let what = invite.laps > 0 ? tr("\(invite.mode.title) · \(invite.laps) laps", comment: "Private race: the kind of race (%@) and its number of laps.") : invite.mode.title
        return VStack(alignment: .leading, spacing: 12) {
            Label("ON A MAP YOU HAVEN'T GOT", systemImage: "map").font(Theme.mono(12, .heavy)).foregroundStyle(Theme.yellow)
            VStack(alignment: .leading, spacing: 4) {
                Text(what.inCapitals).font(Theme.mono(15, .black)).foregroundStyle(.white)
                Label(PrivateRacePage.startText(race), systemImage: invite.waitFor == nil ? "clock.fill" : "checkmark.circle.fill")
                    .font(Theme.mono(12, .heavy)).foregroundStyle(Theme.yellow)
            }
            Text("This race is on a map someone made or added. Everyone in it rides the same file, so you need it too.")
                .font(Theme.body(13, .medium)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
            // A map that's hidden (by you, or by Bikar's maintainers) isn't offered, from anywhere.
            if let hidden = app.customMaps.refusal(for: invite) {
                Label(hidden, systemImage: "eye.slash.fill")
                    .font(Theme.body(13, .medium)).foregroundStyle(Theme.orange).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("mapHidden")
            } else if let url = invite.download {
                let host = RaceMapDownload.host(url)
                Text("Its maker put it at \(host). Bikar downloads it (up to \(RaceMapDownload.maxBytes >> 20) MB), checks every file in it and that it's this race's map, and shows you who made it before anything is added.")
                    .font(Theme.body(13, .medium)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
                switch fetch {
                case .downloading(let from):
                    HStack(spacing: 10) {
                        ProgressView().tint(Theme.cyan)
                        Text("Downloading from \(from)…").font(Theme.mono(12, .bold)).foregroundStyle(Theme.cyan)
                    }
                    .accessibilityIdentifier("downloadingMap")
                case .failed(let why):
                    Text(why).font(Theme.body(13, .medium)).foregroundStyle(Theme.orange).fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("mapProblem")
                    BigButton(title: tr("TRY AGAIN", comment: "A button: try the download again. Short, in capitals."), symbol: "arrow.clockwise") { download(invite, from: url) }
                default:
                    BigButton(title: tr("GET THE MAP FROM \(host.uppercased())", comment: "Private race: download the race's map. %@ is a web address's host, like EXAMPLE.COM. In capitals."), symbol: "arrow.down.circle.fill") { download(invite, from: url) }
                        .accessibilityIdentifier("getMap")
                }
            } else {
                Text("Its maker didn't say where to download it. Ask them for the map's file (.bikarwad): Share sends it with the race, or they can AirDrop it. Open it in Bikar and add it, and the race is ready to join here.")
                    .font(Theme.body(13, .medium)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("askForMap")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .neonCard(Theme.yellow.opacity(0.6), padding: 14)
    }

    // MARK: Getting a race's map

    private func download(_ invite: RaceInvite, from url: URL) {
        fetch = .downloading(host: RaceMapDownload.host(url))
        let fetcher = RaceMapFetcher.make()
        fetching?.cancel()
        fetching = Task {
            do {
                let f = try await RaceMapDownload.fetch(url, wants: { invite.wants($0) }, fetcher: fetcher)
                // Hidden since the link was read (a newer hide list): not offered.
                if let hidden = app.customMaps.refusal(f.id) { fetch = .failed(hidden) } else { fetch = .ready(f) }
            } catch let f as RaceMapDownload.Failure {
                fetch = .failed(f.message)
            } catch {
                fetch = .failed(tr("The download didn't work: \(error.localizedDescription)", comment: "Private race: downloading the map failed. %@ is the system's reason."))
            }
        }
    }

    private var fetched: RaceMapDownload.Fetched? { if case .ready(let f) = fetch { f } else { nil } }
    private var fetchedTitle: String { fetched.map { tr("Add \($0.report.file?.name ?? tr("this map"))?", comment: "Asks before adding a map file. %@ is the map's name.") } ?? "" }

    /// What the rider says yes to: Bikar's check or the warning, who made it, how big it is and where it's from, and
    /// its routes.
    private func fetchedMessage(_ f: RaceMapDownload.Fetched) -> String {
        let units = app.settings.units
        let routes = f.report.routes.map {
            tr("\($0.name): \(Format.distance($0.lapLength, units)) \(Format.distanceUnit(units)), \(Format.elevation($0.ascent, units)) up",
               comment: "A map's route: its name, its lap's length and unit, and how much it climbs (a height with its unit).")
        }
        let size = Int64(f.bytes).formatted(.byteCount(style: .file).locale(Localizer.shared.locale))
        let author = f.report.file?.author.name ?? tr("someone", comment: "Who made a map, when its file doesn't say.")
        let by = f.report.isSigned
            ? tr("By \(author) (signed). \(size) from \(f.host).", comment: "A downloaded map: who made it (their signature checks), its size and the web address it came from.")
            : tr("By \(author). \(size) from \(f.host).", comment: "A downloaded map: who made it, its size and the web address it came from.")
        return (f.report.checkedByBikar ? tr("Checked by Bikar.") : CustomMaps.warning)
            + "\n\n" + by + " " + routes.joined(separator: " · ")
    }

    private func pendingMessage(_ p: CustomMaps.Pending) -> String {
        let units = app.settings.units
        let routes = p.routes.map {
            tr("\($0.name): \(Format.distance($0.length, units)) \(Format.distanceUnit(units)), \(Format.elevation($0.ascent, units)) up",
               comment: "A map's route: its name, its lap's length and unit, and how much it climbs (a height with its unit).")
        }
        let by = p.signedByAuthor ? tr("By \(p.author) (signed).", comment: "A map file: who made it; their signature checks.")
            : tr("By \(p.author).", comment: "A map file: who made it.")
        return (p.checkedByBikar ? tr("Checked by Bikar.") : CustomMaps.warning)
            + "\n\n" + by + " " + routes.joined(separator: " · ")
    }

    /// The rider said yes: the map is added the way any map is (and where it came from remembered, to offer when they
    /// make a race on it), and then it's into the pen.
    private func addFetched() {
        guard let f = fetched else { return }
        fetch = .idle
        do {
            try app.customMaps.install(f.report, from: f.url)
        } catch {
            fetch = .failed(tr("Couldn't add the map: \(String(describing: error))", comment: "Adding a downloaded map failed. %@ is the reason."))
            return
        }
        if case .race(let e) = reading, joinProblem(e) == nil { join(e) }
    }

    // MARK: Joining

    /// Why you can't join this race now, if you can't.
    private func joinProblem(_ e: EventSpec, bike: Bool = true) -> String? {
        if let map = e.mapWad, let hidden = app.customMaps.refusal(map) { return hidden }
        if bike, !app.hub.isConnected { return tr("Connect your trainer to join.") }
        let t = Date().timeIntervalSince(e.start)
        if e.waitFor != nil {
            return t > EventSpec.waitingCodeLasts ? tr("This code has run out. Ask for a new one.") : nil
        }
        if t < -EventSpec.lobbyOpens {
            return tr("The pen opens ten minutes before the start (\(Format.date(e.start, date: .omitted, time: .shortened))).", comment: "Private race: too early to join. %@ is the start time.")
        }
        return e.isJoinable(at: Date()) ? nil : tr("This race has started.")
    }

    private func join(_ e: EventSpec) {
        app.privateRace = nil
        dismiss()
        app.startMultiplayer(e)
    }

    /// When a race starts, in words.
    static func startText(_ e: EventSpec) -> String {
        if e.organiserStarts { return tr("Starts when whoever made the race starts it") }
        if let n = e.waitFor {
            return n >= 2 ? tr("Starts when \(n) riders are in, or everyone's ready", comment: "Private race: when it starts. %lld is a number of riders.")
                : tr("Starts when everyone's ready")
        }
        return tr("Starts \(Format.date(e.start, date: Calendar.current.isDateInToday(e.start) ? .omitted : .abbreviated, time: .shortened))",
                  comment: "Private race: when it starts. %@ is a time, or a date and time.")
    }
}

// MARK: - Pieces

/// A kind of race to pick.
private struct ModeTile: View {
    let mode: RideMode
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: mode.symbol).font(.system(size: 16 * Theme.textScale, weight: .bold))
                    .foregroundStyle(selected ? .black : Theme.magenta).frame(width: 22 * Theme.textScale)
                Text(mode.title.inCapitals).font(Theme.mono(12, .heavy)).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12).padding(.vertical, 13)
            .foregroundStyle(selected ? .black : .white)
            .background(RoundedRectangle(cornerRadius: 14).fill(selected ? Theme.yellow : Theme.faint))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(selected ? .clear : Theme.violet.opacity(0.5)))
            .shadow(color: selected ? Theme.yellow.opacity(0.35) : .clear, radius: 8)
        }
        .buttonStyle(PressScale())
        .accessibilityLabel(mode.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("raceMode_\(mode.rawValue)")
    }
}

/// The map: its shape, how it rises and falls, and how far the race is. The lap is worked out away from the main
/// thread (the first time for a map it's a moment's work), and the card fills in when it's ready.
struct MapPreviewCard: View {
    @Environment(AppModel.self) private var app
    let design: RouteDesign
    /// 0 for a ride by time.
    let laps: Int

    private struct Info: Sendable {
        var id: String
        var length: Double
        var ascent: Double
        var heights: [Double]
    }
    @State private var info: Info?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(design.name.uppercased()).font(Theme.display(22)).foregroundStyle(Theme.sunset)
                    .lineLimit(1).minimumScaleFactor(0.6)
                Text(design.blurb).font(Theme.body(12, .medium)).foregroundStyle(Theme.dim).lineLimit(2)
            }
            MapThumbnail(design: design, color: Theme.yellow)
                .frame(maxWidth: .infinity).frame(height: 170)
            if let info, info.id == design.id {
                ElevationProfile(heights: info.heights).frame(height: 54)
                let units = app.settings.units, unit = Format.distanceUnit(units).inCapitals
                let metric = units == .metric
                HStack(spacing: 0) {
                    stat(Format.distance(info.length, units), tr("\(unit) A LAP", comment: "A map's card: under the lap's length. %@ is the unit, KM or MI. Short, in capitals."))
                    stat(Format.integer(Int((metric ? info.ascent : info.ascent * 3.28084).rounded())),
                         metric ? tr("M CLIMBED", comment: "A map's card: under the metres climbed in a lap. Short, in capitals.")
                             : tr("FT CLIMBED", comment: "A map's card: under the feet climbed in a lap. Short, in capitals."))
                    if laps > 0 { stat(Format.distance(info.length * Double(laps), units), tr("\(unit) RACE", comment: "A map's card: under the race's length. %@ is the unit, KM or MI. Short, in capitals.")) }
                    if !design.splits.isEmpty {
                        stat(Format.integer(design.splits.count), design.splits.count == 1 ? tr("SPLIT", comment: "A map's card: under the number of places the road splits (1). Short, in capitals.")
                             : tr("SPLITS", comment: "A map's card: under the number of places the road splits. Short, in capitals."))
                    }
                }
            } else {
                ProgressView().tint(Theme.cyan).frame(maxWidth: .infinity).frame(height: 96)
            }
        }
        .neonCard(Theme.violet.opacity(0.6), padding: 14)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("mapPreview")
        .task(id: design.id) {
            let d = design
            info = await Task.detached(priority: .userInitiated) {
                let lap = MapLap.of(d)
                return Info(id: d.id, length: lap.length, ascent: lap.course.ascent, heights: lap.course.elevations)
            }.value
        }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(Theme.mono(18, .black)).foregroundStyle(.white).monospacedDigit()
            Text(label).font(Theme.mono(9, .bold)).labelTracking(1).foregroundStyle(Theme.dim).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
    }
}

/// A lap's heights as a filled line. A flat map stays flat: the scale never goes below 30 m top to bottom.
struct ElevationProfile: View {
    let heights: [Double]

    var body: some View {
        Canvas { ctx, size in
            guard heights.count > 1, let lo = heights.min(), let hi = heights.max() else { return }
            let range: Double = max(hi - lo, 30)
            let w = Double(size.width), h = Double(size.height)
            let last = Double(heights.count - 1)
            let step = max(1, heights.count / max(Int(w), 1))
            var pts: [CGPoint] = []
            for i in stride(from: 0, to: heights.count, by: step) {
                let x: Double = w * Double(i) / last
                let y: Double = h - 2 - (heights[i] - lo) / range * (h - 6)
                pts.append(CGPoint(x: x, y: y))
            }
            var line = Path()
            line.addLines(pts)
            var fill = line
            fill.addLine(to: CGPoint(x: pts.last!.x, y: size.height))
            fill.addLine(to: CGPoint(x: 0, y: size.height))
            fill.closeSubpath()
            ctx.fill(fill, with: .linearGradient(Gradient(colors: [Theme.magenta.opacity(0.5), Theme.violet.opacity(0.05)]),
                                                 startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            ctx.stroke(line, with: .color(Theme.magenta), style: StrokeStyle(lineWidth: 1.6, lineJoin: .round))
        }
        .accessibilityHidden(true)
        .keepsLeftToRight()
    }
}

/// A number to set, with − and +.
private struct StepperCard: View {
    let title: String
    let value: String
    let detail: String
    let canDown: Bool
    let canUp: Bool
    let down: () -> Void
    let up: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Theme.mono(10, .bold)).labelTracking(2).foregroundStyle(Theme.dim)
                Text(detail).font(Theme.body(13, .medium)).foregroundStyle(.white)
            }
            Spacer(minLength: 8)
            round("minus", enabled: canDown, action: down)
            Text(value).font(Theme.mono(28, .black)).foregroundStyle(Theme.yellow).monospacedDigit()
                .frame(minWidth: 52 * Theme.textScale)
                .contentTransition(.numericText())
            round("plus", enabled: canUp, action: up)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.faint))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.violet.opacity(0.4)))
        // One thing to VoiceOver, swiped up and down: "Laps, 3".
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(value)
        .accessibilityAdjustableAction { way in
            switch way {
            case .increment: if canUp { up() }
            case .decrement: if canDown { down() }
            @unknown default: break
            }
        }
    }

    private func round(_ symbol: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button { withAnimation(.snappy) { action() } } label: {
            Image(systemName: symbol).font(.system(size: 16 * Theme.textScale, weight: .black))
                .frame(width: 42 * Theme.textScale, height: 42 * Theme.textScale)
                .foregroundStyle(enabled ? .black : Theme.dim)
                .background(Circle().fill(enabled ? Theme.cyan : Theme.faint))
        }
        .buttonStyle(PressScale())
        .disabled(!enabled)
    }
}

/// One way to start, picked like a radio button; its setting shows when it's picked.
private struct StartOption<Stepper: View>: View {
    let symbol: String
    let title: String
    let selected: Bool
    let detail: String
    let pick: () -> Void
    @ViewBuilder let stepper: () -> Stepper

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button(action: pick) {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                        .font(.system(size: 20 * Theme.textScale, weight: .bold))
                        .foregroundStyle(selected ? Theme.lime : Theme.dim)
                    VStack(alignment: .leading, spacing: 4) {
                        Label(title, systemImage: symbol).font(Theme.mono(13, .heavy)).foregroundStyle(.white)
                        Text(detail).font(Theme.body(12, .medium)).foregroundStyle(Theme.dim)
                            .fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected ? .isSelected : [])
            if selected { stepper() }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16).fill(selected ? Theme.lime.opacity(0.06) : Color.clear))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(selected ? Theme.lime.opacity(0.6) : Theme.violet.opacity(0.35)))
    }
}

/// The app's main-action button: black type on the sunset, full width.
struct BigButton: View {
    let title: String
    var symbol: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if let symbol { Image(systemName: symbol).font(.system(size: 17 * Theme.textScale, weight: .black)) }
                Text(title).font(Theme.mono(18, .black))
            }
            .frame(maxWidth: .infinity).padding(.vertical, 16)
            .foregroundStyle(.black)
            .background(Capsule().fill(Theme.sunset))
            .shadow(color: Theme.magenta.opacity(0.6), radius: 12)
        }
        .buttonStyle(PressScale())
    }
}

/// The race made: its QR code (scanned with a phone's camera, it opens the race in Bikar), the code itself, and
/// ways to send it and to join.
private struct RaceCodeCard: View {
    let code: String
    let event: EventSpec
    /// The code with, on a map you've added, its map's ID and where to download it: what the links carry.
    let parts: RaceLink.Parts
    /// The map you've added that the race is on, and its file to send with it (nil on Bikar's own maps).
    let mapName: String?
    let mapFile: URL?
    let canJoin: Bool
    let problem: String?
    /// Opens Bike & sensors, when there's no bike to join with yet.
    let pair: (() -> Void)?
    let onJoin: () -> Void

    /// What the QR code holds: the link the app opens.
    private var appLink: URL { RaceLink.app(parts) }
    /// What the message carries: the web link, whose page offers the app and the map and opens the race in the app.
    private var webLink: URL { RaceLink.web(parts) }
    private var message: String {
        // Read by a friend, so in your language; the link and the code inside stay exactly as they are.
        var s = tr("Race me on Bikar: \(event.title), \(event.subtitle). \(PrivateRacePage.startText(event)).",
                   comment: "The message that shares a private race: the race's name, its details, and when it starts.")
        if let mapName {
            s += " " + (parts.download != nil ? tr("It's on a map I added, \(mapName), and the link gets it for you.", comment: "The message that shares a private race. %@ is the map's name.")
                : tr("It's on a map I added, \(mapName): open its file (sent with this) in Bikar to add it.", comment: "The message that shares a private race. %@ is the map's name."))
        }
        s += " " + (mapName != nil
            ? tr("Join at \(webLink.absoluteString) or enter the code \(code) in Private race (on the newest Bikar).",
                 comment: "The message that shares a private race: %1$@ is a web link, %2$@ the race's code. Private race is the name of Bikar's page for it.")
            : tr("Join at \(webLink.absoluteString) or enter the code \(code) in Private race.",
                 comment: "The message that shares a private race: %1$@ is a web link, %2$@ the race's code. Private race is the name of Bikar's page for it."))
        return s + " " + tr("Got Bikar? \(appLink.absoluteString)", comment: "The end of the message that shares a private race: %@ is a link that opens the race in Bikar.")
    }

    var body: some View {
        let qr = QRCode.image(appLink.absoluteString)
        VStack(alignment: .leading, spacing: 16) {
            Text("YOUR RACE").font(Theme.mono(11, .bold)).labelTracking(3).foregroundStyle(Theme.neon)
            HStack(alignment: .center, spacing: 16) {
                if let qr {
                    Image(uiImage: qr).interpolation(.none).resizable().scaledToFit()
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 14).fill(.white))
                        .frame(width: 156 * Theme.textScale, height: 156 * Theme.textScale)
                        .accessibilityLabel("QR code for the race")
                }
                VStack(alignment: .leading, spacing: 8) {
                    // A race on a map you've added has the longer code (the map's ID is in it): two lines.
                    Text(code).font(Theme.mono(code.count > 14 ? 16 : 24, .black)).foregroundStyle(Theme.cyan)
                        .lineLimit(code.count > 14 ? 3 : 1).minimumScaleFactor(0.5).textSelection(.enabled)
                        .accessibilityIdentifier("raceCode")
                    Text(verbatim: "\(event.title) · \(event.subtitle)").font(Theme.body(13, .semibold)).foregroundStyle(.white)
                    Label(PrivateRacePage.startText(event), systemImage: event.waitFor == nil ? "clock.fill" : "checkmark.circle.fill")
                        .font(Theme.mono(11, .heavy)).foregroundStyle(Theme.yellow)
                    Text("Friends scan the code with their camera, or type it into Join.")
                        .font(Theme.body(12, .medium)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("LINK").font(Theme.mono(9, .heavy)).labelTracking(2).foregroundStyle(Theme.dim)
                Text(webLink.absoluteString).font(Theme.mono(11, .bold)).foregroundStyle(Theme.cyan)
                    .lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                    .accessibilityIdentifier("raceLink")
                if let mapName {
                    Text(parts.download != nil
                         ? "Friends without \(mapName) get it from your download address when they join. Share sends its file too: AirDrop it to a friend nearby, then they scan the code."
                         : "Friends without \(mapName) need its file: Share sends it with the race, and AirDrop takes it to a friend nearby, who then scans the code.")
                        .font(Theme.body(12, .medium)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack(spacing: 10) {
                Button { share(qr) } label: { shareLabel }
                    .buttonStyle(PressScale())
                    .accessibilityIdentifier("shareRace")
                Button(action: pair ?? onJoin) {
                    Group {
                        if pair == nil { Label("JOIN NOW", systemImage: "flag.checkered") } else {
                            Label(tr("CONNECT YOUR BIKE", comment: "Home screen: the big button when no trainer is connected. Short, in capitals."), systemImage: "dot.radiowaves.left.and.right")
                        }
                    }
                        .font(Theme.mono(14, .black)).lineLimit(1).minimumScaleFactor(0.6)
                        .padding(.horizontal, 10)
                        .frame(maxWidth: .infinity).padding(.vertical, 13)
                        .foregroundStyle(.black)
                        .background(Capsule().fill(Theme.sunset))
                }
                .buttonStyle(PressScale())
                .disabled(!canJoin && pair == nil)
                .opacity(canJoin || pair != nil ? 1 : 0.45)
                .accessibilityIdentifier("joinNow")
            }
            if let problem { Text(problem).font(Theme.body(13, .medium)).foregroundStyle(Theme.orange) }
        }
        .neonCard(Theme.cyan, padding: 16)
    }

    /// The share sheet: the message and the QR code, and on a map you've added its file (AirDrop sends only that; on
    /// Bikar's own maps, the link the app opens).
    private func share(_ qr: UIImage?) {
        var items: [Any] = [RaceShareItem(.message(message), title: tr("Race me on Bikar: \(event.title), \(event.subtitle)", comment: "The top of the share sheet for a private race: its name and details."), icon: qr)]
        if let qr { items.append(RaceShareItem(.qrCode(qr))) }
        if let mapFile {
            items.append(RaceShareItem(.mapFile(mapFile)))
        } else if mapName == nil {
            items.append(RaceShareItem(.appLink(appLink)))
        }
        SharePresenter.present(items)
    }

    private var shareLabel: some View {
        Label("SHARE", systemImage: "square.and.arrow.up").font(Theme.mono(14, .black))
            .frame(maxWidth: .infinity).padding(.vertical, 13)
            .foregroundStyle(Theme.cyan)
            .background(Capsule().fill(Theme.faint))
            .overlay(Capsule().strokeBorder(Theme.cyan.opacity(0.7), lineWidth: 1.5))
    }
}

/// QR codes, drawn on the device (Core Image).
public enum QRCode {
    /// Black on white, each module `scale` pixels (drawn without smoothing, it stays sharp at any size).
    public static func image(_ text: String, scale: CGFloat = 12) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let out = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: scale, y: scale)),
              let cg = CIContext().createCGImage(out, from: out.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}
