import SwiftUI
import UniformTypeIdentifiers
import BikarCore
import BikarApp

// MARK: - On the home screen

/// Workout mode's part of the home screen: the workout you've chosen, today's suggestion if it's a different one,
/// and the way into the full menu.
struct WorkoutHomeSection: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let chosen = app.solo.chosenWorkout
        let advice = app.workoutAdvice
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: tr("Your workout", comment: "Home screen, Workout: the heading over the chosen workout."),
                          trailing: tr("\(app.allWorkouts.count + 1) TO CHOOSE FROM", comment: "Home screen, Workout: how many workouts there are. Short, in capitals."))
            WorkoutCard(workout: chosen, selected: true, last: app.lastResult(for: chosen.id)) { OpenPages.shared.workouts = true }
            WorkoutOptionsSummary()
            if advice.workout.id != chosen.id, !chosen.isTest {
                Button { withAnimation(.snappy) { app.chooseWorkout(advice.workout) } } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "sparkles").font(.system(size: 18, weight: .bold)).foregroundStyle(Theme.yellow)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("TODAY'S PICK · \(advice.headline.inCapitals)").font(Theme.mono(10, .heavy)).foregroundStyle(Theme.yellow)
                            Text("\(advice.workout.title) · \(advice.workout.minutes) min").font(Theme.mono(13, .heavy)).foregroundStyle(.white)
                            Text(advice.reason).font(Theme.body(11, .medium)).foregroundStyle(Theme.dim)
                                .fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
                        }
                        Spacer(minLength: 0)
                        Text("RIDE THIS").font(Theme.mono(11, .heavy)).foregroundStyle(.black)
                            .padding(.horizontal, 10).padding(.vertical, 7)
                            .background(Capsule().fill(Theme.yellow))
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Theme.yellow.opacity(0.08)))
                    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.yellow.opacity(0.4)))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("workoutTodaysPick")
            }
            OutlineButton(title: tr("ALL WORKOUTS"), symbol: "square.grid.2x2.fill") { OpenPages.shared.workouts = true }
                .accessibilityIdentifier("workoutMenu")
        }
        // The page itself is HomeView's.
        .onAppear { if LaunchFlags.sheet == "workouts" { OpenPages.shared.workouts = true } }
    }
}

/// The options riding with the chosen workout, in a line: who with, how hard, and anything else that's on.
struct WorkoutOptionsSummary: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let plan = app.solo
        let w = plan.chosenWorkout
        var parts: [String] = []
        if !w.isTest {
            parts.append(plan.company ? tr("With the bunch", comment: "Home screen, Workout: bots ride the workout with you. Short.")
                         : tr("Riding alone", comment: "Home screen, Workout: no bots with you. Short."))
            if plan.workoutBias != 0 {
                parts.append(tr("\(Format.integer(Int((100 * (1 + plan.workoutBias)).rounded())))% intensity", comment: "Home screen, Workout: how hard the workout is set, as a percentage."))
            }
            if w.steps.contains(where: \.isShortFree) {
                parts.append(plan.freeSprints ? tr("Sprints ridden free", comment: "Home screen, Workout: the trainer lets go for sprints. Short.")
                             : tr("Sprints held in ERG", comment: "Home screen, Workout: the trainer holds the sprint's power. ERG is a trainer mode: keep it as ERG. Short."))
            }
            if let cap = plan.hrCap { parts.append(tr("Heart rate held to \(cap) bpm", comment: "Home screen, Workout: the power eases to keep your heart rate under %lld beats a minute.")) }
        } else {
            parts.append(tr("Ridden alone, as hard as you can go", comment: "Home screen: how the FTP test is ridden."))
        }
        return Text(parts.joined(separator: " · ")).font(Theme.body(11, .medium)).foregroundStyle(Theme.dim)
    }
}

/// A workout as a card: its shape, what it is, its numbers, and how you got on last time.
struct WorkoutCard: View {
    let workout: Workout
    let selected: Bool
    var last: RideRecord? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            WorkoutCardContent(workout: workout, selected: selected, last: last)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("workout_\(workout.id)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// What a workout card shows, without a button round it (the menu's cards are links to the workout's page).
struct WorkoutCardContent: View {
    @Environment(AppModel.self) private var app
    let workout: Workout
    let selected: Bool
    var last: RideRecord? = nil

    var body: some View {
        let done = app.completions(of: workout.id)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: workout.focus.symbol).font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.cyan)
                    Text(workout.title.inCapitals).font(Theme.mono(14, .black)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7)
                    if done > 0 { CompletionBadge(count: done) }
                    Spacer(minLength: 0)
                    Text(workout.isTest ? tr("≈20 MIN", comment: "A workout card: the FTP test takes about 20 minutes. Very short, in capitals.")
                         : tr("\(workout.minutes) MIN", comment: "A workout card: how many minutes it takes. Very short, in capitals.")).font(Theme.mono(11, .heavy)).foregroundStyle(Theme.yellow)
                }
                WorkoutStrip(workout: workout).frame(height: 40)
                Text(workout.subtitle).font(Theme.body(12, .medium)).foregroundStyle(Theme.dim)
                    .lineLimit(2, reservesSpace: true).multilineTextAlignment(.leading)
                HStack(spacing: 10) {
                    tag(workout.focus.title.inCapitals)
                    if !workout.isTest {
                        tag(tr("TSS \(Format.integer(Int(workout.tss.rounded())))", comment: "A workout card: its Training Stress Score (how hard it is). Keep TSS if your language uses it. Very short."))
                        tag(workout.stress.title)
                        tag(tr("\(workout.workCount) EFFORTS", comment: "A workout card: how many hard efforts it has. Very short, in capitals."))
                    }
                    Spacer(minLength: 0)
                    LastResultTag(record: last)
                }
            }
            .neonCard(selected ? Theme.yellow : Theme.violet.opacity(0.5), padding: 12)
            .contentShape(Rectangle())
    }

    private func tag(_ t: String) -> some View {
        Text(t).font(Theme.mono(10, .heavy)).foregroundStyle(Theme.dim).lineLimit(1).minimumScaleFactor(0.7)
    }
}

/// A tick, and how many times you've finished the workout when it's more than once: "✓ 3×".
struct CompletionBadge: View {
    let count: Int

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 13, weight: .bold))
            if count > 1 { Text(verbatim: "\(Format.integer(count))×").font(Theme.mono(11, .heavy)).monospacedDigit() }
        }
        .foregroundStyle(Theme.lime)
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(count == 1 ? "Completed once" : "Completed \(count) times")
        .accessibilityIdentifier("workoutDone")
    }
}

/// "★ 7/9 · 3 NOV": how the last go at a workout went, or that it's new to you.
struct LastResultTag: View {
    let record: RideRecord?

    var body: some View {
        if let r = record {
            let scores = r.intervals ?? []
            let stars = scores.reduce(0) { $0 + $1.stars }
            HStack(spacing: 4) {
                if let ftp = r.ftpEstimate {
                    Text(tr("\(Format.integer(Int(ftp))) W", comment: "Power in watts: %@ is the number. W is the unit (watts).")).font(Theme.mono(9, .heavy)).foregroundStyle(Theme.yellow)
                } else if !scores.isEmpty {
                    Image(systemName: "star.fill").font(.system(size: 8)).foregroundStyle(Theme.yellow)
                    Text(verbatim: "\(Format.integer(stars))/\(Format.integer(scores.count * 3))").font(Theme.mono(9, .heavy)).foregroundStyle(Theme.yellow)
                } else {
                    Image(systemName: r.completed ? "checkmark.circle.fill" : "circle.lefthalf.filled").font(.system(size: 9)).foregroundStyle(Theme.lime)
                }
                Text(Format.date(r.date, .dateTime.day().month(.abbreviated)).inCapitals).font(Theme.mono(9, .heavy)).foregroundStyle(Theme.dim)
            }
            .accessibilityLabel("Last ridden \(Format.date(r.date, date: .abbreviated))")
        } else {
            Text("NEW").font(Theme.mono(9, .heavy)).foregroundStyle(Theme.lime)
        }
    }
}

// MARK: - The menu

/// Every way to pick a workout, in four tabs: what suits today, the library, your own, and the FTP test.
struct WorkoutBrowser: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    enum Tab: String, CaseIterable, Identifiable {
        case forYou, library, mine, test
        var id: String { rawValue }
        var title: String {
            switch self {
            case .forYou: tr("For you", comment: "Workouts page: the tab with today's suggestions. Short.")
            case .library: tr("Library", comment: "Workouts page: the tab with every workout that comes with Bikar. Short.")
            case .mine: tr("My workouts", comment: "Workouts page: the tab with your own workouts. Short.")
            case .test: tr("FTP test", comment: "Workouts page: the tab with the threshold test. Short.")
            }
        }
        var symbol: String {
            switch self {
            case .forYou: "sparkles"
            case .library: "square.grid.2x2.fill"
            case .mine: "folder.fill"
            case .test: "chart.line.uptrend.xyaxis"
            }
        }
    }

    @State private var tab: Tab = LaunchFlags.value("-bikar-workout-tab").flatMap(Tab.init(rawValue:)) ?? .forYou
    @State private var band: Workout.LengthBand? = LaunchFlags.value("-bikar-workout-length").flatMap(Int.init).flatMap(Workout.LengthBand.init(rawValue:))
    @State private var focus: Workout.Focus? = LaunchFlags.value("-bikar-workout-kind").flatMap(Workout.Focus.init(rawValue:))
    @State private var importing = false
    @State private var importError: String?
    @State private var building: BuilderTarget?

    struct BuilderTarget: Identifiable {
        var id: String
        var draft: WorkoutDraft
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                tabs
                switch tab {
                case .forYou: forYou
                case .library: library
                case .mine: mine
                case .test: test
                }
            }
            .padding(16)
        }
        .background(Theme.bg)
        // Our own header rather than the system bar; the title still names the way back from a workout's page.
        .navigationTitle("Workouts")
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .top, spacing: 0) { PageHeader(title: tr("Workouts", comment: "The workouts page's title.")) { dismiss() } }
        .navigationDestination(for: Workout.self) { w in WorkoutDetailView(workout: w) { dismiss() } }
        // Workout files dropped in the folder (Files app, Finder) since last time.
        .onAppear {
            app.workouts.rescan()
            // `-bikar-workout-build` opens the builder at once (for UI tests and screenshots).
            if LaunchFlags.arguments.contains("-bikar-workout-build"), building == nil {
                tab = .mine
                building = BuilderTarget(id: "built-" + UUID().uuidString.prefix(8).lowercased(), draft: WorkoutDraft())
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json, .xml, .plainText, .data], allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            var failures: [String] = []
            for url in urls {
                do { try app.workouts.importFile(url, ftp: app.profile.ftp) }
                catch { failures.append("\(url.lastPathComponent): \((error as? LocalizedError)?.errorDescription ?? tr("couldn't be read", comment: "Workouts page: after a file's name, when importing it failed for no known reason."))") }
            }
            importError = failures.isEmpty ? nil : failures.joined(separator: "\n")
        }
        .sheet(item: $building) { target in
            NavigationStack { WorkoutBuilderView(id: target.id, draft: target.draft) }
                .macScaled()
                .sheetSizing(page: true)
                .presentationBackground(Theme.bg)
        }
    }

    private var tabs: some View {
        HStack(spacing: 8) {
            ForEach(Tab.allCases) { t in
                Button { withAnimation(.snappy) { tab = t } } label: {
                    VStack(spacing: 5) {
                        Image(systemName: t.symbol).font(.system(size: 17, weight: .bold))
                        Text(t.title.inCapitals).font(Theme.mono(10, .heavy)).lineLimit(1).minimumScaleFactor(0.6)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 10)
                    .foregroundStyle(tab == t ? .black : .white)
                    .background(RoundedRectangle(cornerRadius: 12).fill(tab == t ? AnyShapeStyle(Theme.cyan) : AnyShapeStyle(Theme.faint)))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.cyan.opacity(tab == t ? 0 : 0.35)))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("workoutTab_\(t.rawValue)")
                .accessibilityAddTraits(tab == t ? .isSelected : [])
            }
        }
    }

    private func card(_ w: Workout) -> some View {
        NavigationLink(value: w) {
            WorkoutCardBody(workout: w, selected: app.solo.chosenWorkout.id == w.id, last: app.lastResult(for: w.id))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("workout_\(w.id)")
    }

    private var grid: [GridItem] { [GridItem(.adaptive(minimum: 260), spacing: 10)] }

    // MARK: For you

    @ViewBuilder private var forYou: some View {
        let advice = app.workoutAdvice
        let chosen = app.solo.chosenWorkout
        FeaturedWorkoutCard()
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: tr("Today's pick", comment: "Workouts page: the heading over today's suggested workout."), trailing: advice.headline.inCapitals)
            Text(advice.reason).font(Theme.body(13, .medium)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
            card(advice.workout)
            HStack(spacing: 0) {
                let form = Int(advice.load.form.rounded())
                load(Format.integer(Int(advice.load.fitness.rounded())), tr("FITNESS", comment: "Workouts page: under your fitness score (training over six weeks). Very short, in capitals."))
                load(Format.integer(Int(advice.load.fatigue.rounded())), tr("FATIGUE", comment: "Workouts page: under your fatigue score (training over one week). Very short, in capitals."))
                load((form >= 0 ? "+" : "") + Format.integer(form), tr("FORM", comment: "Workouts page: under your form (fitness minus fatigue). Very short, in capitals."))
                load(Format.integer(Int(advice.load.week.rounded())), tr("TSS THIS WEEK", comment: "Workouts page: under this week's total Training Stress Score. Short, in capitals."))
            }
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.faint))
            Text("Fitness is your training over six weeks, fatigue over one. Form is the difference: above zero you're fresh, well below it you're tired.")
                .font(Theme.body(11, .medium)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
        }
        let alt = (chosen.isTest ? advice.workout : chosen).alternates()
        if !alt.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(title: tr("Or something different", comment: "Workouts page: the heading over easier, harder, shorter and longer versions of a workout."),
                              trailing: tr("FROM \((chosen.isTest ? advice.workout : chosen).title.inCapitals)", comment: "Workouts page: %@ is the workout the others are versions of. Short, in capitals."))
                LazyVGrid(columns: grid, spacing: 10) {
                    if let w = alt.easier { labelled(tr("EASIER", comment: "Workouts page: an easier version of the workout. Very short, in capitals."), w) }
                    if let w = alt.harder { labelled(tr("HARDER", comment: "Workouts page: a harder version of the workout. Very short, in capitals."), w) }
                    if let w = alt.shorter { labelled(tr("SHORTER", comment: "Workouts page: a shorter version of the workout. Very short, in capitals."), w) }
                    if let w = alt.longer { labelled(tr("LONGER", comment: "Workouts page: a longer version of the workout. Very short, in capitals."), w) }
                }
            }
        }
        let recent = recentWorkouts
        if !recent.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(title: tr("Ride it again", comment: "Workouts page: the heading over workouts you've ridden lately."))
                LazyVGrid(columns: grid, spacing: 10) { ForEach(recent) { card($0) } }
            }
        }
    }

    private func labelled(_ label: String, _ w: Workout) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(Theme.mono(10, .heavy)).labelTracking(2).foregroundStyle(Theme.magenta)
            card(w)
        }
    }

    private func load(_ v: String, _ l: String) -> some View { StatCell(v, l, size: 18) }

    /// The last few different workouts you've ridden, most recent first.
    private var recentWorkouts: [Workout] {
        var seen = Set<String>()
        var out: [Workout] = []
        let all = app.allWorkouts
        for r in app.history.rides {
            guard let id = r.workoutID, seen.insert(id).inserted, let w = all.first(where: { $0.id == id }) else { continue }
            out.append(w)
            if out.count == 4 { break }
        }
        return out
    }

    // MARK: Library

    /// The library, browsed by kind and by length: chips for each, and with every kind shown, a section for each kind
    /// with what it's for. Shortest first within a kind, then the easier before the harder.
    @ViewBuilder private var library: some View {
        let lib = Workout.library
        let shown = lib.filter { (band == nil || $0.lengthBand == band) && (focus == nil || $0.focus == focus) }
            .sorted { $0.minutes != $1.minutes ? $0.minutes < $1.minutes : $0.tss < $1.tss }
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: tr("What kind", comment: "Workouts page, Library: the heading over the kinds of workout (Endurance, Threshold…)."),
                          trailing: tr("\(shown.count) OF \(lib.count)", comment: "Workouts page, Library: how many workouts are shown, of how many. Short, in capitals."))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Chip(title: tr("ALL", comment: "Workouts page, Library: every kind of workout. Very short, in capitals."), selected: focus == nil, color: Theme.cyan) { withAnimation(.snappy) { focus = nil } }
                    ForEach(Workout.Focus.allCases.filter { f in lib.contains { $0.focus == f } }) { f in
                        Chip(title: f.title.inCapitals, selected: focus == f, color: Theme.cyan) { withAnimation(.snappy) { focus = f } }
                            .accessibilityIdentifier("focus_\(f.rawValue)")
                    }
                }
            }
            SectionHeader(title: tr("How long", comment: "Workouts page, Library: the heading over the lengths."))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Chip(title: tr("ANY", comment: "Workouts page, Library: any length. Very short, in capitals."), selected: band == nil, color: Theme.yellow) { withAnimation(.snappy) { band = nil } }
                    ForEach(Workout.LengthBand.allCases) { b in
                        Chip(title: b.title, selected: band == b, color: Theme.yellow) { withAnimation(.snappy) { band = b } }
                            .accessibilityIdentifier("length_\(b.rawValue)")
                    }
                }
            }
            if shown.isEmpty {
                Text("Nothing of that kind at that length. Try another length, or build your own in My workouts.",
                     comment: "Workouts page, Library: when no workout matches the kind and length chosen.")
                    .font(Theme.body(13, .medium)).foregroundStyle(Theme.dim).padding(.vertical, 12)
            }
            if let focus {
                kindIntro(focus)
                LazyVGrid(columns: grid, spacing: 10) { ForEach(shown) { card($0) } }
            } else {
                // Every kind: a section each, in the order the kinds go from easy to hard.
                ForEach(Workout.Focus.allCases.filter { f in shown.contains { $0.focus == f } }) { f in
                    let of = shown.filter { $0.focus == f }
                    VStack(alignment: .leading, spacing: 8) {
                        SectionHeader(title: f.title, trailing: Format.integer(of.count))
                        Text(f.why).font(Theme.body(12, .medium)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                        LazyVGrid(columns: grid, spacing: 10) { ForEach(of) { card($0) } }
                    }
                    .padding(.top, 6)
                    .accessibilityIdentifier("kind_\(f.rawValue)")
                }
            }
        }
    }

    /// What a kind of session is for and how it should feel, over its workouts.
    private func kindIntro(_ f: Workout.Focus) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(f.title.inCapitals, systemImage: f.symbol).font(Theme.mono(12, .heavy)).foregroundStyle(Theme.cyan)
            Text(f.why).font(Theme.body(13, .medium)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
            Text(f.feel).font(Theme.body(12, .medium)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 4)
    }

    // MARK: My workouts

    @ViewBuilder private var mine: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: tr("My workouts"), trailing: Format.integer(app.workouts.saved.count + app.workouts.files.count))
            HStack(spacing: 10) {
                bigButton(tr("IMPORT A FILE", comment: "Workouts page, My workouts: the button that imports a workout file. Short, in capitals."), "square.and.arrow.down.fill", Theme.cyan) { importing = true }
                    .accessibilityIdentifier("workoutImport")
                bigButton(tr("BUILD ONE", comment: "Workouts page, My workouts: the button that opens the workout builder. Short, in capitals."), "hammer.fill", Theme.magenta) {
                    building = BuilderTarget(id: "built-" + UUID().uuidString.prefix(8).lowercased(), draft: WorkoutDraft())
                }
                .accessibilityIdentifier("workoutBuild")
            }
            Text("Bikar reads .zwo, .erg and .mrc workout files, the formats most training apps and coaches export, and its own .json workouts with the coach's words in them.")
                .font(Theme.body(11, .medium)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
            workoutsFolder
            if let importError {
                Text(importError).font(Theme.body(12, .semibold)).foregroundStyle(Theme.orange).fixedSize(horizontal: false, vertical: true)
            }
            // Files in the workouts folder that couldn't be used, and why.
            ForEach(app.workouts.fileProblems, id: \.self) { problem in
                Text(problem).font(Theme.body(12, .semibold)).foregroundStyle(Theme.orange).fixedSize(horizontal: false, vertical: true)
            }
            if app.workouts.saved.isEmpty && app.workouts.files.isEmpty {
                Text("Nothing here yet. Import a file, or build a session of your own from warm-ups, intervals, sprints and steady blocks.")
                    .font(Theme.body(13, .medium)).foregroundStyle(Theme.dim).padding(.vertical, 12)
            }
            LazyVGrid(columns: grid, spacing: 10) {
                // Workouts planned on the rider's calendars first (intervals.icu's and TrainingPeaks' together), in date
                // order, each labelled with where it came from and its day.
                ForEach(app.plannedWorkouts) { p in
                    labelled(p.source.name.uppercased() + (p.day.isEmpty ? "" : " · " + IntervalsService.dayTitle(p.day).inCapitals), p.workout)
                        .contextMenu {
                            Button(role: .destructive) { remove(p.id) } label: { Label("Delete", systemImage: "trash") }
                        }
                }
                ForEach(app.workouts.saved.filter { PlannedSource.of($0.id) == nil }) { entry in
                    card(entry.workout)
                        .contextMenu {
                            if let draft = entry.draft {
                                Button { building = BuilderTarget(id: entry.id, draft: draft) } label: { Label("Edit", systemImage: "pencil") }
                            }
                            Button(role: .destructive) { remove(entry.id) } label: { Label("Delete", systemImage: "trash") }
                        }
                }
                ForEach(app.workouts.files) { w in
                    card(w)
                        .contextMenu {
                            Button(role: .destructive) { remove(w.id) } label: { Label("Delete the file", systemImage: "trash") }
                        }
                }
            }
            if !app.workouts.saved.isEmpty || !app.workouts.files.isEmpty {
                Text("Touch and hold a workout to edit or delete it.").font(Theme.body(11, .medium)).foregroundStyle(Theme.dim)
            }
        }
    }

    /// Where your own workout files go, so you can add them without importing: the Files app on iPhone and iPad, the
    /// Finder on the Mac (the folder is inside the app's container there, so a button opens it).
    @ViewBuilder private var workoutsFolder: some View {
        #if targetEnvironment(macCatalyst)
        VStack(alignment: .leading, spacing: 6) {
            Button { UIApplication.shared.open(app.workouts.folder) } label: {
                Label("OPEN WORKOUTS FOLDER", systemImage: "folder").font(Theme.mono(12, .heavy)).foregroundStyle(Theme.cyan)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("workoutFolder")
            Text("Put .json workout files in \(app.workouts.folder.path) and they appear here.")
                .font(Theme.body(11, .medium)).foregroundStyle(Theme.dim).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        }
        #else
        Text(UIDevice.current.userInterfaceIdiom == .pad
             ? "Or put .json workout files in the Files app, in On My iPad › Bikar › Workouts, and they appear here."
             : "Or put .json workout files in the Files app, in On My iPhone › Bikar › Workouts, and they appear here.",
             comment: "Workouts page: use the Files app's own words for On My iPhone / On My iPad in your language.")
            .font(Theme.body(11, .medium)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
        #endif
    }

    private func remove(_ id: String) {
        app.workouts.delete(id)
        // The chosen workout can't be one that's gone.
        if app.solo.workoutID == id { app.updateSolo { $0.choose(Workout.library[0]) } }
    }

    private func bigButton(_ title: String, _ symbol: String, _ color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol).font(Theme.mono(13, .heavy)).lineLimit(1).minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity).padding(.vertical, 14)
                .foregroundStyle(.black)
                .background(Capsule().fill(color))
        }
        .buttonStyle(PressScale())
    }

    // MARK: FTP test

    @ViewBuilder private var test: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: tr("Your threshold", comment: "Workouts page, FTP test: the heading over your threshold power."),
                          trailing: tr("\(Format.integer(Int(app.profile.ftp))) W", comment: "Power in watts: %@ is the number. W is the unit (watts)."))
            Text("Every target, rival and workout in Bikar is set from your threshold (FTP): the most power you could hold for about an hour. If it's wrong, everything is too easy or too hard.")
                .font(Theme.body(13, .medium)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
            FTPSuggestionCard()
            card(Workout.rampTest)
            VStack(alignment: .leading, spacing: 6) {
                step(Format.integer(1), tr("Warm up for five minutes.", comment: "Workouts page, FTP test: step 1."))
                step(Format.integer(2), tr("The target then rises by \(Int(Workout.rampWatts(ftp: app.profile.ftp).step)) W every minute. Stay seated and hold each one.",
                                           comment: "Workouts page, FTP test: step 2. %lld is watts."))
                step(Format.integer(3), tr("When you can't hold the target any more, stop. That's the test: most people last 15 to 20 minutes.", comment: "Workouts page, FTP test: step 3."))
                step(Format.integer(4), tr("Your threshold is \(Int(Workout.rampFactor * 100))% of your best minute. Bikar offers to set it for you afterwards.",
                                           comment: "Workouts page, FTP test: step 4. %lld is a percentage."))
            }
            Text("Ride it fresh, not the day after a hard session. It's ridden alone, with nothing to change on the way.")
                .font(Theme.body(11, .medium)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
            let others = Workout.library.filter { $0.focus == .test }
            if !others.isEmpty {
                SectionHeader(title: tr("Other tests", comment: "Workouts page, FTP test: the heading over tests other than the ramp test."))
                Text("Ridden free, at your own pace. Your best efforts in them feed the threshold Bikar suggests.",
                     comment: "Workouts page, FTP test: what the other tests are and what they give you.")
                    .font(Theme.body(11, .medium)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                LazyVGrid(columns: grid, spacing: 10) { ForEach(others) { card($0) } }
            }
        }
    }

    private func step(_ n: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(n).font(Theme.mono(12, .black)).foregroundStyle(.black).frame(width: 22, height: 22).background(Circle().fill(Theme.yellow))
            Text(text).font(Theme.body(13, .medium)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// `WorkoutCard`'s look without its button, for use as a link's label. (Wrapping the card with its hit testing
/// switched off would switch off the link round it too, and a card in the menu couldn't be tapped.)
struct WorkoutCardBody: View {
    let workout: Workout
    let selected: Bool
    var last: RideRecord? = nil

    var body: some View {
        WorkoutCardContent(workout: workout, selected: selected, last: last)
    }
}

/// "Your best 20 minutes suggests 262 W": shown when your recent bests put your threshold above the one set.
struct FTPSuggestionCard: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        if let s = app.ftpSuggestion {
            HStack(spacing: 12) {
                Image(systemName: "arrow.up.right.circle.fill").font(.system(size: 22, weight: .bold)).foregroundStyle(Theme.lime)
                VStack(alignment: .leading, spacing: 2) {
                    Text("YOU'VE GOT STRONGER").font(Theme.mono(11, .heavy)).foregroundStyle(Theme.lime)
                    Group {
                        let effort = Int(s.effort.rounded()), now = Int(app.profile.ftp), new = Int(s.watts)
                        let day = Format.date(s.date, .dateTime.day().month())
                        if s.duration >= 3600 {
                            Text("Your best hour, \(effort) W on \(day), puts your threshold at \(new) W, not \(now) W.",
                                 comment: "A rise in threshold Bikar spotted: the hour's average watts, the day it was ridden (\"12 Nov\"), the threshold it suggests, and the one set now.")
                        } else {
                            Text("Your best 20 minutes, \(effort) W on \(day), puts your threshold at \(new) W (95% of it), not \(now) W.",
                                 comment: "A rise in threshold Bikar spotted: the 20 minutes' average watts, the day it was ridden (\"12 Nov\"), the threshold it suggests, and the one set now.")
                        }
                    }
                    .font(Theme.body(12, .medium)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
                    Button { withAnimation(.snappy) { app.fitness.decline(s) } } label: {
                        Text("NOT NOW", comment: "A suggested rise in threshold: turns it down (it's offered again only if a bigger rise turns up).")
                            .font(Theme.mono(10, .heavy)).foregroundStyle(Theme.dim)
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 4)
                    .accessibilityIdentifier("ftpSuggestionDecline")
                }
                Spacer(minLength: 0)
                Button { withAnimation(.snappy) { app.setFTP(s.watts, source: .detected) } } label: {
                    Text("USE \(Int(s.watts)) W").font(Theme.mono(12, .heavy)).foregroundStyle(.black)
                        .padding(.horizontal, 12).padding(.vertical, 9)
                        .background(Capsule().fill(Theme.lime))
                }
                .buttonStyle(PressScale())
                .accessibilityIdentifier("ftpSuggestionUse")
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 14).fill(Theme.lime.opacity(0.08)))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.lime.opacity(0.45)))
        }
    }
}

// MARK: - One workout

/// A workout in full: its shape, why you'd ride it and how it should feel, every step, what's close to it, and
/// the options for riding it. The button at the bottom chooses it.
struct WorkoutDetailView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State var workout: Workout
    /// Closes the whole menu once a workout is chosen.
    let onChosen: () -> Void

    var body: some View {
        let ftp = app.profile.ftp
        let w = workout.ramped(ftp: ftp)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Label(w.focus.title.inCapitals, systemImage: w.focus.symbol).font(Theme.mono(11, .heavy)).foregroundStyle(Theme.cyan)
                        Spacer()
                        LastResultTag(record: app.lastResult(for: w.id))
                    }
                    Text(w.subtitle).font(Theme.body(14, .medium)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
                }
                WorkoutStrip(workout: w, showsLabels: true)
                    .frame(height: 120)
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Color(hex: 0x0A0618)))
                    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.violet.opacity(0.4)))
                HStack(spacing: 0) {
                    stat(w.isTest ? "≈" + Format.clock(20 * 60) : Format.clock(w.duration), tr("TIME"))
                    if !w.isTest {
                        stat(Format.integer(Int(w.tss.rounded())), tr("TSS"))
                        stat(Format.number(w.intensity, decimals: 2), tr("INTENSITY", comment: "A workout's page: under its intensity factor (0.85). Very short, in capitals."))
                        stat(Format.integer(w.workCount), w.workCount == 1 ? tr("EFFORT") : tr("EFFORTS"))
                    } else {
                        stat(tr("\(Format.integer(Int(Workout.rampWatts(ftp: ftp).step))) W", comment: "Power in watts: %@ is the number. W is the unit (watts)."), tr("EVERY MINUTE"))
                    }
                }
                .padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 12).fill(Theme.faint))

                VStack(alignment: .leading, spacing: 8) {
                    SectionHeader(title: tr("Why ride it", comment: "A workout's page: the heading over what it's for."))
                    Text(w.why).font(Theme.body(13, .medium)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
                    Label(w.focus.feel, systemImage: "lungs.fill").font(Theme.body(12, .medium)).foregroundStyle(Theme.dim)
                        .fixedSize(horizontal: false, vertical: true)
                }

                VStack(alignment: .leading, spacing: 6) {
                    SectionHeader(title: tr("The session", comment: "A workout's page: the heading over its steps."),
                                  trailing: tr("AT \(Int(ftp)) W FTP", comment: "A workout's page: the watts shown are for this threshold (FTP). %lld is watts. Short, in capitals."))
                    ForEach(w.outline) { line in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            RoundedRectangle(cornerRadius: 2).fill(Zone(pct: line.pct).color).frame(width: 4, height: 14)
                            Text(line.text).font(Theme.body(13, .medium)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                            if !w.isTest || line.pct < 0.9 {
                                Text(tr("\(Format.integer(Int((line.pct * ftp).rounded()))) W", comment: "Power in watts: %@ is the number. W is the unit (watts).")).font(Theme.mono(11, .bold)).monospacedDigit().foregroundStyle(Theme.dim)
                            }
                        }
                    }
                }

                if !w.isTest { options(w) }

                let alt = w.alternates()
                if !w.isTest, !alt.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        SectionHeader(title: tr("Not quite right?", comment: "A workout's page: the heading over easier, harder, shorter and longer versions."))
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                if let a = alt.easier { swap(tr("EASIER"), "easier", a) }
                                if let a = alt.harder { swap(tr("HARDER"), "harder", a) }
                                if let a = alt.shorter { swap(tr("SHORTER"), "shorter", a) }
                                if let a = alt.longer { swap(tr("LONGER"), "longer", a) }
                            }
                        }
                    }
                }
            }
            .padding(16)
        }
        .background(Theme.bg)
        .navigationTitle(w.title)
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .top, spacing: 0) {
            PageHeader(title: w.title, back: true, accessory: AnyView(WorkoutShareMenu(workout: w))) { dismiss() }
        }
        .safeAreaInset(edge: .bottom) {
            MainButton(title: app.solo.chosenWorkout.id == w.id && app.solo.mode == .workout ? tr("KEEP THIS WORKOUT") : tr("CHOOSE THIS WORKOUT")) {
                app.chooseWorkout(w)
                onChosen()
            }
            .accessibilityIdentifier("chooseWorkout")
            .mainButtonBar()
        }
    }

    private func stat(_ v: String, _ l: String) -> some View { StatCell(v, l) }

    private func swap(_ label: String, _ id: String, _ to: Workout) -> some View {
        Button { withAnimation(.snappy) { workout = to } } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(Theme.mono(9, .heavy)).labelTracking(1.5).foregroundStyle(Theme.magenta).lineLimit(1).minimumScaleFactor(0.7)
                Text(to.title.inCapitals).font(Theme.mono(12, .heavy)).foregroundStyle(.white).lineLimit(1)
                Text("\(to.minutes) min · TSS \(Int(to.tss.rounded()))").font(Theme.body(11, .medium)).foregroundStyle(Theme.dim)
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.faint))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.magenta.opacity(0.35)))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("alt_\(id)")
    }

    /// How it's ridden: how hard, who with, and (where they apply) free sprints and a heart-rate hold. They stay
    /// set from workout to workout.
    @ViewBuilder private func options(_ w: Workout) -> some View {
        let plan = app.solo
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: tr("How you'll ride it", comment: "A workout's page: the heading over the options for riding it."))
            VStack(alignment: .leading, spacing: 6) {
                Text("INTENSITY").font(Theme.mono(10, .bold)).labelTracking(2).foregroundStyle(Theme.dim)
                HStack(spacing: 8) {
                    ForEach([-0.1, -0.05, 0, 0.05, 0.1], id: \.self) { b in
                        Chip(title: Format.integer(Int((100 * (1 + b)).rounded())) + "%", selected: abs(plan.workoutBias - b) < 0.001, color: Theme.yellow) {
                            app.updateSolo { $0.workoutBias = b }
                        }
                    }
                }
                Text(plan.workoutBias == 0 ? tr("As written. You can still tap + or − while you ride.", comment: "A workout's page: the intensity is 100%. + and − are the ride screen's buttons.")
                     : plan.workoutBias < 0 ? tr("Every target eased by \(Int((abs(plan.workoutBias) * 100).rounded()))%. On the ride it shows as ERG −\(Int((abs(plan.workoutBias) * 100).rounded()))%.", comment: "A workout's page: both numbers are the same percentage. ERG −5% is the badge the ride screen shows: write it as you translated that badge.")
                     : tr("Every target raised by \(Int((abs(plan.workoutBias) * 100).rounded()))%. On the ride it shows as ERG +\(Int((abs(plan.workoutBias) * 100).rounded()))%.", comment: "A workout's page: both numbers are the same percentage. ERG +5% is the badge the ride screen shows: write it as you translated that badge."))
                    .font(Theme.body(11, .medium)).foregroundStyle(Theme.dim)
            }
            toggle(tr("RIDE IT WITH THE BUNCH", comment: "A workout's page: a switch. Short, in capitals."), tr("Three riders do the efforts with you, and have something to say about them."),
                   isOn: Binding(get: { plan.company }, set: { v in app.updateSolo { $0.company = v } }), id: "optCompany")
            if w.steps.contains(where: \.isShortFree) {
                toggle(tr("SPRINTS RIDDEN FREE", comment: "A workout's page: a switch. Short, in capitals."), tr("The trainer lets go of ERG for each sprint, so you can jump as hard as you like. Off, it holds the sprint's target.", comment: "ERG is a trainer mode: keep it as ERG."),
                       isOn: Binding(get: { plan.freeSprints }, set: { v in app.updateSolo { $0.freeSprints = v } }), id: "optFree")
            }
            if [.recovery, .endurance, .tempo].contains(w.focus) || plan.hrCap != nil {
                let suggested = Int((app.profile.maxHR * 0.75).rounded())
                toggle(tr("HOLD MY HEART RATE", comment: "A workout's page: a switch. Short, in capitals."), tr("In the steady and easy parts, the power eases to keep your heart rate at or under the number. Needs a heart-rate strap."),
                       isOn: Binding(get: { plan.hrCap != nil }, set: { v in app.updateSolo { $0.hrCap = v ? suggested : nil } }), id: "optHeart")
                if let cap = plan.hrCap {
                    HStack(spacing: 12) {
                        roundButton("minus") { app.updateSolo { $0.hrCap = max(cap - 1, 80) } }
                        Text(verbatim: Format.integer(cap)).font(Theme.mono(28, .black)).monospacedDigit().foregroundStyle(Theme.magenta)
                        Text("BPM · \(Int((Double(cap) / max(app.profile.maxHR, 1) * 100).rounded()))% OF MAX").font(Theme.mono(10, .bold)).foregroundStyle(Theme.dim)
                        Spacer()
                        roundButton("plus") { app.updateSolo { $0.hrCap = min(cap + 1, 200) } }
                    }
                }
            }
        }
    }

    private func toggle(_ title: String, _ detail: String, isOn: Binding<Bool>, id: String) -> some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Theme.mono(13, .heavy)).foregroundStyle(.white)
                Text(detail).font(Theme.body(11, .medium)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
            }
        }
        .tint(Theme.cyan)
        .accessibilityIdentifier(id)
    }

    private func roundButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 15, weight: .black))
                .frame(width: 40, height: 40)
                .background(Circle().fill(Theme.faint))
                .overlay(Circle().strokeBorder(Theme.magenta.opacity(0.5)))
        }
        .buttonStyle(PressScale())
        .foregroundStyle(.white)
    }
}
