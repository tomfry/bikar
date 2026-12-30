import SceneKit
import UIKit
import simd
import BikarModelKit

/// One name on the setup map: a region's sign, a fork's choice, a village, or a landmark's badge with its name beside.
/// It faces the camera at a constant size on screen, and fades in and out (never pops) as the zoom calls for it or
/// as it would collide with a name that matters more.
@MainActor
public final class MapLabel {
    let node: SCNNode
    let kind: MapData.Label.Kind
    /// Where it stands: table x, z, its true-height y (scaled by the map's height scale each frame) and how far above.
    let anchor: SIMD3<Float>
    let lift: Float
    /// Its size on screen (points) and where the anchor is in it (points from its top left).
    let size: CGSize
    let pivot: CGPoint
    /// A landmark's name, beside its badge, shown only close in: its node, size and offset from the anchor.
    let name: SCNNode?
    let nameSize: CGSize
    var opacity: Float = 0
    var nameOpacity: Float = 0

    init(node: SCNNode, kind: MapData.Label.Kind, anchor: SIMD3<Float>, lift: Float, size: CGSize, pivot: CGPoint,
         name: SCNNode? = nil, nameSize: CGSize = .zero) {
        self.node = node
        self.kind = kind
        self.anchor = anchor
        self.lift = lift
        self.size = size
        self.pivot = pivot
        self.name = name
        self.nameSize = nameSize
    }
}

@MainActor
public enum MapLabels {
    /// A label's nodes. `order`: its place in the drawing order (labels are drawn over everything, each in a fixed
    /// order, so two that overlap never swap places from one frame to the next).
    static func make(_ l: MapData.Label, order: Int) -> MapLabel {
        let node = SCNNode()
        node.simdPosition = l.position
        let bb = SCNBillboardConstraint()
        bb.freeAxes = .all
        node.constraints = [bb]
        switch l.kind {
        case .region, .fork:
            // The neon sign, as the ride's gantries are drawn.
            let width = max(384, CGFloat(l.text.count) * 44 + 72)
            let img = RetroTextures.sign(l.text, color: UIColor(hex: l.color), size: CGSize(width: width, height: 140))
            let h: CGFloat = l.kind == .region ? 17 : 15
            let size = CGSize(width: h * width / 140, height: h)
            node.addChildNode(plane(img, size: size, offset: .zero, order: order))
            return MapLabel(node: node, kind: l.kind, anchor: l.position, lift: l.lift, size: size,
                            pivot: CGPoint(x: size.width / 2, y: size.height / 2))
        case .village:
            let (img, size, pivot) = placeName(l.text, ink: UIColor(hex: l.color))
            node.addChildNode(plane(img, size: size, offset: CGPoint(x: size.width / 2 - pivot.x, y: pivot.y - size.height / 2), order: order))
            return MapLabel(node: node, kind: .village, anchor: l.position, lift: l.lift, size: size, pivot: pivot)
        case .landmark:
            let badgeSide: CGFloat = 24
            let badge = Self.badge(l.badge, ring: UIColor(hex: l.color), side: badgeSide)
            node.addChildNode(plane(badge, size: CGSize(width: badgeSide, height: badgeSide), offset: .zero, order: order))
            let (img, size) = landmarkName(l.text)
            let nameNode = plane(img, size: size, offset: CGPoint(x: badgeSide / 2 + 3 + size.width / 2, y: 0), order: order + 1)
            node.addChildNode(nameNode)
            return MapLabel(node: node, kind: .landmark, anchor: l.position, lift: l.lift, size: CGSize(width: badgeSide, height: badgeSide),
                            pivot: CGPoint(x: badgeSide / 2, y: badgeSide / 2), name: nameNode, nameSize: size)
        }
    }

    /// A camera-facing card `size` points big (the node's scale turns points into table units), its middle `offset`
    /// points right of and above the anchor.
    private static func plane(_ image: UIImage, size: CGSize, offset: CGPoint, order: Int) -> SCNNode {
        let p = SCNPlane(width: size.width, height: size.height)
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = image
        // Mipmapped, so a name drawn smaller than its image stays steady instead of shimmering as the map moves.
        m.diffuse.mipFilter = .linear
        m.diffuse.minificationFilter = .linear
        m.diffuse.magnificationFilter = .linear
        m.isDoubleSided = true
        m.readsFromDepthBuffer = false
        m.writesToDepthBuffer = false
        p.materials = [m]
        let n = SCNNode(geometry: p)
        n.simdPosition = SIMD3(Float(offset.x), Float(offset.y), 0)
        n.renderingOrder = 100 + order
        return n
    }

    // MARK: Drawing the names

    private static func serif(_ size: CGFloat, _ weight: UIFont.Weight, italic: Bool = false) -> UIFont {
        var d = UIFont.systemFont(ofSize: size, weight: weight).fontDescriptor
        if let s = d.withDesign(.serif) { d = s }
        if italic, let i = d.withSymbolicTraits(d.symbolicTraits.union(.traitItalic)) { d = i }
        return UIFont(descriptor: d, size: size)
    }

    /// Text in ink with a white halo, so it reads on fields, forest or sand.
    private static func haloText(_ text: String, font: UIFont, ink: UIColor, in ctx: CGContext, at p: CGPoint) {
        let halo: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor.white, .strokeColor: UIColor.white.withAlphaComponent(0.92),
                                                   .strokeWidth: 9]
        let fill: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: ink]
        ctx.setLineJoin(.round)
        (text as NSString).draw(at: p, withAttributes: halo)
        (text as NSString).draw(at: p, withAttributes: fill)
    }

    /// A village's name over a dot where it stands, in the map's ink for its villages.
    private static func placeName(_ text: String, ink: UIColor) -> (UIImage, CGSize, CGPoint) {
        let font = serif(13, .bold)
        let t = (text as NSString).size(withAttributes: [.font: font])
        let size = CGSize(width: ceil(t.width) + 10, height: ceil(t.height) + 14)
        let dot: CGFloat = 6
        let pivot = CGPoint(x: size.width / 2, y: size.height - dot / 2 - 1)
        let img = RetroTextures.render(size, scale: 3) { r in
            let c = r.cgContext
            haloText(text, font: font, ink: ink, in: c, at: CGPoint(x: 5, y: 1))
            let rect = CGRect(x: pivot.x - dot / 2, y: pivot.y - dot / 2, width: dot, height: dot)
            c.setFillColor(UIColor.white.cgColor)
            c.fillEllipse(in: rect)
            c.setStrokeColor(ink.cgColor)
            c.setLineWidth(1.6)
            c.strokeEllipse(in: rect)
        }
        return (img, size, pivot)
    }

    private static func landmarkName(_ text: String) -> (UIImage, CGSize) {
        let font = serif(12, .semibold, italic: true)
        let t = (text as NSString).size(withAttributes: [.font: font])
        let size = CGSize(width: ceil(t.width) + 8, height: ceil(t.height) + 4)
        let img = RetroTextures.render(size, scale: 3) { r in
            haloText(text, font: font, ink: UIColor(hex: 0x2A1A40), in: r.cgContext, at: CGPoint(x: 4, y: 2))
        }
        return (img, size)
    }

    /// A round badge: night-blue with a ring in the landmark's colour and its symbol in white (the first of `symbols`, as
    /// the map's chart.json names them, this system has).
    private static func badge(_ symbols: [String], ring: UIColor, side: CGFloat) -> UIImage {
        RetroTextures.render(CGSize(width: side, height: side), scale: 3) { r in
            let c = r.cgContext
            let rect = CGRect(x: 1.5, y: 1.5, width: side - 3, height: side - 3)
            c.setShadow(offset: CGSize(width: 0, height: 0.5), blur: 1.5, color: UIColor.black.withAlphaComponent(0.5).cgColor)
            c.setFillColor(UIColor(hex: 0x14102A).cgColor)
            c.fillEllipse(in: rect)
            c.setShadow(offset: .zero, blur: 0)
            c.setStrokeColor(ring.cgColor)
            c.setLineWidth(2)
            c.strokeEllipse(in: rect)
            let config = UIImage.SymbolConfiguration(pointSize: side * 0.42, weight: .bold)
            if let name = symbols.first(where: { UIImage(systemName: $0) != nil }),
               let sym = UIImage(systemName: name, withConfiguration: config)?.withTintColor(.white, renderingMode: .alwaysOriginal) {
                let s = sym.size
                sym.draw(in: CGRect(x: (side - s.width) / 2, y: (side - s.height) / 2, width: s.width, height: s.height))
            }
        }
    }

    // MARK: Every frame

    /// Places, sizes and shows the labels for the camera this frame. `unitsPerPoint`: how many table units one point
    /// of the view spans at one unit's depth (from the camera's field of view across the view's width or height).
    /// `scale`: the labels' size for the view (smaller in the setup screen's card than full screen).
    public static func update(_ labels: [MapLabel], view: SCNView, camera: SCNNode, zoom: Float, vert: Float, dt: Float, unitsPerPoint: Float,
                       scale labelScale: CGFloat = 1) {
        let camPos = camera.simdWorldPosition
        let forward = camera.simdWorldFront   // where the camera looks
        let bounds = view.bounds
        var placed: [CGRect] = []
        let k = min(dt * 9, 1)
        // The fork's choices first (they're about today's route), then the regions' big signs (the overview's), the
        // landmarks' badges, the villages and the landmarks' names.
        let order: [MapData.Label.Kind] = [.fork, .region, .landmark, .village]
        func depth(_ p: SIMD3<Float>) -> Float { max(simd_dot(p - camPos, forward), 0.01) }
        for kind in order {
            for l in labels where l.kind == kind {
                // Signs that stand well above the ground in the overview come down to it close in.
                let raise = l.kind == .region || l.kind == .fork ? l.lift * min(max(zoom, 0.04), 1) : l.lift
                let p = SIMD3(l.anchor.x, l.anchor.y * vert + raise, l.anchor.z)
                l.node.simdPosition = p
                let d = depth(p)
                let scale = d * unitsPerPoint * Float(labelScale)
                l.node.simdScale = SIMD3(repeating: scale)
                var want: Float
                switch l.kind {
                case .region: want = sstep(0.22, 0.32, zoom)
                case .fork, .landmark: want = 1
                case .village: want = 1 - sstep(0.45, 0.6, zoom)
                }
                let q = view.projectPoint(SCNVector3(p.x, p.y, p.z))
                let onScreen = q.z > 0 && q.z < 1 && bounds.insetBy(dx: -40, dy: -40).contains(CGPoint(x: CGFloat(q.x), y: CGFloat(q.y)))
                if !onScreen { want = 0 }
                if want > 0.01 {
                    let rect = CGRect(x: CGFloat(q.x) - l.pivot.x * labelScale, y: CGFloat(q.y) - l.pivot.y * labelScale,
                                      width: l.size.width * labelScale, height: l.size.height * labelScale)
                    // Kept while it only touches another; shown again only once it's clearly clear.
                    let test = l.opacity > 0.5 ? rect.insetBy(dx: 3, dy: 2) : rect.insetBy(dx: -4, dy: -3)
                    if placed.contains(where: { $0.intersects(test) }) { want = 0 } else { placed.append(rect) }
                }
                l.opacity += (want - l.opacity) * k
                if abs(want - l.opacity) < 0.01 { l.opacity = want }
                l.node.opacity = CGFloat(l.opacity)
                l.node.isHidden = l.opacity < 0.01
            }
            // The landmarks' names, once their badges have their places.
            if kind == .landmark {
                for l in labels where l.kind == .landmark {
                    guard let name = l.name else { continue }
                    var want: Float = (1 - sstep(0.3, 0.42, zoom)) * (l.opacity > 0.5 ? 1 : 0)
                    if want > 0.01 {
                        let p = l.node.simdPosition
                        let q = view.projectPoint(SCNVector3(p.x, p.y, p.z))
                        let rect = CGRect(x: CGFloat(q.x) + (l.size.width / 2 + 3) * labelScale, y: CGFloat(q.y) - l.nameSize.height / 2 * labelScale,
                                          width: l.nameSize.width * labelScale, height: l.nameSize.height * labelScale)
                        // (Never against its own badge, just left of it.)
                        let test = l.nameOpacity > 0.5 ? rect.insetBy(dx: 3, dy: 2)
                            : CGRect(x: rect.minX + 1, y: rect.minY - 3, width: rect.width + 3, height: rect.height + 6)
                        if placed.contains(where: { $0.intersects(test) }) { want = 0 } else { placed.append(rect) }
                    }
                    l.nameOpacity += (want - l.nameOpacity) * k
                    if abs(want - l.nameOpacity) < 0.01 { l.nameOpacity = want }
                    name.opacity = CGFloat(l.nameOpacity)
                    name.isHidden = l.nameOpacity < 0.01
                }
            }
        }
    }
}
