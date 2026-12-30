import SwiftUI
import BikarCore
import BikarApp

// MARK: - A workout's steps

/// A workout's steps as a list: the one you're on, filling as it goes, then the next few, each with its zone's colour,
/// its length, its name and its watts (FREE RIDE for a free one). Beside the world in place of what's next, as cycling
/// games list a workout's intervals.
struct WorkoutSteps: View {
    let engine: RideEngine
    /// The steps shown: the one you're on and those after it.
    var rows = 4
    var compact = false

    /// A workout's steps show in place of what's next, except once the ramp test is over: what's next then says your
    /// new threshold.
    @MainActor static func shows(_ engine: RideEngine) -> Bool {
        guard let w = engine.workout, engine.workoutStep != nil, engine.phase == .riding else { return false }
        return !(w.isTest && engine.rampOver)
    }

    var body: some View {
        if let w = engine.workout, let now = engine.workoutStep {
            let shown = Array(now.index..<min(now.index + rows, w.steps.count))
            let done = now.step.seconds > 0 ? 1 - now.left / now.step.seconds : 0
            // One by one, never in a ForEach: SwiftUI lays this out on its own render thread at times, and a
            // ForEach's content there (it belongs to the main actor) stops the app.
            VStack(spacing: compact ? 3 : 4) {
                if shown.count > 0 { row(w.steps[shown[0]], current: true, done: done) }
                if shown.count > 1 { row(w.steps[shown[1]]) }
                if shown.count > 2 { row(w.steps[shown[2]]) }
                if shown.count > 3 { row(w.steps[shown[3]]) }
                if shown.count > 4 { row(w.steps[shown[4]]) }
                if shown.count > 5 { row(w.steps[shown[5]]) }
            }
            .padding(compact ? 5 : 7)
            .dash(.none, name: "steps")
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("workoutSteps")
        }
    }

    private func row(_ s: WorkoutStep, current: Bool = false, done: Double = 0) -> some View {
        let free = s.isFree
        let color = free ? Theme.yellow : Zone(pct: s.pct(at: s.seconds / 2)).color
        let text: CGFloat = compact ? 12 : 14
        return HStack(spacing: compact ? 4 : 6) {
            Capsule().fill(color).frame(width: 4, height: text + 3)
            Text(Format.clock(s.seconds)).font(Theme.mono(text, .heavy)).monospacedDigit()
                .foregroundStyle(current ? .white : Theme.glassLabel).lineLimit(1).fixedSize()
            Text(title(s)).font(Theme.mono(text - 2, .bold)).foregroundStyle(current ? .white : Theme.glassLabel)
                .lineLimit(1).minimumScaleFactor(0.6)
            Spacer(minLength: compact ? 0 : 4)
            Group {
                if free {
                    Text("FREE RIDE", comment: "Ride screen: a workout step with no power target, ride as hard as you like. Short.")
                } else {
                    Text(watts(s))
                }
            }
            .font(Theme.mono(text, .heavy)).monospacedDigit().foregroundStyle(color).lineLimit(1).fixedSize()
        }
        .padding(.horizontal, 6)
        .padding(.vertical, compact ? 3 : 4)
        .background {
            if current {
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 8).fill(color.opacity(0.14))
                    RoundedRectangle(cornerRadius: 8).fill(color.opacity(0.3)).scaleEffect(x: max(min(done, 1), 0), anchor: .leading)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// Its name, with which effort of how many it is (SET 2/3 · SWEET SPOT, THRESHOLD · 2/4), as what's next says.
    private func title(_ s: WorkoutStep) -> String {
        var title = s.title.inCapitals
        if let set = s.set, let sets = s.setCount, sets > 1 {
            title = tr("SET \(set)/\(sets) · \(title)", comment: "Ride screen card: which set of a workout you're on, of how many (SET 2/3), then the step's name. Short.")
        }
        if let rep = s.rep, let reps = s.repCount, reps > 1 { title += " · \(Format.integer(rep))/\(Format.integer(reps))" }
        return title
    }

    /// Its watts at your threshold and your harder or easier; a ramp's from its start to its end.
    private func watts(_ s: WorkoutStep) -> String {
        let ftp = engine.profile.ftp, bias = 1 + engine.bias
        let a = Int((ftp * s.from * bias).rounded()), b = Int((ftp * s.to * bias).rounded())
        let end = tr("\(b) W", comment: "Ride screen: the power target in watts. Very short.")
        return abs(a - b) < 5 ? end : "\(Format.integer(a))→\(end)"
    }
}
