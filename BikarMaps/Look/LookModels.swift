import Foundation
import SceneKit
import SwiftUI
import UIKit
import simd
import BikarCore
import BikarEngine

/// Models as Look shows them: read from a map's working files (or Bikar's own folder) through the same reader and
/// conversion the ride uses (`OBJModel`, `ModelLibrary.convert`), and turned into SceneKit nodes lit simply, faceted as
/// the world draws them, glowing faces glowing, textured faces in their textures.
enum LookModels {
    /// Bikar's own models' folder in the app, and its materials.
    static let baseFolder: URL? = Bundle.main.resourceURL.map { BaseFolder.models(in: $0) }
    static let baseMaterials: ModelMaterials = {
        guard let url = Bundle.main.resourceURL.map({ BaseFolder.book("materials.json", in: $0) }), let d = try? Data(contentsOf: url) else { return ModelMaterials() }
        return (try? ModelMaterials.read(d)) ?? ModelMaterials()
    }()
    /// Bikar's own folder in the app (`BaseFolder`: its models, materials.json and textures), to copy a model from.
    static let baseRoot: URL? = Bundle.main.resourceURL.map { BaseFolder.url(in: $0) }
    /// Bikar's own models' files by name (`pine.far.obj`), listed once.
    static let baseFiles: ModelFolder? = baseFolder.map { ModelFolder($0) }

    /// A model from its OBJ bytes, as the ride converts it. `far`: read under a lighter version's limits.
    static func model(_ data: Data, name: String, materials: ModelMaterials, far: Bool = false) throws -> ModelLibrary.Model {
        let obj = try OBJModel.read(data, limits: far ? .far : .model)
        return ModelLibrary.convert(obj, name: name, materials: materials)
    }

    /// The map's materials.json, read (empty if it isn't there or doesn't read).
    static func materials(_ files: [String: Data]) -> ModelMaterials {
        files["materials.json"].flatMap { try? ModelMaterials.read($0) } ?? ModelMaterials()
    }

    /// A model's file name for a level (`gate.far.obj`).
    static func file(_ name: String, _ level: MapWad.ModelLevel) -> String { name + level.rawValue + ".obj" }

    /// The fog a scene's materials fade into (as the world's fog: none for `near` metres, then 1 − e^(−density × d)).
    struct Fog: Equatable {
        var colour: SIMD3<Float>
        var near: Float
        var density: Float
        var most: Float = 0.98
    }

    /// The model as a node in its own frame (parts at their pivots), each piece in a material Look makes for its look.
    /// `texture` gives a material's texture by file name (nil: drawn in its colours). Main thread.
    @MainActor static func node(_ m: ModelLibrary.Model, texture: (String) -> CGImage?, pixelArt: Bool = false, fog: Fog? = nil,
                                night: Bool = false) -> SCNNode {
        let root = SCNNode()
        root.name = m.name
        var lit = MeshData(), glow = MeshData(), animated = MeshData()
        var textured: [String: (mesh: MeshData, glow: Bool)] = [:]
        for part in m.parts {
            let at: simd_float4x4 = .place(part.pivot)
            for piece in part.pieces {
                let tint = piece.tint == nil ? SIMD3<Float>.one : piece.colour
                switch piece.look {
                case .lamplight, .halo:
                    continue
                case .light:
                    if night { glow.append(piece.mesh, at, tint: tint) }
                case .plain, .drape:
                    if let tex = piece.texture {
                        var e = textured[tex] ?? (MeshData(), piece.glow > 0)
                        e.mesh.append(piece.mesh, at, tint: tint * (piece.glow > 0 ? piece.glow : 1))
                        textured[tex] = e
                    } else if piece.glow > 0 {
                        glow.append(piece.mesh, at, tint: tint * piece.glow)
                    } else {
                        lit.append(piece.mesh, at, tint: tint)
                    }
                case .sway, .leaves, .flutter:
                    animated.append(piece.mesh, at, tint: tint)
                case .windows, .water, .falls, .board, .screen:
                    // Drawn in their colours (the world gives them its own textures and motion).
                    lit.append(piece.mesh, at, tint: tint)
                }
            }
        }
        // Leaves and swaying faces carry the shaders' flags in their texture coordinates: drawn plain here.
        lit.append(animated)
        if let n = lit.node(material(.lit, fog: fog)) { n.castsShadow = true; root.addChildNode(n) }
        if let n = glow.node(material(.glow, fog: fog)) { n.castsShadow = false; root.addChildNode(n) }
        for (tex, e) in textured.sorted(by: { $0.key < $1.key }) {
            let mat = material(e.glow ? .glow : .lit, fog: fog)
            if let image = texture(tex) {
                mat.diffuse.contents = image
                mat.diffuse.wrapS = .repeat
                mat.diffuse.wrapT = .repeat
                mat.diffuse.magnificationFilter = pixelArt ? .nearest : .linear
                mat.diffuse.mipFilter = .linear
            }
            if let n = e.mesh.node(mat) { n.castsShadow = !e.glow; root.addChildNode(n) }
        }
        return root
    }

    enum Kind { case lit, glow }

    /// A material for Look's views: lambert and faceted (lit), or its own light (glowing), with the world's fog.
    @MainActor static func material(_ kind: Kind, fog: Fog?) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = kind == .lit ? .lambert : .constant
        m.diffuse.contents = UIColor.white
        m.isDoubleSided = true
        var mods: [SCNShaderModifierEntryPoint: String] = [:]
        if kind == .lit { mods[.surface] = facets }
        if let fog {
            mods[.fragment] = fogShader
            setFog(m, fog)
        }
        m.shaderModifiers = mods
        return m
    }

    @MainActor static func setFog(_ m: SCNMaterial, _ fog: Fog) {
        m.setValue(NSValue(scnVector3: SCNVector3(fog.colour.x, fog.colour.y, fog.colour.z)), forKey: "fogColour")
        m.setValue(NSNumber(value: fog.near), forKey: "fogNear")
        m.setValue(NSNumber(value: fog.density), forKey: "fogDensity")
        m.setValue(NSNumber(value: fog.most), forKey: "fogMost")
    }

    /// Flat facets from the screen-space slope of each triangle, as the world shaders draw everything.
    static let facets = """
    #pragma body
    float3 facet = normalize(cross(dfdx(_surface.position), dfdy(_surface.position)));
    _surface.normal = facet.z < 0.0 ? -facet : facet;
    """

    /// The world's fog, by distance from the eye.
    static let fogShader = """
    #pragma arguments
    float3 fogColour;
    float fogNear;
    float fogDensity;
    float fogMost;
    #pragma body
    float fogD = max(length(_surface.position) - fogNear, 0.0);
    float fogF = min(1.0 - exp(-fogD * fogDensity), fogMost);
    _output.color.rgb = mix(_output.color.rgb, fogColour * _output.color.a, fogF);
    """
}

// MARK: - The turntable

/// One model, turning slowly on a floor, with a person for scale: what Models and Bikar's Models show. Drag to turn it,
/// scroll or pinch to zoom.
struct LookTurntable: UIViewRepresentable {
    /// What to show, already converted (nil: nothing yet).
    let model: ModelLibrary.Model?
    /// Changes when the model does (its file's bytes, its level): the view reframes for a new one.
    let key: String
    var textures: [String: CGImage] = [:]
    var pixelArt = false
    var night = false
    var spin = true
    var person = true

    final class Coordinator {
        var key = ""
        var look = ""
        let turntable = SCNNode(), holder = SCNNode(), figure = SCNNode(), sun = SCNNode(), sky = SCNNode(), camera = SCNNode(), floor = SCNNode()
    }
    func makeCoordinator() -> Coordinator { Coordinator() }

    /// Frames the model whatever the view's shape: by width in a tall view, by height in a wide one.
    final class FramingView: SCNView {
        override func layoutSubviews() {
            super.layoutSubviews()
            guard let cam = pointOfView?.camera, bounds.width > 0 else { return }
            cam.projectionDirection = bounds.height > bounds.width ? .horizontal : .vertical
        }
    }

    func makeUIView(context: Context) -> SCNView {
        let c = context.coordinator
        let v = FramingView(frame: .zero)
        let scene = SCNScene()
        v.scene = scene
        v.allowsCameraControl = true
        v.antialiasingMode = .multisampling4X
        v.isPlaying = true
        v.rendersContinuously = false
        v.defaultCameraController.interactionMode = .orbitTurntable

        c.camera.camera = SCNCamera()
        c.camera.camera?.fieldOfView = 32
        c.camera.camera?.zNear = 0.05
        c.camera.camera?.zFar = 3000
        scene.rootNode.addChildNode(c.camera)
        v.pointOfView = c.camera

        c.sun.light = SCNLight()
        c.sun.light?.type = .directional
        c.sun.light?.castsShadow = true
        c.sun.light?.shadowRadius = 3
        c.sun.light?.shadowColor = UIColor(white: 0, alpha: 0.4)
        c.sun.light?.automaticallyAdjustsShadowProjection = true
        c.sun.eulerAngles = SCNVector3(-0.9, 0.7, 0)
        scene.rootNode.addChildNode(c.sun)
        c.sky.light = SCNLight()
        c.sky.light?.type = .ambient
        scene.rootNode.addChildNode(c.sky)

        let floor = SCNFloor()
        floor.reflectivity = 0
        floor.firstMaterial?.lightingModel = .lambert
        c.floor.geometry = floor
        scene.rootNode.addChildNode(c.floor)

        // Someone 1.75 m tall, for scale.
        let grey = SCNMaterial()
        grey.lightingModel = .lambert
        grey.diffuse.contents = UIColor(white: 0.55, alpha: 1)
        let body = SCNNode(geometry: SCNCapsule(capRadius: 0.17, height: 1.5))
        body.position = SCNVector3(0, 0.75, 0)
        let head = SCNNode(geometry: SCNSphere(radius: 0.115))
        head.position = SCNVector3(0, 1.635, 0)
        for n in [body, head] { n.geometry?.materials = [grey]; c.figure.addChildNode(n) }
        scene.rootNode.addChildNode(c.figure)

        c.turntable.addChildNode(c.holder)
        scene.rootNode.addChildNode(c.turntable)
        c.turntable.runAction(.repeatForever(.rotateBy(x: 0, y: 2 * .pi, z: 0, duration: 18)), forKey: "spin")
        update(v, c)
        return v
    }

    func updateUIView(_ v: SCNView, context: Context) { update(v, context.coordinator) }

    private func update(_ v: SCNView, _ c: Coordinator) {
        v.scene?.background.contents = night ? UIColor(red: 0.03, green: 0.04, blue: 0.08, alpha: 1) : UIColor(red: 0.62, green: 0.74, blue: 0.88, alpha: 1)
        c.sun.light?.intensity = night ? 90 : 1000
        c.sun.light?.color = night ? UIColor(red: 0.6, green: 0.7, blue: 1, alpha: 1) : UIColor(red: 1, green: 0.97, blue: 0.92, alpha: 1)
        c.sky.light?.intensity = night ? 70 : 420
        c.sky.light?.color = night ? UIColor(red: 0.5, green: 0.6, blue: 1, alpha: 1) : UIColor(red: 0.8, green: 0.88, blue: 1, alpha: 1)
        c.floor.geometry?.firstMaterial?.diffuse.contents = UIColor(white: night ? 0.12 : 0.36, alpha: 1)
        c.figure.isHidden = !person
        c.turntable.isPaused = !spin
        let look = "\(key)|\(night)|\(pixelArt)"
        guard look != c.look else { return }
        let reframe = key != c.key
        c.look = look
        c.key = key
        c.holder.childNodes.forEach { $0.removeFromParentNode() }
        guard let model else { return }
        let node = LookModels.node(model, texture: { textures[$0] }, pixelArt: pixelArt, night: night)
        c.holder.addChildNode(node)
        let b = model.bounds
        c.figure.position = SCNVector3(b.lo.x - 0.7, 0, b.lo.z + 0.3)
        guard reframe else { return }
        let centre = (b.lo + b.hi) / 2, reach = max(simd_length(b.hi - b.lo), 0.5)
        let distance = max(reach * 1.45, (b.hi.y - b.lo.y) * 1.3 / (2 * tan(16 * .pi / 180)))
        let eye = centre + simd_normalize(SIMD3<Float>(0.62, 0.32, -0.75)) * distance
        v.pointOfView = c.camera
        c.camera.simdPosition = eye
        c.camera.simdLook(at: centre)
        v.defaultCameraController.target = SCNVector3(centre)
    }
}
