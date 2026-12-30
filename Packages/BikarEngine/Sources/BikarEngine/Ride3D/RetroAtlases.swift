import UIKit
import BikarCore
import BikarModelKit

/// Texture atlases for the world: window facades (and which windows are lit at night), neon shop signs,
/// sponsor hoardings, light pools, particle sprites and road signs: the facades, the neon and the hoardings are the base's
/// pictures, the rest drawn in code.
extension RetroTextures {
    public static let white: UIImage = render(CGSize(width: 4, height: 4)) { r in
        UIColor.white.setFill()
        r.cgContext.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
    }

    nonisolated static let windowCells = 16

    /// Facades: 16 × 16 windows (each cell about 2.2 m by 3 m of wall), `Content/Base/textures/window-wall.png`: a wall of
    /// brick or ashlar in greys (the building's colour multiplies it), each window in its reveal under a lintel, with a
    /// sash's bars and some blinds and curtains.
    static let windowAtlas = base("window-wall")

    /// The same windows' light at night (`window-wall-lit.png`), in warm and cool colours: those of `windowLitCells`, on black.
    static let windowLit = base("window-wall-lit")

    /// One of the base's pictures (`Content/Base/textures/<name>.png`); white where it isn't in the app.
    static func base(_ name: String) -> UIImage {
        Bundle.main.url(forResource: name, withExtension: "png", subdirectory: BaseFolder.textures).flatMap { UIImage(contentsOfFile: $0.path) } ?? white
    }

    /// Which of the texture's windows glow at night (about a third), each with which of the lit texture's six colours
    /// and how brightly: the lit texture is drawn from this, and a house picks its lit windows from it (`glazeFlatWindows`).
    nonisolated static let windowLitCells: [(i: Int, j: Int, tone: Int, alpha: CGFloat)] = {
        var rng = SeededRNG(seed: 7)
        var out: [(i: Int, j: Int, tone: Int, alpha: CGFloat)] = []
        for j in 0..<windowCells {
            for i in 0..<windowCells where Double.random(in: 0...1, using: &rng) < 0.34 {
                let tone = Int.random(in: 0..<6, using: &rng)
                out.append((i, j, tone, CGFloat.random(in: 0.55...1, using: &rng)))
            }
        }
        return out
    }()

    /// Eight sponsors' boards, one above another (`Content/Base/textures/sponsor-boards.png`, drawn by
    /// Tools/textures/make_boards.py): barriers and boards pick a row.
    nonisolated static let sponsorRows = 8
    static let sponsorAtlas = base("sponsor-boards")

    /// Eight neon shop signs (`neon-signs.png`, by the same script; additive: black is transparent).
    nonisolated static let neonRows = 8
    static let neonAtlas = base("neon-signs")

    /// Soft round pool of light, for under street lamps.
    static let lightPool: UIImage = radial(size: 128, stops: [(0, 0.55), (0.45, 0.22), (1, 0)])

    /// A bright core with a soft halo, for lamp heads and bike lights.
    static let halo: UIImage = radial(size: 64, stops: [(0, 1), (0.12, 0.8), (0.35, 0.2), (1, 0)])

    static let rainStreak: UIImage = render(CGSize(width: 8, height: 64)) { r in
        let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                           colors: [UIColor(white: 1, alpha: 0).cgColor, UIColor(white: 1, alpha: 0.9).cgColor, UIColor(white: 1, alpha: 0).cgColor] as CFArray,
                           locations: [0, 0.75, 1])!
        r.cgContext.clip(to: CGRect(x: 3, y: 0, width: 2, height: 64))
        r.cgContext.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: 64), options: [])
    }

    static let snowFlake: UIImage = radial(size: 24, stops: [(0, 1), (0.5, 0.7), (1, 0)])

    static func radial(size: CGFloat, stops: [(CGFloat, CGFloat)]) -> UIImage {
        render(CGSize(width: size, height: size)) { r in
            let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                               colors: stops.map { UIColor(white: 1, alpha: $0.1).cgColor } as CFArray,
                               locations: stops.map(\.0))!
            let c = CGPoint(x: size / 2, y: size / 2)
            r.cgContext.drawRadialGradient(g, startCenter: c, startRadius: 0, endCenter: c, endRadius: size / 2, options: [])
        }
    }

    /// A motorway-style gantry sign for a fork: each side's road with an arrow and what's on it.
    static func forkSign(left: String, leftSub: String, right: String, rightSub: String, highlightLeft: Bool) -> UIImage {
        let size = CGSize(width: 1024, height: 320)
        return render(size, scale: 1.5) { r in
            let c = r.cgContext
            let rect = CGRect(origin: .zero, size: size).insetBy(dx: 6, dy: 6)
            let shape = UIBezierPath(roundedRect: rect, cornerRadius: 26)
            UIColor(hex: 0x0D5C3A).setFill()
            shape.fill()
            UIColor.white.setStroke()
            shape.lineWidth = 10
            shape.stroke()
            UIColor.white.withAlphaComponent(0.85).setFill()
            c.fill(CGRect(x: size.width / 2 - 3, y: 40, width: 6, height: size.height - 80))
            func half(_ x: CGFloat, _ title: String, _ sub: String, arrowLeft: Bool, star: Bool) {
                let style = NSMutableParagraphStyle()
                style.alignment = .center
                let w = size.width / 2
                let arrow = UIBezierPath()
                let ay: CGFloat = 92, ax = arrowLeft ? x + 70 : x + w - 70
                let dir: CGFloat = arrowLeft ? -1 : 1
                arrow.move(to: CGPoint(x: ax + dir * 46, y: ay))
                arrow.addLine(to: CGPoint(x: ax - dir * 6, y: ay - 42))
                arrow.addLine(to: CGPoint(x: ax - dir * 6, y: ay - 16))
                arrow.addLine(to: CGPoint(x: ax - dir * 50, y: ay - 16))
                arrow.addLine(to: CGPoint(x: ax - dir * 50, y: ay + 16))
                arrow.addLine(to: CGPoint(x: ax - dir * 6, y: ay + 16))
                arrow.addLine(to: CGPoint(x: ax - dir * 6, y: ay + 42))
                arrow.close()
                UIColor.white.setFill()
                arrow.fill()
                (title as NSString).draw(in: CGRect(x: x + 20, y: 150, width: w - 40, height: 90), withAttributes: [
                    .font: UIFont.systemFont(ofSize: 76, weight: .heavy), .foregroundColor: UIColor.white, .paragraphStyle: style,
                ])
                (sub as NSString).draw(in: CGRect(x: x + 20, y: 236, width: w - 40, height: 50), withAttributes: [
                    .font: UIFont.systemFont(ofSize: 36, weight: .bold), .foregroundColor: UIColor(hex: star ? 0xFFE45E : 0xBFE8D0), .paragraphStyle: style,
                ])
            }
            half(0, left, leftSub, arrowLeft: true, star: highlightLeft)
            half(size.width / 2, right, rightSub, arrowLeft: false, star: !highlightLeft)
        }
    }

    /// A banner's words in `font`, made smaller until they're `width` across at most (no smaller than `least` points), on
    /// one line, with where they go: in the middle of a box `height` high whose top is at `y`.
    static func fitted(_ words: String, font: UIFont, least: CGFloat, width: CGFloat, y: CGFloat, height: CGFloat) -> (attributes: [NSAttributedString.Key: Any], rect: CGRect) {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineBreakMode = .byClipping
        let across = (words as NSString).size(withAttributes: [.font: font]).width
        let points = across > width ? max(least, (font.pointSize * width / across).rounded(.down)) : font.pointSize
        let fit = points < font.pointSize ? font.withSize(points) : font
        // (Where even the smallest is too wide, the ends run past the width rather than wrapping out of sight.)
        let line = fit.lineHeight
        return ([.font: fit, .paragraphStyle: style], CGRect(x: 0, y: y + (height - line) / 2, width: 1024, height: line + 2))
    }

    /// The widest a flat banner's words may be, between its edges.
    static let flatWords: CGFloat = 944

    /// An arch's own words (`ArchWords`), on nothing.
    static func archWords(_ title: String, _ under: String?, color: UInt32, underColor: UInt32) -> UIImage {
        let area = ArchWords.area, k = ArchWords.pixels
        return render(CGSize(width: area.width * k, height: area.height * k)) { _ in
            for (i, l) in ArchWords.lines(title, under).enumerated() {
                // The capitals stand on the box's bottom.
                let at = CGPoint(x: (l.box.minX - area.minX) * k, y: (area.maxY - l.box.minY) * k - l.font.ascender)
                (l.text as NSString).draw(at: at, withAttributes: [.font: l.font, .foregroundColor: UIColor(hex: i == 0 ? color : underColor)])
            }
        }
    }

    /// A solid board (a village's name, a shop's, a bridge's).
    static func flatBanner(_ title: String, sub: String? = nil, fill: UInt32, text: UInt32 = 0xFFFFFF) -> UIImage {
        let size = CGSize(width: 1024, height: 220)
        return render(size, scale: 1.5) { r in
            UIColor(hex: fill).setFill()
            r.cgContext.fill(CGRect(origin: .zero, size: size))
            UIColor(hex: text).withAlphaComponent(0.8).setFill()
            r.cgContext.fill(CGRect(x: 0, y: 12, width: size.width, height: 6))
            r.cgContext.fill(CGRect(x: 0, y: size.height - 18, width: size.width, height: 6))
            let big = fitted(title, font: UIFont.systemFont(ofSize: 92, weight: .black).italic(), least: 48, width: flatWords, y: sub == nil ? 50 : 30, height: 110)
            (title as NSString).draw(in: big.rect, withAttributes: big.attributes.merging([.foregroundColor: UIColor(hex: text)]) { $1 })
            if let sub {
                let small = fitted(sub, font: .monospacedSystemFont(ofSize: 40, weight: .bold), least: 22, width: flatWords, y: 136, height: 50)
                (sub as NSString).draw(in: small.rect, withAttributes: small.attributes.merging([.foregroundColor: UIColor(hex: text).withAlphaComponent(0.85)]) { $1 })
            }
        }
    }

    /// A numbered bend's board (HairpinSigns), drawn the shape it stands (1.5 m by 1.9): "TORNANTE" in a red band across
    /// the top, the bend's number filling the middle in heavy condensed black figures nearly a metre high, and the height
    /// reached under it, in a red border on a cream board.
    static func bendSign(_ number: Int, sub: String) -> UIImage {
        let size = CGSize(width: 480, height: 608)
        let red = UIColor(hex: 0xB0261C), cream = UIColor(hex: 0xF4F1E8), ink = UIColor(hex: 0x16181C)
        return render(size) { r in
            let c = r.cgContext
            red.setFill()
            c.fill(CGRect(origin: .zero, size: size))
            cream.setFill()
            c.fill(CGRect(x: 16, y: 16, width: size.width - 32, height: size.height - 32))
            red.setFill()
            c.fill(CGRect(x: 16, y: 16, width: size.width - 32, height: 104))
            let style = NSMutableParagraphStyle()
            style.alignment = .center
            ("TORNANTE" as NSString).draw(in: CGRect(x: 0, y: 34, width: size.width, height: 80), withAttributes: [
                .font: UIFont.systemFont(ofSize: 58, weight: .heavy), .foregroundColor: cream, .paragraphStyle: style, .kern: 3,
            ])
            // The number as big as the board's width allows (two figures at most on these climbs).
            let figures = "\(number)" as NSString
            func figureFont(_ points: CGFloat) -> UIFont { UIFont.systemFont(ofSize: points, weight: .black, width: .condensed) }
            var points: CGFloat = 400
            var attrs: [NSAttributedString.Key: Any] = [.font: figureFont(points), .foregroundColor: ink, .paragraphStyle: style]
            while figures.size(withAttributes: attrs).width > size.width - 56, points > 120 {
                points -= 10
                attrs[.font] = figureFont(points)
            }
            let font = attrs[.font] as! UIFont
            // Centred on the figures' own height (cap height), between the band and the line under them.
            let middle: CGFloat = 120 + (size.height - 120 - 104) / 2
            figures.draw(at: CGPoint(x: (size.width - figures.size(withAttributes: attrs).width) / 2, y: middle - font.ascender + font.capHeight / 2), withAttributes: attrs)
            red.setFill()
            c.fill(CGRect(x: 40, y: size.height - 104, width: size.width - 80, height: 6))
            (sub as NSString).draw(in: CGRect(x: 0, y: size.height - 90, width: size.width, height: 64), withAttributes: [
                .font: UIFont.monospacedSystemFont(ofSize: 50, weight: .bold), .foregroundColor: ink, .paragraphStyle: style,
            ])
        }
    }
}

extension RetroTextures {
    /// A jersey design in a rider's colours, as it's wrapped round the torso (u round the body, v down it): drawn from
    /// the design's data (`JerseyArt`), or plain colour for the plain jersey.
    public static func jersey(_ pattern: JerseyPattern, color: UIColor, accent: UIColor = .white) -> UIImage {
        if let image = JerseyArt.image(pattern, jersey: color, trim: accent) { return image }
        let size = CGSize(width: 64, height: 64)
        return render(size) { r in
            color.setFill()
            r.fill(CGRect(origin: .zero, size: size))
        }
    }
}

private extension UIFont {
    func italic() -> UIFont {
        guard let d = fontDescriptor.withSymbolicTraits([.traitItalic, .traitBold]) else { return self }
        return UIFont(descriptor: d, size: pointSize)
    }
}
