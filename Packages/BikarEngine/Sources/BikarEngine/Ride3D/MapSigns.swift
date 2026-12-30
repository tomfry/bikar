import UIKit
import BikarCore
import BikarModelKit

/// A map's signs (its sign kit, `signs.json`): the picture of a sign of one of its styles with a name on it, for the
/// city's stations' posts and the signs a landmark carries. The plate is the style's texture; the name is written on it
/// as the style says (where, how big, in what colour), smaller until it fits.
@MainActor
enum MapSigns {
    /// The sign of `style` with `text` on it, as the map registered as `library` draws it (a clear picture if it hasn't
    /// the style).
    static func picture(library: String, style: String, text: String) -> UIImage {
        guard let kit = MapKits.signs(library), let s = kit.styles[style] else {
            return RetroTextures.render(CGSize(width: 16, height: 16)) { _ in }
        }
        let plate = MapTextures.image(library, s.plate)
        let size = CGSize(width: s.size.x, height: s.size.y)
        return RetroTextures.render(size) { r in
            if let plate { UIImage(cgImage: plate).draw(at: .zero) }
            let t = s.text
            let style = NSMutableParagraphStyle()
            style.alignment = t.align == "left" ? .left : t.align == "right" ? .right : .center
            let words = (t.upper ? text.uppercased() : text) as NSString
            let colour = UIColor(hex: UInt32(t.hex.dropFirst(), radix: 16) ?? 0)
            var fontSize = CGFloat(t.font)
            var attrs: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: fontSize, weight: .bold), .foregroundColor: colour, .paragraphStyle: style]
            while words.size(withAttributes: attrs).width > CGFloat(t.fit), fontSize > CGFloat(t.least) {
                fontSize -= CGFloat(t.step)
                attrs[.font] = UIFont.systemFont(ofSize: fontSize, weight: .bold)
            }
            let h = words.size(withAttributes: attrs).height
            words.draw(in: CGRect(x: CGFloat(t.x), y: CGFloat(t.y) - h / 2 + CGFloat(t.nudge), width: CGFloat(t.width), height: h + CGFloat(t.pad)),
                       withAttributes: attrs)
            _ = r
        }
    }
}
