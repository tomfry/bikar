import SwiftUI
import BikarCore
import BikarApp
import BikarEngine

/// The ride's figures along the top of its screenshot (`RideShots`, through `AppPlatform.caption`), as the ride screen's
/// top band has them and in its colours (`Theme`): a dark rounded panel edged in violet, the clock and the distance at
/// its left, your power big in the middle on a wash of its zone's colour, then cadence, heart rate and speed, and your
/// place in a race at its right. Sized to the picture, so it reads the same on a phone and shared at any size, and kept
/// to the top, over the sky, clear of the riders. Drawn by SwiftUI (`ImageRenderer`), on the main thread.
@MainActor
enum PhotoCaption {
    /// The caption for a picture `width` by `height` pixels, and where it goes on it: about a ninth of the picture's
    /// height, so it reads when the picture is shared smaller, and on a narrow picture (a phone held upright) most of its
    /// width, a size smaller where it would run wider than that; centred across the top.
    static func overlay(_ caption: SceneCaption, width: Double, height: Double) -> SceneOverlay? {
        guard width > 0, height > 0 else { return nil }
        // A point of the ride screen's band, in the picture's pixels.
        var u = max(min(width / 640, height / 620), 0.3)
        var picture = render(caption, u)
        let room = width * 0.94
        if let first = picture, Double(first.width) > room {
            u *= room / Double(first.width)
            picture = render(caption, u)
        }
        guard let picture else { return nil }
        let w = Double(picture.width), h = Double(picture.height)
        return SceneOverlay(picture: picture, x: ((width - w) / 2).rounded(), y: max(height * 0.03, 10 * u).rounded(), width: w, height: h)
    }

    /// The panel at `u` pixels a point.
    private static func render(_ caption: SceneCaption, _ u: Double) -> CGImage? {
        // Left to right, whatever the language: a row of figures reads that way on the ride screen too.
        let r = ImageRenderer(content: PhotoCaptionView(caption: caption).environment(\.layoutDirection, .leftToRight))
        r.scale = u
        r.isOpaque = false
        return r.cgImage
    }

    /// A figure's colour: the one the ride screen gives it (`RideNumbers`).
    static func colour(_ tone: SceneCaption.Figure.Tone) -> Color {
        switch tone {
        case .plain: .white
        case .cadence: Theme.cyan
        case .lowCadence: Theme.orange
        case .heart: Theme.magenta
        case .speed, .leader: Theme.yellow
        case .zone(let z): z.color
        }
    }
}

/// The caption's panel, in the ride screen's band's points.
struct PhotoCaptionView: View {
    let caption: SceneCaption

    var body: some View {
        HStack(spacing: 22) {
            if !caption.left.isEmpty { row(caption.left) }
            power
            if !caption.right.isEmpty { row(caption.right) }
            if let place = caption.place { figure(place, big: true) }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 26).fill(Color.black.opacity(0.5)))
        .overlay(RoundedRectangle(cornerRadius: 26).strokeBorder(Theme.violet.opacity(0.45), lineWidth: 1.2))
        .fixedSize()
    }

    /// Figures and labels in the monospaced face, or (`plainFace`) in the plain one, its figures still of even width.
    private func face(_ size: CGFloat, _ weight: Font.Weight) -> Font {
        .system(size: size, weight: weight, design: caption.plainFace ? .default : .monospaced).monospacedDigit()
    }

    private func row(_ figures: [SceneCaption.Figure]) -> some View {
        HStack(spacing: 16) { ForEach(Array(figures.enumerated()), id: \.offset) { figure($0.element) } }
    }

    /// A figure over its label: small, dimmed, letter-spaced where the script takes it; your place (`big`) bigger.
    private func figure(_ f: SceneCaption.Figure, big: Bool = false) -> some View {
        VStack(spacing: -1) {
            Text(f.value).font(face(big ? 26 : 21, big ? .black : .bold)).foregroundStyle(PhotoCaption.colour(f.tone))
            Text(f.label).font(face(10, .bold)).kerning(caption.spaced ? 1 : 0).foregroundStyle(Theme.dim)
        }
        .fixedSize()
    }

    /// Your power, washed in its zone's colour: the watts white with the zone's glow, the unit after them in the zone's
    /// colour, on one baseline.
    private var power: some View {
        let zone = PhotoCaption.colour(caption.power.tone)
        return HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(caption.power.value).font(face(44, .black)).foregroundStyle(.white).shadow(color: zone.opacity(0.8), radius: 10)
            Text(caption.power.label).font(face(16, .heavy)).foregroundStyle(zone)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 2)
        .background(RoundedRectangle(cornerRadius: 16).fill(zone.opacity(0.14)))
        .fixedSize()
    }
}
