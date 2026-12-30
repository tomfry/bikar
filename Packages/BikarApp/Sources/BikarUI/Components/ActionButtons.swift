import SwiftUI
import BikarCore
import BikarApp

/// The spaces between things, the same on every page.
enum Space {
    /// Between a page's sections.
    static let section: CGFloat = 24
    /// A page's margin at the sides.
    static let page: CGFloat = 16
    /// Between the parts of a section, and between cards.
    static let part: CGFloat = 12
    /// Between things that go together.
    static let tight: CGFloat = 8
}

/// A page's one main action: a big capsule with what it does and, under it, what with ("RACE · 3 LAPS · LAKESIDE").
struct MainButton: View {
    enum Look { case go, connect, off }
    let title: String
    var detail: String?
    var symbol: String?
    var look: Look = .go
    /// Less tall, for a window as short as a phone's on its side.
    var short = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                HStack(spacing: 10) {
                    if let symbol { Image(systemName: symbol) }
                    Text(title).lineLimit(1).minimumScaleFactor(0.6)
                }
                .font(Theme.mono(short ? 17 : 20, .black))
                if let detail {
                    Text(detail).font(Theme.mono(11, .bold)).opacity(0.75).lineLimit(1).minimumScaleFactor(0.65)
                }
            }
            .padding(.horizontal, 22)
            .frame(maxWidth: .infinity, minHeight: short ? 46 : 60)
            .foregroundStyle(look == .off ? AnyShapeStyle(Theme.dim) : AnyShapeStyle(.black))
            .background(Capsule().fill(fill))
            .shadow(color: glow, radius: 14)
        }
        .buttonStyle(PressScale())
        .disabled(look == .off)
        .accessibilityLabel(title)
        .accessibilityValue(detail ?? "")
    }

    private var fill: AnyShapeStyle {
        switch look {
        case .go: AnyShapeStyle(Theme.sunset)
        case .connect: AnyShapeStyle(Theme.cyan)
        case .off: AnyShapeStyle(Theme.faint)
        }
    }

    private var glow: Color {
        switch look {
        case .go: Theme.magenta.opacity(0.6)
        case .connect: Theme.cyan.opacity(0.6)
        case .off: .clear
        }
    }
}

extension View {
    /// The bar a page's main button sits in, at the foot of the page: what scrolls under it fades out.
    func mainButtonBar(inset: CGFloat = Space.page) -> some View {
        padding(.horizontal, inset)
            .padding(.top, 10)
            .padding(.bottom, 4)
            .background(LinearGradient(colors: [Theme.bg.opacity(0), Theme.bg], startPoint: .top, endPoint: .center).ignoresSafeArea())
    }

    /// Room for a finger round something drawn smaller than 44 points, without moving what's beside it.
    func touchRoom(_ extra: CGFloat = 6) -> some View {
        padding(extra).contentShape(Rectangle()).padding(-extra)
    }
}

/// A page's second action: an outlined capsule across its column.
struct OutlineButton: View {
    let title: String
    let symbol: String
    var color: Color = Theme.cyan
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(Theme.mono(13, .heavy)).lineLimit(1).minimumScaleFactor(0.7)
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, minHeight: 46)
                .foregroundStyle(color)
                .background(Capsule().fill(Theme.faint))
                .overlay(Capsule().strokeBorder(color.opacity(0.6)))
                .contentShape(Capsule())
        }
        .buttonStyle(PressScale())
    }
}

/// A number over what it is, sharing a row's width with those beside it. VoiceOver reads the two together.
struct StatCell: View {
    let value: String
    let label: String
    var size: CGFloat = 16

    init(_ value: String, _ label: String, size: CGFloat = 16) {
        self.value = value
        self.label = label
        self.size = size
    }

    var body: some View {
        VStack(spacing: 2) {
            Text(value).font(Theme.mono(size, .heavy)).monospacedDigit().foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(Theme.mono(10, .bold)).foregroundStyle(Theme.dim).lineLimit(1).minimumScaleFactor(0.6)
        }
        .padding(.horizontal, 2)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}
