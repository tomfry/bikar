import UIKit
import BikarCore
import BikarEngine
import BikarApp

/// The map's buttons, as a maps app has them down its right side: a compass (turn either way, or tap the needle
/// for north up), 2D/3D, show the whole route, zoom in and out, and Street View. Plain UIKit controls over the
/// SceneKit map, so they get the pointer, VoiceOver and the Mac's clicks for free. `MapView` owns the actions.
@MainActor
enum MapControlStyle {
    static let ink = UIColor(hex: 0x0B0518, alpha: 0.84)
    static let edge = UIColor(hex: 0x22E4FF, alpha: 0.45)
    static let glyph = UIColor(hex: 0xF2F0FA)
    static let rider = UIColor(hex: 0xFFE45E)

    /// A dark rounded button with an SF Symbol or a short text glyph.
    static func button(symbol: String? = nil, text: String? = nil, color: UIColor = glyph) -> UIButton {
        var c = UIButton.Configuration.plain()
        c.baseForegroundColor = color
        c.contentInsets = .zero
        c.background.backgroundColor = ink
        c.background.strokeColor = edge
        c.background.strokeWidth = 1
        if let symbol { c.image = UIImage(systemName: symbol) }
        if let text { c.title = text }
        let b = UIButton(configuration: c)
        b.pointerStyleProvider = { button, _, _ in UIPointerStyle(effect: .highlight(UITargetedPreview(view: button))) }
        return b
    }

    /// Sizes a button's glyph and corners for a button `side` points across.
    static func size(_ b: UIButton, side: CGFloat, symbolScale: CGFloat = 0.42, textScale: CGFloat = 0.36) {
        guard var c = b.configuration else { return }
        c.background.cornerRadius = side * 0.26
        if c.image != nil || b.configuration?.image != nil {
            c.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: side * symbolScale, weight: .bold)
        }
        if let t = c.title {
            var a = AttributedString(t)
            a.font = UIFont.monospacedSystemFont(ofSize: side * textScale, weight: .black)
            c.attributedTitle = a
        }
        b.configuration = c
    }
}

/// The compass: a dial whose needle points north as the map turns, with a turn arrow either side. Tap the
/// needle for north up; press an arrow to turn the map that way (hold to keep turning).
@MainActor
final class MapCompass: UIView {
    let left = UIButton(type: .custom)
    let north = UIButton(type: .custom)
    let right = UIButton(type: .custom)
    private let needle = NeedleView()
    /// The map's bearing in degrees (0 is north up). As it grows the map turns clockwise, and so does the needle,
    /// which always points at north on the map.
    var heading: Float = 0 {
        didSet { needle.transform = CGAffineTransform(rotationAngle: CGFloat(heading) * .pi / 180) }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
        needle.isUserInteractionEnabled = false
        addSubview(needle)
        for (b, label) in [(left, tr("Turn the map left", comment: "Map, VoiceOver: the compass's left button.")), (north, tr("North up", comment: "Map, VoiceOver: the compass's needle, which turns the map north up.")),
                           (right, tr("Turn the map right", comment: "Map, VoiceOver: the compass's right button."))] {
            b.accessibilityLabel = label
            addSubview(b)
        }
        left.accessibilityIdentifier = "map_turnLeft"
        north.accessibilityIdentifier = "map_north"
        right.accessibilityIdentifier = "map_turnRight"
        north.pointerStyleProvider = { button, _, _ in UIPointerStyle(effect: .highlight(UITargetedPreview(view: button))) }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width, h = bounds.height
        left.frame = CGRect(x: 0, y: 0, width: w * 0.3, height: h)
        right.frame = CGRect(x: w * 0.7, y: 0, width: w * 0.3, height: h)
        north.frame = CGRect(x: w * 0.3, y: 0, width: w * 0.4, height: h)
        let n = min(w, h) * 0.52
        needle.bounds = CGRect(x: 0, y: 0, width: n * 0.42, height: n)
        needle.center = CGPoint(x: w / 2, y: h / 2)
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let c = UIGraphicsGetCurrentContext() else { return }
        let r = min(bounds.width, bounds.height) / 2 - 1
        let centre = CGPoint(x: bounds.midX, y: bounds.midY)
        let disc = CGRect(x: centre.x - r, y: centre.y - r, width: 2 * r, height: 2 * r)
        c.setFillColor(MapControlStyle.ink.cgColor)
        c.fillEllipse(in: disc)
        c.setStrokeColor(MapControlStyle.edge.cgColor)
        c.setLineWidth(1)
        c.strokeEllipse(in: disc.insetBy(dx: 0.5, dy: 0.5))
        // A curved arrow hugging each side of the dial, its head at the bottom: the left one runs anticlockwise (it
        // turns the map left), the right one clockwise. Drawn as polylines, clear of UIKit's flipped arc direction.
        let arc = r * 0.74
        let grey = UIColor(white: 0.82, alpha: 0.9).cgColor
        c.setStrokeColor(grey)
        c.setFillColor(grey)
        c.setLineWidth(max(r * 0.09, 1.5))
        c.setLineCap(.round)
        c.setLineJoin(.round)
        // Angles in UIKit's y-down frame: π is the left of the dial, 0 the right; +0.55 is below the middle.
        for (from, to) in [(CGFloat.pi + 0.55, CGFloat.pi - 0.55), (-0.55 as CGFloat, 0.55 as CGFloat)] {
            let steps = 14
            for k in 0...steps {
                let a = from + (to - from) * CGFloat(k) / CGFloat(steps)
                let pt = CGPoint(x: centre.x + arc * cos(a), y: centre.y + arc * sin(a))
                if k == 0 { c.move(to: pt) } else { c.addLine(to: pt) }
            }
            c.strokePath()
            // The head: a small triangle at the end, pointing on round the dial.
            let sign: CGFloat = to > from ? 1 : -1
            let tip = CGPoint(x: centre.x + arc * cos(to), y: centre.y + arc * sin(to))
            let along = CGPoint(x: -sin(to) * sign, y: cos(to) * sign)
            let outward = CGPoint(x: cos(to), y: sin(to))
            let s = r * 0.22
            c.move(to: CGPoint(x: tip.x + along.x * s * 0.7, y: tip.y + along.y * s * 0.7))
            c.addLine(to: CGPoint(x: tip.x - along.x * s * 0.5 + outward.x * s * 0.75, y: tip.y - along.y * s * 0.5 + outward.y * s * 0.75))
            c.addLine(to: CGPoint(x: tip.x - along.x * s * 0.5 - outward.x * s * 0.75, y: tip.y - along.y * s * 0.5 - outward.y * s * 0.75))
            c.closePath()
            c.fillPath()
        }
    }
}

/// The compass needle: red to the north, white to the south.
private final class NeedleView: UIView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func draw(_ rect: CGRect) {
        guard let c = UIGraphicsGetCurrentContext() else { return }
        let w = bounds.width, h = bounds.height, mid = h / 2
        c.setFillColor(UIColor(hex: 0xFF3B4E).cgColor)
        c.move(to: CGPoint(x: w / 2, y: 0)); c.addLine(to: CGPoint(x: w, y: mid)); c.addLine(to: CGPoint(x: 0, y: mid)); c.closePath()
        c.fillPath()
        c.setFillColor(UIColor(white: 0.93, alpha: 1).cgColor)
        c.move(to: CGPoint(x: w / 2, y: h)); c.addLine(to: CGPoint(x: w, y: mid)); c.addLine(to: CGPoint(x: 0, y: mid)); c.closePath()
        c.fillPath()
    }
}

/// Zoom in over zoom out, in one rounded pill.
@MainActor
final class MapZoomPill: UIView {
    let plus = UIButton(type: .custom)
    let minus = UIButton(type: .custom)
    private let rule = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = MapControlStyle.ink
        layer.borderColor = MapControlStyle.edge.cgColor
        layer.borderWidth = 1
        rule.backgroundColor = UIColor(white: 1, alpha: 0.25)
        addSubview(rule)
        for (b, symbol, label, id) in [(plus, "plus", tr("Zoom in", comment: "Map, VoiceOver: the zoom-in button."), "map_zoomIn"), (minus, "minus", tr("Zoom out", comment: "Map, VoiceOver: the zoom-out button."), "map_zoomOut")] {
            b.tintColor = MapControlStyle.glyph
            b.accessibilityLabel = label
            b.accessibilityIdentifier = id
            b.setImage(UIImage(systemName: symbol), for: .normal)
            b.pointerStyleProvider = { button, _, _ in UIPointerStyle(effect: .highlight(UITargetedPreview(view: button))) }
            addSubview(b)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width, h = bounds.height
        layer.cornerRadius = w * 0.26
        plus.frame = CGRect(x: 0, y: 0, width: w, height: h / 2)
        minus.frame = CGRect(x: 0, y: h / 2, width: w, height: h / 2)
        rule.frame = CGRect(x: w * 0.22, y: h / 2 - 0.5, width: w * 0.56, height: 1)
        let config = UIImage.SymbolConfiguration(pointSize: w * 0.42, weight: .bold)
        plus.setPreferredSymbolConfiguration(config, forImageIn: .normal)
        minus.setPreferredSymbolConfiguration(config, forImageIn: .normal)
    }
}
