import Charts
import SwiftUI
import BikarCore
import BikarApp

struct RideSummaryView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let record: RideRecord
    var isFresh = false
    @State private var samples: [RideSample] = []
    @State private var tcxURL: URL?
    /// The ride as a FIT file, for Export ride (any app: Garmin Connect, TrainingPeaks, intervals.icu…).
    @State private var fitURL: URL?
    /// The ride's kept screenshots (`RideShotStore`).
    @State private var shotURLs: [URL] = []
    /// A race ridden with others: the age rankings, if this device kept them, and the one on show.
    @State private var rankings: RankingBook.Entry?
    @State private var ranking: Ranking = .race
    #if targetEnvironment(macCatalyst)
    @State private var savingTCX = false
    @State private var savingFIT = false
    #endif
    /// Fresh from a saved ride: whether it goes to Strava. Asked every time, unless it goes up by itself (Settings ›
    /// Strava › Upload every ride automatically) or is already there.
    @State private var askStrava = false
    /// Asked once: not again on coming back from a page opened from here.
    @State private var askedStrava = false
    /// "Connect Strava" chosen: Strava's settings are open, and the ride goes up once it's connected.
    @State private var connectingStrava = false
    @State private var uploadWhenConnected = false

    var body: some View {
        let units = app.settings.units
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                // Long enough on a map a rider added to rate it (MapRatingCard).
                if isFresh, let offer = app.mapRatings.offer, offer.ride == record.id { MapRatingCard(offer: offer) }
                if record.placing != nil, record.results.count >= 2 {
                    PodiumView(record: record, kit: app.progress.progress.kit, mapKit: app.settings.mapKit)
                        .frame(height: 230)
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.yellow.opacity(0.5)))
                }
                // The ride's own climbs, at sunset.
                if let heights = RideHorizon.heights(samples.map(\.e)) { RideHorizon(heights: heights).equatable().frame(height: 110) }
                // The ride in nine figures, before what it earned and the charts.
                statsGrid(units)
                if let ftp = record.ftpEstimate { RampResultCard(record: record, estimate: ftp) }
                // The library's twenty-minute test measures a threshold too (TrainingSummaryViews); it, not a suggestion.
                let twenty = FTPTest.estimate(workoutID: record.workoutID, intervals: record.intervals)
                if record.ftpEstimate == nil, let twenty { TwentyMinuteTestCard(record: record, estimate: twenty) }
                if record.ftpEstimate == nil, twenty == nil, isFresh { FTPSuggestionCard() }
                if let r = record.rewards { RewardsCard(rewards: r) }
                if let r = record.rewards, !r.badges.isEmpty { BadgesRow(ids: r.badges) }
                if let segs = record.segments, !segs.isEmpty { SegmentsCard(segments: segs) }
                if let ints = record.intervals, !ints.isEmpty {
                    // A workout's efforts carry what was asked and ridden; road intervals and older rides, the stars.
                    if ints.contains(where: { $0.avgPower != nil }) { WorkoutIntervalsCard(intervals: ints, recovery: recoveries(ints)) } else { IntervalsCard(intervals: ints) }
                }
                // The ride as training: stress, zones, how closely the efforts went, new bests, and form (TrainingSummaryViews).
                RideTrainingCard(record: record, samples: samples)
                // The ride as a trace, then what its heart rate says.
                if samples.count > 10 {
                    RideTraceChart(samples: samples, ftp: record.ftp, maxHR: app.profile.maxHR)
                    HeartSummaryCard(samples: samples, record: record, maxHR: app.profile.maxHR)
                }
                if let bests = record.powerBests, !bests.isEmpty { PowerBestsCard(bests: bests, records: app.progress.progress.powerRecords, date: record.date) }
                if Self.offersSharing(record) { shareCard }
                // Ridden alone there's no order to show.
                if record.results.count > 1 { results }
            }
            .padding(16)
        }
        .background(Theme.bg)
        .navigationTitle(isFresh ? tr("Results", comment: "The ride's results page: its title. Short.") : Format.date(record.date, date: .abbreviated, time: .shortened))
        .navigationBarTitleDisplayMode(.inline)
        // Fresh from a ride, the results are a full page with our own header; from the history, a page in it.
        .toolbar(isFresh ? .hidden : .automatic, for: .navigationBar)
        .safeAreaInset(edge: .top, spacing: 0) {
            if isFresh { PageHeader(title: tr("Results", comment: "The ride's results page: its title. Short.")) { dismiss() } }
        }
        // Kept a moment after the ride ends (the last one is encoded then): show them when they're there.
        .onChange(of: app.rideShots[record.id]) { shotURLs = RideShotStore.urls(for: record.id) }
        .task {
            samples = app.history.samples(for: record.id)
            // A ride that wasn't saved (the demo bike) still shows its charts, from the ride just ridden.
            if samples.isEmpty, let kept = app.summarySamples, kept.id == record.id { samples = kept.samples }
            // Only a saved ride with its data (not a demo ride, nor one whose samples are still coming from iCloud).
            if fitURL == nil, app.history.has(record.id) && app.history.hasSamples(record.id) {
                tcxURL = app.history.exportTCX(record)
                fitURL = app.history.exportFIT(record)
            }
            rankings = RankingBook.entry(for: record.id)
            shotURLs = RideShotStore.urls(for: record.id)
            if LaunchFlags.mpRanking == "age", let b = rankings?.myAgeBand { ranking = .age(b) }
            // Not a demo-bike ride (never saved), nor one already on its way.
            if isFresh, !askedStrava, app.history.has(record.id), !app.settings.stravaAutoUpload, app.stravaActivity(for: record.id) == nil,
               app.stravaUploads[record.id] == nil {
                askedStrava = true
                askStrava = true
            }
        }
        .bikarDialog(tr("Save this ride to Strava?"), isPresented: $askStrava,
                     message: app.strava.isConnected
                        ? tr("It goes up as a Virtual Ride, with the map you rode, the climbing, and your power and heart rate.", comment: "Strava dialog after a ride. 'Virtual Ride' is Strava's name for an indoor ride on a virtual course: use Strava's own word for it in your language.")
                        : tr("Connect Strava first, and the ride goes up as soon as you're connected.")) {
            if app.strava.isConnected {
                BikarDialogButton(tr("Save to Strava", comment: "Strava dialog after a ride: the button that uploads it. Short."), role: .primary) { app.uploadToStrava(record) }
            } else {
                BikarDialogButton(tr("Connect Strava", comment: "A button that starts connecting your Strava account. Short."), role: .primary) {
                    uploadWhenConnected = true
                    connectingStrava = true
                }
            }
            BikarDialogButton(tr("Not this time", comment: "Strava dialog after a ride: the button that doesn't upload it. Short."), role: .cancel) {}
        }
        .navigationDestination(isPresented: $connectingStrava) { StravaSettingsView() }
        // Back without connecting: the ride doesn't go up by itself if Strava's connected later.
        .onChange(of: connectingStrava) { _, open in if !open { uploadWhenConnected = false } }
        .onChange(of: app.strava.isConnected) { _, connected in
            guard connected, uploadWhenConnected else { return }
            uploadWhenConnected = false
            app.uploadToStrava(record)
        }
    }

    /// How far your heart rate fell in the minute after each effort, by effort number.
    private func recoveries(_ intervals: [IntervalScore]) -> [Int: Double] {
        let times = samples.map(\.t), heart = samples.map(\.hr)
        var out: [Int: Double] = [:]
        for i in intervals {
            if let end = i.endedAt, let drop = HeartTrace.recovery(times: times, heart: heart, end: end) { out[i.rep] = drop }
        }
        return out
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(record.courseName.uppercased()).font(Theme.display(24)).foregroundStyle(Theme.sunset)
            Text(record.completed ? record.courseSubtitle
                 : tr("\(record.courseSubtitle) · ended early", comment: "Ride results: the course's description, then a note that you ended the ride before the end."))
                .font(Theme.body(13, .medium)).foregroundStyle(Theme.dim)
            if record.recovered == true {
                Label("Recovered after the app closed", systemImage: "arrow.counterclockwise")
                    .font(Theme.body(12, .semibold)).foregroundStyle(Theme.yellow)
            }
            if let sc = record.scenery {
                Text([sc, record.timeOfDay?.title ?? "",
                      record.weather == .rain ? (record.biomes?.contains(.mars) == true ? tr("dust storm", comment: "Ride results: the weather on Mars, a dust storm. Short.")
                                                 : tr("rain", comment: "Ride results: the weather, rain. Short.")) : ""]
                    .filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(Theme.mono(10, .bold)).foregroundStyle(Theme.cyan)
            }
            if let p = record.placing {
                Text(tr("\(Format.ordinal(p).inCapitals) OF \(record.fieldSize)", comment: "Finish banner: your place (1ST) out of how many riders. Short."))
                    .font(Theme.mono(40, .black))
                    .foregroundStyle(p == 1 ? Theme.yellow : .white)
                    .shadow(color: (p == 1 ? Theme.yellow : Theme.magenta).opacity(0.6), radius: 12)
                    .padding(.top, 6)
                // A race with others, on the device you rode it: "4th Cat B · 1st 40–49".
                if let places = rankings?.places(record.results) {
                    Text(places).font(Theme.mono(14, .heavy)).foregroundStyle(Theme.cyan).accessibilityIdentifier("summaryPlaces")
                }
            }
        }
    }

    /// The training figures (stress, intensity, normalised power) are the Training card's.
    private func statsGrid(_ units: Units) -> some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
            let watts = tr("W", comment: "Unit: watts, after your power. Very short.")
            let bpm = tr("BPM", comment: "Unit: heartbeats a minute. Very short.")
            StatTile(label: tr("TIME", comment: "Ride results: the time ridden. Short."), value: Format.clock(record.movingTime), unit: "", color: .white)
            StatTile(label: tr("DISTANCE", comment: "Ride results: the distance ridden. Short."), value: Format.distance(record.distance, units), unit: Format.distanceUnit(units).inCapitals, color: Theme.yellow)
            StatTile(label: tr("CLIMBED", comment: "Ride results: the total climbing. Short."), value: Format.elevation(record.ascent, units), unit: "", color: Theme.orange)
            StatTile(label: tr("AVG POWER", comment: "Ride results: your average power. Short."), value: Format.integer(Int(record.avgPower)), unit: watts, color: Theme.cyan)
            StatTile(label: tr("MAX", comment: "Ride results: your highest power. Very short."), value: Format.integer(Int(record.maxPower)), unit: watts, color: Theme.magenta)
            StatTile(label: tr("CADENCE", comment: "Ride screen: the label over your cadence. Short."), value: Format.integer(Int(record.avgCadence)), unit: tr("RPM", comment: "Unit: pedal turns a minute (cadence). Very short."), color: Theme.cyan)
            StatTile(label: tr("AVG HR", comment: "Ride results: your average heart rate. Short."), value: record.avgHR.map { Format.integer(Int($0)) } ?? "--", unit: bpm, color: Theme.magenta)
            StatTile(label: tr("MAX HR", comment: "Ride results: your highest heart rate. Short."), value: record.maxHR.map { Format.integer(Int($0)) } ?? "--", unit: bpm, color: Theme.magenta)
            StatTile(label: tr("ENERGY", comment: "Ride results: the work done, in kilojoules. Short."), value: Format.integer(Int(record.kilojoules)), unit: tr("KJ", comment: "Unit: kilojoules. Very short."), color: Theme.yellow)
        }
    }

    // MARK: Share

    /// Share your ride (Strava, intervals.icu, Health, screenshots, the file), for every ride but one on the demo bike,
    /// which is never saved and has nothing to share.
    static func offersSharing(_ record: RideRecord) -> Bool { record.demo != true }

    private var shareCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: tr("Share your ride", comment: "Ride results: the heading over Strava, files and photos. Short."))
            stravaRow
            Divider().overlay(Theme.faint)
            intervalsRow
            if app.trainingPeaks.isAvailable {
                Divider().overlay(Theme.faint)
                trainingPeaksRow
            }
            if app.health.isAvailable {
                Divider().overlay(Theme.faint)
                healthRow
            }
            if !shotURLs.isEmpty || app.rideShots[record.id] == .saving {
                Divider().overlay(Theme.faint)
                shotsRow
            }
            Divider().overlay(Theme.faint)
            exportRow
        }
        .neonCard(Theme.orange, padding: 14)
    }

    /// Export ride: the ride as a file for any app, through the share sheet (on a Mac, a save panel). FIT first, as
    /// Garmin Connect, TrainingPeaks and intervals.icu all read it; TCX for the apps that want that.
    private var exportRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "square.and.arrow.up").foregroundStyle(Theme.cyan)
                Text("EXPORT RIDE", comment: "Ride results: the row that shares the ride as a file for other apps. Under 16 characters.")
                    .font(Theme.mono(13, .heavy)).lineLimit(1).minimumScaleFactor(0.7)
                Spacer()
                if let fitURL {
                    #if targetEnvironment(macCatalyst)
                    // The Mac's share menu has nowhere to save a file: a save panel instead. It moves the file, so
                    // write a fresh one each time.
                    Button {
                        guard let fresh = app.history.exportFIT(record) else { return }
                        self.fitURL = fresh
                        savingFIT = true
                    } label: { fileLabel(".FIT", primary: true) }
                    .buttonStyle(.plain)
                    .fileMover(isPresented: $savingFIT, file: fitURL) { _ in }
                    .accessibilityIdentifier("exportFIT")
                    #else
                    ShareLink(item: fitURL) { fileLabel(".FIT", primary: true) }
                        .accessibilityIdentifier("exportFIT")
                    #endif
                }
                if let tcxURL {
                    #if targetEnvironment(macCatalyst)
                    Button {
                        guard let fresh = app.history.exportTCX(record) else { return }
                        self.tcxURL = fresh
                        savingTCX = true
                    } label: { fileLabel(".TCX", primary: false) }
                    .buttonStyle(.plain)
                    .fileMover(isPresented: $savingTCX, file: tcxURL) { _ in }
                    #else
                    ShareLink(item: tcxURL) { fileLabel(".TCX", primary: false) }
                    #endif
                }
            }
            Text(MacApp.isMac
                 ? "Save the .fit file for Garmin Connect, TrainingPeaks or any training app. Garmin doesn't let apps upload for you: on connect.garmin.com, click the upload icon › Import Data and choose the file."
                 : "Share the .fit file with Garmin Connect, TrainingPeaks or any training app, or save it to Files. Garmin doesn't let apps upload for you: on connect.garmin.com, tap the upload icon › Import Data and choose the file.",
                 comment: "Ride results: under Export ride. 'Import Data' is a menu on Garmin Connect's website (keep its English name).")
                .font(Theme.body(12)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
            Link(destination: URL(string: "https://connect.garmin.com/modern/import-data")!) {
                Text("Open Garmin Connect import", comment: "Ride results: a link to Garmin Connect's import page.")
            }
            .font(Theme.body(12, .semibold))
        }
    }

    /// A file button: ".FIT" filled, ".TCX" outlined.
    private func fileLabel(_ kind: String, primary: Bool) -> some View {
        Label { Text(verbatim: kind) } icon: { Image(systemName: "square.and.arrow.up") }
            .font(Theme.mono(12, .heavy))
            .padding(.horizontal, 12).padding(.vertical, 8)
            .foregroundStyle(primary ? Color.black : Theme.cyan)
            .background(Capsule().fill(primary ? Theme.cyan : Theme.faint))
            .overlay(Capsule().strokeBorder(Theme.cyan.opacity(0.6)))
    }

    /// intervals.icu: on it already (a link to the activity), going up, or a button to upload or connect.
    @ViewBuilder
    private var intervalsRow: some View {
        let icu = app.intervals
        HStack(spacing: 10) {
            Image(systemName: "chart.xyaxis.line").foregroundStyle(Theme.cyan)
            Text(verbatim: "INTERVALS.ICU").font(Theme.mono(13, .heavy)).lineLimit(1).minimumScaleFactor(0.7)
            Spacer()
            if let activity = app.intervalsActivity(for: record.id), let page = IntervalsICU.activityPage(activity) {
                Link(destination: page) {
                    Label { Text("ON INTERVALS.ICU", comment: "Ride results: the ride is on intervals.icu (a link to it). Under 18 characters.") } icon: {
                        Image(systemName: "checkmark.circle.fill")
                    }
                    .font(Theme.mono(12, .heavy)).lineLimit(1).minimumScaleFactor(0.7)
                }
                .foregroundStyle(Theme.lime)
                .accessibilityIdentifier("intervalsDone")
            } else if icu.uploads[record.id] == .working {
                ProgressView()
                Text("UPLOADING", comment: "Ride results: a ride going up to a service. Short.").font(Theme.mono(11, .bold)).foregroundStyle(Theme.dim)
            } else if icu.isConnected && !app.history.has(record.id) {
                Text("NOT SAVED", comment: "Ride results: a demo-bike ride, which can't be uploaded. Short.").font(Theme.mono(11, .bold)).foregroundStyle(Theme.dim)
            } else if icu.isConnected {
                Button { app.uploadToIntervals(record) } label: {
                    Label { Text("UPLOAD", comment: "Ride results: the button that uploads the ride to a service. Short.") } icon: {
                        Image(systemName: "arrow.up.circle.fill")
                    }
                    .font(Theme.mono(12, .heavy))
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(Capsule().fill(Theme.cyan)).foregroundStyle(.black)
                }
                .accessibilityIdentifier("intervalsUpload")
            } else {
                NavigationLink { IntervalsSettingsView() } label: {
                    Text("CONNECT", comment: "Ride results: opens a service's settings to connect it. Short.").font(Theme.mono(12, .heavy))
                }
                .foregroundStyle(Theme.cyan)
                .accessibilityIdentifier("intervalsConnectRow")
            }
        }
        if case .failed(let why) = icu.uploads[record.id] {
            Text(why).font(Theme.body(12)).foregroundStyle(Theme.magenta)
        }
    }

    /// TrainingPeaks (while it's offered): on it already, going up, or a button to upload or connect.
    @ViewBuilder
    private var trainingPeaksRow: some View {
        let tp = app.trainingPeaks
        HStack(spacing: 10) {
            Image(systemName: "calendar.badge.checkmark").foregroundStyle(TrainingPeaksSettingsView.color)
            Text(verbatim: "TRAININGPEAKS").font(Theme.mono(13, .heavy)).lineLimit(1).minimumScaleFactor(0.7)
            Spacer()
            if app.isOnTrainingPeaks(record.id) {
                Label { Text("ON TRAININGPEAKS", comment: "Ride results: the ride is on TrainingPeaks. Under 18 characters.") } icon: {
                    Image(systemName: "checkmark.circle.fill")
                }
                .font(Theme.mono(12, .heavy)).lineLimit(1).minimumScaleFactor(0.7)
                .foregroundStyle(Theme.lime)
                .accessibilityIdentifier("trainingPeaksDone")
            } else if tp.uploads[record.id] == .working {
                ProgressView()
                Text("UPLOADING", comment: "Ride results: a ride going up to a service. Short.").font(Theme.mono(11, .bold)).foregroundStyle(Theme.dim)
            } else if tp.isConnected && !app.history.has(record.id) {
                Text("NOT SAVED", comment: "Ride results: a demo-bike ride, which can't be uploaded. Short.").font(Theme.mono(11, .bold)).foregroundStyle(Theme.dim)
            } else if tp.isConnected {
                Button { app.uploadToTrainingPeaks(record) } label: {
                    Label { Text("UPLOAD", comment: "Ride results: the button that uploads the ride to a service. Short.") } icon: {
                        Image(systemName: "arrow.up.circle.fill")
                    }
                    .font(Theme.mono(12, .heavy))
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(Capsule().fill(TrainingPeaksSettingsView.color)).foregroundStyle(.black)
                }
                .accessibilityIdentifier("trainingPeaksUpload")
            } else {
                NavigationLink { TrainingPeaksSettingsView() } label: {
                    Text("CONNECT", comment: "Ride results: opens a service's settings to connect it. Short.").font(Theme.mono(12, .heavy))
                }
                .foregroundStyle(TrainingPeaksSettingsView.color)
                .accessibilityIdentifier("trainingPeaksConnectRow")
            }
        }
        if case .failed(let why) = tp.uploads[record.id] {
            Text(why).font(Theme.body(12)).foregroundStyle(Theme.magenta)
        }
    }

    /// Apple Health (iPhone and iPad): in it already, being saved, or a button to save or connect.
    @ViewBuilder
    private var healthRow: some View {
        let health = app.health
        HStack(spacing: 10) {
            Image(systemName: "heart.fill").foregroundStyle(HealthSettingsView.healthRed)
            Text("APPLE HEALTH", comment: "Ride results: the Apple Health row (Apple's name for Health in your language). Under 16 characters.")
                .font(Theme.mono(13, .heavy)).lineLimit(1).minimumScaleFactor(0.7)
            Spacer()
            if health.isSaved(record.id) {
                Label { Text("IN HEALTH", comment: "Ride results: the ride is saved in Apple Health. Short.") } icon: {
                    Image(systemName: "checkmark.circle.fill")
                }
                .font(Theme.mono(12, .heavy)).foregroundStyle(Theme.lime)
                .accessibilityIdentifier("healthDone")
            } else if health.saves[record.id] == .working {
                ProgressView()
            } else if !app.history.has(record.id) {
                Text("NOT SAVED", comment: "Ride results: a demo-bike ride, which can't be uploaded. Short.").font(Theme.mono(11, .bold)).foregroundStyle(Theme.dim)
            } else if health.canSave {
                Button { app.saveToHealth(record) } label: {
                    Label { Text("SAVE", comment: "Ride results: the button that saves the ride to Apple Health. Short.") } icon: {
                        Image(systemName: "heart.circle.fill")
                    }
                    .font(Theme.mono(12, .heavy))
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(Capsule().fill(HealthSettingsView.healthRed)).foregroundStyle(.black)
                }
                .accessibilityIdentifier("healthSave")
            } else {
                NavigationLink { HealthSettingsView() } label: {
                    Text("CONNECT", comment: "Ride results: opens a service's settings to connect it. Short.").font(Theme.mono(12, .heavy))
                }
                .foregroundStyle(HealthSettingsView.healthRed)
                .accessibilityIdentifier("healthConnectRow")
            }
        }
        if case .failed(let why) = health.saves[record.id] {
            Text(why).font(Theme.body(12)).foregroundStyle(Theme.magenta)
        }
    }

    @ViewBuilder
    private var stravaRow: some View {
        let strava = app.strava
        HStack(spacing: 10) {
            Image(systemName: "figure.outdoor.cycle").foregroundStyle(Theme.orange)
            Text(verbatim: "STRAVA").font(Theme.mono(13, .heavy))
            Spacer()
            if let activity = app.stravaActivity(for: record.id) {
                Link(destination: URL(string: "https://www.strava.com/activities/\(activity)")!) {
                    Label("ON STRAVA", systemImage: "checkmark.circle.fill").font(Theme.mono(12, .heavy))
                }
                .foregroundStyle(Theme.lime)
            } else if app.stravaUploads[record.id] == .uploading {
                ProgressView()
                Text("UPLOADING").font(Theme.mono(11, .bold)).foregroundStyle(Theme.dim)
            } else if strava.isConnected && !app.history.has(record.id) {
                Text("NOT SAVED").font(Theme.mono(11, .bold)).foregroundStyle(Theme.dim)
            } else if strava.isConnected {
                Button { app.uploadToStrava(record) } label: {
                    Label("UPLOAD", systemImage: "arrow.up.circle.fill").font(Theme.mono(12, .heavy))
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(Capsule().fill(Theme.orange)).foregroundStyle(.black)
                }
            } else {
                NavigationLink { StravaSettingsView() } label: {
                    Text("CONNECT").font(Theme.mono(12, .heavy))
                }
                .foregroundStyle(Theme.orange)
            }
        }
        if case .failed(let why) = app.stravaUploads[record.id] {
            Text(why).font(Theme.body(12)).foregroundStyle(Theme.magenta)
        }
    }

    /// The ride's three screenshots, to put on the Strava activity from Strava's app (its API only lets partners add
    /// photos): added to Photos at the end of the ride with the setting on, or from here.
    @ViewBuilder
    private var shotsRow: some View {
        let state = app.rideShots[record.id]
        HStack(spacing: 10) {
            Image(systemName: "photo.on.rectangle.angled").foregroundStyle(Theme.cyan)
            Text("SCREENSHOTS").font(Theme.mono(13, .heavy))
            Spacer()
            switch state {
            case .saving:
                ProgressView()
            case .inPhotos:
                Label("IN PHOTOS", systemImage: "checkmark.circle.fill").font(Theme.mono(12, .heavy)).foregroundStyle(Theme.lime)
            default:
                Button { app.addShotsToPhotos(record.id) } label: {
                    Label("SAVE TO PHOTOS", systemImage: "square.and.arrow.down").font(Theme.mono(12, .heavy))
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(Capsule().fill(Theme.faint))
                        .overlay(Capsule().strokeBorder(Theme.cyan.opacity(0.6)))
                }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.cyan)
            }
            if !shotURLs.isEmpty {
                ShareLink(items: shotURLs) { Image(systemName: "square.and.arrow.up") }
                    .foregroundStyle(Theme.cyan)
                    .accessibilityLabel("Share screenshots")
            }
        }
        if !shotURLs.isEmpty {
            HStack(spacing: 8) {
                ForEach(shotURLs, id: \.self) { url in
                    AsyncImage(url: url) { image in
                        image.resizable().aspectRatio(contentMode: .fill)
                    } placeholder: {
                        Theme.faint
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 72)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                }
            }
        }
        Text(state == .notAllowed
             ? "Bikar isn't allowed to add to Photos. Allow it in Settings › Privacy & Security › Photos, then tap Save to Photos."
             : "Strava only lets its partners add photos for you, so add these to the activity in Strava's app when you edit it.")
            .font(Theme.body(12)).foregroundStyle(state == .notAllowed ? Theme.magenta : Theme.dim)
    }

    private var results: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: tr("Results", comment: "The ride's results page: the heading over the finishing order. Short."))
            // A race with others: switch between the race and the age rankings within it.
            let rows = rankings.map { $0.results(record.results, in: ranking) } ?? record.results
            if let rankings, record.results.count >= 2 {
                Picker("Ranking", selection: $ranking) {
                    ForEach(rankings.choices, id: \.self) { Text($0.title(category: rankings.raceCategory)).tag($0) }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("summaryRanking")
                if rows.isEmpty {
                    Text("Nobody in this ranking.").font(Theme.body(12)).foregroundStyle(Theme.dim)
                }
            }
            let winner = rows.compactMap(\.time).min()
            ForEach(rows.sorted { $0.position < $1.position }) { r in
                HStack(spacing: 10) {
                    Text(Format.integer(r.position)).font(Theme.mono(15, .black)).frame(width: 22)
                    if r.isUser {
                        Circle().fill(Theme.cyan).frame(width: 30, height: 30)
                    } else {
                        Avatar(emoji: r.emoji, hex: r.colorHex, size: 30)
                    }
                    Text(r.isUser ? tr("YOU", comment: "Leaderboard: your own row. Very short.") : r.name.uppercased()).font(Theme.mono(14, .heavy)).foregroundStyle(r.isUser ? Theme.cyan : .white)
                    Spacer()
                    if let t = r.time {
                        Text(winner.map { t - $0 > 0.5 ? Format.gap(t - $0) : Format.clock(t) } ?? Format.clock(t))
                            .font(Theme.mono(13, .bold)).monospacedDigit().foregroundStyle(Theme.dim)
                    } else {
                        Text("DNF", comment: "Ride results: did not finish. Very short; many languages keep DNF.").font(Theme.mono(13, .bold)).foregroundStyle(Theme.dim)
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .neonCard(Theme.violet, padding: 14)
    }
}

struct HistoryView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    /// The ride swiped away, while the dialog asks if you're sure: a ride deleted can't be brought back.
    @State private var deleting: RideRecord?

    var body: some View {
        List {
            if app.history.rides.isEmpty {
                VStack(spacing: 14) {
                    Image(systemName: "bicycle").font(.system(size: 44, weight: .semibold)).foregroundStyle(Theme.cyan).accessibilityHidden(true)
                    Text("No rides yet. Go and beat Mara up a hill.").font(Theme.body(15, .medium)).foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 60)
                .listRowBackground(Color.clear)
            }
            ForEach(app.history.rides) { r in
                NavigationLink(value: r) {
                    HStack(spacing: 12) {
                        Group {
                            if let place = r.placing {
                                Text(Format.ordinal(place)).font(Theme.mono(16, .black)).foregroundStyle(place == 1 ? Theme.yellow : .white)
                                    .lineLimit(1).fixedSize()
                            } else {
                                // Not a race: no place to give.
                                Image(systemName: "bicycle").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.dim)
                                    .accessibilityHidden(true)
                            }
                        }
                        .frame(minWidth: 44)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(r.courseName).font(Theme.body(15))
                            Text("\(Format.date(r.date, date: .abbreviated, time: .shortened)) · \(Format.clock(r.movingTime)) · TSS \(Int(r.tss))",
                                 comment: "Ride history: a ride's date and time, the time ridden, then its Training Stress Score (TSS).")
                                .font(Theme.body(12, .regular)).foregroundStyle(Theme.dim)
                        }
                    }
                }
                // Not `role: .destructive`: that takes the row away before the rider has said yes.
                .swipeActions(edge: .trailing) {
                    Button(tr("Delete"), systemImage: "trash") { deleting = r }.tint(.red)
                }
                .listRowBackground(Theme.panel)
            }
        }
        .bikarDialog(deleting.map { tr("Delete \($0.courseName)?", comment: "Asks before deleting for good a map you added, or a ride. %@ is the map's name, or the ride's course.") } ?? "",
                     isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                     message: deleting.map { "\(Format.date($0.date, date: .abbreviated, time: .shortened)) · \(Format.clock($0.movingTime))" }) {
            BikarDialogButton(tr("Delete"), role: .destructive) { [deleting] in
                guard let id = deleting?.id else { return }
                RankingBook.remove(id)
                app.history.delete(id)
            }
            BikarDialogButton(tr("Keep it"), role: .cancel) {}
        }
        .scrollContentBackground(.hidden)
        .neonTitle(tr("Ride history"))
        .navigationDestination(for: RideRecord.self) { RideSummaryView(record: $0) }
        .toolbar { ToolbarItem(placement: .confirmationAction) { BarDone { dismiss() } } }
    }
}
