import SceneKit
import UIKit
import BikarModelKit

/// Camera-space tag positions published by the render thread. UIKit must
/// never ask the presentation tree for each rider: those reads take SceneKit's
/// scene lock and can stall input for several consecutive display refreshes.
struct NameTagFrame: Sendable {
    struct Label: Sendable {
        var slot: Int
        var centre: SIMD3<Float>
        var opacity: Float
    }
    var labels: [Label] = []
    var fov: CGFloat = 60

    // Bikar sets the field of view on the shorter side of the window.
    func focalLength(in size: CGSize) -> CGFloat {
        min(size.width, size.height) / (2 * tan(fov * .pi / 360))
    }
}

/// Sharp screen-resolution names even when the 3D picture renders smaller.
@MainActor final class NameTagOverlay: UIView {
    private var layers: [ObjectIdentifier: CALayer] = [:]
    private var images: [ObjectIdentifier: UIImage] = [:]
    /// How much of each tag shows, nearer ones being in its way or not (0-1), on its way there.
    private var clear: [ObjectIdentifier: CGFloat] = [:]
    private var crowded = Set<ObjectIdentifier>()
    private var last: CFTimeInterval = 0

    /// A tag is a sign over the rider's head, as big as it is in the world close to, and no smaller than its name can be
    /// read (`least`, points high), out to where it goes (`fades`, metres): smaller, it would only be a smudge.
    static let least: CGFloat = 20
    static let fades: ClosedRange<CGFloat> = 45...60

    /// Where a tag is on screen, or nil where it isn't drawn: its middle over the head at `centre` (the camera's own
    /// space), or, where it's drawn bigger than it is, its foot where its foot would be, so it doesn't cover the rider.
    static func place(_ centre: SIMD3<Float>, picture: CGSize, focal: CGFloat, in size: CGSize) -> (frame: CGRect, opacity: CGFloat)? {
        let away = CGFloat(-centre.z)
        guard away > 0, picture.width > 0, picture.height > 0 else { return nil }
        let opacity = min((fades.upperBound - away) / (fades.upperBound - fades.lowerBound), 1)
        guard opacity > 0 else { return nil }
        let points = focal / away
        let own = RetroTextures.labelHeight * points, height = max(own, least)
        let width = height * picture.width / picture.height
        guard width < size.width * 2 else { return nil }
        let foot = size.height / 2 - CGFloat(centre.y) * points + own / 2
        return (CGRect(x: size.width / 2 + CGFloat(centre.x) * points - width / 2, y: foot - height, width: width, height: height), opacity)
    }

    /// Which of `frames`, nearest first, are behind nearer ones or the screen's `panels`, so that a bunch's names don't pile
    /// up on each other or show through the figures. Behind another, a tag goes once a third of it is covered, and comes
    /// back (`was`) when less than a sixth is; behind a panel it goes as soon as they touch, and comes back 4 points clear.
    static func covered(_ frames: [CGRect], was: [Bool], panels: [CGRect] = []) -> [Bool] {
        var kept: [CGRect] = []
        return zip(frames, was).map { f, was in
            let share: CGFloat = was ? 1 / 6 : 1 / 3
            let near = f.insetBy(dx: was ? -4 : 1, dy: was ? -4 : 1)
            let hidden = panels.contains { $0.intersects(near) } || kept.contains { k in
                let i = k.intersection(f)
                return !i.isNull && i.width * i.height > share * f.width * f.height
            }
            if !hidden { kept.append(f) }
            return hidden
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        isAccessibilityElement = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// `panels`: where the screen's panels are, in the window.
    func update(_ frame: NameTagFrame, riders: [RiderNode], panels: [CGRect] = []) {
        let focal = frame.focalLength(in: bounds.size)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let now = CACurrentMediaTime(), step = CGFloat(min(now - last, 0.1) / 0.2)
        last = now
        var shown = Set<ObjectIdentifier>()
        let tags = frame.labels.sorted { $0.centre.z > $1.centre.z }.compactMap { label in
            let rider = riders[label.slot]
            return rider.tagImage.flatMap { image in
                Self.place(label.centre, picture: image.size, focal: focal, in: bounds.size).map { (label, ObjectIdentifier(rider), image, $0) }
            }
        }
        let covered = Self.covered(tags.map(\.3.frame), was: tags.map { crowded.contains($0.1) },
                                   panels: panels.map { convert($0, from: nil) })
        crowded = Set(zip(tags, covered).compactMap { $1 ? $0.1 : nil })
        for ((label, id, image, place), covered) in zip(tags, covered) {
            guard let cg = image.cgImage else { continue }
            let to: CGFloat = covered ? 0 : 1, from = clear[id] ?? to
            let share = from < to ? min(from + step, to) : max(from - step, to)
            clear[id] = share
            let layer = layers[id] ?? {
                let l = CALayer()
                l.contentsGravity = .resizeAspect
                // Its picture is drawn for close to: made smaller, it's averaged rather than picked at.
                l.minificationFilter = .trilinear
                self.layer.addSublayer(l)
                layers[id] = l
                return l
            }()
            if images[id] !== image {
                images[id] = image
                layer.contents = cg
                layer.contentsScale = image.scale
            }
            layer.bounds = CGRect(origin: .zero, size: place.frame.size)
            layer.position = CGPoint(x: place.frame.midX, y: place.frame.midY)
            layer.zPosition = 1 / CGFloat(-label.centre.z)
            layer.opacity = label.opacity * Float(place.opacity * share)
            layer.isHidden = false
            shown.insert(id)
        }
        for (id, l) in layers where !shown.contains(id) { l.isHidden = true; clear[id] = nil }
        CATransaction.commit()
    }
}
