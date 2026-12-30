import SwiftUI
import BikarCore
import BikarApp

/// The route choice as a fork approaches: two big buttons, left and right, with what's down each road.
/// The planned road is picked unless you tap the other; you can change your mind until the junction.
struct ForkPrompt: View {
    let engine: RideEngine
    var compact = false

    /// Whether there's a choice to make, or one just made.
    static func shows(_ engine: RideEngine) -> Bool {
        if engine.upcomingFork != nil, engine.phase == .racing || engine.phase == .riding { return true }
        return engine.lastFork.map { engine.elapsed - $0.at < 6 } ?? false
    }

    var body: some View {
        if let f = engine.upcomingFork, engine.phase == .racing || engine.phase == .riding {
            let units = engine.settings.units
            let alt = engine.takesAlternative(f)
            let leftIsAlt = f.altSide < 0
            let secs = engine.secondsToFork(f)
            VStack(spacing: 6) {
                HStack {
                    Label("ROUTE CHOICE", systemImage: "arrow.triangle.branch").font(Theme.mono(compact ? 10 : 11, .heavy))
                        .foregroundStyle(Theme.yellow)
                    Spacer()
                    // A countdown: the last five seconds in big digits.
                    if secs <= 5 {
                        Text(Format.integer(secs)).font(Theme.mono(compact ? 22 : 28, .black)).monospacedDigit()
                            .foregroundStyle(secs <= 2 ? Theme.magenta : Theme.yellow)
                            .contentTransition(.numericText(countsDown: true))
                            .animation(.snappy, value: secs)
                    } else {
                        Text("IN \(secs) S").font(Theme.mono(compact ? 11 : 13, .black)).monospacedDigit().foregroundStyle(.white)
                    }
                }
                HStack(spacing: 8) {
                    option(f, left: true, isAlt: leftIsAlt, chosen: leftIsAlt == alt, units: units)
                    option(f, left: false, isAlt: !leftIsAlt, chosen: leftIsAlt != alt, units: units)
                }
                // The road on the left is on the left in every language.
                .keepsLeftToRight()
            }
            .padding(compact ? 8 : 10)
            .background(RoundedRectangle(cornerRadius: 16).fill(Theme.glass))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.yellow.opacity(0.6), lineWidth: 1.5))
            .transition(.calm(.move(edge: .bottom).combined(with: .opacity)))
            .sensoryFeedback(.selection, trigger: alt)
            .sensoryFeedback(.impact(weight: .light), trigger: secs) { _, new in new <= 5 }
        } else if let last = engine.lastFork, engine.elapsed - last.at < 6 {
            let title = last.alt ? last.fork.altTitle : last.fork.mainTitle
            let wentLeft = (last.fork.altSide < 0) == last.alt
            HStack(spacing: 8) {
                Image(systemName: wentLeft ? "arrow.turn.up.left" : "arrow.turn.up.right").font(.system(size: 18, weight: .black))
                Text("YOU TOOK THE \(Self.roadTitle(title))", comment: "Ride screen, after a fork: the road you took (HILLS, FLATS or a road's name). Short.").font(Theme.mono(compact ? 13 : 15, .black))
                if last.alt { Text("· RIVALS TURNING ROUND").font(Theme.mono(compact ? 10 : 11, .bold)).foregroundStyle(Theme.magenta) }
            }
            .foregroundStyle(Theme.yellow)
            .padding(.horizontal, 14).padding(.vertical, 9)
            .background(Capsule().fill(Theme.glass))
            .overlay(Capsule().strokeBorder(Theme.yellow.opacity(0.5)))
            .transition(.opacity)
        }
    }

    private func option(_ f: CourseFork, left: Bool, isAlt: Bool, chosen: Bool, units: Units) -> some View {
        let title = isAlt ? f.altTitle : f.mainTitle
        let climbs = isAlt ? f.altClimbs : f.mainClimbs
        let length = isAlt ? f.altLength : f.mainLength
        let ascent = isAlt ? f.altAscent : f.mainAscent
        // Made-up roads are "HILLS" or "FLATS"; a real road (Velora) is the hillier of the two by its climbing.
        let other = isAlt ? f.mainAscent : f.altAscent
        let hills = title == "HILLS" || (title != "FLATS" && ascent > other + 5)
        let color = hills ? Theme.orange : Theme.cyan
        return Button {
            engine.choose(f, alternative: isAlt)
        } label: {
            HStack(spacing: 8) {
                if left { Image(systemName: "arrowshape.left.fill").font(.system(size: compact ? 18 : 22, weight: .black)) }
                VStack(alignment: left ? .leading : .trailing, spacing: 1) {
                    HStack(spacing: 4) {
                        // (A narrow one needs the room for the road's name; its colour says which is the hilly one.)
                        if !compact { Image(systemName: hills ? "mountain.2.fill" : "road.lanes") }
                        Text(Self.roadTitle(title)).lineLimit(1).minimumScaleFactor(0.55)
                    }
                    .font(Theme.mono(compact ? 14 : 17, .black))
                    Text(climbs > 0 ? tr("\(climbs) climbs · +\(Format.elevation(ascent, units)) · \(Format.shortDistance(length, units))",
                                         comment: "Route choice at a fork: how many climbs down this road, their total climbing (+120 m), then the road's length (2.4 km).")
                         : Format.shortDistance(length, units))
                        .font(Theme.body(compact ? 10 : 11, .semibold)).lineLimit(2).multilineTextAlignment(left ? .leading : .trailing)
                        .opacity(0.8)
                    if !isAlt { Text("PLANNED").font(Theme.mono(8, .heavy)).opacity(0.7) }
                }
                .frame(maxWidth: .infinity, alignment: left ? .leading : .trailing)
                if !left { Image(systemName: "arrowshape.right.fill").font(.system(size: compact ? 18 : 22, weight: .black)) }
            }
            .foregroundStyle(chosen ? .black : color)
            .padding(.horizontal, 10).padding(.vertical, compact ? 7 : 10)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 12).fill(chosen ? AnyShapeStyle(color) : AnyShapeStyle(Color.white.opacity(0.06))))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(color.opacity(chosen ? 0 : 0.7), lineWidth: 1.5))
            .shadow(color: chosen ? color.opacity(0.6) : .clear, radius: 10)
        }
        .buttonStyle(PressScale())
        .accessibilityIdentifier(left ? "forkLeft" : "forkRight")
        .accessibilityValue(chosen ? "chosen" : "not chosen")
    }

    /// A fork's road as it's shown: the made-up roads' HILLS and FLATS in the rider's language (the course keeps them in
    /// English, and decides by them), a real road's name as it is.
    static func roadTitle(_ title: String) -> String {
        switch title {
        case "HILLS": tr("HILLS", comment: "Route choice at a fork: the hillier of two roads. Very short.")
        case "FLATS": tr("FLATS", comment: "Route choice at a fork: the flatter of two roads. Very short.")
        default: title
        }
    }
}

/// Shown while the 3D world is being built: the plan for today's scenery.
struct WorldLoading: View {
    let stage: String
    let plan: WorldPlan?
    @State private var spin = false

    var body: some View {
        ZStack {
            Theme.bg
            VStack(spacing: 14) {
                Image(systemName: "globe.europe.africa.fill")
                    .font(.system(size: 46))
                    .foregroundStyle(Theme.neon)
                    .rotationEffect(.degrees(spin ? 360 : 0))
                    .animation(.linear(duration: 6).repeatForever(autoreverses: false), value: spin)
                Text("GENERATING WORLD").font(Theme.mono(15, .black)).labelTracking(3).foregroundStyle(.white)
                    .multilineTextAlignment(.center).minimumScaleFactor(0.6)
                if let plan {
                    Text([plan.time.title.inCapitals, plan.weather == .rain ? plan.weatherTitle.inCapitals : nil].compactMap { $0 }.joined(separator: " · "))
                        .font(Theme.mono(11, .bold)).foregroundStyle(Theme.cyan)
                }
                Text(stage + "…").font(Theme.body(13)).foregroundStyle(Theme.dim)
                // A new build's first ride compiles the 3D graphics: say so, so the wait reads as a one-off.
                if FirstRun.world {
                    FirstTimeSetupSign().padding(.top, 12)
                }
            }
        }
        .onAppear { spin = !UIAccessibility.isReduceMotionEnabled }
        .transition(.opacity)
    }
}
