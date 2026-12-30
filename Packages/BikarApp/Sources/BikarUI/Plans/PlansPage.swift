import SwiftUI
import BikarCore
import BikarApp

/// The training plan's page, full screen: on a plan, its calendar (this week, then every week, each day's session and
/// what became of it) and the way to change your days or leave; with none, the plans to choose from.
struct PlansPage: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var path: [String] = LaunchFlags.value("-bikar-plan-setup").map { [$0] } ?? []
    @State private var picked: PlanDay?
    @State private var changing = false
    @State private var leaving = false

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if let s = app.planSchedule {
                        PlanCalendar(schedule: s) { picked = $0 }
                        actions
                    } else {
                        PlanChooser()
                    }
                }
                .padding(16)
            }
            .background(Theme.bg)
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .top, spacing: 0) {
                PageHeader(title: tr("Training plan", comment: "The training plan page's title. Under 20 characters."),
                           subtitle: app.plans.plan.map { trData($0.name) }) { dismiss() }
            }
            .navigationDestination(for: String.self) { id in PlanSetupView(planID: id, editing: false) { path = [] } }
        }
        .sheet(item: $picked) { day in
            NavigationStack { PlanDayView(date: day.date) { picked = nil; dismiss() } }
                .macScaled()
                .presentationBackground(Theme.bg)
        }
        .sheet(isPresented: $changing) {
            if let id = app.plans.enrolment?.planID {
                NavigationStack { PlanSetupView(planID: id, editing: true) { changing = false } }
                    .macScaled()
                    .sheetSizing(page: true)
                    .presentationBackground(Theme.bg)
            }
        }
        .bikarDialog(tr("Leave this plan?", comment: "Training plan: the dialog before leaving a plan."), isPresented: $leaving,
                     message: tr("Your rides stay. You can start this plan, or another, again at any time.", comment: "Training plan: the dialog before leaving a plan.")) {
            BikarDialogButton(tr("Leave the plan", comment: "Training plan: confirms leaving a plan."), role: .destructive) { app.plans.leave() }
            BikarDialogButton(tr("Stay on it", comment: "Training plan: keeps the plan."), role: .cancel) {}
        }
        .onAppear {
            app.plans.rescan()
            if LaunchFlags.value("-bikar-plan-day") == "today", let today = app.planSchedule?.todayDay { picked = today }
        }
    }

    private var actions: some View {
        VStack(spacing: 10) {
            OutlineButton(title: tr("CHANGE DAYS AND HOURS", comment: "Training plan: opens the plan's settings. Capitals."), symbol: "slider.horizontal.3") { changing = true }
            .accessibilityIdentifier("planChange")
            Button { leaving = true } label: {
                Text("LEAVE THE PLAN", comment: "Training plan: stops following the plan. Capitals.")
                    .font(Theme.mono(12, .heavy)).foregroundStyle(Theme.magenta)
                    .frame(maxWidth: .infinity).padding(.vertical, 10)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("planLeave")
        }
    }
}

// MARK: - The calendar

/// A plan's weeks: where you are, this week day by day, and every week as a row of days.
struct PlanCalendar: View {
    @Environment(AppModel.self) private var app
    let schedule: PlanSchedule
    let onDay: (PlanDay) -> Void

    var body: some View {
        let s = schedule
        let current = s.currentWeek.map { s.weeks[$0] } ?? (s.notStarted ? s.weeks.first : s.weeks.last)
        VStack(alignment: .leading, spacing: 20) {
            header(s, current)
            if let current {
                VStack(alignment: .leading, spacing: 8) {
                    SectionHeader(title: tr("This week", comment: "Training plan: the current week's days. Under 20 characters."),
                                  trailing: tr("WEEK \(current.index + 1) · \(trData(current.phase).inCapitals)", comment: "Training plan: a week's number and phase, like \"WEEK 2 · BUILD\". Capitals."))
                    if let note = current.note {
                        Text(trData(note)).font(Theme.body(12, .medium)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach(current.days) { d in
                        if d.session != nil || !d.rides.isEmpty { dayRow(d) }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(title: tr("Every week", comment: "Training plan: the whole plan, week by week. Under 20 characters."))
                weekdayHeader
                ForEach(s.weeks) { w in weekRow(w, current: w.index == current?.index) }
                legend
            }
        }
    }

    private func header(_ s: PlanSchedule, _ current: PlanScheduleWeek?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(trData(s.plan.name).inCapitals).font(Theme.display(24)).foregroundStyle(Theme.sunset).lineLimit(1).minimumScaleFactor(0.6)
            if !s.plan.summary.isEmpty {
                Text(trData(s.plan.summary)).font(Theme.body(13, .medium)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 0) {
                if let current {
                    stat(s.plan.repeats ? "\(current.index + 1)" : "\(current.index + 1)/\(s.plan.weeks.count)",
                         tr("WEEK", comment: "Training plan: label under the week number. Capitals, short."))
                    stat("\(current.sessionsDone)/\(current.sessionsPlanned)", tr("SESSIONS", comment: "Training plan: label under sessions done of planned this week. Capitals, short."))
                    stat("\(Int(current.stressDone.rounded()))/\(Int(current.stressPlanned.rounded()))", tr("TSS", comment: "Training plan: label under stress ridden of planned. Keep TSS unless your language has its own."))
                }
                stat(tr("\(PlanCard.hours(s.enrolment.hours)) h", comment: "Training plan: weekly hours, like \"6 h\"."), tr("A WEEK", comment: "Training plan: label under the weekly hours. Capitals, short."))
            }
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.faint))
            if s.ftpChanged {
                Label {
                    Text(tr("Your FTP has gone from \(Int(s.enrolment.ftpAtStart.rounded())) W to \(Int(s.ftp.rounded())) W since the plan began: every session's targets have moved with it.",
                            comment: "Training plan: the threshold changed. Two numbers of watts."))
                } icon: { Image(systemName: "bolt.fill") }
                .font(Theme.body(12, .semibold)).foregroundStyle(Theme.lime).fixedSize(horizontal: false, vertical: true)
            }
            Text("Miss a session and the plan moves it to a free day that week, or drops it. Tired, and it eases off. Your FTP is tested every four to six weeks.",
                 comment: "Training plan: how the plan adapts, under its header.")
                .font(Theme.body(11, .medium)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
        }
        .neonCard(Theme.lime.opacity(0.6), padding: 14)
    }

    private func stat(_ v: String, _ l: String) -> some View { StatCell(v, l) }

    /// One day of this week: the day, the session, and what became of it.
    private func dayRow(_ d: PlanDay) -> some View {
        Button { onDay(d) } label: {
            HStack(spacing: 12) {
                VStack(spacing: 0) {
                    Text(PlanWords.shortDay(d.date).inCapitals).font(Theme.mono(10, .heavy)).foregroundStyle(d.status == .today ? Theme.yellow : Theme.dim)
                    Text(d.date.formatted(.dateTime.day().locale(Localizer.shared.locale))).font(Theme.mono(17, .black)).foregroundStyle(.white)
                }
                .frame(width: 44)
                if let s = d.session {
                    RoundedRectangle(cornerRadius: 2).fill(PlanWords.color(s.kind)).frame(width: 4, height: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(PlanWords.title(s).inCapitals).font(Theme.mono(13, .heavy)).foregroundStyle(faded(d) ? Theme.dim : .white)
                            .strikethrough(isMissed(d)).lineLimit(1).minimumScaleFactor(0.7)
                        Text(PlanWords.what(s)).font(Theme.body(11, .medium)).foregroundStyle(Theme.dim).lineLimit(1)
                        if !s.adaptations.isEmpty, d.isAhead {
                            Text(PlanWords.adaptation(s.adaptations.last!)).font(Theme.body(10, .semibold)).foregroundStyle(Theme.orange).lineLimit(2)
                        }
                    }
                } else {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("EXTRA RIDE", comment: "Training plan: a ride on a day with nothing planned. Capitals.").font(Theme.mono(13, .heavy)).foregroundStyle(.white)
                        Text(tr("TSS \(Int(d.stress.rounded()))", comment: "Training stress score, like \"TSS 75\".")).font(Theme.body(11, .medium)).foregroundStyle(Theme.dim)
                    }
                }
                Spacer(minLength: 0)
                statusTag(d)
                Image(systemName: "chevron.forward").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.dim)
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 12).fill(d.status == .today ? Theme.yellow.opacity(0.08) : Theme.faint))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(d.status == .today ? Theme.yellow.opacity(0.5) : .clear))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("planDay_\(d.weekday)")
    }

    private func faded(_ d: PlanDay) -> Bool {
        switch d.status {
        case .missed, .moved, .skipped: true
        default: false
        }
    }

    private func isMissed(_ d: PlanDay) -> Bool { d.status == .missed || d.status == .skipped }

    @ViewBuilder private func statusTag(_ d: PlanDay) -> some View {
        if let text = PlanWords.status(d) {
            let color: Color = d.status == .done ? Theme.lime : d.status == .today ? Theme.yellow : Theme.dim
            Text(text.inCapitals).font(Theme.mono(9, .heavy)).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.7)
                .padding(.horizontal, 7).padding(.vertical, 4)
                .background(Capsule().fill(color.opacity(0.12)))
        }
    }

    // MARK: Every week

    private var columns: [GridItem] { Array(repeating: GridItem(.flexible(), spacing: 4), count: 7) }

    private var weekdayHeader: some View {
        let monday = schedule.weeks.first?.start ?? schedule.today
        return HStack(spacing: 4) {
            Color.clear.frame(width: 56)
            LazyVGrid(columns: columns, spacing: 4) {
                ForEach(0..<7, id: \.self) { i in
                    let d = Calendar.current.date(byAdding: .day, value: i, to: monday) ?? monday
                    Text(PlanWords.shortDay(d).inCapitals).font(Theme.mono(9, .heavy)).foregroundStyle(Theme.dim).lineLimit(1).minimumScaleFactor(0.6)
                }
            }
        }
    }

    private func weekRow(_ w: PlanScheduleWeek, current: Bool) -> some View {
        HStack(spacing: 4) {
            VStack(alignment: .leading, spacing: 1) {
                Text(tr("WK \(w.index + 1)", comment: "Training plan: a week's number in the grid, like \"WK 3\". Capitals, very short."))
                    .font(Theme.mono(11, .black)).foregroundStyle(current ? Theme.yellow : .white)
                Text(trData(w.phase).inCapitals).font(Theme.mono(7, .bold)).foregroundStyle(Theme.dim).lineLimit(1).minimumScaleFactor(0.6)
            }
            .frame(width: 56, alignment: .leading)
            LazyVGrid(columns: columns, spacing: 4) {
                ForEach(w.days) { d in cell(d) }
            }
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 4)
        .background(RoundedRectangle(cornerRadius: 10).fill(current ? Theme.yellow.opacity(0.06) : .clear))
    }

    private func cell(_ d: PlanDay) -> some View {
        Button { if d.session != nil || !d.rides.isEmpty { onDay(d) } } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 6)
                    .fill(d.session.map { PlanWords.color($0.kind).opacity(faded(d) ? 0.12 : 0.3) } ?? Theme.faint.opacity(d.isRidingDay ? 1 : 0.4))
                if let s = d.session {
                    VStack(spacing: 1) {
                        Image(systemName: PlanWords.symbol(s.kind)).font(.system(size: 11, weight: .bold))
                        Text("\(s.minutes)").font(Theme.mono(9, .heavy)).monospacedDigit()
                    }
                    .foregroundStyle(faded(d) ? Theme.dim : .white)
                } else if !d.rides.isEmpty {
                    Image(systemName: "bicycle").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.dim)
                }
                mark(d)
            }
            .frame(height: 42)
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(d.status == .today ? Theme.yellow : .clear, lineWidth: 1.5))
        }
        .buttonStyle(.plain)
        // "Tuesday 17 November, Threshold · 75 min, Missed"; a day with nothing on it is passed over.
        .accessibilityLabel([PlanWords.longDate(d.date), d.session.map { PlanWords.title($0) }, PlanWords.status(d)].compactMap { $0 }.joined(separator: ", "))
        .accessibilityHidden(d.session == nil && d.rides.isEmpty)
    }

    @ViewBuilder private func mark(_ d: PlanDay) -> some View {
        let symbol: String? = switch d.status {
        case .done: "checkmark.circle.fill"
        case .missed: "xmark.circle.fill"
        case .moved: "arrow.right.circle.fill"
        case .skipped: "minus.circle.fill"
        default: d.session?.adaptations.isEmpty == false && d.isAhead ? "arrow.triangle.2.circlepath.circle.fill" : nil
        }
        if let symbol {
            Image(systemName: symbol).font(.system(size: 10, weight: .bold))
                .foregroundStyle(d.status == .done ? Theme.lime : d.status == .missed ? Theme.magenta : Theme.orange)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .padding(2)
        }
    }

    private var legend: some View {
        let kinds = Array(Set(schedule.days.compactMap { $0.session?.kind })).sorted { $0.rawValue < $1.rawValue }
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 6)], alignment: .leading, spacing: 6) {
            ForEach(kinds) { k in
                HStack(spacing: 5) {
                    RoundedRectangle(cornerRadius: 2).fill(PlanWords.color(k)).frame(width: 10, height: 10)
                    Text(PlanWords.kind(k)).font(Theme.body(10, .semibold)).foregroundStyle(Theme.dim).lineLimit(1)
                }
            }
        }
        .padding(.top, 4)
    }
}

// MARK: - Choosing a plan

/// The plans to choose from: Bikar's six and any of your own, each a link to setting it up.
struct PlanChooser: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Pick a plan, then your days and hours. Bikar lays out every session on them, picks each workout, and adapts as you go: missed sessions move, tired days ease off, and your FTP is retested every four to six weeks.",
                 comment: "Training plan page: the introduction when you're not on a plan.")
                .font(Theme.body(13, .medium)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 10)], spacing: 10) {
                ForEach(app.plans.plans) { p in
                    NavigationLink(value: p.id) { PlanCard(plan: p) }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("plan_\(p.id)")
                }
            }
            ForEach(app.plans.fileProblems, id: \.self) { problem in
                Text(problem).font(Theme.body(12, .semibold)).foregroundStyle(Theme.orange).fixedSize(horizontal: false, vertical: true)
            }
            Text("Plans of your own go in the Files app, in Bikar › Plans: docs/agents/writing-plans.md in Bikar's source says how to write one.",
                 comment: "Training plan page: where riders' own plan files go.")
                .font(Theme.body(11, .medium)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// A plan as a card: its name, length, hours and what it's for.
struct PlanCard: View {
    let plan: TrainingPlan

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: Self.symbol(plan.goal)).font(.system(size: 14, weight: .bold)).foregroundStyle(Theme.lime)
                Text(trData(plan.name).inCapitals).font(Theme.mono(15, .black)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 0)
                Text(plan.repeats ? tr("\(plan.weeks.count)-WEEK CYCLE", comment: "Training plan card: a plan that repeats, like \"4-WEEK CYCLE\". Capitals.")
                     : tr("\(plan.weeks.count) WEEKS", comment: "Training plan card: a plan's length, like \"6 WEEKS\". Capitals."))
                    .font(Theme.mono(11, .heavy)).foregroundStyle(Theme.yellow)
            }
            Text(trData(plan.summary)).font(Theme.body(12, .semibold)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
            if let note = plan.note {
                Text(trData(note)).font(Theme.body(11, .medium)).foregroundStyle(Theme.dim).lineLimit(3).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 10) {
                Text(tr("\(Self.hours(plan.hours.lowerBound))–\(Self.hours(plan.hours.upperBound)) H A WEEK", comment: "Training plan card: the hours it suits, like \"4–10 H A WEEK\". Capitals."))
                Text(tr("\(plan.days.lowerBound)–\(plan.days.upperBound) DAYS", comment: "Training plan card: the days a week it suits, like \"3–6 DAYS\". Capitals."))
                if plan.origin == .imported { Text("YOURS", comment: "Training plan card: a plan from the rider's own file. Capitals.").foregroundStyle(Theme.cyan) }
                Spacer(minLength: 0)
            }
            .font(Theme.mono(10, .heavy)).foregroundStyle(Theme.dim)
        }
        .neonCard(Theme.violet.opacity(0.5), padding: 12)
        .contentShape(Rectangle())
    }

    static func hours(_ h: Double) -> String { Format.number(h, decimals: h == h.rounded() ? 0 : 1) }

    static func symbol(_ g: TrainingPlan.Goal) -> String {
        switch g {
        case .ftp: "bolt.fill"
        case .base: "road.lanes"
        case .climbing, .sportive: "mountain.2.fill"
        case .comeback: "arrow.uturn.backward.circle.fill"
        case .race: "flag.checkered"
        case .maintain: "arrow.triangle.2.circlepath"
        }
    }
}

// MARK: - Days and hours

/// Setting a plan up (or changing the one you're on): your days, hours a week, long-ride day, when you usually ride (for
/// the races it offers) and, for a new plan, when it starts. The first week is shown as it would be.
struct PlanSetupView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let planID: String
    let editing: Bool
    let onDone: () -> Void

    @State private var days: Set<Int> = [2, 4, 6, 7]
    @State private var hours = 6.0
    @State private var longDay: Int? = nil
    @State private var rideHour = 18
    @State private var nextMonday = false
    @State private var loaded = false

    var body: some View {
        let plan = app.plans.plans.first { $0.id == planID }
        ScrollView {
            if let plan {
                VStack(alignment: .leading, spacing: 18) {
                    if let note = plan.note {
                        Text(trData(note)).font(Theme.body(13, .medium)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
                    }
                    daysPicker(plan)
                    hoursPicker(plan)
                    longDayPicker
                    rideTimePicker
                    if !editing { startPicker }
                    preview(plan)
                }
                .padding(16)
            }
        }
        .background(Theme.bg)
        .navigationTitle(plan.map { trData($0.name) } ?? "")
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .top, spacing: 0) { PageHeader(title: plan.map { trData($0.name) } ?? "", back: true) { dismiss() } }
        .safeAreaInset(edge: .bottom) {
            if let plan {
                MainButton(title: editing ? tr("SAVE CHANGES", comment: "Training plan setup: saves new days and hours. Capitals.")
                                : tr("START THE PLAN", comment: "Training plan setup: starts the plan. Capitals."),
                           look: days.isEmpty ? .off : .go) { go(plan) }
                    .accessibilityIdentifier("planStart")
                    .mainButtonBar()
            }
        }
        .onAppear(perform: load)
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        if editing, let e = app.plans.enrolment {
            days = Set(e.days)
            hours = e.hours
            longDay = e.longDay
            rideHour = e.rideHour
        }
    }

    private func go(_ plan: TrainingPlan) {
        let chosen = days.sorted()
        if editing {
            app.plans.update(days: chosen, hours: hours, longDay: longDay, rideHour: rideHour)
        } else {
            app.plans.start(plan, days: chosen, hours: hours, longDay: longDay, start: startDate, rideHour: rideHour, ftp: app.profile.ftp)
        }
        onDone()
    }

    private var startDate: Date { nextMonday ? Calendar.current.date(byAdding: .day, value: 7, to: PlanStore.monday(of: Date())) ?? Date() : Date() }

    /// Monday … Sunday, as dates in the week holding today (only their names are shown).
    private var weekDates: [Date] {
        let monday = PlanStore.monday(of: Date())
        return (0..<7).map { Calendar.current.date(byAdding: .day, value: $0, to: monday) ?? monday }
    }

    private func daysPicker(_ plan: TrainingPlan) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: tr("Your riding days", comment: "Training plan setup: heading over the days of the week. Under 20 characters."),
                          trailing: tr("\(days.count) A WEEK", comment: "Training plan setup: how many days chosen, like \"4 A WEEK\". Capitals."))
            HStack(spacing: 6) {
                ForEach(1...7, id: \.self) { d in
                    let on = days.contains(d)
                    Button {
                        withAnimation(.snappy) {
                            if on { days.remove(d) } else { days.insert(d) }
                            if let l = longDay, !days.contains(l) { longDay = nil }
                        }
                    } label: {
                        Text(PlanWords.shortDay(weekDates[d - 1]).inCapitals).font(Theme.mono(12, .heavy)).lineLimit(1).minimumScaleFactor(0.6)
                            .frame(maxWidth: .infinity).padding(.vertical, 12)
                            .foregroundStyle(on ? .black : .white)
                            .background(RoundedRectangle(cornerRadius: 10).fill(on ? AnyShapeStyle(Theme.lime) : AnyShapeStyle(Theme.faint)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("planDayToggle_\(d)")
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            if !days.isEmpty && !plan.days.contains(days.count) {
                Text(tr("This plan is made for \(plan.days.lowerBound) to \(plan.days.upperBound) days a week. It will still fit itself to yours.",
                        comment: "Training plan setup: the rider chose a number of days outside the plan's range. Two numbers of days."))
                    .font(Theme.body(11, .semibold)).foregroundStyle(Theme.orange).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func hoursPicker(_ plan: TrainingPlan) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: tr("Hours a week", comment: "Training plan setup: heading over the weekly hours. Under 20 characters."))
            HStack(spacing: 14) {
                round("minus") { hours = max(hours - 0.5, 1) }
                Text(PlanCard.hours(hours)).font(Theme.mono(30, .black)).monospacedDigit().foregroundStyle(Theme.yellow)
                Text("HOURS", comment: "Training plan setup: unit after the weekly hours. Capitals.").font(Theme.mono(11, .bold)).foregroundStyle(Theme.dim)
                Spacer()
                round("plus") { hours = min(hours + 0.5, 20) }
            }
            .accessibilityIdentifier("planHours")
            if !plan.hours.contains(hours) {
                Text(tr("This plan is made for \(PlanCard.hours(plan.hours.lowerBound)) to \(PlanCard.hours(plan.hours.upperBound)) hours a week. Its sessions will be shortened or lengthened to fit.",
                        comment: "Training plan setup: the rider chose hours outside the plan's range. Two numbers of hours."))
                    .font(Theme.body(11, .semibold)).foregroundStyle(Theme.orange).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var longDayPicker: some View {
        let chosen = days.sorted()
        let auto = PlanEnrolment(planID: planID, start: Date(), days: chosen, hours: hours, ftpAtStart: 0).longRideDay
        return VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: tr("Long ride on", comment: "Training plan setup: heading over the long ride's day. Under 20 characters."))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(chosen, id: \.self) { d in
                        Chip(title: PlanWords.weekday(weekDates[d - 1]).inCapitals, selected: (longDay ?? auto) == d, color: Theme.cyan) { longDay = d }
                    }
                }
            }
        }
    }

    private var rideTimePicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: tr("You usually ride at", comment: "Training plan setup: heading over the time of day, used to offer races. Under 24 characters."))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach([6, 7, 8, 12, 17, 18, 19, 20, 21], id: \.self) { h in
                        let time = Calendar.current.date(bySettingHour: h, minute: 0, second: 0, of: Date()) ?? Date()
                        Chip(title: time.formatted(.dateTime.hour().minute().locale(Localizer.shared.locale)), selected: rideHour == h, color: Theme.magenta) { rideHour = h }
                    }
                }
            }
            Text("Races on the calendar near this time can stand in for some sessions.", comment: "Training plan setup: why it asks the time of day.")
                .font(Theme.body(11, .medium)).foregroundStyle(Theme.dim)
        }
    }

    private var startPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: tr("Start", comment: "Training plan setup: heading over when the plan starts. Under 20 characters."))
            HStack(spacing: 8) {
                Chip(title: tr("TODAY", comment: "Training plan setup: start the plan today. Capitals."), selected: !nextMonday, color: Theme.yellow) { nextMonday = false }
                Chip(title: tr("NEXT MONDAY", comment: "Training plan setup: start the plan next Monday. Capitals."), selected: nextMonday, color: Theme.yellow) { nextMonday = true }
            }
            Text("Starting today, the first week uses the days left in it.", comment: "Training plan setup: what starting today means.")
                .font(Theme.body(11, .medium)).foregroundStyle(Theme.dim)
        }
    }

    /// The first week (or, changing a plan, this week) as these choices would lay it out.
    @ViewBuilder private func preview(_ plan: TrainingPlan) -> some View {
        if !days.isEmpty {
            let e = PlanEnrolment(planID: plan.id, start: editing ? (app.plans.enrolment?.start ?? Date()) : startDate, days: days.sorted(), hours: hours,
                                  longDay: longDay, rideHour: rideHour, ftpAtStart: app.profile.ftp, changes: editing ? (app.plans.enrolment?.changes ?? []) : [])
            let s = PlanSchedule(plan: plan, enrolment: e, fitness: app.fitness.model, rides: app.trainingRides)
            let week = editing ? (s.currentWeek.map { s.weeks[$0] } ?? s.weeks.first) : s.weeks.first
            if let week {
                VStack(alignment: .leading, spacing: 6) {
                    SectionHeader(title: editing ? tr("This week would be", comment: "Training plan setup: preview heading when changing a plan. Under 24 characters.")
                                  : tr("Your first week", comment: "Training plan setup: preview heading. Under 20 characters."),
                                  trailing: tr("TSS \(Int(week.stressPlanned.rounded()))", comment: "Training stress score, like \"TSS 75\"."))
                    ForEach(week.days.filter { $0.session != nil && $0.status != .before }) { d in
                        HStack(spacing: 10) {
                            Text(PlanWords.weekday(d.date)).font(Theme.mono(11, .heavy)).foregroundStyle(Theme.dim).frame(width: 96, alignment: .leading).lineLimit(1)
                            RoundedRectangle(cornerRadius: 2).fill(PlanWords.color(d.session!.kind)).frame(width: 4, height: 16)
                            Text(PlanWords.title(d.session!)).font(Theme.body(13, .semibold)).foregroundStyle(.white).lineLimit(1)
                            Spacer(minLength: 0)
                        }
                    }
                }
            }
        }
    }

    private func round(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 15, weight: .black))
                .frame(width: 40, height: 40)
                .background(Circle().fill(Theme.faint))
                .overlay(Circle().strokeBorder(Theme.yellow.opacity(0.5)))
        }
        .buttonStyle(PressScale())
        .foregroundStyle(.white)
    }
}

// MARK: - One day

/// A day of the plan in full: the session, why it's there, what's changed and what was ridden; and, for one still to
/// ride, riding it, skipping it or moving it.
struct PlanDayView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let date: Date
    /// Closes the plan's page too, once a session is chosen to ride.
    let onRide: () -> Void

    var body: some View {
        let schedule = app.planSchedule
        let day = schedule?.day(date)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(PlanWords.longDate(date).inCapitals).font(Theme.display(20)).foregroundStyle(Theme.sunset)
                if let day, let s = day.session {
                    session(s, day: day)
                    if let schedule, day.isAhead { actions(s, day: day, schedule: schedule) }
                }
                if let day, !day.rides.isEmpty {
                    let minutes = day.rides.reduce(0) { $0 + $1.minutes }
                    Label {
                        Text(tr("Ridden: \(minutes) min, TSS \(Int(day.stress.rounded())).", comment: "Training plan: what was ridden on a day. %lld minutes, %lld training stress."))
                    } icon: { Image(systemName: "bicycle") }
                    .font(Theme.body(13, .semibold)).foregroundStyle(Theme.lime)
                }
                if app.plans.changeOn(date) != nil {
                    Button { app.plans.change(date, nil) } label: {
                        Text("UNDO MY CHANGE", comment: "Training plan: undoes a skip or move the rider made. Capitals.")
                            .font(Theme.mono(12, .heavy)).foregroundStyle(Theme.cyan)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("planUndo")
                }
            }
            .padding(16)
        }
        .background(Theme.bg)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { DoneButton { dismiss() } }
        }
    }

    private func session(_ s: PlanSession, day: PlanDay) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: PlanWords.symbol(s.kind)).font(.system(size: 20, weight: .bold)).foregroundStyle(PlanWords.color(s.kind))
                VStack(alignment: .leading, spacing: 2) {
                    Text(PlanWords.title(s).inCapitals).font(Theme.mono(16, .black)).foregroundStyle(.white)
                    Text(PlanWords.what(s)).font(Theme.body(12, .semibold)).foregroundStyle(Theme.dim)
                }
                Spacer(minLength: 0)
                if let status = PlanWords.status(day) {
                    Text(status.inCapitals).font(Theme.mono(10, .heavy)).foregroundStyle(day.status == .done ? Theme.lime : Theme.yellow)
                }
            }
            if let w = s.workout.flatMap({ Workout.find($0.id) }) {
                WorkoutStrip(workout: w, showsLabels: true)
                    .frame(height: 90)
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color(hex: 0x0A0618)))
                Text(w.summary).font(Theme.body(12, .medium)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
            }
            Text(tr("TSS \(Int(s.tss.rounded()))", comment: "Training stress score, like \"TSS 75\".")).font(Theme.mono(11, .heavy)).foregroundStyle(Theme.yellow)
            if let note = s.note {
                Text(trData(note)).font(Theme.body(13, .medium)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
            }
            Text(s.kind.focus?.why ?? "").font(Theme.body(12, .medium)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
            ForEach(Array(s.adaptations.enumerated()), id: \.offset) { _, a in
                Label { Text(PlanWords.adaptation(a)) } icon: { Image(systemName: "arrow.triangle.2.circlepath") }
                    .font(Theme.body(12, .semibold)).foregroundStyle(Theme.orange).fixedSize(horizontal: false, vertical: true)
            }
            if let easy = day.displaced {
                Text(tr("It takes the place of \(PlanWords.title(easy)).", comment: "Training plan: a moved session replaced an easy one. %@ is the easy session, like \"Recovery · 30 min\"."))
                    .font(Theme.body(11, .medium)).foregroundStyle(Theme.dim)
            }
            if let race = s.race, day.isAhead { PlanRaceRow(race: race) }
        }
        .neonCard(PlanWords.color(s.kind).opacity(0.6), padding: 14)
    }

    /// Ride it, skip it, or move it to another day this week (or the next few days).
    private func actions(_ s: PlanSession, day: PlanDay, schedule: PlanSchedule) -> some View {
        // Today on, within a week of it, and not a day already ridden. A day with a session swaps with it.
        let later = schedule.days.filter { d in
            d.date >= schedule.today && d.date != day.date && abs(d.date.timeIntervalSince(day.date)) < 7 * 86_400 && d.status != .done
        }
        return VStack(alignment: .leading, spacing: 10) {
            if day.status == .today {
                Button {
                    app.choosePlanSession(s)
                    onRide()
                } label: {
                    Text("RIDE THIS", comment: "Training plan: sets up the session to ride. Capitals.")
                        .font(Theme.mono(16, .black)).frame(maxWidth: .infinity).padding(.vertical, 14)
                        .foregroundStyle(.black).background(Capsule().fill(Theme.sunset))
                }
                .buttonStyle(PressScale())
                .accessibilityIdentifier("planRideDay")
            }
            if !later.isEmpty {
                Text("MOVE IT TO", comment: "Training plan: heading over the days a session can move to. Capitals.").font(Theme.mono(10, .heavy)).labelTracking(1.5).foregroundStyle(Theme.dim)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(later) { d in
                            Chip(title: PlanWords.shortDay(d.date).inCapitals + " " + PlanWords.shortDate(d.date).inCapitals, selected: false, color: Theme.cyan) {
                                app.plans.change(day.date, .move(to: d.date))
                                dismiss()
                            }
                        }
                    }
                }
            }
            Button {
                app.plans.change(day.date, .skip)
                dismiss()
            } label: {
                Text("SKIP IT", comment: "Training plan: skips a session. Capitals.")
                    .font(Theme.mono(13, .heavy)).foregroundStyle(Theme.magenta)
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                    .background(Capsule().strokeBorder(Theme.magenta.opacity(0.5)))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("planSkip")
        }
    }
}
