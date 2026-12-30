import Foundation
import Observation
import SwiftUI
import UIKit
import BikarCore
import BikarEngine
import BikarApp

/// Synthwave arcade palette: deep night purples, neon magenta and cyan, a sunset of orange and yellow.
public enum Theme {
    static let bg = Color(hex: 0x0A0618)
    static let bg2 = Color(hex: 0x160B33)
    static let panel = Color(hex: 0x120A2A)
    static let magenta = Color(hex: 0xFF2E88)
    public static let cyan = Color(hex: 0x22E4FF)
    static let yellow = Color(hex: 0xFFE45E)
    static let orange = Color(hex: 0xFF8A3D)
    static let violet = Color(hex: 0x8B5CFF)
    static let lime = Color(hex: 0xC6FF3D)
    static let dim = Color.white.opacity(0.55)
    static let faint = Color.white.opacity(0.08)

    static let sunset = LinearGradient(colors: [yellow, orange, magenta], startPoint: .top, endPoint: .bottom)
    static let neon = LinearGradient(colors: [magenta, violet, cyan], startPoint: .leading, endPoint: .trailing)

    /// Chunky monospaced type for numbers and labels: the arcade-cabinet feel.
    /// Text is a size up on an iPad, which sits further away (on a stand, past the bars) than a phone in hand,
    /// and on a Mac, which also draws the iPad interface at 77% of its size.
    static let textScale: CGFloat = {
        if MacApp.isMac { return 1.25 }
        let env = ProcessInfo.processInfo.environment
        var model = env["SIMULATOR_MODEL_IDENTIFIER"] ?? ""
        if model.isEmpty {
            var size = 0
            sysctlbyname("hw.machine", nil, &size, nil, 0)
            var bytes = [CChar](repeating: 0, count: max(size, 1))
            sysctlbyname("hw.machine", &bytes, &size, nil, 0)
            model = String(cString: bytes)
        }
        return model.hasPrefix("iPad") ? 1.25 : 1
    }()

    /// In Arabic, Urdu and Persian the default design: the monospaced one has no joined letters for their script, so
    /// its words would come apart. Figures keep their even width with `.monospacedDigit()`.
    /// The smallest labels grow with the rider's text size (`TextSize.label`); bigger ones are read as they are.
    static func mono(_ size: CGFloat, _ weight: Font.Weight = .heavy) -> Font {
        .system(size: TextSize.shared.label(size) * textScale, weight: weight, design: Localizer.shared.language.isRightToLeft ? .default : .monospaced)
    }

    static func display(_ size: CGFloat) -> Font {
        .system(size: size * textScale, weight: .black, design: .default).width(.expanded).italic()
    }

    /// Running text, at the size the rider has chosen in iOS's settings (`TextSize`).
    static func body(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font {
        .system(size: size * textScale * TextSize.shared.scale, weight: weight, design: .rounded)
    }
}

/// How much bigger the rider has asked for text to be (Settings › Accessibility › Larger Text on the device), for `Theme.body`
/// and the smallest labels: 1 at the standard size and smaller ones, up to 1.4. The ride screen's figures and notices are measured to fit round the
/// road, so on a ride it's 1.
final class TextSize: Observable, @unchecked Sendable {
    static let shared = TextSize()
    static let most: CGFloat = 1.4
    /// The most a small label grows to: on a ride, what its tiles have room for.
    static let label: CGFloat = 11, rideLabel: CGFloat = 10

    private let lock = NSLock()
    private var asked: CGFloat = 1
    private var rides = 0
    private let registrar = ObservationRegistrar()

    var scale: CGFloat {
        registrar.access(self, keyPath: \.scale)
        return lock.withLock { rides > 0 ? 1 : asked }
    }

    /// A label's size at the rider's text size. Only the smallest grow, up to a cap, so none overtakes a bigger one. They
    /// grow on a ride too, to a lower cap.
    func label(_ size: CGFloat) -> CGFloat {
        guard size < Self.label else { return size }
        registrar.access(self, keyPath: \.scale)
        return lock.withLock {
            let most: CGFloat = rides > 0 ? Self.rideLabel : Self.label
            return max(size, min(size * asked, most))
        }
    }

    /// Follows the device's setting from now on.
    @MainActor func follow() {
        update(UIApplication.shared.preferredContentSizeCategory)
        NotificationCenter.default.addObserver(forName: UIContentSizeCategory.didChangeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { TextSize.shared.update(UIApplication.shared.preferredContentSizeCategory) }
        }
    }

    func update(_ category: UIContentSizeCategory) { change { asked = Self.scale(for: category) } }

    /// A ride screen came, or went.
    func riding(_ on: Bool) { change { rides = max(rides + (on ? 1 : -1), 0) } }

    static func scale(for category: UIContentSizeCategory) -> CGFloat {
        let size = UIFontMetrics(forTextStyle: .body).scaledValue(for: 100, compatibleWith: UITraitCollection(preferredContentSizeCategory: category))
        return min(max(size / 100, 1), most)
    }

    private func change(_ set: () -> Void) {
        registrar.withMutation(of: self, keyPath: \.scale) { lock.withLock(set) }
    }
}

/// Reduce Motion (Settings › Accessibility › Motion on the device): what would slide or zoom only fades.
extension AnyTransition {
    @MainActor static func calm(_ moving: AnyTransition) -> AnyTransition { UIAccessibility.isReduceMotionEnabled ? .opacity : moving }
}

extension Color {
    public init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: alpha)
    }
}

/// A power zone's colour in SwiftUI and UIKit (the zones are BikarCore's `Zone`).
extension Zone {
    var color: Color { Color(hex: hex) }
    var uiColor: UIColor { UIColor(hex: hex) }
}

// MARK: - Building blocks

struct NeonCard: ViewModifier {
    var glow: Color = Theme.violet
    var padding: CGFloat = 16

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(LinearGradient(colors: [Theme.panel.opacity(0.92), Theme.bg2.opacity(0.85)], startPoint: .top, endPoint: .bottom))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [glow.opacity(0.7), glow.opacity(0.12)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
            )
            .shadow(color: glow.opacity(0.25), radius: 14)
    }
}

extension View {
    func neonCard(_ glow: Color = Theme.violet, padding: CGFloat = 16) -> some View {
        modifier(NeonCard(glow: glow, padding: padding))
    }
}

struct SectionHeader: View {
    let title: String
    var trailing: String?

    var body: some View {
        HStack {
            Text(title.uppercased(with: Localizer.shared.locale))
                .font(Theme.mono(12, .bold))
                .labelTracking(3)
                .foregroundStyle(Theme.neon)
                .lineLimit(1).minimumScaleFactor(0.7)
                // The words first: the line after them takes what's left.
                .layoutPriority(2)
            Rectangle().fill(Theme.neon.opacity(0.35)).frame(height: 1)
            if let trailing {
                Text(trailing).font(Theme.mono(11, .semibold)).foregroundStyle(Theme.dim).lineLimit(1).minimumScaleFactor(0.7)
                    .layoutPriority(1)
            }
        }
    }
}

struct Chip: View {
    let title: String
    let selected: Bool
    var color: Color = Theme.cyan
    /// Share a row's width with the chips beside it, the label shrinking to fit, rather than take its own width: for a
    /// row of a few short choices that must all show (a longer word in another language would push one off the end).
    var fill = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(Theme.mono(13, .bold))
                .lineLimit(1)
                .minimumScaleFactor(fill ? 0.5 : 1)
                .padding(.horizontal, fill ? 6 : 14)
                .frame(maxWidth: fill ? .infinity : nil)
                .padding(.vertical, 9)
                .foregroundStyle(selected ? Color.black : .white)
                .background(Capsule().fill(selected ? AnyShapeStyle(color) : AnyShapeStyle(Theme.faint)))
                .overlay(Capsule().strokeBorder(color.opacity(selected ? 0 : 0.35), lineWidth: 1))
                .shadow(color: selected ? color.opacity(0.6) : .clear, radius: 8)
                .touchRoom()
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct Avatar: View {
    let emoji: String
    let hex: UInt32
    var size: CGFloat = 44
    var selected = true

    var body: some View {
        ZStack {
            Circle().fill(RadialGradient(colors: [Color(hex: hex).opacity(0.95), Color(hex: hex).opacity(0.25)],
                                         center: .topLeading, startRadius: 0, endRadius: size))
            Text(emoji).font(.system(size: size * 0.52))
        }
        .frame(width: size, height: size)
        .overlay(Circle().strokeBorder(Color(hex: hex), lineWidth: selected ? 2 : 0))
        .shadow(color: Color(hex: hex).opacity(selected ? 0.7 : 0), radius: 8)
        .saturation(selected ? 1 : 0.15)
        .opacity(selected ? 1 : 0.55)
    }
}

/// Thin CRT scanlines over the HUD.
struct Scanlines: View {
    var opacity: Double = 0.07
    var body: some View {
        Canvas { ctx, size in
            var y: CGFloat = 0
            while y < size.height {
                ctx.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 1)), with: .color(.black.opacity(opacity * 4)))
                y += 3
            }
        }
        .allowsHitTesting(false)
        .blendMode(.multiply)
    }
}

/// The 80s chrome wordmark.
struct Wordmark: View {
    var size: CGFloat = 34
    var body: some View {
        // One line always: on a narrow phone it shrinks rather than break into BIKA / R.
        Text(verbatim: "BIKAR")
            .font(Theme.display(size))
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .foregroundStyle(LinearGradient(stops: [
                .init(color: Theme.yellow, location: 0), .init(color: Theme.orange, location: 0.45),
                .init(color: Theme.magenta, location: 0.55), .init(color: Theme.violet, location: 1),
            ], startPoint: .top, endPoint: .bottom))
            .shadow(color: Theme.magenta.opacity(0.8), radius: 10)
            .overlay(
                VStack(spacing: size * 0.09) {
                    ForEach(0..<4, id: \.self) { _ in Rectangle().fill(Theme.bg.opacity(0.55)).frame(height: max(1, size * 0.035)) }
                }
                .padding(.top, size * 0.5)
                .mask(Text(verbatim: "BIKAR").font(Theme.display(size)).lineLimit(1).minimumScaleFactor(0.5))
            )
    }
}

/// Sunset, stars and a perspective grid: the retro backdrop for the setup screen.
struct RetroBackdrop: View {
    /// Stops the stars and the grid, for while a ride covers the home screen (on a Mac it stays in the window
    /// underneath and would go on drawing).
    var paused = false
    @State private var onScreen = true

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: paused || !onScreen)) { tl in
            RetroPicture(t: tl.date.timeIntervalSinceReferenceDate)
        }
        .ignoresSafeArea()
        .onScreenChange { onScreen = $0 }
    }
}

/// The backdrop at a moment. The sky, the ground and the sun never change, so they're drawings of their own, made once;
/// only the stars, between the sky and the sun, and the grid over it all are drawn again for each frame.
struct RetroPicture: View {
    let t: Double

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let horizon = h * 0.28
            let r = min(w, h) * 0.2
            let sun = CGPoint(x: w * 0.74, y: horizon - r * 0.15)
            // Whole points, so each drawing's pixels are the screen's.
            let sky = horizon.rounded(.up), ground = horizon.rounded(.down)
            let halo = CGRect(x: sun.x - r * 1.9, y: sun.y - r * 1.9, width: r * 3.8, height: r * 3.8).integral
            ZStack(alignment: .topLeading) {
                RetroLand().equatable()
                stars(horizon: horizon).frame(width: w, height: sky)
                RetroSun(centre: CGPoint(x: sun.x - halo.minX, y: sun.y - halo.minY), r: r, horizon: horizon - halo.minY).equatable()
                    .frame(width: halo.width, height: halo.height)
                    .offset(x: halo.minX, y: halo.minY)
                grid(horizon: horizon - ground, h: h - ground).frame(width: w, height: max(h - ground, 0)).offset(y: ground)
            }
            .frame(width: w, height: h, alignment: .topLeading)
            .clipped()
        }
    }

    private func stars(horizon: CGFloat) -> some View {
        Canvas { ctx, size in
            for i in 0..<50 {
                let x = (sin(Double(i) * 12.9898) * 43758.5453).truncatingRemainder(dividingBy: 1)
                let y = (sin(Double(i) * 78.233) * 12543.123).truncatingRemainder(dividingBy: 1)
                let tw = 0.3 + 0.5 * (0.5 + 0.5 * sin(t * (1 + Double(i % 5)) + Double(i)))
                ctx.fill(Path(ellipseIn: CGRect(x: abs(x) * size.width, y: abs(y) * horizon * 0.9, width: 1.6, height: 1.6)), with: .color(.white.opacity(tw)))
            }
        }
    }

    /// Perspective grid scrolling towards you.
    private func grid(horizon: CGFloat, h: CGFloat) -> some View {
        Canvas { ctx, size in
            let w = size.width
            let vanish = CGPoint(x: w * 0.5, y: horizon)
            var grid = Path()
            for i in -12...12 {
                grid.move(to: vanish)
                grid.addLine(to: CGPoint(x: w * 0.5 + Double(i) * w * 0.22, y: h))
            }
            let phase = (t * 0.35).truncatingRemainder(dividingBy: 1)
            for k in 0..<14 {
                let z = (Double(k) + phase) / 14
                let y = horizon + (h - horizon) * pow(z, 2.2)
                grid.move(to: CGPoint(x: 0, y: y))
                grid.addLine(to: CGPoint(x: w, y: y))
            }
            ctx.stroke(grid, with: .linearGradient(Gradient(colors: [Theme.magenta.opacity(0.0), Theme.magenta.opacity(0.35), Theme.magenta.opacity(0.08)]),
                                                   startPoint: CGPoint(x: 0, y: horizon), endPoint: CGPoint(x: 0, y: h)), lineWidth: 1)
        }
    }
}

/// The night sky down to the horizon, and the ground under it.
private struct RetroLand: View, Equatable {
    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height, horizon = h * 0.28
            ctx.fill(Path(CGRect(origin: .zero, size: size)),
                     with: .linearGradient(Gradient(colors: [Color(hex: 0x05030F), Color(hex: 0x1D0A3D), Color(hex: 0x4A1260)]),
                                           startPoint: .zero, endPoint: CGPoint(x: 0, y: horizon)))
            ctx.fill(Path(CGRect(x: 0, y: horizon, width: w, height: h - horizon)),
                     with: .linearGradient(Gradient(colors: [Color(hex: 0x2A0B45), Theme.bg]), startPoint: CGPoint(x: 0, y: horizon), endPoint: CGPoint(x: 0, y: h * 0.7)))
        }
    }
}

/// Striped sun sitting on the horizon, in its glow.
struct RetroSun: View, Equatable {
    let centre: CGPoint
    let r: CGFloat
    let horizon: CGFloat

    var body: some View {
        Canvas { ctx, size in
            let c = centre
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - r * 1.9, y: c.y - r * 1.9, width: r * 3.8, height: r * 3.8)),
                     with: .radialGradient(Gradient(colors: [Theme.magenta.opacity(0.35), .clear]), center: c, startRadius: r * 0.8, endRadius: r * 1.9))
            ctx.drawLayer { l in
                l.clip(to: Path(CGRect(x: 0, y: 0, width: size.width, height: horizon)))
                l.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)),
                       with: .linearGradient(Gradient(colors: [Theme.yellow, Theme.orange, Theme.magenta]), startPoint: CGPoint(x: 0, y: c.y - r), endPoint: CGPoint(x: 0, y: c.y + r)))
                l.blendMode = .destinationOut
                for k in 0..<6 {
                    let y = c.y + r * (0.05 + Double(k) * 0.16)
                    l.fill(Path(CGRect(x: c.x - r, y: y, width: 2 * r, height: 2 + Double(k) * 1.6)), with: .color(.black))
                }
            }
        }
    }
}

extension View {
    /// Says whether the view is on screen, or scrolled well out of the page it's in, where what moves can stop.
    func onScreenChange(_ change: @escaping (Bool) -> Void) -> some View {
        onGeometryChange(for: Bool.self) { geo in
            guard let page = geo.bounds(of: .scrollView(axis: .vertical)) else { return true }
            return page.insetBy(dx: 0, dy: -120).intersects(CGRect(origin: .zero, size: geo.size))
        } action: { change($0) }
    }
}

// MARK: - Room

/// How much room a window has, for picking layouts. It goes by size, not by device: an iPad in Slide Over
/// or a third of Split View gets the iPhone layouts, and a full-screen or large Stage Manager window gets
/// the iPad ones.
enum Room {
    /// The home screen has room for two columns: an 11-inch iPad or bigger in portrait, any iPad in
    /// landscape. The iPad mini in portrait (744 points) gets one full-width column. An iPhone on its
    /// side gets the two: one would show little but the top of the page.
    static func isWide(_ size: CGSize) -> Bool { size.width >= 820 || (isShort(size) && size.width >= 640) }
    /// As short as an iPhone on its side: headers and buttons take less of the height.
    static func isShort(_ size: CGSize) -> Bool { size.height < 520 }
    /// Room for the home screen's name, switch and pages in one row: an iPad on its side, or an iPhone (its type is
    /// smaller). An iPad upright takes two rows, or the switch would be squeezed till its words were cut off.
    static func oneHeaderRow(_ size: CGSize) -> Bool { isShort(size) || size.width >= 1100 }
    /// The right-hand column of the two-column home screen.
    static func sideColumn(_ width: CGFloat) -> CGFloat { min(max(width * 0.45, 340), 540) }
    /// The course map on the two-column home screen: taller when the screen is (an iPad in portrait).
    static func mapHeight(_ height: CGFloat) -> CGFloat { min(max(height * 0.32, height < 520 ? 150 : 260), 440) }
    /// A tall ride screen with room to spare (an iPad in portrait): the stats sit at their natural height
    /// and the 3D world gets everything else.
    static func roomyPortrait(_ size: CGSize) -> Bool { size.width >= 700 && size.height > size.width }
    /// A landscape ride screen the size of an iPad: bigger panels and numbers than on a phone.
    static func roomyLandscape(_ size: CGSize) -> Bool { size.width > size.height && size.width >= 1000 && size.height >= 680 }
    /// A full-screen page with a picture and its choices (the Kit page's rider): side by side in a window wider than
    /// it's tall (an iPhone on its side, an iPad in landscape, a Mac window), the picture above the choices otherwise.
    static func sideBySide(_ size: CGSize) -> Bool { size.width > size.height && size.width >= 640 }
}

extension View {
    /// On iPad, a page-sized sheet for things worth the room (history, trophies, results); otherwise a
    /// form-sized one. iPhone sheets are full width either way. On the Mac the sheet grows with the
    /// window, as its content does (`MacScale`).
    @ViewBuilder func sheetSizing(page: Bool) -> some View {
        #if targetEnvironment(macCatalyst)
        modifier(MacSheetSizing(page: page))
        #else
        if page { presentationSizing(.page) } else { presentationSizing(.form) }
        #endif
    }

    /// Debug: `-bikar-window 320` lays the screen out as if the window were that wide, to check the
    /// Slide Over and Split View layouts on an iPad simulator.
    @ViewBuilder func debugWindow() -> some View {
        if let w = LaunchFlags.windowWidth {
            frame(width: w).environment(\.horizontalSizeClass, .compact).frame(maxWidth: .infinity).background(Color.black.ignoresSafeArea())
        } else {
            self
        }
    }
}

/// The small × that closes a message or notice. The visible circle is small; the tap target is 44 points.
struct CloseX: View {
    var label = tr("Close", comment: "The small × that closes a message or notice (read aloud by VoiceOver).")
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 11, weight: .black))
                .foregroundStyle(.white.opacity(0.85))
                .frame(width: 26, height: 26)
                .background(Circle().fill(Color.white.opacity(0.14)))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
