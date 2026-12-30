import SwiftUI
import BikarCore
import BikarApp

/// The home screen's word from your training plan: today's session and a button to ride it (or that it's a rest day,
/// or done, and what's next), with the week so far. With no plan, a line offering one. Either opens the plan's page.
struct TodaySessionCard: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        Group {
            if let schedule = app.planSchedule {
                planned(schedule)
            } else {
                offer
            }
        }
        // The page itself is HomeView's.
        .onAppear { if LaunchFlags.sheet == "plans" { OpenPages.shared.plan = true } }
    }

    // MARK: No plan

    private var offer: some View {
        Button { OpenPages.shared.plan = true } label: {
            HStack(spacing: 12) {
                Image(systemName: "calendar.badge.plus").font(.system(size: 20, weight: .bold)).foregroundStyle(Theme.lime)
                VStack(alignment: .leading, spacing: 2) {
                    Text("TRAIN TO A PLAN", comment: "Home: the card offering a training plan. Capitals, under 22 characters.")
                        .font(Theme.mono(12, .heavy)).foregroundStyle(Theme.lime)
                    Text("Plans of four to twelve weeks, built round your days and hours, that adapt as you ride.",
                         comment: "Home: under the card offering a training plan.")
                        .font(Theme.body(11, .medium)).foregroundStyle(Theme.dim)
                        .fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.forward").foregroundStyle(Theme.dim)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 14).fill(Theme.lime.opacity(0.06)))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.lime.opacity(0.35)))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("planOffer")
    }

    // MARK: On a plan

    @ViewBuilder private func planned(_ s: PlanSchedule) -> some View {
        let week = s.currentWeek.map { s.weeks[$0] }
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: tr("Today's session", comment: "Home: the training plan card's title. Under 20 characters."),
                          trailing: week.map { w in
                              tr("WEEK \(w.index + 1) · \(trData(w.phase).inCapitals)", comment: "Home: the plan's week and phase, like \"WEEK 2 · BUILD\". Capitals.")
                          })
            VStack(alignment: .leading, spacing: 10) {
                Text(trData(s.plan.name).inCapitals).font(Theme.mono(10, .heavy)).labelTracking(1.5).foregroundStyle(Theme.dim).lineLimit(1).minimumScaleFactor(0.7)
                if s.isFinished {
                    message(tr("Plan complete. Well ridden: choose what's next.", comment: "Home: the training plan has ended."), symbol: "flag.checkered", color: Theme.lime)
                } else if let today = s.todayDay, let session = today.session, today.status == .today {
                    sessionBlock(session, day: today)
                } else if let today = s.todayDay, today.status == .done, let session = today.session {
                    message(tr("Done: \(PlanWords.title(session)). Nicely ridden.", comment: "Home: today's plan session is done. %@ is the session, like \"Threshold · 75 min\"."),
                            symbol: "checkmark.circle.fill", color: Theme.lime)
                    nextLine(s)
                } else if s.notStarted, let next = s.next {
                    message(tr("Your plan starts on \(PlanWords.longDate(next.date)).", comment: "Home: a training plan that hasn't begun. %@ is a date like \"Monday 16 November\"."),
                            symbol: "calendar", color: Theme.cyan)
                    nextLine(s)
                } else {
                    message(tr("A rest day. Recovery is when the training sinks in.", comment: "Home: no session today on the training plan."),
                            symbol: "bed.double.fill", color: Theme.cyan)
                    nextLine(s)
                }
                if let week { weekBar(week) }
                OutlineButton(title: tr("SEE THE PLAN", comment: "Home: opens the training plan's calendar. Capitals."), symbol: "calendar") { OpenPages.shared.plan = true }
                .accessibilityIdentifier("planOpen")
            }
            .neonCard(Theme.lime.opacity(0.7), padding: 12)
        }
    }

    private func sessionBlock(_ session: PlanSession, day: PlanDay) -> some View {
        let chosen = app.isChosen(session)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                ZStack {
                    Circle().fill(PlanWords.color(session.kind).opacity(0.18)).frame(width: 44, height: 44)
                    Image(systemName: PlanWords.symbol(session.kind)).font(.system(size: 19, weight: .bold)).foregroundStyle(PlanWords.color(session.kind))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(PlanWords.title(session).inCapitals).font(Theme.mono(15, .black)).foregroundStyle(.white)
                        .lineLimit(1).minimumScaleFactor(0.7)
                    Text(PlanWords.what(session)).font(Theme.body(12, .semibold)).foregroundStyle(Theme.dim).lineLimit(1)
                    Text(tr("TSS \(Int(session.tss.rounded()))", comment: "Training stress score, like \"TSS 75\". Keep TSS as it is unless your language has its own abbreviation."))
                        .font(Theme.mono(10, .heavy)).foregroundStyle(Theme.yellow)
                }
                Spacer(minLength: 0)
                Button { withAnimation(.snappy) { app.choosePlanSession(session) } } label: {
                    Group {
                        if chosen {
                            Text("READY", comment: "Home: the plan session is set up to ride (press Start). Capitals, under 10 characters.")
                        } else {
                            Text("RIDE THIS", comment: "Home: sets up today's plan session to ride. Capitals, under 10 characters.")
                        }
                    }
                    .font(Theme.mono(11, .heavy)).foregroundStyle(.black).lineLimit(1)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(Capsule().fill(chosen ? Theme.lime : Theme.yellow))
                }
                .buttonStyle(PressScale())
                .accessibilityIdentifier("planRideToday")
            }
            if let note = session.note {
                Text(trData(note)).font(Theme.body(12, .medium)).foregroundStyle(.white.opacity(0.85)).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(Array(session.adaptations.enumerated()), id: \.offset) { _, a in
                Label { Text(PlanWords.adaptation(a)) } icon: { Image(systemName: "arrow.triangle.2.circlepath") }
                    .font(Theme.body(11, .semibold)).foregroundStyle(Theme.orange).fixedSize(horizontal: false, vertical: true)
            }
            if let race = session.race {
                PlanRaceRow(race: race)
            }
        }
    }

    private func message(_ text: String, symbol: String, color: Color) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 20, weight: .bold)).foregroundStyle(color).frame(width: 44)
            Text(text).font(Theme.body(13, .semibold)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder private func nextLine(_ s: PlanSchedule) -> some View {
        if let next = s.next, let session = next.session, next.date > s.today {
            Text(tr("Next: \(PlanWords.weekday(next.date)), \(PlanWords.title(session)).", comment: "Home: the plan's next session. First %@ a day of the week, second the session like \"Threshold · 75 min\"."))
                .font(Theme.body(12, .medium)).foregroundStyle(Theme.dim)
        }
    }

    private func weekBar(_ w: PlanScheduleWeek) -> some View {
        let planned = max(w.sessionsPlanned, 1)
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(tr("This week: \(w.sessionsDone) of \(w.sessionsPlanned) sessions", comment: "Home: the plan's week so far. %lld done, %lld planned."))
                Spacer()
                Text(tr("TSS \(Int(w.stressDone.rounded())) / \(Int(w.stressPlanned.rounded()))", comment: "Home: training stress ridden this week and planned, like \"TSS 120 / 340\"."))
            }
            .font(Theme.mono(10, .bold)).foregroundStyle(Theme.dim)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.faint)
                    Capsule().fill(Theme.lime).frame(width: g.size.width * min(Double(w.sessionsDone) / Double(planned), 1))
                }
            }
            .frame(height: 6)
        }
    }
}

/// A race on the calendar the plan offers for a session, with a button to join it once it's open.
struct PlanRaceRow: View {
    @Environment(AppModel.self) private var app
    let race: PlanRace

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: race.event.mode.symbol).font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.magenta)
            Text(PlanWords.race(race)).font(Theme.body(11, .semibold)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if race.event.isJoinable(at: Date()) {
                Button { app.startMultiplayer(race.event) } label: {
                    Text("JOIN", comment: "Training plan: joins the race offered for a session. Capitals.")
                        .font(Theme.mono(11, .heavy)).foregroundStyle(.black)
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(Capsule().fill(Theme.magenta))
                }
                .buttonStyle(PressScale())
                .accessibilityIdentifier("planJoinRace")
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.magenta.opacity(0.08)))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.magenta.opacity(0.35)))
    }
}
