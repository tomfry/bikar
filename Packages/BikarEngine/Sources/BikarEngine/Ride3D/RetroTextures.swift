import UIKit
import BikarCore
import BikarModelKit

/// Procedurally drawn textures for the synthwave world, so there are no image assets to manage.
@MainActor
public enum RetroTextures {
    /// UIGraphicsImageRenderer defaults to the screen scale (3x), which makes textures huge. Pin it.
    static func render(_ size: CGSize, scale: CGFloat = 1, _ draw: (UIGraphicsImageRendererContext) -> Void) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).image(actions: draw)
    }

    /// Floor grid for the course diorama.
    public static let floorGrid: UIImage = gridTile(line: UIColor(hex: 0x8B5CFF), fill: UIColor(hex: 0x0A0618), width: 3)

    static func gridTile(line: UIColor, fill: UIColor, width: CGFloat) -> UIImage {
        let s: CGFloat = 128
        return render(CGSize(width: s, height: s)) { r in
            let c = r.cgContext
            fill.setFill()
            c.fill(CGRect(x: 0, y: 0, width: s, height: s))
            line.withAlphaComponent(0.25).setFill()
            c.fill(CGRect(x: 0, y: 0, width: s, height: width * 2.4))
            c.fill(CGRect(x: 0, y: 0, width: width * 2.4, height: s))
            line.setFill()
            c.fill(CGRect(x: 0, y: 0, width: s, height: width))
            c.fill(CGRect(x: 0, y: 0, width: width, height: s))
        }
    }

    /// One soft pool of ambient shade with a tighter contact at each tyre, `Content/Base/textures/tyre-contact.png`:
    /// 0.8 × 1.6 m in the bike's frame.
    static let tyreContact = base("tyre-contact")

    /// A rider and bike from the side, as the shadow they throw (`Content/Base/textures/rider-shadow.png`): 2.4 × 2 m.
    static let riderShadow = base("rider-shadow")
    /// The same for a low sun, drawn out over the road: wheels and frame filled in, or it's a row of thin bars.
    static let riderShadowLow = base("rider-shadow-low")

    /// A glowing sign: title plus an optional second line.
    public static func sign(_ title: String, sub: String? = nil, color: UIColor, size: CGSize = CGSize(width: 768, height: 200), checker: Bool = false) -> UIImage {
        render(size) { r in
            let c = r.cgContext
            let rect = CGRect(origin: .zero, size: size).insetBy(dx: 6, dy: 6)
            let shape = UIBezierPath(roundedRect: rect, cornerRadius: 18)
            UIColor(hex: 0x0B0518, alpha: 0.92).setFill()
            shape.fill()
            if checker {
                let sq: CGFloat = size.height / 6
                c.saveGState()
                shape.addClip()
                for row in 0..<7 {
                    for col in 0..<Int(size.width / sq) + 1 where (row + col) % 2 == 0 {
                        UIColor.white.withAlphaComponent(0.13).setFill()
                        c.fill(CGRect(x: CGFloat(col) * sq, y: CGFloat(row) * sq, width: sq, height: sq))
                    }
                }
                c.restoreGState()
            }
            color.setStroke()
            shape.lineWidth = 8
            shape.stroke()
            c.setShadow(offset: .zero, blur: 18, color: color.cgColor)
            var titleSize = sub == nil ? size.height * 0.5 : size.height * 0.4
            let style = NSMutableParagraphStyle()
            style.alignment = .center
            // A long title (a route's name on its line's arch) is made smaller to fit across, rather than broken over a
            // second line that the sign cuts off: within the middle 70%, clear of an arch's tube in front of its ends.
            let room = size.width * 0.7
            let wide = (title as NSString).size(withAttributes: [.font: UIFont.monospacedSystemFont(ofSize: titleSize, weight: .black)]).width
            if wide > room { titleSize *= room / wide }
            let titleAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedSystemFont(ofSize: titleSize, weight: .black),
                .foregroundColor: UIColor.white, .paragraphStyle: style,
            ]
            let titleHeight = (title as NSString).size(withAttributes: titleAttrs).height
            let subAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedSystemFont(ofSize: size.height * 0.24, weight: .bold),
                .foregroundColor: color, .paragraphStyle: style,
            ]
            let subHeight = sub.map { ($0 as NSString).size(withAttributes: subAttrs).height } ?? 0
            var y = (size.height - titleHeight - subHeight) / 2
            (title as NSString).draw(in: CGRect(x: 10, y: y, width: size.width - 20, height: titleHeight), withAttributes: titleAttrs)
            y += titleHeight
            if let sub {
                (sub as NSString).draw(in: CGRect(x: 10, y: y, width: size.width - 20, height: subHeight), withAttributes: subAttrs)
            }
        }
    }

    /// How tall a name tag is over a rider's head (metres), however long the name.
    static let labelHeight: CGFloat = 1.5 * 112 / 360

    /// Floating name tag above each opponent, as wide as the name needs: the longest a rider may have fits.
    public static func label(emoji: String, name: String, color: UIColor) -> UIImage {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.monospacedSystemFont(ofSize: 44, weight: .black), .foregroundColor: UIColor.white,
        ]
        let words = name.uppercased() as NSString
        let size = CGSize(width: 112 + max(words.size(withAttributes: attrs).width.rounded(.up), 60) + 36, height: 112)
        return render(size, scale: 1.5) { _ in
            let rect = CGRect(origin: .zero, size: size).insetBy(dx: 4, dy: 4)
            let shape = UIBezierPath(roundedRect: rect, cornerRadius: 52)
            UIColor(hex: 0x0B0518, alpha: 0.85).setFill()
            shape.fill()
            color.setStroke()
            shape.lineWidth = 6
            shape.stroke()
            (emoji as NSString).draw(at: CGPoint(x: 22, y: 18), withAttributes: [.font: UIFont.systemFont(ofSize: 66)])
            words.draw(at: CGPoint(x: 112, y: 28), withAttributes: attrs)
        }
    }

    /// A rider's name tag as a ride describes it (`RiderTag`).
    public static func label(_ tag: RiderTag) -> UIImage { label(emoji: tag.emoji, name: tag.name, color: UIColor(hex: tag.color)) }
}
