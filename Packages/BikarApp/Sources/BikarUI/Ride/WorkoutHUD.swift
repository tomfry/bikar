import SwiftUI
import BikarCore
import BikarApp

// MARK: - The coach

/// Has VoiceOver read a notice that comes up by itself on the ride screen.
@MainActor func announce(_ title: String, _ detail: String?) {
    guard UIAccessibility.isVoiceOverRunning else { return }
    AccessibilityNotification.Announcement([title, detail].compactMap { $0 }.joined(separator: ". ")).post()
}

/// The coach's latest call, big across the sky for a few seconds: "GO NOW!", "LAST SET", "ALMOST DONE".
struct CoachShoutView: View {
    let engine: RideEngine
    var big: CGFloat = 34

    var body: some View {
        ZStack {
            if let s = engine.shout {
                let color = Self.color(s.call.style)
                VStack(spacing: 4) {
                    Text(s.call.text).font(Theme.display(big)).foregroundStyle(color)
                        .shadow(color: color.opacity(0.8), radius: 12)
                        .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.5)
                    if let d = s.call.detail {
                        Text(d).font(Theme.mono(big * 0.4, .bold)).foregroundStyle(.white)
                            .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.7)
                    }
                }
                .padding(.horizontal, 22).padding(.vertical, big < 30 ? 6 : 12)
                .background(RoundedRectangle(cornerRadius: 20).fill(Theme.glass))
                .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(color.opacity(0.8), lineWidth: 2))
                .id(s.id)
                .transition(.calm(.scale(scale: 0.7).combined(with: .opacity)))
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.updatesFrequently)
            }
        }
        .animation(.spring(duration: 0.35, bounce: 0.4), value: engine.shout?.id)
        .onChange(of: engine.shout?.id) { if let c = engine.shout?.call { announce(c.text, c.detail) } }
        .allowsHitTesting(false)
    }

    static func color(_ style: WorkoutCoach.Call.Style) -> Color {
        switch style {
        case .go: Theme.yellow
        case .push: Theme.orange
        case .info: Theme.cyan
        case .relax: Theme.lime
        case .done: Theme.magenta
        }
    }
}

/// "3 · 2 · 1" into each effort, huge in the middle of the screen.
struct WorkoutCountdown: View {
    let engine: RideEngine

    var body: some View {
        ZStack {
            if let n = engine.workoutCountdown {
                Text(Format.integer(n))
                    .font(Theme.display(140)).monospacedDigit()
                    .foregroundStyle(Theme.sunset)
                    .shadow(color: Theme.magenta, radius: 24)
                    .id(n)
                    .transition(.calm(.scale(scale: 1.6).combined(with: .opacity)))
            }
        }
        .animation(.easeOut(duration: 0.3), value: engine.workoutCountdown)
        .sensoryFeedback(.impact(weight: .heavy), trigger: engine.workoutCountdown) { _, new in new != nil }
        .allowsHitTesting(false)
    }
}

// MARK: - Strips

/// The workout as blocks, height for power and width for time, coloured by zone: done, now and to come. With a
/// `trace`, your own power is drawn over the blocks as you ride them. With a `window`, only that stretch of the
/// session is shown (the next few minutes of a long one), and a thin bar underneath shows where it sits in the whole.
/// Where you are is `WorkoutStripDot`, laid over it.
struct WorkoutStrip: View {
    let workout: Workout
    /// Seconds in (nil on the setup screen).
    var at: Double? = nil
    var showsLabels = false
    /// Your power, as fractions of FTP, one for each second ridden.
    var trace: [Double] = []
    /// Your heart rate, as fractions of your maximum, one for each second ridden (0 where there was no reading). It's
    /// drawn on a scale of its own, 50% of maximum at the bottom to 100% at the top, so it shares the strip with
    /// the power without either being squashed flat.
    var heart: [Double] = []
    /// The stretch of the session to show, in seconds; nil shows all of it.
    var window: ClosedRange<Double>? = nil

    /// Where things fall on a strip of a given size: time across, power up.
    fileprivate struct Plot {
        let total, lo, hi, span, top: Double
        let w, h, mini: CGFloat
        func x(_ t: Double) -> CGFloat { CGFloat((t - lo) / span) * w }
        func y(_ p: Double) -> CGFloat { h - CGFloat(min(p, top) / top) * (h - 4) }
    }

    fileprivate func plot(in size: CGSize) -> Plot {
        let total = max(workout.duration, 1)
        let lo = window?.lowerBound ?? 0, hi = min(window?.upperBound ?? total, max(total, (window?.lowerBound ?? 0) + 1))
        // A window leaves room underneath for the whole session in miniature.
        let mini: CGFloat = window == nil ? 0 : 7
        let top = max(workout.steps.map { max($0.from, $0.to) }.max() ?? 1.2, trace.max() ?? 0, 1.2)
        return Plot(total: total, lo: lo, hi: hi, span: max(hi - lo, 1), top: top, w: size.width, h: size.height - mini, mini: mini)
    }

    var body: some View {
        Canvas { ctx, size in
            let g = plot(in: size)
            let total = g.total, lo = g.lo, hi = g.hi, span = g.span, w = g.w, h = g.h, mini = g.mini
            func x(_ t: Double) -> CGFloat { g.x(t) }
            func y(_ p: Double) -> CGFloat { g.y(p) }
            for (i, s) in workout.steps.enumerated() {
                let t0 = workout.starts[i], t1 = t0 + s.seconds
                guard t1 > lo, t0 < hi else { continue }
                let a = max(t0, lo), b = min(t1, hi)
                var path = Path()
                path.move(to: CGPoint(x: x(a), y: h))
                path.addLine(to: CGPoint(x: x(a), y: y(s.pct(at: a - t0))))
                path.addLine(to: CGPoint(x: x(b), y: y(s.pct(at: b - t0))))
                path.addLine(to: CGPoint(x: x(b), y: h))
                path.closeSubpath()
                let done = (at ?? -1) >= t1
                let color = Zone(pct: (s.from + s.to) / 2).color
                if s.isFree {
                    // A free sprint has no load to hold: an outline to aim for rather than a block.
                    ctx.fill(path, with: .color(color.opacity(done ? 0.12 : 0.3)))
                    ctx.stroke(path, with: .color(color.opacity(done ? 0.4 : 1)), style: StrokeStyle(lineWidth: 1.5, dash: [3, 2]))
                } else {
                    ctx.fill(path, with: .color(color.opacity(done ? 0.3 : 0.85)))
                }
                if showsLabels, s.role == .work, x(b) - x(a) > 34 {
                    ctx.draw(Text(Format.integer(Int((max(s.from, s.to) * 100).rounded())) + "%").font(Theme.mono(8, .heavy)).foregroundStyle(.white.opacity(0.85)),
                             at: CGPoint(x: (x(a) + x(b)) / 2, y: max(y(max(s.from, s.to)) - 7, 5)))
                }
            }
            // Threshold line.
            ctx.stroke(Path { p in p.move(to: CGPoint(x: 0, y: y(1))); p.addLine(to: CGPoint(x: w, y: y(1))) },
                       with: .color(.white.opacity(0.35)), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
            // Your heart rate so far, behind the power: it climbs through an effort and falls in the recovery.
            if heart.count > 2 {
                var line = Path()
                var started = false
                let first = max(Int(lo), 0), last = min(Int(hi), heart.count - 1)
                let step = max((last - first) / 600, 1)
                var i = first
                while i <= last {
                    let f = heart[i]
                    if f > 0 {
                        let pt = CGPoint(x: x(Double(i) + 0.5), y: h - CGFloat(min(max((f - 0.5) / 0.5, 0), 1)) * (h - 4))
                        if started { line.addLine(to: pt) } else { line.move(to: pt); started = true }
                    } else {
                        started = false   // a gap in the readings is a gap in the line
                    }
                    i += step
                }
                ctx.stroke(line, with: .color(.black.opacity(0.5)), style: StrokeStyle(lineWidth: 2.6, lineJoin: .round))
                ctx.stroke(line, with: .color(Theme.magenta), style: StrokeStyle(lineWidth: 1.3, lineJoin: .round))
            }
            // Your power so far, smoothed over a few seconds.
            if trace.count > 2 {
                var line = Path()
                var started = false
                let first = max(Int(lo), 0), last = min(Int(hi), trace.count - 1)
                let step = max((last - first) / 600, 1)
                var i = first
                while i <= last {
                    let a = max(i - 2, 0), b = min(i + 2, trace.count - 1)
                    let p = trace[a...b].reduce(0, +) / Double(b - a + 1)
                    let pt = CGPoint(x: x(Double(i) + 0.5), y: y(p))
                    if started { line.addLine(to: pt) } else { line.move(to: pt); started = true }
                    i += step
                }
                ctx.stroke(line, with: .color(.black.opacity(0.55)), style: StrokeStyle(lineWidth: 3.2, lineJoin: .round))
                ctx.stroke(line, with: .color(.white), style: StrokeStyle(lineWidth: 1.6, lineJoin: .round))
            }
            if mini > 0 {
                // The whole session underneath, with the window marked on it.
                let y0 = size.height - mini + 3, mh = mini - 3
                for (i, s) in workout.steps.enumerated() {
                    let t0 = workout.starts[i]
                    let color = Zone(pct: (s.from + s.to) / 2).color
                    ctx.fill(Path(CGRect(x: CGFloat(t0 / total) * w, y: y0, width: max(CGFloat(s.seconds / total) * w, 0.5), height: mh)),
                             with: .color(color.opacity((at ?? -1) >= t0 + s.seconds ? 0.3 : 0.8)))
                }
                ctx.stroke(Path(CGRect(x: CGFloat(lo / total) * w, y: y0 - 1, width: CGFloat(span / total) * w, height: mh + 2)),
                           with: .color(.white), lineWidth: 1)
            }
        }
        .accessibilityLabel(Text(verbatim: "\(workout.title): \(workout.subtitle)"))
        .keepsLeftToRight()
    }
}

/// The same picture: `at` only shows in it as each step is done (`WorkoutStripDot` is where you are).
extension WorkoutStrip: Equatable {
    nonisolated static func == (a: WorkoutStrip, b: WorkoutStrip) -> Bool {
        a.workout == b.workout && a.stepsDone == b.stepsDone && a.showsLabels == b.showsLabels && a.window == b.window
            && a.trace == b.trace && a.heart == b.heart
    }

    private nonisolated var stepsDone: Int {
        guard let at else { return 0 }
        return zip(workout.starts, workout.steps).count { at >= $0 + $1.seconds }
    }
}

/// Your power and heart rate so far as the strip draws them, added to as each second's sample arrives.
final class RideTrace {
    private(set) var power: [Double] = [], heart: [Double] = []
    private var scale = (ftp: 0.0, maxHR: 0.0)

    func lines(_ samples: [RideSample], ftp: Double, maxHR: Double) -> (power: [Double], heart: [Double]) {
        if scale != (ftp, maxHR) || samples.count < power.count {
            scale = (ftp, maxHR)
            power = []; heart = []
        }
        for s in samples[power.count...] {
            power.append(Double(s.p) / ftp)
            heart.append(Double(s.hr ?? 0) / maxHR)
        }
        return (power, heart)
    }
}

/// Where you are on a `WorkoutStrip` (its `at`), laid over it at its size: a bright dot on the blocks' outline, riding
/// along the top of the block you're in. Into a block of another height it slides up or down to it, rather than
/// jumping. It's a view of its own, not drawn in the strip, so it isn't cut off on the tallest block, and it stays
/// bright when the strip under it is dimmed (a short workout's, which can't be tapped).
struct WorkoutStripDot: View {
    let strip: WorkoutStrip

    var body: some View {
        GeometryReader { geo in
            let g = strip.plot(in: geo.size)
            if let at = strip.at, at >= g.lo, at <= g.hi {
                let t = min(at, g.total)
                let y = g.y(strip.workout.pct(at: t))
                let d = min(max(g.h * 0.16, 8), 10)
                Circle().fill(.white)
                    .frame(width: d, height: d)
                    .shadow(color: .black.opacity(0.6), radius: 1)
                    .shadow(color: .white.opacity(0.8), radius: d * 0.5)
                    .offset(y: y - d / 2)
                    .animation(.spring(duration: 0.4), value: y)
                    .offset(x: g.x(t) - d / 2)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .keepsLeftToRight()
    }
}

/// The strip along the bottom of the ride screen: the workout during a workout, otherwise the road. A long
/// workout shows the next few minutes; tap it to switch between that and the whole session.
/// The strip's tap: it never greys the strip out. A short session's strip can't zoom, so its button is
/// disabled, and the plain style would dim the whole strip for it.
private struct StripPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.85 : 1)
    }
}

struct RideStrip: View {
    let engine: RideEngine
    @AppStorage("bikar.workout.strip.whole") private var whole = false
    @State private var trace = RideTrace()

    /// Long sessions are shown ten minutes at a time: two behind you and eight ahead.
    static func window(_ w: Workout, at t: Double) -> ClosedRange<Double>? {
        guard w.duration > 30 * 60 else { return nil }
        let lo = min(max(t - 120, 0), max(w.duration - 600, 0))
        return lo...(lo + 600)
    }

    var body: some View {
        if let w = engine.workout {
            let zoom = whole ? nil : Self.window(w, at: engine.elapsed)
            let lines = trace.lines(engine.samples, ftp: max(engine.profile.ftp, 1), maxHR: max(engine.profile.maxHR, 100))
            let strip = WorkoutStrip(workout: w, at: engine.elapsed, trace: lines.power, heart: lines.heart, window: zoom)
            HStack(spacing: 6) {
                WorkoutControls(engine: engine)
                Button { whole.toggle() } label: {
                    strip.equatable().contentShape(Rectangle())
                }
                .buttonStyle(StripPress())
                .disabled(Self.window(w, at: engine.elapsed) == nil)
                .accessibilityHint(zoom == nil ? "Shows the next few minutes" : "Shows the whole workout")
                .overlay { WorkoutStripDot(strip: strip) }
            }
            .padding(6)
            .background(RoundedRectangle(cornerRadius: 10).fill(Theme.glass))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.violet.opacity(0.4), lineWidth: 1))
        } else {
            CourseStrip(engine: engine)
        }
    }
}

// MARK: - Changing the workout as you ride

/// Skip this step, a minute more of it, or one more effort: a menu at the end of the workout strip. Keys on a
/// keyboard: → skips, M adds a minute, R goes again.
struct WorkoutControls: View {
    let engine: RideEngine

    var body: some View {
        if engine.canEditWorkout, let info = engine.workoutStep {
            Menu {
                Button { engine.skipStep() } label: {
                    Label(info.index == (engine.workout?.steps.count ?? 0) - 1 ? "End the workout" : "Skip \(info.step.title.inSentence)", systemImage: "forward.end.fill")
                }
                .keyboardShortcut(.rightArrow, modifiers: [])
                Button { engine.extendStep() } label: { Label("One more minute of \(info.step.title.inSentence)", systemImage: "plus.circle") }
                    .keyboardShortcut("m", modifiers: [])
                    .disabled(!engine.canExtendStep)
                Button { engine.repeatEffort() } label: { Label("One more effort", systemImage: "arrow.clockwise") }
                    .keyboardShortcut("r", modifiers: [])
                    .disabled(!engine.canRepeatEffort)
            } label: {
                Image(systemName: "slider.horizontal.3").font(.system(size: 14, weight: .bold))
                    .frame(width: 44)
                    .frame(maxHeight: .infinity)
                    .background(RoundedRectangle(cornerRadius: 7).fill(Theme.faint))
                    .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.cyan.opacity(0.5)))
                    .foregroundStyle(Theme.cyan)
            }
            .accessibilityLabel("Change the workout")
            .accessibilityIdentifier("workoutControls")
        }
    }
}

/// The coach's offer when you've fallen short of the efforts twice: ease the rest of the session by 5%, or carry on.
struct EaseOfferCard: View {
    let engine: RideEngine

    var body: some View {
        ZStack {
            if engine.easeOffered {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("TOUGH ONE TODAY?").font(Theme.mono(13, .heavy)).foregroundStyle(Theme.yellow)
                        Text("Ease the rest by 5% and finish the session.").font(Theme.body(12, .medium)).foregroundStyle(.white)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    Button { engine.acceptEase() } label: {
                        Text("EASE 5%").font(Theme.mono(13, .heavy))
                            .padding(.horizontal, 14).padding(.vertical, 10)
                            .background(Capsule().fill(Theme.cyan)).foregroundStyle(.black)
                    }
                    .buttonStyle(PressScale())
                    .accessibilityIdentifier("easeAccept")
                    Button { engine.declineEase() } label: {
                        Text("KEEP IT").font(Theme.mono(13, .heavy))
                            .padding(.horizontal, 12).padding(.vertical, 10)
                            .overlay(Capsule().strokeBorder(Color.white.opacity(0.4)))
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(PressScale())
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 16).fill(Color.black.opacity(0.75)))
                .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.yellow.opacity(0.8), lineWidth: 1.5))
                .transition(.calm(.move(edge: .bottom).combined(with: .opacity)))
            }
        }
        .animation(.spring(duration: 0.4), value: engine.easeOffered)
    }
}
