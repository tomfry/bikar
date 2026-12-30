import AuthenticationServices
import SwiftUI
import BikarCore
import BikarApp

// Settings › Sharing › Apple Health, intervals.icu and TrainingPeaks (Services/AppleHealth.swift,
// Services/IntervalsService.swift, Services/TrainingPeaksService.swift), the card that offers Health's weight to the
// profile, and the list of workouts planned on the rider's calendars. Laid out like the Strava page beside them.

// MARK: - Apple Health

struct HealthSettingsView: View {
    @Environment(AppModel.self) private var app
    @State private var busy = false
    @State private var message: String?

    /// Health's own red, for its button.
    static let healthRed = Color(hex: 0xFF375F)

    var body: some View {
        @Bindable var app = app
        let health = app.health
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ServiceHeader(name: tr("Apple Health", comment: "Apple Health page: its title (the app's name; keep Apple's own name for it in your language)."),
                              subtitle: health.canSave
                                ? tr("Your rides go to Health", comment: "Apple Health page: under the title once Bikar may save rides. Under 40 characters.")
                                : tr("Save your rides to Health", comment: "Apple Health page: under the title before connecting. Under 40 characters."),
                              symbol: "heart.fill", color: Self.healthRed, connected: health.canSave)
                if !health.isAvailable {
                    Text("Health isn't on this device. Rides you save on your iPhone or iPad go to Health from there.",
                         comment: "Apple Health page on a Mac (or a device without Health).")
                        .font(Theme.body(14, .medium)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
                        .neonCard(Theme.violet)
                } else if health.canSave {
                    VStack(alignment: .leading, spacing: 14) {
                        Label { Text("Bikar can save to Health", comment: "Apple Health page: shown once the rider has allowed it.") } icon: {
                            Image(systemName: "checkmark.seal.fill")
                        }
                        .font(Theme.body(16, .bold)).foregroundStyle(Theme.lime)
                        Toggle(isOn: $app.settings.healthAutoSave) {
                            Text("Save every ride automatically", comment: "Apple Health page: the switch that saves each ride as it ends.")
                                .font(Theme.body(15, .semibold)).foregroundStyle(.white)
                        }
                        .tint(Self.healthRed)
                        .accessibilityIdentifier("healthAutoSave")
                        Text(app.settings.healthAutoSave
                             ? tr("Every ride you save goes to Health as soon as it ends.", comment: "Apple Health page: under the switch when it's on.")
                             : tr("Off: save a ride to Health from its results page.", comment: "Apple Health page: under the switch when it's off."))
                            .font(Theme.body(12)).foregroundStyle(Theme.dim)
                        bullets
                        Text("To stop, turn Bikar off in the Health app: your profile picture › Apps › Bikar.",
                             comment: "Apple Health page: how to take the permission back. '›' separates the Health app's menus.")
                            .font(Theme.body(12, .medium)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                    }
                    .neonCard(Theme.lime)
                } else {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Bikar saves each ride to Health as an indoor cycling workout, and reads your weight to keep your profile up to date.",
                             comment: "Apple Health page: what connecting does, before connecting.")
                            .font(Theme.body(14, .medium)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
                        bullets
                        ServiceButton(title: tr("Connect Apple Health", comment: "Apple Health page: the button that asks for permission. Under 26 characters."),
                                      busyTitle: tr("Asking Health…", comment: "Apple Health page: the button while Health's permission sheet is up."),
                                      symbol: "heart.fill", color: Self.healthRed, busy: busy, enabled: true) { Task { await connect() } }
                            .accessibilityIdentifier("healthConnect")
                        ServiceError(message: $message)
                        if health.asked {
                            Text("Health has asked already. If you said no, allow Bikar in the Health app: your profile picture › Apps › Bikar.",
                                 comment: "Apple Health page: once asked and not allowed; Health only shows its sheet once.")
                                .font(Theme.body(12, .medium)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .neonCard(Self.healthRed)
                }
                HealthWeightCard()
            }
            .padding(16)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.bg.ignoresSafeArea())
        .fontDesign(.rounded)
        .neonTitle(tr("Apple Health", comment: "Apple Health page: the navigation title."))
        .task { await app.refreshLinks() }
    }

    private var bullets: some View {
        VStack(alignment: .leading, spacing: 7) {
            ServiceBullet("figure.indoor.cycle", tr("An indoor cycling workout, with its energy and distance",
                                                    comment: "Apple Health page: what's saved, first point."), color: Self.healthRed)
            ServiceBullet("bolt.heart.fill", tr("Heart rate, power, cadence and speed through the ride",
                                                comment: "Apple Health page: what's saved, second point."), color: Self.healthRed)
            ServiceBullet("scalemass.fill", tr("Your weight from Health, offered to your profile when it changes",
                                               comment: "Apple Health page: what's read."), color: Self.healthRed)
        }
    }

    private func connect() async {
        busy = true
        defer { busy = false }
        do {
            try await app.health.requestAccess()
            message = app.health.canSave ? nil
                : tr("Health didn't allow saving workouts. You can allow it in the Health app: your profile picture › Apps › Bikar.",
                     comment: "Apple Health page: after the sheet, when saving wasn't allowed.")
        } catch {
            message = error.localizedDescription
        }
    }
}

/// Health has a newer weight than the profile: use it? On the Apple Health page and at the top of Settings.
struct HealthWeightCard: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        if let kg = app.health.weightOffer(profileKg: app.profile.weightKg), let date = app.health.weight?.date {
            HStack(spacing: 12) {
                Image(systemName: "scalemass.fill").font(.system(size: 20, weight: .bold)).foregroundStyle(HealthSettingsView.healthRed)
                VStack(alignment: .leading, spacing: 2) {
                    Text("WEIGHT FROM HEALTH", comment: "Weight offer card: its heading. Under 24 characters.")
                        .font(Theme.mono(11, .heavy)).foregroundStyle(HealthSettingsView.healthRed)
                    let health = Format.number(kg, decimals: 1), profile = Format.number(app.profile.weightKg, decimals: 1)
                    let day = date.formatted(.dateTime.day().month().locale(Localizer.shared.locale))
                    Text("Health has you at \(health) kg on \(day). Your profile says \(profile) kg.",
                         comment: "Weight offer card: %1$@ is Health's weight, %2$@ the day it was measured (\"12 Nov\"), %3$@ the profile's weight.")
                        .font(Theme.body(12, .medium)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
                    Button { withAnimation(.snappy) { app.health.declineWeight() } } label: {
                        Text("NOT NOW", comment: "Weight offer card: turns it down (this reading isn't offered again).")
                            .font(Theme.mono(10, .heavy)).foregroundStyle(Theme.dim)
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 4)
                    .accessibilityIdentifier("healthWeightDecline")
                }
                Spacer(minLength: 0)
                Button { withAnimation(.snappy) { app.useHealthWeight(kg) } } label: {
                    Text("USE \(Format.number(kg, decimals: 1)) KG", comment: "Weight offer card: the button that sets the profile's weight. %@ is the weight. Under 14 characters.")
                        .font(Theme.mono(12, .heavy)).foregroundStyle(.black).lineLimit(1).minimumScaleFactor(0.7)
                        .padding(.horizontal, 12).padding(.vertical, 9)
                        .background(Capsule().fill(HealthSettingsView.healthRed))
                }
                .buttonStyle(PressScale())
                .accessibilityIdentifier("healthWeightUse")
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 14).fill(HealthSettingsView.healthRed.opacity(0.08)))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(HealthSettingsView.healthRed.opacity(0.45)))
        }
    }
}

// MARK: - intervals.icu

struct IntervalsSettingsView: View {
    @Environment(AppModel.self) private var app
    @State private var apiKey = ""
    @State private var athleteID = ""
    @State private var busy = false
    @State private var fetching = false
    @State private var message: String?
    @State private var fetchNote: String?

    private static let color = Theme.cyan

    var body: some View {
        @Bindable var app = app
        let icu = app.intervals
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ServiceHeader(name: "intervals.icu",
                              subtitle: icu.isConnected
                                ? tr("Your rides go to intervals.icu", comment: "intervals.icu page: under the title once connected. Under 40 characters.")
                                : tr("Send rides, fetch planned workouts", comment: "intervals.icu page: under the title before connecting. Under 40 characters."),
                              symbol: "chart.xyaxis.line", color: Self.color, connected: icu.isConnected)
                if icu.isConnected {
                    connected
                    planned
                    ServiceDisconnect(title: tr("Disconnect intervals.icu", comment: "intervals.icu page: the button that forgets the key.")) {
                        app.disconnectIntervals()
                        apiKey = ""; athleteID = ""; message = nil; fetchNote = nil
                    }
                } else {
                    connectForm
                }
            }
            .padding(16)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.bg.ignoresSafeArea())
        .fontDesign(.rounded)
        .neonTitle("intervals.icu")
    }

    private var connected: some View {
        @Bindable var app = app
        let icu = app.intervals
        return VStack(alignment: .leading, spacing: 14) {
            Label {
                if let name = icu.athleteName {
                    Text("Connected as \(name)", comment: "intervals.icu page: %@ is the rider's name on intervals.icu.")
                } else {
                    Text("Connected", comment: "intervals.icu page: connected, when the site gave no name.")
                }
            } icon: { Image(systemName: "checkmark.seal.fill") }
            .font(Theme.body(16, .bold)).foregroundStyle(Theme.lime)
            .accessibilityIdentifier("intervalsConnected")
            Toggle(isOn: $app.settings.intervalsAutoUpload) {
                Text("Upload every ride automatically", comment: "intervals.icu page: the switch that uploads each ride as it ends.")
                    .font(Theme.body(15, .semibold)).foregroundStyle(.white)
            }
            .tint(Self.color)
            Text(app.settings.intervalsAutoUpload
                 ? tr("Every ride you save goes up as soon as it ends.", comment: "intervals.icu page: under the switch when it's on.")
                 : tr("Off: upload a ride from its results page.", comment: "intervals.icu page: under the switch when it's off."))
                .font(Theme.body(12)).foregroundStyle(Theme.dim)
            VStack(alignment: .leading, spacing: 7) {
                ServiceBullet("doc.fill", tr("Uploaded as a FIT file: power, heart rate, cadence, speed and the climbing",
                                             comment: "intervals.icu page: what's uploaded."), color: Self.color)
                ServiceBullet("arrow.up.doc.fill", tr("Upload any ride by hand from its results page, too",
                                                      comment: "intervals.icu page: second point."), color: Self.color)
                ServiceBullet("key.fill", tr("Your API key stays in this device's Keychain and goes only to intervals.icu",
                                             comment: "intervals.icu page: where the key is kept."), color: Self.color)
            }
        }
        .neonCard(Theme.lime)
    }

    /// The workouts on the rider's intervals.icu calendar, fetched into Your workouts (listed with TrainingPeaks' too).
    private var planned: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("PLANNED WORKOUTS", comment: "intervals.icu and TrainingPeaks pages: heading over the calendar's workouts.")
                .font(Theme.mono(12, .black)).labelTracking(2).foregroundStyle(Theme.neon)
            Text("Fetch the bike workouts on your intervals.icu calendar for the next two weeks. They go in Workouts › Your workouts, ready to ride in ERG.",
                 comment: "intervals.icu page: what fetching planned workouts does. 'Workouts › Your workouts' is Bikar's own menu.")
                .font(Theme.body(13, .medium)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
            ServiceButton(title: tr("Get planned workouts", comment: "intervals.icu and TrainingPeaks pages: the button that fetches the calendar. Under 26 characters."),
                          busyTitle: tr("Fetching…", comment: "intervals.icu and TrainingPeaks pages: the button while fetching."),
                          symbol: "calendar", color: Self.color, busy: fetching, enabled: true) { Task { await fetch() } }
                .accessibilityIdentifier("intervalsFetch")
            if let fetchNote {
                Text(fetchNote).font(Theme.body(12, .medium)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
            }
            ServiceError(message: $message)
            PlannedWorkoutRows()
        }
        .neonCard(Self.color)
    }

    private var connectForm: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("YOUR INTERVALS.ICU KEY", comment: "intervals.icu page: heading over the sign-in form.")
                .font(Theme.mono(12, .black)).labelTracking(2).foregroundStyle(Theme.neon)
            Text("intervals.icu connects with an API key of your own. It's one-time.",
                 comment: "intervals.icu page: before the steps.")
                .font(Theme.body(14, .medium)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
            ServiceStep(1) {
                Link(destination: IntervalsICU.settingsPage) { Text(verbatim: "intervals.icu/settings") }.foregroundStyle(Theme.cyan)
            }
            ServiceStep(2) {
                Text("Under **Developer Settings**, copy your **Athlete ID** and **API Key** (make a key if there isn't one).",
                     comment: "intervals.icu page, step 2. 'Developer Settings', 'Athlete ID' and 'API Key' are labels on intervals.icu's settings page.")
            }
            ServiceStep(3) {
                Text("Paste them here and connect. The key stays in this device's Keychain and goes only to intervals.icu.",
                     comment: "intervals.icu page, step 3.")
            }
            ServiceField {
                TextField(text: $athleteID) { Text("Athlete ID (i123456)", comment: "intervals.icu page: placeholder for the athlete ID field.") }
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .accessibilityIdentifier("intervalsAthlete")
            }
            ServiceField {
                SecureField(text: $apiKey) { Text("API key", comment: "intervals.icu page: placeholder for the API key field.") }
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .accessibilityIdentifier("intervalsKey")
            }
            ServiceButton(title: tr("Connect intervals.icu", comment: "intervals.icu page: the button that checks the key and saves it. Under 26 characters."),
                          busyTitle: tr("Checking…", comment: "intervals.icu page: the button while the key is checked."),
                          symbol: "link", color: Self.color, busy: busy, enabled: !apiKey.isEmpty && !athleteID.isEmpty) { Task { await connect() } }
                .accessibilityIdentifier("intervalsConnect")
            ServiceError(message: $message)
        }
        .neonCard(Theme.violet)
    }

    private func connect() async {
        busy = true
        defer { busy = false }
        do {
            try await app.intervals.connect(apiKey: apiKey, athleteID: athleteID)
            apiKey = ""
            message = nil
        } catch {
            message = error.localizedDescription
        }
    }

    private func fetch() async {
        fetching = true
        defer { fetching = false }
        do {
            let got = try await app.fetchPlannedWorkouts()
            message = nil
            if got.added == 0 && got.skipped == 0 {
                fetchNote = tr("Nothing planned for the next two weeks.", comment: "intervals.icu and TrainingPeaks pages: after fetching an empty calendar.")
            } else if got.skipped > 0 {
                fetchNote = tr("Some workouts have no power targets (heart rate or pace only), so Bikar left them out.",
                               comment: "intervals.icu page: after fetching, when some workouts couldn't be read.")
            } else {
                fetchNote = nil
            }
        } catch {
            message = error.localizedDescription
        }
    }
}

// MARK: - Planned workouts, from every calendar

extension PlannedSource {
    /// Its colour on Bikar's pages (not the service's own marks).
    var color: Color {
        switch self {
        case .intervals: Theme.cyan
        case .trainingPeaks: TrainingPeaksSettingsView.color
        }
    }
}

/// The workouts fetched from the rider's calendars, intervals.icu's and TrainingPeaks' together, in date order, each
/// with its day and where it came from.
struct PlannedWorkoutRows: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        ForEach(app.plannedWorkouts) { p in
            let w = p.workout
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: p.day.isEmpty ? "" : IntervalsService.dayTitle(p.day))
                        .font(Theme.mono(11, .heavy)).foregroundStyle(p.source.color).lineLimit(1).minimumScaleFactor(0.7)
                    Text(verbatim: p.source.name.uppercased())
                        .font(Theme.mono(8, .heavy)).labelTracking(1).foregroundStyle(Theme.dim).lineLimit(1).minimumScaleFactor(0.6)
                }
                .frame(width: 92, alignment: .leading)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: w.name).font(Theme.body(14, .semibold)).foregroundStyle(.white).lineLimit(1)
                    Text("\(w.minutes) min · \(w.focus.title)", comment: "intervals.icu and TrainingPeaks pages: a planned workout's length and kind. %1$lld is minutes, %2$@ the kind (\"Sweet spot\").")
                        .font(Theme.body(11)).foregroundStyle(Theme.dim)
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("planned-\(w.id)")
        }
    }
}

// MARK: - TrainingPeaks

struct TrainingPeaksSettingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.webAuthenticationSession) private var webAuth
    @State private var busy = false
    @State private var fetching = false
    @State private var message: String?
    @State private var fetchNote: String?

    /// Bikar's own cyan for its page and rows, not TrainingPeaks' marks (and a theme colour, not one of its own: the look is
    /// data, EngineHasNoLookTests).
    static let color = Theme.cyan

    var body: some View {
        let tp = app.trainingPeaks
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ServiceHeader(name: "TrainingPeaks",
                              subtitle: tp.isConnected
                                ? tr("Your rides go to TrainingPeaks", comment: "TrainingPeaks page: under the title once connected. Under 40 characters.")
                                : tr("Send rides, fetch planned workouts", comment: "intervals.icu page: under the title before connecting. Under 40 characters."),
                              symbol: "calendar.badge.checkmark", color: Self.color, connected: tp.isConnected)
                if !tp.isAvailable {
                    unavailable
                } else if tp.isConnected {
                    connected
                    planned
                    ServiceDisconnect(title: tr("Disconnect TrainingPeaks", comment: "TrainingPeaks page: the button that signs out and takes Bikar off the account.")) {
                        app.disconnectTrainingPeaks()
                        message = nil; fetchNote = nil
                    }
                } else {
                    connectCard
                }
            }
            .padding(16)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.bg.ignoresSafeArea())
        .fontDesign(.rounded)
        .neonTitle("TrainingPeaks")
    }

    /// Bikar can't connect yet: the status file names no sign-in helper.
    private var unavailable: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label { Text("Not available yet", comment: "TrainingPeaks: what Bikar says while it can't connect to TrainingPeaks yet (the Sharing row's value and the page's heading). Short.") } icon: {
                Image(systemName: "clock.fill")
            }
            .font(Theme.body(16, .bold)).foregroundStyle(.white)
            .accessibilityIdentifier("trainingPeaksUnavailable")
            Text("TrainingPeaks lets an app connect only once it has approved it, and Bikar can't connect to it yet. Until it can, Export ride on a ride's results shares the ride as a .fit file, which TrainingPeaks imports.",
                 comment: "TrainingPeaks page: while Bikar can't connect to TrainingPeaks. 'Export ride' is the button on a ride's results.")
                .font(Theme.body(13, .medium)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
        }
        .neonCard(Theme.violet)
    }

    private var sandboxNote: some View {
        Text("Bikar is connected to TrainingPeaks' test system (sandbox), not your real account.",
             comment: "TrainingPeaks page: shown while Bikar's TrainingPeaks app is on TrainingPeaks' sandbox. 'sandbox' is TrainingPeaks' own word for it.")
            .font(Theme.body(12, .semibold)).foregroundStyle(Theme.orange).fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("trainingPeaksSandbox")
    }

    private var connectCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Sign in to TrainingPeaks and allow Bikar. It uploads your rides and reads the workouts planned on your calendar; it never changes your plan.",
                 comment: "TrainingPeaks page: what connecting does, before connecting.")
                .font(Theme.body(14, .medium)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
            ServiceButton(title: tr("Connect TrainingPeaks", comment: "TrainingPeaks page: the button that opens TrainingPeaks' sign-in. Under 26 characters."),
                          busyTitle: tr("Opening TrainingPeaks…", comment: "TrainingPeaks page: the button while TrainingPeaks' sign-in is open."),
                          symbol: "link", color: Self.color, busy: busy, enabled: true) { Task { await connect() } }
                .accessibilityIdentifier("trainingPeaksConnect")
            ServiceError(message: $message)
            if app.trainingPeaks.revokeFailed {
                Text("Bikar is disconnected here, but couldn't tell TrainingPeaks. Remove Bikar in your TrainingPeaks account's settings too.",
                     comment: "TrainingPeaks page: after Disconnect, when TrainingPeaks couldn't be reached to take Bikar off the account.")
                    .font(Theme.body(12, .semibold)).foregroundStyle(Theme.orange).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("trainingPeaksRevokeFailed")
            }
            Text("TrainingPeaks opens so you can sign in and say yes. Your sign-in stays in this device's Keychain and goes only to TrainingPeaks.",
                 comment: "TrainingPeaks page: under the Connect button.")
                .font(Theme.body(12, .medium)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
            if app.trainingPeaks.isSandbox { sandboxNote }
        }
        .neonCard(Self.color)
    }

    private var connected: some View {
        @Bindable var app = app
        let tp = app.trainingPeaks
        return VStack(alignment: .leading, spacing: 14) {
            Label {
                if let name = tp.athleteName {
                    Text("Connected as \(name)", comment: "TrainingPeaks page: %@ is the rider's name on TrainingPeaks.")
                } else {
                    Text("Connected", comment: "TrainingPeaks page: connected, when TrainingPeaks gave no name.")
                }
            } icon: { Image(systemName: "checkmark.seal.fill") }
            .font(Theme.body(16, .bold)).foregroundStyle(Theme.lime)
            .accessibilityIdentifier("trainingPeaksConnected")
            Toggle(isOn: $app.settings.trainingPeaksAutoUpload) {
                Text("Upload every ride automatically", comment: "intervals.icu page: the switch that uploads each ride as it ends.")
                    .font(Theme.body(15, .semibold)).foregroundStyle(.white)
            }
            .tint(Self.color)
            .accessibilityIdentifier("trainingPeaksAutoUpload")
            Text(app.settings.trainingPeaksAutoUpload
                 ? tr("Every ride you save goes up as soon as it ends.", comment: "intervals.icu page: under the switch when it's on.")
                 : tr("Off: upload a ride from its results page.", comment: "intervals.icu page: under the switch when it's off."))
                .font(Theme.body(12)).foregroundStyle(Theme.dim)
            VStack(alignment: .leading, spacing: 7) {
                ServiceBullet("doc.fill", tr("Each ride goes up as a FIT file: power, heart rate, cadence, speed and the climbing",
                                             comment: "TrainingPeaks page: what's uploaded."), color: Self.color)
                ServiceBullet("calendar.badge.checkmark", tr("A ride of a workout planned on TrainingPeaks completes that workout on your calendar",
                                                             comment: "TrainingPeaks page: what happens to a planned workout you ride."), color: Self.color)
                ServiceBullet("key.fill", tr("Your sign-in stays in this device's Keychain and goes only to TrainingPeaks",
                                             comment: "TrainingPeaks page: where the sign-in is kept."), color: Self.color)
            }
            if tp.isSandbox { sandboxNote }
        }
        .neonCard(Theme.lime)
    }

    /// The workouts on the rider's TrainingPeaks calendar, fetched into Your workouts (listed with intervals.icu's too).
    private var planned: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("PLANNED WORKOUTS", comment: "intervals.icu and TrainingPeaks pages: heading over the calendar's workouts.")
                .font(Theme.mono(12, .black)).labelTracking(2).foregroundStyle(Theme.neon)
            Text("Fetch the bike workouts on your TrainingPeaks calendar for the next two weeks. They go in Workouts › My workouts, ready to ride in ERG.",
                 comment: "TrainingPeaks page: what fetching planned workouts does. 'Workouts › My workouts' is Bikar's own menu.")
                .font(Theme.body(13, .medium)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
            ServiceButton(title: tr("Get planned workouts", comment: "intervals.icu and TrainingPeaks pages: the button that fetches the calendar. Under 26 characters."),
                          busyTitle: tr("Fetching…", comment: "intervals.icu and TrainingPeaks pages: the button while fetching."),
                          symbol: "calendar", color: Self.color, busy: fetching, enabled: true) { Task { await fetch() } }
                .accessibilityIdentifier("trainingPeaksFetch")
            if let fetchNote {
                Text(fetchNote).font(Theme.body(12, .medium)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("trainingPeaksFetchNote")
            }
            ServiceError(message: $message)
            PlannedWorkoutRows()
        }
        .neonCard(Self.color)
    }

    private func connect() async {
        busy = true
        defer { busy = false }
        do {
            // Which app, system and redirect: from Bikar's sign-in helper, which holds the secret.
            let url = try await app.trainingPeaks.authorizeURL()
            #if DEBUG
            // Tests and screenshots (`-bikar-test-trainingpeaks`): the recorded stand-in's code, without the sign-in sheet.
            if TrainingPeaksService.testing {
                try await app.trainingPeaks.completeAuthorization(TrainingPeaksStub.callback(from: url))
                message = nil
                return
            }
            #endif
            // The browser's own session, as for Strava: a rider already signed in to TrainingPeaks goes straight to its
            // Authorize page, and sign-in popups hang in a private one.
            let callback = try await webAuth.authenticate(using: url, callbackURLScheme: TrainingPeaksService.callbackScheme,
                                                          preferredBrowserSession: .shared)
            try await app.trainingPeaks.completeAuthorization(callback)
            message = nil
        } catch let e as ASWebAuthenticationSessionError where e.code == .canceledLogin {
            message = nil
        } catch {
            message = error.localizedDescription
        }
    }

    private func fetch() async {
        fetching = true
        defer { fetching = false }
        do {
            let got = try await app.fetchTrainingPeaksWorkouts()
            message = nil
            var notes: [String] = []
            if got.added == 0 && got.skipped == 0 {
                notes.append(tr("Nothing planned for the next two weeks.", comment: "intervals.icu and TrainingPeaks pages: after fetching an empty calendar."))
            }
            if got.skipped > 0 {
                notes.append(tr("Some workouts have no steps Bikar can ride in ERG (no structure, or heart-rate, pace or distance targets only), so Bikar left them out.",
                                comment: "TrainingPeaks page: after fetching, when some workouts couldn't be read at all."))
            }
            if got.unreadSteps > 0 {
                notes.append(tr("\(got.unreadSteps) of the steps had heart-rate, pace or distance targets, which Bikar can't ride in ERG, so it left them out.",
                                comment: "TrainingPeaks page: after fetching, when some steps of the workouts kept couldn't be read. %lld is how many steps."))
            }
            fetchNote = notes.isEmpty ? nil : notes.joined(separator: " ")
        } catch {
            message = error.localizedDescription
        }
    }
}
