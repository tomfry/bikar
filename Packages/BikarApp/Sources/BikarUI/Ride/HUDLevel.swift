import SwiftUI
import BikarCore
import BikarApp

/// How much data the ride screen shows over the world: the button on it goes round the three, and Settings has them too.
enum HUDLevel: String, CaseIterable, Sendable {
    /// Your power, what's next, and the one figure that matters most now.
    case simple
    /// The two panels, the ride's strip between them and the road's profile.
    case standard
    /// All that, with the ride's averages and totals and every rival there's room for.
    case everything

    static let key = "bikar.hud.level"
    /// The setting older versions saved: the few stats, or all of them.
    static let oldKey = "bikar.hud.minimal"

    /// The level before a rider has chosen one: Simple for whoever had the few stats on, Standard for everyone else.
    static var first: HUDLevel { first(in: .standard) }
    static func first(in defaults: UserDefaults) -> HUDLevel { defaults.bool(forKey: oldKey) ? .simple : .standard }

    var title: String {
        switch self {
        case .simple: tr("Simple", comment: "Ride screen and Settings: the least data on the screen (power and what's next). One short word.")
        case .standard: tr("Standard", comment: "Ride screen and Settings: the usual amount of data on the screen. One short word.")
        case .everything: tr("Everything", comment: "Ride screen and Settings: all the data there is on the screen. One short word.")
        }
    }

    var next: HUDLevel { Self.allCases[(rank + 1) % Self.allCases.count] }
    /// 0, 1 or 2.
    var rank: Int { Self.allCases.firstIndex(of: self) ?? 0 }
}

/// Goes round the levels: three lines, as many lit as the level it's on. For a moment after, its name stands over it.
struct HUDLevelButton: View {
    @Binding var level: HUDLevel
    var size: CGFloat = 46
    @State private var named = false
    @State private var taps = 0

    var body: some View {
        Button {
            level = level.next
            taps += 1
            announce(level.title, nil)
        } label: {
            VStack(spacing: size * 0.075) {
                line(0)
                line(1)
                line(2)
            }
            .frame(width: size, height: size)
            .background(Circle().fill(Theme.glass))
            .overlay(Circle().strokeBorder(Color.white.opacity(0.25)))
            .contentShape(Circle())
        }
        .buttonStyle(PressScale())
        .overlay(alignment: .topTrailing) {
            if named {
                Text(level.title.inCapitals).font(Theme.mono(15, .black)).foregroundStyle(.white).lineLimit(1).fixedSize()
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .background(DashShape(cut: .none).fill(Theme.glass))
                    .overlay(DashShape(cut: .none).stroke(Theme.neon, lineWidth: 1.5))
                    .offset(y: -size * Theme.textScale)
                    .transition(.opacity)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .animation(.easeOut(duration: 0.2), value: named)
        .task(id: taps) {
            guard taps > 0 else { return }
            named = true
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { named = false }
        }
        .keyboardShortcut("d", modifiers: [])
        .accessibilityLabel(tr("Data on screen", comment: "Settings › Riding, and the ride screen's button for VoiceOver: how much data rides show (Simple, Standard, Everything). Short."))
        .accessibilityValue(level.title)
        .accessibilityIdentifier("hudLevel")
    }

    private func line(_ n: Int) -> some View {
        Capsule().fill(level.rank >= n ? AnyShapeStyle(Color.white) : AnyShapeStyle(Color.white.opacity(0.28)))
            .frame(width: size * 0.42, height: size * 0.1)
    }
}
