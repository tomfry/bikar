import AppKit
import BikarCore
import SceneKit
import SwiftUI
import BikarModelKit

extension Notification.Name {
    /// Posted by the toolbar's zoom buttons; the object is the factor to multiply the camera's distance by.
    static let zoomModel = Notification.Name("zoomModel")
    /// Posted by the arrow buttons; the object is an NSValue point: which way the model should move on screen.
    static let panModel = Notification.Name("panModel")
    /// Posted by the reset button: back to the framing the model opened with.
    static let resetModel = Notification.Name("resetModel")
}

/// The view's own orbit camera. Turn: drag (round the model, and up or down to look from higher or lower). Zoom:
/// scroll (mouse wheel or two fingers), pinch, the toolbar's buttons, + and -. Move: the arrow keys or the toolbar's
/// arrows, or scroll with shift held. Reset: the toolbar's button or 0.
///
/// The camera is always level (it never rolls, as SceneKit's own camera control can with a trackpad twist) and never
/// goes below the ground: it can look up at a model from low down, but not from under the floor.
final class ZoomingSceneView: SCNView {
    private var observers: [NSObjectProtocol] = []
    /// The camera this view opened with, and where it stood and looked when the model was framed.
    var camera: SCNNode?
    var home: (eye: SIMD3<Float>, target: SIMD3<Float>)?
    /// The orbit: the point looked at; which way round it the camera stands (radians about the upright, 0 on +z);
    /// how far above level it looks down from (radians); and how far off it stands (metres).
    private var target = SIMD3<Float>(0, 0.9, 0)
    private var yaw: Float = 0
    private var pitch: Float = 0.2
    private var distance: Float = 5
    /// The lowest the camera may come, metres above the ground (y 0), and the steepest it may look down.
    static let lowest: Float = 0.15
    static let steepest: Float = 89 * .pi / 180

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard observers.isEmpty else { return }
        let centre = NotificationCenter.default
        observers = [
            centre.addObserver(forName: .zoomModel, object: nil, queue: .main) { [weak self] note in
                let factor = note.object as? Double ?? 1
                MainActor.assumeIsolated { self?.zoom(by: factor) }
            },
            centre.addObserver(forName: .panModel, object: nil, queue: .main) { [weak self] note in
                let by = (note.object as? NSValue)?.pointValue ?? .zero
                MainActor.assumeIsolated { self?.pan(x: Double(by.x), y: Double(by.y)) }
            },
            centre.addObserver(forName: .resetModel, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.reset() }
            },
        ]
    }

    /// Back to the framing the model opened with.
    func reset() {
        guard let camera, let home else { return }
        pointOfView = camera
        look(from: home.eye, at: home.target)
    }

    /// Stands the camera at `eye` looking at `target`, as an orbit about `target` (kept at or above the ground).
    func look(from eye: SIMD3<Float>, at target: SIMD3<Float>) {
        self.target = SIMD3(target.x, max(target.y, 0), target.z)
        let offset = eye - self.target
        distance = max(simd_length(offset), 0.3)
        yaw = atan2(offset.x, offset.z)
        pitch = asin(max(-1, min(1, offset.y / distance)))
        apply()
    }

    /// Puts the camera where the orbit says: level, looking at the target, and no lower than `lowest`.
    private func apply() {
        guard let eye = pointOfView else { return }
        // The lowest angle it may look from at this distance, so that it stays above the ground.
        let floor = asin(max(-1, min(1, (Self.lowest - target.y) / distance)))
        pitch = min(max(pitch, floor), Self.steepest)
        let level = cos(pitch)
        eye.simdWorldPosition = target + SIMD3(level * sin(yaw), sin(pitch), level * cos(yaw)) * distance
        eye.simdLook(at: target, up: SIMD3(0, 1, 0), localFront: SIMD3(0, 0, -1))
    }

    /// Slides the model across the screen: x to the right, y up, in tenths of the camera's distance. Sideways
    /// along the ground and straight up or down, so the view stays level; the target never goes underground.
    func pan(x: Double, y: Double) {
        guard let eye = pointOfView else { return }
        let r = eye.simdWorldRight
        let right = simd_length(SIMD2(r.x, r.z)) > 0.001 ? simd_normalize(SIMD3(r.x, 0, r.z)) : SIMD3<Float>(1, 0, 0)
        // The model goes right when the camera goes left.
        target += (right * Float(-x) + SIMD3(0, Float(-y), 0)) * distance * 0.1
        target.y = max(target.y, 0)
        apply()
    }

    /// Moves the camera towards (factor < 1) or away from the point it turns about.
    func zoom(by factor: Double) {
        distance = min(max(distance * Float(factor), 0.3), 600)
        apply()
    }

    /// Dragging turns the camera round the model (left and right) and up and down over it.
    override func mouseDragged(with event: NSEvent) {
        yaw -= Float(event.deltaX) * 0.008
        pitch += Float(event.deltaY) * 0.008
        apply()
    }

    /// A trackpad twist would roll the view: ignored, so the horizon stays level.
    override func rotate(with event: NSEvent) {}

    override func scrollWheel(with event: NSEvent) {
        if event.modifierFlags.contains(.shift) {
            let k = event.hasPreciseScrollingDeltas ? 0.02 : 0.3
            // With shift held a mouse wheel reports its turn as sideways scrolling.
            pan(x: Double(event.scrollingDeltaX) * k, y: Double(-event.scrollingDeltaY) * k)
            return
        }
        let step = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY * 0.004 : event.scrollingDeltaY * 0.05
        zoom(by: exp(-Double(step)))
    }

    override func magnify(with event: NSEvent) {
        zoom(by: 1 / (1 + Double(event.magnification)))
    }

    override var acceptsFirstResponder: Bool { true }

    override func keyDown(with event: NSEvent) {
        switch event.charactersIgnoringModifiers {
        case "+", "=": zoom(by: 0.8)
        case "-", "_": zoom(by: 1.25)
        case "0": reset()
        default:
            switch event.specialKey {
            case .leftArrow: pan(x: -1, y: 0)
            case .rightArrow: pan(x: 1, y: 0)
            case .upArrow: pan(x: 0, y: 1)
            case .downArrow: pan(x: 0, y: -1)
            default: super.keyDown(with: event)
            }
        }
    }
}

/// The 3D view: drag to turn, scroll or pinch to zoom, arrows to move, 0 to reset.
struct ModelView: NSViewRepresentable {
    let library: Library

    @MainActor final class Coordinator {
        var version = -1
        var name: String?
        var look = ""
        let pedaller = Pedaller()
        let holder = SCNNode(), turntable = SCNNode(), ground = SCNNode(), figure = SCNNode()
        let sun = SCNNode(), sky = SCNNode(), camera = SCNNode()
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> ZoomingSceneView {
        let c = context.coordinator
        let view = ZoomingSceneView()
        let scene = SCNScene()
        view.scene = scene
        // The view turns its own camera (`ZoomingSceneView`): always level, never underground.
        view.allowsCameraControl = false
        // The rider pedals from the render loop, so the view keeps drawing.
        view.delegate = c.pedaller
        view.isPlaying = true
        view.rendersContinuously = true
        view.antialiasingMode = .multisampling4X

        c.camera.camera = SCNCamera()
        c.camera.camera?.fieldOfView = 32
        c.camera.camera?.zNear = 0.1
        c.camera.camera?.zFar = 2000
        scene.rootNode.addChildNode(c.camera)
        view.pointOfView = c.camera

        c.sun.light = SCNLight()
        c.sun.light?.type = .directional
        c.sun.light?.castsShadow = true
        c.sun.light?.shadowRadius = 4
        c.sun.light?.shadowColor = NSColor(white: 0, alpha: 0.45)
        c.sun.eulerAngles = SCNVector3(-0.9, 0.7, 0)
        scene.rootNode.addChildNode(c.sun)
        c.sky.light = SCNLight()
        c.sky.light?.type = .ambient
        scene.rootNode.addChildNode(c.sky)

        let floor = SCNFloor()
        floor.reflectivity = 0
        floor.firstMaterial?.lightingModel = .lambert
        c.ground.geometry = floor
        scene.rootNode.addChildNode(c.ground)

        // Someone 1.75 m tall standing by the kerb side, for scale.
        let person = SCNMaterial()
        person.lightingModel = .lambert
        person.diffuse.contents = NSColor(white: 0.55, alpha: 1)
        let body = SCNNode(geometry: SCNCapsule(capRadius: 0.17, height: 1.5))
        body.position = SCNVector3(0, 0.75, 0)
        let head = SCNNode(geometry: SCNSphere(radius: 0.115))
        head.position = SCNVector3(0, 1.635, 0)
        for n in [body, head] { n.geometry?.materials = [person]; c.figure.addChildNode(n) }
        scene.rootNode.addChildNode(c.figure)

        c.turntable.addChildNode(c.holder)
        c.turntable.addChildNode(MaterialEditor.shared.node)
        scene.rootNode.addChildNode(c.turntable)
        c.turntable.runAction(.repeatForever(.rotateBy(x: 0, y: 2 * .pi, z: 0, duration: 16)))

        if let i = CommandLine.arguments.firstIndex(of: "-snapshot"), i + 1 < CommandLine.arguments.count {
            let path = CommandLine.arguments[i + 1]
            let pedaller = c.pedaller
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                // A window that isn't in front draws no frames, so step the rider through two seconds here:
                // the snapshot then shows it mid-stroke, or stopped with its foot down.
                for _ in 0..<60 { pedaller.advance(1 / 30) }
                guard let tiff = view.snapshot().tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return }
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
                NSApp.terminate(nil)
            }
        }
        return view
    }

    func updateNSView(_ view: ZoomingSceneView, context: Context) {
        let c = context.coordinator
        let night = library.night
        view.scene?.background.contents = night ? NSColor(red: 0.03, green: 0.04, blue: 0.08, alpha: 1) : NSColor(red: 0.62, green: 0.74, blue: 0.88, alpha: 1)
        c.sun.light?.intensity = night ? 90 : 1000
        c.sun.light?.color = night ? NSColor(red: 0.6, green: 0.7, blue: 1, alpha: 1) : NSColor(red: 1, green: 0.97, blue: 0.92, alpha: 1)
        c.sky.light?.intensity = night ? 60 : 420
        c.sky.light?.color = night ? NSColor(red: 0.5, green: 0.6, blue: 1, alpha: 1) : NSColor(red: 0.8, green: 0.88, blue: 1, alpha: 1)
        c.ground.geometry?.firstMaterial?.diffuse.contents = NSColor(white: night ? 0.12 : 0.34, alpha: 1)
        c.ground.isHidden = !library.ground
        c.figure.isHidden = !library.figure || library.isPerson || library.isRider
        c.pedaller.pedalling = library.pedalling
        c.pedaller.stopped = library.stopped
        library.rider?.spaceHelmet = library.mars
        let look = "\(library.pattern)\(library.robot)\(library.version)"
        if look != c.look {
            c.look = look
            library.rider?.setLook(pattern: library.pattern ? Library.hoops : nil, robot: library.robot)
        }
        c.turntable.isPaused = !library.spin
        MaterialEditor.shared.sync(library, holder: c.holder, view: view)

        guard c.version != library.version else { return }
        c.version = library.version
        c.holder.childNodes.forEach { $0.removeFromParentNode() }
        c.pedaller.rig = library.rider
        if let rider = library.rider {
            c.holder.addChildNode(rider.root)
            guard c.name != library.selected else { return }
            c.name = library.selected
            // From behind and to the right, a little above: about where the ride's camera sits.
            let centre = SIMD3<Float>(0, 0.85, 0)
            view.camera = c.camera
            view.home = (centre + simd_normalize(SIMD3<Float>(0.45, 0.28, 0.85)) * 3.5, centre)
            view.reset()
            return
        }
        guard let meshes = library.meshes else { return }
        if let node = meshes.painted(library.colours).node(Self.painted) {
            node.castsShadow = true
            c.holder.addChildNode(node)
        }
        if let node = meshes.glow.node(Self.lit) {
            node.castsShadow = false
            c.holder.addChildNode(node)
        }
        let all = meshes.props.positions + meshes.glow.positions
        let lo = all.reduce(SIMD3<Float>(repeating: .infinity)) { simd_min($0, $1) }
        let hi = all.reduce(SIMD3<Float>(repeating: -.infinity)) { simd_max($0, $1) }
        c.figure.position = SCNVector3(CGFloat(lo.x) - 0.6, 0, CGFloat(lo.z) + 0.3)
        // A new model is framed from its front, road side; a reloaded one keeps the view you had.
        guard c.name != library.selected else { return }
        c.name = library.selected
        let centre = (lo + hi) / 2, reach = simd_length(hi - lo)
        // Far enough back for its length, and for its height to fit the view (the camera sees 32° top to bottom).
        let distance = max(reach * 1.45, (hi.y - lo.y) * 1.3 / (2 * tan(16 * .pi / 180)))
        let eye = centre + simd_normalize(SIMD3<Float>(0.62, 0.22, -0.75)) * distance
        view.camera = c.camera
        view.home = (eye, centre)
        view.reset()
    }

    /// Flat facets from the screen-space slope of each triangle, as the world shaders draw everything.
    private static let facets = """
    #pragma body
    float3 facet = normalize(cross(dfdx(_surface.position), dfdy(_surface.position)));
    _surface.normal = facet.z < 0.0 ? -facet : facet;
    """

    @MainActor private static let painted: SCNMaterial = {
        let m = SCNMaterial()
        m.lightingModel = .lambert
        m.diffuse.contents = NSColor.white
        m.isDoubleSided = true
        m.shaderModifiers = [.surface: facets]
        return m
    }()

    @MainActor private static let lit: SCNMaterial = {
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = NSColor.white
        m.isDoubleSided = true
        return m
    }()
}
