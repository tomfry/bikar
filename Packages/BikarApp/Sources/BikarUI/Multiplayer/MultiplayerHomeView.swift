import SwiftUI
import BikarCore
import BikarApp

/// Solo or with others: the one big choice on the home screen.
struct PlayModeSwitch: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        HStack(spacing: 6) {
            option(.solo, tr("SOLO", comment: "Home screen: the switch between riding alone and with others. One short word."), "cpu",
                   tr("Race the machines", comment: "Home screen: under SOLO on the switch. Very short."))
            option(.together, tr("WITH OTHERS", comment: "Home screen: the switch between riding alone and with others. Very short."), "person.3.fill",
                   tr("Peer to peer, no servers", comment: "Home screen: under WITH OTHERS on the switch. Very short."))
        }
        .padding(5)
        .background(Capsule().fill(Color.black.opacity(0.45)))
        .overlay(Capsule().strokeBorder(Theme.violet.opacity(0.6)))
        .accessibilityIdentifier("playMode")
    }

    private func option(_ mode: PlayMode, _ title: String, _ symbol: String, _ sub: String) -> some View {
        let on = app.playMode == mode
        return Button {
            withAnimation(.snappy) { app.playMode = mode }
        } label: {
            VStack(spacing: 2) {
                // Always one line and never cut off ("WITH OTHE…"), however narrow the switch (between the wordmark and
                // the buttons on an iPad in portrait, an iPhone mini): the icon goes first, then the words get smaller,
                // and last they shrink to whatever fits. Never wider than the room it's given: insisting on its full
                // width would push the iPad's whole home screen off to the right.
                ViewThatFits(in: .horizontal) {
                    Label(title, systemImage: symbol).font(Theme.mono(14, .black)).fixedSize()
                    Text(title).font(Theme.mono(14, .black)).fixedSize()
                    Text(title).font(Theme.mono(12, .black)).fixedSize()
                    Text(title).font(Theme.mono(11, .black)).lineLimit(1).minimumScaleFactor(0.5)
                }
                Text(sub).font(Theme.body(10, .medium)).opacity(0.75)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .foregroundStyle(on ? Color.black : .white)
            .background(Capsule().fill(on ? AnyShapeStyle(mode == .solo ? AnyShapeStyle(Theme.sunset) : AnyShapeStyle(Theme.cyan)) : AnyShapeStyle(Color.clear)))
        }
        .buttonStyle(PressScale())
        .accessibilityIdentifier(mode == .solo ? "modeSolo" : "modeTogether")
    }
}

/// Everything on the home screen when you're riding with others. On a wide iPad the home screen shows
/// it in two columns: what you can ride (`.rides`) on the left; who you are and the network (`.rider`),
/// then your records and the series (`.records`), on the right.
struct MultiplayerHome: View {
    @Environment(AppModel.self) private var app
    enum Part { case all, rider, rides, records }
    var part: Part = .all

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            if part == .all || part == .rider {
                IdentityCard()
                NetworkCard()
            }
            if part == .all || part == .rides {
                if let gate = app.net.gate {
                    // Riding with others is off on this version: say why, and how to get back on.
                    NetworkGateCard(gate: gate)
                } else {
                    // Before your first few races: a practice race with a coach.
                    if app.mp.races < 3 { PracticeRaceCard() }
                    EventsCard()
                    FreeRideCard()
                    Button { app.privateRace = PrivateRaceRequest() } label: {
                        Label("Private race with friends", systemImage: "person.2.badge.key.fill")
                            .font(Theme.mono(14, .bold)).frame(maxWidth: .infinity).padding(.vertical, 14)
                    }
                    .buttonStyle(PressScale())
                    .foregroundStyle(.white)
                    .neonCard(Theme.magenta, padding: 4)
                    .accessibilityIdentifier("privateRace")
                }
            }
            if part == .all || part == .records {
                RecordsCard()
                SeriesCard()
            }
        }
    }
}

// MARK: - Identity

extension RiderCategory {
    /// Each category's colour on badges.
    var color: Color {
        switch self {
        case .a: Theme.magenta
        case .b: Theme.orange
        case .c: Theme.cyan
        case .d: Theme.lime
        }
    }
}

/// Your name, flag and racing category, with what moves you up. Opens the name sheet by itself the first time,
/// until you've chosen a name.
struct IdentityCard: View {
    @Environment(AppModel.self) private var app
    @State private var editing = false

    var body: some View {
        let status = app.racing
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                Text(FlagChoice.emoji(app.mp.flag)).font(.system(size: 44))
                VStack(alignment: .leading, spacing: 3) {
                    Text(app.mp.isSet ? NameRules.tidy(app.mp.name) : tr("Choose your name")).font(Theme.mono(20, .black)).foregroundStyle(.white)
                    // Your W/kg (FTP over weight), then what the rankings know of you: "3.21 W/KG · 40–49 · MAN".
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(tr("\(Format.number(app.profile.wattsPerKg, decimals: 2)) W/KG", comment: "Your card: watts per kilogram (FTP over weight). %@ is the number, 3.21. A short label in capitals.")).font(Theme.mono(14, .black)).foregroundStyle(Theme.cyan)
                        Text(identityDetail).font(Theme.mono(10, .bold)).labelTracking(1.2).foregroundStyle(Theme.dim)
                    }
                    .lineLimit(1).minimumScaleFactor(0.8)
                    .accessibilityElement(children: .combine)
                    HStack(spacing: 10) {
                        Label(Format.integer(app.mp.thumbsReceived), systemImage: "hand.thumbsup.fill")
                        Label(Format.integer(app.mp.races), systemImage: "flag.checkered")
                        Label(Format.integer(app.mp.podiums), systemImage: "trophy.fill")
                        if let id = app.net.identity { Text("ID \(id.shortID)") }
                    }
                    .font(Theme.mono(11, .bold)).foregroundStyle(Theme.dim)
                }
                Spacer()
                Button { editing = true } label: {
                    Text("Edit").font(Theme.mono(12, .bold)).foregroundStyle(Theme.cyan)
                        .padding(14).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(-14)
            }
            CategoryProgress(status: status)
        }
        .neonCard(Theme.cyan, padding: 14)
        .sheet(isPresented: $editing) {
            NavigationStack { IdentitySheet() }
                .macScaled()
                .sheetSizing(page: false)
                .presentationBackground(Theme.bg)
        }
        .onChange(of: editing) { _, on in OpenPages.shared.sheet = on }
        .onChange(of: OpenPages.shared.closings) { editing = false }
        .task { if !app.mp.isSet { try? await Task.sleep(for: .milliseconds(300)); editing = true } }
        // A promotion (here or on another device), or a new age band, goes out on your card straight away.
        .onChange(of: status) { app.net.refreshCard(profile: app.profile, mp: app.mp, kit: app.progress.progress.kit) }
        .onChange(of: app.profile) { app.net.refreshCard(profile: app.profile, mp: app.mp, kit: app.progress.progress.kit) }
    }

    /// "· 40–49": your age band as riders see it, if you've given a year of birth.
    private var identityDetail: String {
        var parts: [String] = []
        if let b = app.profile.ageBand() { parts.append(b.title) }
        return parts.map { "· " + $0 }.joined(separator: " ")
    }
}

/// Your racing category, big, and the two ways up: podium points in its races, or a strong enough 20 minutes.
struct CategoryProgress: View {
    let status: CategoryStatus

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            CategoryBadge(category: status.category, size: 64)
            VStack(alignment: .leading, spacing: 5) {
                if let points = status.pointsLine {
                    Text(points.inCapitals).font(Theme.mono(11, .heavy)).foregroundStyle(.white)
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Theme.faint)
                            Capsule().fill(status.category.color).frame(width: max(6, g.size.width * status.fraction))
                        }
                    }
                    .frame(height: 8)
                    if let power = status.powerLine {
                        Text(power).font(Theme.body(12, .medium)).foregroundStyle(Theme.dim)
                    }
                } else {
                    Text("THE TOP CATEGORY").font(Theme.mono(11, .heavy)).foregroundStyle(.white)
                    Text("You race the strongest riders. \(status.points) podium points in Cat A.", comment: "Your card, in the top category: %lld is your podium points. Cat A is the top racing category.")
                        .font(Theme.body(12, .medium)).foregroundStyle(Theme.dim)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(status.summary)
        .accessibilityIdentifier("categoryProgress")
    }
}

/// "CAT C" in its colour.
struct CategoryBadge: View {
    let category: RiderCategory
    var size: CGFloat = 64

    var body: some View {
        VStack(spacing: -size * 0.06) {
            Text("CAT").font(Theme.mono(size * 0.17, .black)).labelTracking(2)
            Text(category.rawValue).font(Theme.mono(size * 0.62, .black))
        }
        .foregroundStyle(.black)
        .frame(width: size, height: size)
        .background(RoundedRectangle(cornerRadius: size * 0.22).fill(category.color))
        .shadow(color: category.color.opacity(0.6), radius: 8)
        .accessibilityLabel("Category \(category.rawValue)")
    }
}

struct IdentitySheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var flag = ""
    @State private var search = ""
    /// "Delete my rider ID" tapped: asking whether they're sure.
    @State private var deletingID = false

    var body: some View {
        @Bindable var app = app
        let problem = NameRules.check(name)
        let renaming = NameRules.tidy(name) != NameRules.tidy(app.mp.name) && app.mp.isSet
        List {
            Section {
                TextField("Your name", text: $name).font(Theme.mono(18, .bold)).textInputAutocapitalization(.words).autocorrectionDisabled()
                if let problem, !name.isEmpty { Text(problem.message).font(Theme.body(12)).foregroundStyle(Theme.orange) }
                if renaming && !app.mp.canRename {
                    Text("You can change your name once a week.").font(Theme.body(12)).foregroundStyle(Theme.orange)
                }
            } header: { ListHeading(tr("Name")) } footer: {
                Text("Other riders see your name and flag. No links or handles. Names can be reported, and anyone can hide yours on their own phone.")
            }
            .listRowBackground(Theme.panel)
            Section(header: ListHeading(tr("Flag"))) {
                TextField("Search", text: $search)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHGrid(rows: [GridItem(.fixed(44)), GridItem(.fixed(44)), GridItem(.fixed(44))], spacing: 8) {
                        ForEach(FlagChoice.all.filter { search.isEmpty || $0.title.localizedCaseInsensitiveContains(search) || $0.name.localizedCaseInsensitiveContains(search) }) { f in
                            Button { flag = f.code } label: {
                                Text(f.emoji).font(.system(size: 28)).frame(width: 46, height: 42)
                                    .background(RoundedRectangle(cornerRadius: 8).fill(flag == f.code ? Theme.cyan.opacity(0.35) : Theme.faint))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(f.title)
                        }
                    }
                }
                .frame(height: 150)
                Text(FlagChoice.find(flag).title).font(Theme.body(13)).foregroundStyle(Theme.dim)
            }
            .listRowBackground(Theme.panel)
            Section {
                Picker("Show names", selection: $app.mp.showNames) {
                    ForEach(MultiplayerProfile.ShowNames.allCases) { Text($0.title).tag($0) }
                }
                Toggle("Follow the wheel ahead", isOn: $app.mp.followWheel)
                Toggle("Run bots for my races", isOn: Binding(get: { app.mp.hostsBots }, set: { app.mp.hostBots = $0 }))
            } header: { ListHeading(tr("Riding")) } footer: {
                Text("Following the wheel moves you into the slipstream of the rider ahead. Steer and it lets go for a few seconds.\n\nRace pens are filled to 12 with bots. Bikar Servers fill them first; if none has, riders' own devices fill the rest, on Wi-Fi only. Bots your device runs never count towards your own category points.")
            }
            .listRowBackground(Theme.panel)
            if !app.net.moderation.hiddenByMe.isEmpty {
                Section(header: ListHeading(tr("Hidden riders"))) {
                    ForEach(Array(app.net.moderation.hiddenByMe).sorted(), id: \.self) { key in
                        HStack {
                            Text("Rider \(Data(hex: key).map(Identity.shortID) ?? key.prefix(4).uppercased())")
                            Spacer()
                            Button("Show again") { app.net.unhide(key) }.font(Theme.body(13))
                        }
                    }
                }
                .listRowBackground(Theme.panel)
            }
            Section {
                Link("Contact the moderators", destination: URL(string: "mailto:\(ModerationBook.contactEmail)")!)
                Button("Delete my rider ID", role: .destructive) { deletingID = true }
                    .accessibilityIdentifier("deleteRiderID")
            } footer: {
                Text("Riding with others shares your name, flag, kit, category, rounded weight, your age band if you've given a year of birth (never the year itself), and live ride data (power, speed, cadence, position) with other riders, and your IP address with the riders you connect to. Results you've already shared can't be recalled.")
            }
            .listRowBackground(Theme.panel)
        }
        .scrollContentBackground(.hidden)
        .bikarDialog(tr("Delete your rider ID?", comment: "Your rider: the dialog's title before the rider's ID and record for riding with others are deleted."), isPresented: $deletingID,
                     message: tr("Your rider key, your name and flag, your races, podiums, wins and series points, your race records and the list of riders you've hidden are all deleted. They can't be brought back.",
                                 comment: "Your rider: the dialog before deleting the rider ID, saying what is lost.")) {
            BikarDialogButton(tr("Delete my rider ID"), role: .destructive) {
                app.net.deleteIdentity()
                app.mp = MultiplayerProfile()
                (name, flag) = ("", "")
            }
            BikarDialogButton(tr("Keep it"), role: .cancel) {}
        }
        .neonTitle(tr("Your rider"))
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    var m = app.mp
                    if NameRules.tidy(name) != NameRules.tidy(m.name) { m.nameSince = Date().timeIntervalSince1970 }
                    m.name = NameRules.tidy(name)
                    m.flag = flag
                    app.mp = m
                    dismiss()
                }
                .disabled(problem != nil || (renaming && !app.mp.canRename))
            }
        }
        .onAppear {
            name = app.mp.name
            flag = app.mp.flag
        }
    }
}

// MARK: - Network

struct NetworkCard: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let s = app.net.snapshot
        let n = app.net.counts()
        HStack(spacing: 12) {
            Circle().fill(app.net.isRunning ? (s.connected > 0 ? Theme.lime : Theme.yellow) : Theme.dim).frame(width: 10, height: 10)
                .shadow(color: Theme.lime.opacity(0.8), radius: s.connected > 0 ? 6 : 0)
            VStack(alignment: .leading, spacing: 2) {
                if app.net.makingIdentity {
                    Text("Making your rider ID…").font(Theme.mono(13, .bold))
                } else if !app.net.isRunning {
                    Text("Offline").font(Theme.mono(13, .bold))
                } else if s.connected == 0 {
                    // "Connecting…", "Looking for riders…", or what's wrong: no internet, or a network that blocks it.
                    Text(s.health.headline).font(Theme.mono(13, .bold)).foregroundStyle(s.health.isProblem ? Theme.orange : .white)
                        .accessibilityIdentifier("netHeadline")
                } else {
                    // "12 riders online · 40 bots": people first, then the bots keeping the roads busy.
                    Text(n.bots > 0 ? tr("\(n.people) riders online · \(n.bots) bots", comment: "Riding with others: people online, then bots riding. Two counts.")
                         : tr("\(n.people) riders online", comment: "Riding with others: how many people are online."))
                        .font(Theme.mono(13, .bold))
                }
                Text(detail(s)).font(Theme.body(11, .medium)).foregroundStyle(Theme.dim)
            }
            Spacer()
        }
        .foregroundStyle(.white)
        .neonCard(Theme.lime, padding: 12)
    }

    private func detail(_ s: NetSnapshot) -> String {
        guard app.net.isRunning else { return tr("Your ghost still rides with you.", comment: "Riding with others, offline: your recorded ride (ghost) still rides alongside you.") }
        // Something wrong, or nobody linked yet: say what it means. Otherwise, how you're connected.
        if s.connected == 0 || s.health.nat == .strict {
            return s.health.isProblem ? tr("\(s.health.advice) Your ghost still rides with you.", comment: "Riding with others: %@ is advice about the network, then this sentence.") : s.health.advice
        }
        var parts: [String] = [s.health.headline, s.health.relayedLinks > 0
            ? tr("\(s.health.directLinks) direct, \(s.health.relayedLinks) relayed", comment: "Riding with others: links to other riders, direct and through a relay. Two counts. Short.")
            : tr("\(s.health.directLinks) direct", comment: "Riding with others: links straight to other riders. Short.")]
        let lan = s.peers.filter { $0.connected && $0.onLAN }.count
        if lan > 0 { parts.append(tr("\(lan) on this Wi-Fi", comment: "Riding with others: riders on the same Wi-Fi network. Short.")) }
        if s.health.ipv6 { parts.append("IPv6") }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Events

/// What's on. Each race runs one race per category on the same road: yours unless you choose to race up.
/// Before a first race: a short practice race against bots, with a coach explaining each part of it.
struct PracticeRaceCard: View {
    @Environment(AppModel.self) private var app
    @State private var pairing = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "graduationcap.fill").font(.system(size: 22, weight: .bold)).foregroundStyle(Theme.yellow).frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text("NEW TO RACING?").font(Theme.mono(13, .black)).foregroundStyle(.white)
                Text("Ride a short practice race against bots first. A coach talks you through the start, the draft, attacks and the sprint. It doesn't count for anything. For more options (laps, format, power-ups), choose Race in Solo.")
                    .font(Theme.body(11, .medium)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
            }
            .layoutPriority(1)
            Spacer(minLength: 4)
            CapsuleButton(title: tr("PRACTISE"), fill: AnyShapeStyle(Theme.yellow)) {
                // No bike yet: connect one first, rather than a button that does nothing.
                guard app.hub.isConnected else { return pairing = true }
                app.startMultiplayer(.practice(map: EventCalendar.homeMaps.last ?? MapLibrary.multiplayerIDs.first ?? "", category: app.racing.category))
            }
            .accessibilityIdentifier("practiceRace")
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.yellow.opacity(0.1)))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.yellow.opacity(0.5)))
        .bikeAndSensors(isPresented: $pairing, app: app)
    }
}

/// A small capsule at the end of a card (JOIN, PRACTISE): all of it is the button, and it's 44 pt tall to a finger.
private struct CapsuleButton: View {
    let title: String
    let fill: AnyShapeStyle
    var ink: Color = .black
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).font(Theme.mono(12, .black)).padding(.horizontal, 12).padding(.vertical, 8)
                .background(Capsule().fill(fill)).foregroundStyle(ink)
                .contentShape(Rectangle().inset(by: -7))
        }
        .buttonStyle(.plain)
        .fixedSize()
    }
}

struct EventsCard: View {
    @Environment(AppModel.self) private var app
    /// Races you've chosen to race up in (event id → category).
    @State private var raceUp: [String: RiderCategory] = [:]
    @State private var pairing = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let soon = EventCalendar.events(around: ctx.date, before: 1, after: 6).filter { $0.start.addingTimeInterval(Double(max($0.minutes, 40) * 60)) > ctx.date }.prefix(6)
            // Specials further off than the next few slots are listed too, so riders can plan for them.
            let later = EventCalendar.upcomingSpecials(after: ctx.date).filter { s in !soon.contains { $0.id == s.id } }
            let events = (Array(soon) + later).sorted { $0.start < $1.start }
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(title: tr("Coming up", comment: "Riding with others: the heading of the race calendar."), trailing: tr("Times are local", comment: "Riding with others: beside Coming up, the times shown are in your time zone. Short."))
                ForEach(events) { e in row(e, now: ctx.date) }
            }
        }
        .bikeAndSensors(isPresented: $pairing, app: app)
    }

    private func row(_ e: EventSpec, now: Date) -> some View {
        let t = e.start.timeIntervalSince(now)
        let joinable = e.isJoinable(at: now)
        // Under way: still joinable as a heat of your own until the next race (or to ride along, with others racing).
        let heat = !joinable && e.allowsHeat(at: now)
        let mine = app.racing.category
        // Your race: your category's, or the one you chose to race up into (never below yours).
        let chosen: RiderCategory? = e.splitsByCategory ? max(raceUp[e.id] ?? mine, mine) : nil
        let race = chosen.map { e.race(for: $0) } ?? e
        let count = app.net.ridersIn(race: race.race64)
        let total = e.splitsByCategory ? app.net.ridersIn(races: e.categoryRaces.map(\.race64)) : count
        return HStack(spacing: 12) {
            Image(systemName: e.special != nil ? "star.fill" : e.mode.symbol).font(.system(size: 18, weight: .bold)).frame(width: 30)
                .foregroundStyle(e.special != nil ? Theme.magenta : e.series != nil ? Theme.yellow : Theme.cyan)
            VStack(alignment: .leading, spacing: 2) {
                Text(e.title).font(Theme.mono(13, .bold)).foregroundStyle(.white)
                Text((e.special != nil ? e.mode.title + " · " : "") + e.subtitle
                     + (e.distanceKm.map { " · \(Format.distance($0 * 1000, app.settings.units, decimals: 0)) \(Format.distanceUnit(app.settings.units))" } ?? ""))
                    .font(Theme.body(11, .medium)).foregroundStyle(Theme.dim)
                if let special = e.special, !special.about.isEmpty {
                    Text(special.about).font(Theme.body(11, .medium)).foregroundStyle(.white.opacity(0.85)).fixedSize(horizontal: false, vertical: true)
                }
                if let link = e.special?.link {
                    Link("More about it", destination: link).font(Theme.mono(10, .bold)).foregroundStyle(Theme.cyan)
                }
                if let chosen {
                    yourRace(e, chosen: chosen, mine: mine)
                } else if e.mode == .chase {
                    Text("One race for all · head start by category").font(Theme.mono(10, .bold)).foregroundStyle(Theme.dim)
                }
                if heat {
                    Label(count == 0 ? tr("Under way: join for your own heat, with bots", comment: "A race on the calendar that's started with nobody in it: you can ride a heat of your own with bots.")
                          : tr("Under way: join to ride along", comment: "A race on the calendar that's started: you can join and ride along."),
                          systemImage: "flag.2.crossed").font(Theme.mono(10, .bold)).foregroundStyle(Theme.violet)
                        .accessibilityIdentifier("heat")
                } else if FieldFill.fills(e), t > -20 {
                    // Nobody skips a race thinking it's empty: bots take the places nobody has.
                    Label("Bots fill it to \(e.splitsByCategory ? FieldFill.serverField : FieldFill.size(e))", systemImage: "cpu").font(Theme.mono(10, .bold)).foregroundStyle(Theme.violet)
                        .accessibilityIdentifier("botsFill")
                }
            }
            // The title column gets its room before the spacer does (the race menu has a fixed width).
            .layoutPriority(1)
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 2) {
                Text(t > 0 ? countdown(t) : (e.mode.isRace ? tr("Started", comment: "Race calendar: a race that has begun. One short word.") : tr("On now", comment: "Race calendar: a group ride that is happening now. Short."))).font(Theme.mono(12, .heavy)).monospacedDigit()
                    .foregroundStyle(t > 0 && t < 600 ? Theme.yellow : .white)
                if total > 0 {
                    // Riders in your race (and in all of the event's races, when they differ).
                    Label(count == total ? Format.integer(count) : "\(Format.integer(count)) · \(Format.integer(total))", systemImage: "person.fill").font(Theme.mono(10, .bold)).foregroundStyle(Theme.lime)
                        .accessibilityLabel(count == total ? "\(count) riders" : "\(count) in your race, \(total) in all")
                }
            }
            .fixedSize()
            CapsuleButton(title: joinable || heat ? tr("JOIN") : tr("SOON"), fill: joinable || heat ? AnyShapeStyle(Theme.cyan) : AnyShapeStyle(Theme.faint),
                          ink: joinable || heat ? .black : Theme.dim) {
                // Open to join, but no bike yet: connect one first, rather than a button that does nothing.
                if app.hub.isConnected { app.startMultiplayer(race) } else { pairing = true }
            }
            .disabled(!(joinable || heat))
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12).fill(e.special != nil ? Theme.magenta.opacity(0.14) : Theme.faint))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(e.special != nil ? Theme.magenta.opacity(0.6) : .clear))
    }

    private func countdown(_ t: Double) -> String {
        let at = Date(timeIntervalSinceNow: t)
        // Beyond today: the day and the time ("Sat 14:00").
        if t > 3600, !Calendar.current.isDateInToday(at) { return Format.date(at, .dateTime.weekday(.abbreviated).hour().minute()) }
        if t > 3600 { return Format.date(at, date: .omitted, time: .shortened) }
        return Format.clock(Double(Int(t)))
    }

    /// "Your race: Cat C", and a menu to race up into a stronger category's race instead.
    @ViewBuilder
    private func yourRace(_ e: EventSpec, chosen: RiderCategory, mine: RiderCategory) -> some View {
        let up = chosen > mine
        let label = Label(up ? tr("Your race: Cat \(chosen.rawValue) · racing up", comment: "Race calendar: you chose a stronger category's race. %@ is the category letter.")
                              : tr("Your race: Cat \(chosen.rawValue)", comment: "Race calendar: the category race you're in. %@ is the category letter (A–D)."),
                          systemImage: up ? "arrow.up.circle.fill" : "flag.checkered")
            .font(Theme.mono(10, .heavy)).foregroundStyle(up ? Theme.orange : chosen.color)
        if mine == .a {
            label
        } else {
            Menu {
                ForEach(mine.raceable, id: \.self) { c in
                    Button(c == mine ? "Cat \(c.rawValue): your category" : "Cat \(c.rawValue): race up") { raceUp[e.id] = c }
                }
            } label: {
                HStack(spacing: 3) {
                    label
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 8, weight: .black)).foregroundStyle(Theme.dim)
                }
                .padding(.vertical, 6)
                .contentShape(Rectangle().inset(by: -8))
            }
            .fixedSize()
            .accessibilityIdentifier("raceUp")
        }
    }
}

// MARK: - Free ride

struct FreeRideCard: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let counts = app.net.ridersByMap()
        VStack(alignment: .leading, spacing: 10) {
            let maps = MapLibrary.rideWithOthers
            SectionHeader(title: tr("Free ride", comment: "Riding with others: the heading of the maps you can ride freely."), trailing: tr("\(maps.count) maps, all loops", comment: "Riding with others: beside Free ride. %lld is the number of maps. Short."))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(maps) { d in
                        let lap = MapLap.of(d)
                        Button { app.mpMapID = d.id } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                MapThumbnail(design: d, color: app.mpMapID == d.id ? Theme.cyan : Theme.violet).frame(width: 140, height: 100)
                                    .accessibilityHidden(true)
                                Text(d.name).font(Theme.mono(11, .bold)).lineLimit(1)
                                HStack(spacing: 6) {
                                    Text(verbatim: "\(Format.distance(lap.length, app.settings.units)) \(Format.distanceUnit(app.settings.units))")
                                    Label(Format.integer(counts[d.index] ?? 0), systemImage: "person.fill").foregroundStyle((counts[d.index] ?? 0) > 0 ? Theme.lime : Theme.dim)
                                }
                                .font(Theme.mono(10, .semibold)).foregroundStyle(Theme.dim)
                            }
                            .padding(8)
                            .frame(width: 156)
                            .background(RoundedRectangle(cornerRadius: 12).fill(app.mpMapID == d.id ? Theme.cyan.opacity(0.15) : Theme.faint))
                            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(app.mpMapID == d.id ? Theme.cyan : .clear))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.white)
                        .accessibilityAddTraits(app.mpMapID == d.id ? .isSelected : [])
                    }
                }
            }
            if let d = MapLibrary.find(app.mpMapID) {
                Text(d.blurb).font(Theme.body(12, .medium)).foregroundStyle(Theme.dim)
                HStack {
                    let n = app.net.counts(map: d.index)
                    Text(n.people + n.bots == 0 ? tr("Nobody on this map right now.")
                         : tr("On this map: \(n.people) people · \(n.bots) bots", comment: "Free ride: who's riding the chosen map. Two counts: people, then bots."))
                        .font(Theme.body(11, .medium)).foregroundStyle(Theme.dim)
                    Spacer()
                    if MultiplayerSession.loadGhost(d.id) != nil {
                        Button("Race my ghost") { app.freeRide(d.id, ghost: true) }.font(Theme.mono(11, .bold)).foregroundStyle(Theme.magenta)
                    }
                }
            }
        }
    }
}

// Private races: `PrivateRacePage`.

// MARK: - Records and series

struct RecordsCard: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let list = app.net.records[app.mpMapID] ?? []
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: tr("Lap records", comment: "Riding with others: the heading of the fastest laps on the chosen map."), trailing: MapLibrary.find(app.mpMapID)?.name)
            if list.isEmpty {
                Text("No laps recorded yet. Ride a clean lap (no shortcuts or power-ups) and yours will be the one to beat.")
                    .font(Theme.body(12, .medium)).foregroundStyle(Theme.dim)
            }
            ForEach(Array(list.prefix(5).enumerated()), id: \.element.id) { i, r in
                HStack {
                    Text(Format.integer(i + 1)).font(Theme.mono(13, .black)).frame(width: 22).foregroundStyle(i == 0 ? Theme.yellow : Theme.dim)
                    Text(FlagChoice.emoji(r.flag))
                    Text(app.net.moderation.display(key: Data(hex: r.key) ?? Data(), name: r.name)).font(Theme.mono(13, .bold))
                    Text(r.category).font(Theme.mono(10, .bold)).foregroundStyle(Theme.cyan)
                    Spacer()
                    Text(Format.clock(r.lapTime)).font(Theme.mono(13, .bold)).monospacedDigit()
                }
                .foregroundStyle(.white)
            }
        }
    }
}

struct SeriesCard: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let stage = EventCalendar.events(around: Date(), before: 0, after: 48).first { $0.series != nil }
        let series = stage?.series ?? ""
        let results = app.net.seriesResults[series] ?? [:]
        var table: [String: (name: String, flag: String, points: Int)] = [:]
        for (k, r) in results {
            guard let place = r.place else { continue }
            let key = String(k.split(separator: "|").first ?? "")
            guard !app.net.moderation.isBarred(key: key) else { continue }
            let name = app.net.moderation.display(key: Data(hex: key) ?? Data(), name: r.name)
            table[key] = (name, r.flag, (table[key]?.points ?? 0) + max(0, 26 - place))
        }
        let leaders = table.values.sorted { $0.points > $1.points }.prefix(3)
        return VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: tr("Weekly series", comment: "Riding with others: the heading of this week's series of races and its points."), trailing: series)
            if let stage {
                Text("Stage \(stage.stage ?? 1): \(stage.mode.title), \(stage.subtitle) · \(Format.date(stage.start, date: .abbreviated, time: .shortened))")
                    .font(Theme.body(12, .medium)).foregroundStyle(Theme.dim)
            }
            Text("Your points this week: \(app.mp.seriesPoints[series] ?? 0)").font(Theme.mono(13, .bold)).foregroundStyle(Theme.yellow)
            ForEach(Array(leaders.enumerated()), id: \.offset) { i, l in
                Text("\(i + 1). \(FlagChoice.emoji(l.flag)) \(l.name) · \(l.points) pts").font(Theme.mono(12, .semibold)).foregroundStyle(.white)
            }
            Text("Seven stages a week at 19:00 UTC. Finish to score; the points table builds from the signed results your phone has seen.")
                .font(Theme.body(11, .medium)).foregroundStyle(Theme.dim)
        }
    }
}

// MARK: - Riding with others is off

/// Why this version can't ride with others, from bikar.app's status file: too old (the update fixes it), or paused for
/// everyone. Solo rides are unaffected.
struct NetworkGateCard: View {
    let gate: AppStatus.NetworkGate
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: symbol).font(Theme.mono(15, .black)).foregroundStyle(.white)
            Text(detail).font(Theme.body(13, .medium)).foregroundStyle(.white.opacity(0.9)).fixedSize(horizontal: false, vertical: true)
            if let download {
                Button { openURL(download) } label: {
                    Label("Download the update", systemImage: "arrow.down.circle.fill").font(Theme.mono(13, .bold))
                        .frame(maxWidth: .infinity).padding(.vertical, 10)
                }
                .buttonStyle(PressScale())
                .foregroundStyle(.black)
                .background(Capsule().fill(Theme.cyan))
            }
            Text("Solo rides work as usual.").font(Theme.body(11, .medium)).foregroundStyle(Theme.dim)
        }
        .neonCard(Theme.orange, padding: 14)
        .accessibilityIdentifier("networkGate")
    }

    private var title: String {
        switch gate {
        case .appTooOld, .tooOld: tr("Update to ride with others", comment: "Riding with others is off on this version: the card's title.")
        case .paused(let m): m?.title ?? tr("Riding with others is paused", comment: "Riding with others is switched off for everyone for now: the card's title.")
        }
    }

    private var symbol: String {
        if case .paused = gate { return "pause.circle.fill" }
        return "arrow.down.app.fill"
    }

    private var detail: String {
        switch gate {
        case .appTooOld(let min, _), .tooOld(let min, _):
            return download == nil
                ? tr("Riding with others needs Bikar \(min.text) or later. Update Bikar from where you got it, then come back here.",
                     comment: "Riding with others is off on this version. %@ is a version number, 0.9.2.")
                : tr("Riding with others needs Bikar \(min.text) or later. Update, then come back here.",
                     comment: "Riding with others is off on this version. %@ is a version number, 0.9.2.")
        case .paused(let m):
            return m?.body ?? tr("It's switched off for everyone for now while something is fixed. It'll be back soon.")
        }
    }

    private var download: URL? {
        switch gate {
        case .appTooOld(_, let d), .tooOld(_, let d): d
        case .paused: nil
        }
    }
}
