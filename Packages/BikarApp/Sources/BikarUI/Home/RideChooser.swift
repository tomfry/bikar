import SwiftUI
import UIKit
import BikarCore
import BikarApp

/// The first thing you see when Bikar opens: what kind of ride today? Ride solo (workouts, solo races, free rides)
/// or with others (races on the calendar, group rides). One tap and you're on that home screen; last time's choice
/// is marked. The switch at the top of the home screen changes it any time after.
struct RideChooser: View {
    @Environment(AppModel.self) private var app
    let choose: (PlayMode) -> Void

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width > 700
            ZStack {
                // The startup screen's sunset carries on behind the question: the stars, the sun on the horizon, the grid.
                StartupBackdrop().ignoresSafeArea()
                ScrollView {
                    VStack(spacing: wide ? 34 : 24) {
                        VStack(spacing: 10) {
                            Image("LaunchLogo").resizable().scaledToFit().frame(maxWidth: wide ? 360 : 260)
                                .shadow(color: Theme.magenta.opacity(0.5), radius: 16)
                                .accessibilityLabel(Text(verbatim: "Bikar"))
                            Text("WHAT'S TODAY'S RIDE?").font(Theme.mono(wide ? 20 : 16, .black)).labelTracking(3).foregroundStyle(.white)
                                .multilineTextAlignment(.center)
                                .shadow(color: .black.opacity(0.6), radius: 6)
                        }
                        .padding(.top, wide ? 40 : 24)
                        // Side by side on a wide screen, one above the other on a phone: the same size either way.
                        EqualCards(horizontal: wide, spacing: wide ? 22 : 16) {
                            card(.solo, title: tr("RIDE SOLO", comment: "The first screen: the title of the solo card. Short, in capitals."), symbol: "figure.indoor.cycle",
                                 lines: [tr("Workouts with a coach"), tr("Race the twelve rivals"), tr("Just ride a map")],
                                 accent: Theme.yellow, gradient: Theme.sunset, live: nil)
                            card(.together, title: tr("WITH OTHERS", comment: "The first screen: the title of the card for riding with other people. Short, in capitals."), symbol: "person.3.fill",
                                 lines: [tr("Races on the calendar, bots filling the field"), tr("Group rides and workouts"), tr("A practice race to start")],
                                 accent: Theme.cyan, gradient: LinearGradient(colors: [Theme.cyan, Theme.violet], startPoint: .top, endPoint: .bottom),
                                 live: nextRace)
                        }
                        .frame(maxWidth: wide ? 900 : 560)
                        Text("Switch any time at the top of the home screen.")
                            .font(Theme.body(13, .medium)).foregroundStyle(.white.opacity(0.7)).multilineTextAlignment(.center)
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 30)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: geo.size.height)
                }
            }
        }
        .accessibilityIdentifier("rideChooser")
    }

    /// "Next race: Scratch race · London Loop in 12 min".
    private var nextRace: String? {
        let now = Date()
        guard let e = EventCalendar.events(around: now).first(where: { $0.mode.isRace && $0.start > now }) else { return nil }
        let mins = max(1, Int(e.start.timeIntervalSince(now) / 60))
        let when = mins < 60 ? tr("in \(mins) min", comment: "The first screen: when the next race starts, in minutes from now.")
            : Format.date(e.start, date: .omitted, time: .shortened)
        // The race's kind, not its calendar name ("2026-W46 · Stage 4 · Elimination" reads as a code).
        let kind = e.stage.map { tr("\(e.mode.title) · Stage \($0)", comment: "A race's kind and its stage in a series: Scratch race · Stage 4.") } ?? e.mode.title
        return tr("Next race: \(kind) · \(e.design?.name ?? e.mapID) \(when)",
                  comment: "The first screen: the next race. Placeholder 1 is its kind (Scratch race), 2 the map's name, 3 when (in 12 min, or a time).")
    }

    private func card(_ mode: PlayMode, title: String, symbol: String, lines: [String], accent: Color,
                      gradient: LinearGradient, live: String?) -> some View {
        let last = app.playMode == mode
        return Button { choose(mode) } label: {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    Image(systemName: symbol).font(.system(size: 26, weight: .bold)).foregroundStyle(.black)
                        .frame(width: 56, height: 56)
                        .background(Circle().fill(gradient))
                        .shadow(color: accent.opacity(0.6), radius: 12)
                    Text(title).font(Theme.mono(22, .black)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7)
                    Spacer(minLength: 0)
                    if last {
                        Text("LAST TIME").font(Theme.mono(9, .black)).labelTracking(1).foregroundStyle(.black)
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(Capsule().fill(accent))
                    }
                }
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(lines, id: \.self) { l in
                        Label(l, systemImage: "chevron.forward").font(Theme.body(15, .medium)).foregroundStyle(.white.opacity(0.85))
                            .labelStyle(BulletLabel(color: accent))
                    }
                }
                if let live {
                    Label(live, systemImage: "flag.checkered").font(Theme.mono(11, .heavy)).foregroundStyle(accent)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
                HStack {
                    Spacer()
                    // Both buttons one width, so the two cards match.
                    Text(mode == .solo ? "RIDE SOLO" : "RIDE WITH OTHERS").font(Theme.mono(14, .black)).foregroundStyle(.black)
                        .lineLimit(1).minimumScaleFactor(0.8)
                        .frame(width: 190)
                        .padding(.vertical, 11)
                        .background(Capsule().fill(gradient))
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 22).fill(Theme.panel.opacity(0.9)))
            .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(accent.opacity(last ? 0.9 : 0.4), lineWidth: last ? 2 : 1))
            .shadow(color: accent.opacity(last ? 0.35 : 0.12), radius: 18)
            .contentShape(RoundedRectangle(cornerRadius: 22))
        }
        .buttonStyle(PressScale())
        .accessibilityIdentifier(mode == .solo ? "chooseSolo" : "chooseTogether")
    }
}

private struct BulletLabel: LabelStyle {
    let color: Color
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            configuration.icon.font(.system(size: 10, weight: .black)).foregroundStyle(color)
            configuration.title
        }
    }
}

extension RideChooser {
    /// Shown once per launch: not when a launch flag picks the ride (testing and screenshots), and not while a ride
    /// is waiting to be resumed (the home screen asks about that first).
    static var showsOnLaunch: Bool {
        !(LaunchFlags.multiplayer || LaunchFlags.solo || LaunchFlags.autoRide || LaunchFlags.mpAutoFree || LaunchFlags.mpQuickRace
          || LaunchFlags.mpPractice || LaunchFlags.mpAutoEvent || LaunchFlags.sheet != nil
          || LaunchFlags.arguments.contains("-bikar-no-chooser"))
    }
}

/// Two or more cards at one size: the tallest's height, and the same width, side by side or one above the other.
private struct EqualCards: Layout {
    var horizontal: Bool
    var spacing: CGFloat

    private func cell(_ width: CGFloat, _ n: Int) -> CGFloat {
        horizontal ? (width - spacing * CGFloat(n - 1)) / CGFloat(n) : width
    }

    private func height(_ subviews: Subviews, width: CGFloat) -> CGFloat {
        subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }.max() ?? 0
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let width = proposal.width ?? 560
        let n = subviews.count
        let h = height(subviews, width: cell(width, n))
        return CGSize(width: width, height: horizontal ? h : h * CGFloat(n) + spacing * CGFloat(n - 1))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard !subviews.isEmpty else { return }
        let n = subviews.count
        let w = cell(bounds.width, n)
        let h = height(subviews, width: w)
        for (i, view) in subviews.enumerated() {
            let origin = horizontal
                ? CGPoint(x: bounds.minX + CGFloat(i) * (w + spacing), y: bounds.minY)
                : CGPoint(x: bounds.minX, y: bounds.minY + CGFloat(i) * (h + spacing))
            view.place(at: origin, proposal: ProposedViewSize(width: w, height: h))
        }
    }
}

/// The startup screen's sunset without its wordmark or sign (`StartupScreenView` as a backdrop).
private struct StartupBackdrop: UIViewRepresentable {
    func makeUIView(context: Context) -> StartupScreenView {
        let view = StartupScreenView()
        view.backdrop = true
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: StartupScreenView, context: Context) {}
}
