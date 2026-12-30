import SwiftUI
import SceneKit
import UIKit
import simd
import BikarCore
import BikarEngine

/// The look a quick preview draws: the sky, light and fog worked out as the ride does (`LookAtmosphere`), and the
/// ground, road and water with their colours and textures.
struct SwatchLook: Equatable {
    var zenith: SIMD3<Float> = .zero
    var horizon: SIMD3<Float> = .zero
    var below: SIMD3<Float> = .zero
    var fogColour: SIMD3<Float> = .zero
    var fogNear: Float = 0
    var fogDensity: Float = 0.0003
    var fogMost: Float = 0.95
    var sunDir: SIMD3<Float> = SIMD3(0, 1, 0)
    var sunColour: SIMD3<Float> = .one
    var disc: SIMD3<Float> = .one
    var discRadius: Float = 0.05
    var glow: SIMD3<Float> = .zero
    var ambient: SIMD3<Float> = .one
    var stars: Float = 0
    var night: Float = 0
    var ground: UInt32 = 0x6E8A4A
    var groundTexture: Data?
    var groundTile: Double = 16
    var road: UInt32 = 0x3A3C40
    var roadTextured = false
    var roadTexture: Data?
    var roadTile: Double = 8
    var edge: UInt32?
    var lines: UInt32 = 0x3A8CFF
    var water: SIMD3<Float> = .zero
    var waterGlow: Float = 0
    var skyTexture: Data?
    var skyHeight: Double = 20
    var pixelArt = false
    var indoors = false
    var kit = Kit()
    var jersey: Data?
    var jerseyTint: Data?
    var trees: [LookSwatch.Tree] = []

    /// The look at the top level of `theme` (or inside its zone `zone`), over the time of day's own.
    @MainActor static func make(project: MapProject, theme: MapTheme?, zone: Int?, mars: Bool) -> SwatchLook {
        let a = zone.map { LookAtmosphere.inside(theme, zone: $0, mars: mars) } ?? LookAtmosphere.outside(theme, mars: mars)
        var s = SwatchLook()
        s.zenith = a.zenith
        s.horizon = a.horizon
        s.below = a.ground
        s.fogColour = a.fogColor ?? a.horizon
        s.fogNear = a.fogNear
        s.fogDensity = a.fogDensity
        s.fogMost = a.fogMax
        s.sunDir = a.sunDir
        s.sunColour = a.sunColor
        s.disc = a.disc
        s.discRadius = a.discRadius
        s.glow = a.glow
        s.ambient = a.ambSky
        s.stars = a.stars
        s.night = a.night
        s.water = a.water
        s.waterGlow = a.waterGlow
        let z = zone.flatMap { theme?.zones.indices.contains($0) == true ? theme!.zones[$0] : nil }
        s.indoors = z?.indoors != nil
        // The ground and road: the zone's, over the theme's.
        func pick<T>(_ zone: T?, _ top: T?) -> T? { zone ?? top }
        let g = theme?.ground, r = theme?.road, zg = z?.look.ground, zr = z?.look.road
        let groundTex = pick(zg?.texture, g?.texture)
        s.groundTexture = groundTex.flatMap { project.data("textures/" + $0) }
        s.ground = pick(zg?.color, g?.color) ?? (groundTex != nil ? 0xFFFFFF : (mars ? 0xB0623A : 0x6E8A4A))
        s.groundTile = pick(zg?.tile, g?.tile) ?? 16
        let roadTex = pick(zr?.texture, r?.texture)
        s.roadTexture = roadTex.flatMap { project.data("textures/" + $0) }
        s.roadTextured = roadTex != nil
        s.road = pick(zr?.color, r?.color) ?? (roadTex != nil ? 0xFFFFFF : 0x3A3C40)
        s.roadTile = pick(zr?.tile, r?.tile) ?? 8
        s.edge = pick(zr?.edge, r?.edge)
        s.lines = pick(zr?.lines, r?.lines) ?? 0x3A8CFF
        if let zw = z?.look.water {
            if let c = zw.color { s.water = Atmosphere.lin(c) }
            if let g = zw.glow { s.waterGlow = Float(g) }
        }
        let skyTex = z?.indoors != nil ? nil : pick(z?.look.sky.texture, theme?.sky.texture)
        s.skyTexture = skyTex.flatMap { project.data("textures/" + $0) }
        s.skyHeight = pick(z?.look.sky.height, theme?.sky.height) ?? 20
        s.pixelArt = theme?.pixelArt ?? false
        s.trees = LookSwatch.trees(project: project, theme: theme, mars: mars)
        if let you = theme?.youWear, let skin = project.report?.skins[you] {
            s.kit = skin.kit
            s.jersey = skin.jerseyTexture.flatMap { project.data("textures/" + $0) }
            s.jerseyTint = skin.jerseyTint.flatMap { project.data("textures/" + $0) }
        }
        return s
    }
}

/// A quick look at a theme: a road running off to the horizon under its sky, through its fog, over its ground, past
/// a lake of its water and a few trees, with a rider on it. Drawn at once from the theme itself (the map's own world is
/// Street View's, in the 3D preview).
struct LookSwatch: UIViewRepresentable {
    let look: SwatchLook

    final class Coordinator {
        var look: SwatchLook?
        let rig = SCNNode(), camera = SCNNode(), sun = SCNNode(), amb = SCNNode(), dome = SCNNode()
        let ground = SCNNode(), road = SCNNode(), lake = SCNNode(), trees = SCNNode(), riderSpot = SCNNode()
        var edges: [SCNNode] = [], lines: [SCNNode] = []
        var rider: RiderNode?
        var riderKey = ""
    }
    func makeCoordinator() -> Coordinator { Coordinator() }

    static let roadLength: Float = 4000

    func makeUIView(context: Context) -> SCNView {
        let c = context.coordinator
        let v = FramingView(frame: .zero)
        let scene = SCNScene()
        v.scene = scene
        v.antialiasingMode = .multisampling4X
        v.isPlaying = true
        v.backgroundColor = .black
        let cam = SCNCamera()
        cam.fieldOfView = 52
        cam.zNear = 0.1
        cam.zFar = 9000
        c.camera.camera = cam
        c.camera.simdPosition = SIMD3(-0.7, 1.8, 6.2)
        c.camera.simdLook(at: SIMD3(0.3, 1.1, -40))
        c.rig.addChildNode(c.camera)
        scene.rootNode.addChildNode(c.rig)
        v.pointOfView = c.camera

        c.sun.light = SCNLight()
        c.sun.light?.type = .directional
        c.sun.light?.castsShadow = true
        c.sun.light?.shadowRadius = 2
        c.sun.light?.shadowColor = UIColor(white: 0, alpha: 0.45)
        c.sun.light?.orthographicScale = 30
        c.sun.light?.shadowMapSize = CGSize(width: 2048, height: 2048)
        scene.rootNode.addChildNode(c.sun)
        c.amb.light = SCNLight()
        c.amb.light?.type = .ambient
        scene.rootNode.addChildNode(c.amb)

        // The sky: a dome round the camera, drawn first and never fogged.
        c.dome.geometry = Self.dome()
        c.dome.renderingOrder = -100
        c.dome.castsShadow = false
        c.camera.addChildNode(c.dome)

        let plane = SCNPlane(width: 9000, height: 9000)
        c.ground.geometry = plane
        c.ground.eulerAngles.x = -.pi / 2
        c.ground.castsShadow = false
        c.rig.addChildNode(c.ground)

        let road = SCNPlane(width: 10, height: CGFloat(Self.roadLength))
        c.road.geometry = road
        c.road.eulerAngles.x = -.pi / 2
        c.road.simdPosition = SIMD3(0, 0.03, -Self.roadLength / 2 + 20)
        c.road.castsShadow = false
        c.rig.addChildNode(c.road)
        for x: Float in [-4.55, 4.55] {
            let e = SCNNode(geometry: SCNPlane(width: 0.14, height: CGFloat(Self.roadLength)))
            e.eulerAngles.x = -.pi / 2
            e.simdPosition = SIMD3(x, 0.04, -Self.roadLength / 2 + 20)
            c.rig.addChildNode(e)
            c.edges.append(e)
        }
        for x: Float in [-5.08, 5.08] {
            let e = SCNNode(geometry: SCNPlane(width: 0.12, height: CGFloat(Self.roadLength)))
            e.eulerAngles.x = -.pi / 2
            e.simdPosition = SIMD3(x, 0.05, -Self.roadLength / 2 + 20)
            c.rig.addChildNode(e)
            c.lines.append(e)
        }
        let lake = SCNCylinder(radius: 38, height: 0.02)
        lake.radialSegmentCount = 48
        c.lake.geometry = lake
        c.lake.simdPosition = SIMD3(-62, 0.06, -150)
        c.lake.castsShadow = false
        c.rig.addChildNode(c.lake)
        c.rig.addChildNode(c.trees)
        c.riderSpot.simdPosition = SIMD3(0.8, 0.03, 0)
        c.rig.addChildNode(c.riderSpot)
        apply(c)
        return v
    }

    func updateUIView(_ v: SCNView, context: Context) { apply(context.coordinator) }

    /// Keeps the road in view whatever the preview's shape: the field of view across in a tall one, up and down in a
    /// wide one.
    final class FramingView: SCNView {
        override func layoutSubviews() {
            super.layoutSubviews()
            guard let cam = pointOfView?.camera, bounds.width > 0 else { return }
            let tall = bounds.height > bounds.width
            cam.projectionDirection = tall ? .horizontal : .vertical
            cam.fieldOfView = tall ? 64 : 50
        }
    }

    private func apply(_ c: Coordinator) {
        guard c.look != look else { return }
        let old = c.look
        c.look = look
        let s = look
        let fog = LookModels.Fog(colour: s.fogColour, near: s.fogNear, density: s.fogDensity, most: s.fogMost)
        // The road heads towards the sun when it's low, so the sky's best part is in view.
        let from = atan2(s.sunDir.x, -s.sunDir.z), up = asin(min(max(s.sunDir.y, -1), 1))
        c.rig.simdOrientation = up < 0.6 ? simd_quatf(angle: -(from - 0.42), axis: SIMD3(0, 1, 0)) : simd_quatf(angle: 0, axis: SIMD3(0, 1, 0))
        // Light.
        let sunMax = max(s.sunColour.max(), 1e-4)
        c.sun.light?.color = Self.colour(s.sunColour / sunMax)
        c.sun.light?.intensity = CGFloat(sunMax * (s.indoors ? 0 : 1000) * max(0.15, min(1, up * 3 + 0.25)))
        c.sun.simdLook(at: -s.sunDir, up: SIMD3(0, 1, 0), localFront: SIMD3(0, 0, -1))
        let ambMax = max(s.ambient.max(), 1e-4)
        c.amb.light?.color = Self.colour(s.ambient / ambMax)
        c.amb.light?.intensity = CGFloat(ambMax * 900)
        // Sky.
        if old == nil || old!.zenith != s.zenith || old!.horizon != s.horizon || old!.below != s.below || old!.fogColour != s.fogColour
            || old!.sunDir != s.sunDir || old!.disc != s.disc || old!.discRadius != s.discRadius || old!.stars != s.stars
            || old!.skyTexture != s.skyTexture || old!.skyHeight != s.skyHeight || old!.glow != s.glow || old!.indoors != s.indoors {
            let m = SCNMaterial()
            m.lightingModel = .constant
            m.isDoubleSided = true
            m.writesToDepthBuffer = false
            m.readsFromDepthBuffer = false
            m.diffuse.contents = Self.skyImage(s)
            c.dome.geometry?.materials = [m]
        }
        // The ground.
        let gm = LookModels.material(.lit, fog: fog)
        gm.shaderModifiers?[.surface] = nil
        gm.diffuse.contents = s.groundTexture.flatMap(LookPictures.image) ?? UIColor.white
        gm.multiply.contents = Self.srgb(s.ground)
        Self.tile(gm.diffuse, 9000 / Float(max(s.groundTile, 0.25)), 9000 / Float(max(s.groundTile, 0.25)), pixel: s.pixelArt)
        c.ground.geometry?.materials = [gm]
        let rm = LookModels.material(.lit, fog: fog)
        rm.shaderModifiers?[.surface] = nil
        if let tex = s.roadTexture.flatMap(LookPictures.image) {
            rm.diffuse.contents = tex
            Self.tile(rm.diffuse, 10 / Float(max(s.roadTile, 0.25)), Self.roadLength / Float(max(s.roadTile, 0.25)), pixel: s.pixelArt)
        } else {
            rm.diffuse.contents = UIColor.white
        }
        rm.multiply.contents = Self.srgb(s.road)
        c.road.geometry?.materials = [rm]
        for e in c.edges {
            let m = LookModels.material(.lit, fog: fog)
            m.diffuse.contents = s.edge.map(Self.srgb) ?? UIColor.clear
            e.isHidden = s.edge == nil
            e.geometry?.materials = [m]
        }
        for e in c.lines {
            let m = LookModels.material(.glow, fog: fog)
            m.diffuse.contents = Self.srgb(s.lines)
            e.geometry?.materials = [m]
        }
        // The lake.
        let wm = LookModels.material(s.waterGlow > 0 ? .glow : .lit, fog: fog)
        wm.shaderModifiers?[.surface] = nil
        wm.diffuse.contents = Self.colour(s.waterGlow > 0 ? s.water * min(1 + s.waterGlow * 0.3, 2) : s.water * 1.6 + SIMD3(repeating: 0.02))
        c.lake.geometry?.materials = [wm]
        // The trees (again only if the fog changed).
        if old?.fogColour != s.fogColour || old?.fogDensity != s.fogDensity || old?.fogNear != s.fogNear || old?.trees != s.trees || c.trees.childNodes.isEmpty {
            c.trees.childNodes.forEach { $0.removeFromParentNode() }
            Self.plantTrees(c.trees, kinds: s.trees, fog: fog)
        }
        // The rider, in the kit you'd wear here.
        let key = "\(s.kit.hashValue)|\(s.jersey?.hashValue ?? 0)|\(s.jerseyTint?.hashValue ?? 0)|\(s.pixelArt)"
        if key != c.riderKey {
            c.riderKey = key
            c.rider?.root.removeFromParentNode()
            var look = s.kit.look
            look.pixelArt = s.pixelArt
            look.jerseyImage = s.jersey.flatMap(LookPictures.image).map { UIImage(cgImage: $0) }
            look.jerseyTint = s.jerseyTint.flatMap(LookPictures.image).map { UIImage(cgImage: $0) }
            let rider = RiderNode(look: look, label: nil, scale: 1)
            rider.update(position: .zero, forward: SIMD3(0, 0, -1), speed: 0, cadence: 0, dt: 0)
            c.riderSpot.addChildNode(rider.root)
            c.rider = rider
        }
        c.rider?.setSun(s.sunDir, night: s.night)
    }

    // MARK: Pieces

    static func colour(_ lin: SIMD3<Float>) -> UIColor {
        let s = LookColour.srgb(lin)
        return srgb(s)
    }

    static func srgb(_ c: UInt32) -> UIColor {
        UIColor(red: CGFloat(c >> 16 & 0xFF) / 255, green: CGFloat(c >> 8 & 0xFF) / 255, blue: CGFloat(c & 0xFF) / 255, alpha: 1)
    }

    static func tile(_ p: SCNMaterialProperty, _ u: Float, _ v: Float, pixel: Bool) {
        p.wrapS = .repeat
        p.wrapT = .repeat
        p.contentsTransform = SCNMatrix4MakeScale(u, v, 1)
        p.magnificationFilter = pixel ? .nearest : .linear
        p.minificationFilter = .linear
        p.mipFilter = .linear
        p.maxAnisotropy = 8
    }

    /// What grows beside the test road, for scale: Bikar's (or the map's `plants` in their place), as OBJ bytes and the
    /// materials they're read with, by kind.
    struct Tree: Equatable {
        var name: String
        var data: Data
        /// The map's materials.json, for a model of the map's own (nil: Bikar's).
        var materials: Data?
    }

    /// The trees (or on Mars, rocks) beside the test road, with the map's own models where its `plants` say so.
    @MainActor static func trees(project: MapProject, theme: MapTheme?, mars: Bool) -> [Tree] {
        let kinds = mars ? ["mars-rock", "mars-boulder"] : ["pine", "cypress", "fir"]
        return kinds.compactMap { k in
            switch theme?.plants[k] {
            case .some(.none): return nil
            case .some(.some(let own)): return project.data("models/\(own).obj").map { Tree(name: own, data: $0, materials: project.data("materials.json") ?? Data("{}".utf8)) }
            case .none:
                return LookModels.baseFiles?.files[k + ".obj"].flatMap { try? Data(contentsOf: $0) }.map { Tree(name: k, data: $0, materials: nil) }
            }
        }
    }

    @MainActor static func plantTrees(_ parent: SCNNode, kinds trees: [Tree], fog: LookModels.Fog) {
        var rng = SeededRNG(seed: 7)
        var models: [ModelLibrary.Model] = []
        for t in trees {
            let mats = t.materials.map { (try? ModelMaterials.read($0)) ?? ModelMaterials() } ?? LookModels.baseMaterials
            if let m = try? LookModels.model(t.data, name: t.name, materials: mats) { models.append(m) }
        }
        guard !models.isEmpty else { return }
        for i in 0..<22 {
            let side: Float = i % 2 == 0 ? -1 : 1
            let z = -Float(i) * 18 - Float.random(in: 0...10, using: &rng)
            let x = side * Float.random(in: 11...40, using: &rng)
            let m = models[i % models.count]
            let n = LookModels.node(m, texture: { _ in nil }, fog: fog)
            n.simdPosition = SIMD3(x, 0, z)
            n.simdScale = SIMD3(repeating: Float.random(in: 0.8...1.3, using: &rng))
            n.simdEulerAngles.y = Float.random(in: 0...6.28, using: &rng)
            parent.addChildNode(n)
        }
    }

    /// A dome round the camera: rings from 40° below the horizon to the top, its texture coordinates the sky picture's
    /// (u round from north, clockwise; v down from the top).
    static func dome() -> SCNGeometry {
        var m = MeshData()
        let segs = 96, rings = 48, r: Float = 3000
        for j in 0...rings {
            let el = (-40 + 130 * Float(j) / Float(rings)) * .pi / 180
            for i in 0...segs {
                let az = Float(i) / Float(segs) * 2 * .pi
                let d = Atmosphere.direction(azimuth: az, elevation: min(el, .pi / 2 - 0.0001))
                m.positions.append(d * r)
                m.colors.append(SIMD4(1, 1, 1, 1))
                m.uvs.append(SIMD2(Float(i) / Float(segs), 1 - (min(el, .pi / 2) + .pi / 2) / .pi))
            }
        }
        for j in 0..<rings {
            for i in 0..<segs {
                let a = UInt32(j * (segs + 1) + i), b = a + 1, c = a + UInt32(segs + 1), d = c + 1
                m.indices += [a, c, b, b, c, d]
            }
        }
        return m.makeGeometry()!.geometry
    }

    /// The sky as a picture round the dome (equirectangular: u round from north, v from straight up to straight down):
    /// its colours from the top to the horizon, the fog at the horizon, the ground's colour below, the sun's disc and
    /// glow, the stars, and the sky picture over the horizon.
    static func skyImage(_ s: SwatchLook) -> UIImage {
        let w = 1024, h = 512
        var px = [UInt8](repeating: 255, count: w * h * 4)
        func enc(_ x: Float) -> UInt8 {
            let v = min(max(x, 0), 1)
            let e = v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1 / 2.4) - 0.055
            return UInt8(min(max(e * 255, 0), 255))
        }
        var rng = SeededRNG(seed: 3)
        var starAt = Set<Int>()
        if s.stars > 0 { for _ in 0..<500 { starAt.insert(Int.random(in: 0..<(w * h / 2), using: &rng)) } }
        let sun = simd_normalize(s.sunDir)
        for y in 0..<h {
            let el = (0.5 - (Float(y) + 0.5) / Float(h)) * .pi
            for x in 0..<w {
                let az = (Float(x) + 0.5) / Float(w) * 2 * .pi
                var c: SIMD3<Float>
                if el >= 0 {
                    let t = pow(el / (.pi / 2), 0.55)
                    c = s.horizon + (s.zenith - s.horizon) * t
                    // The fog's own colour just above the horizon.
                    let f = max(0, 1 - el / 0.12)
                    c = c + (s.fogColour - c) * f * f * 0.85
                    if !s.indoors {
                        let d = Atmosphere.direction(azimuth: az, elevation: el)
                        let cosA = simd_dot(d, sun)
                        let ang = acos(min(max(cosA, -1), 1))
                        c += s.glow * pow(max(cosA, 0), 8) * 0.8
                        if ang < s.discRadius { c = s.disc / max(s.disc.max(), 1) }
                        if s.stars > 0, starAt.contains(y * w + x) { c += SIMD3(repeating: 0.6 * s.stars * (1 - t * 0.2)) }
                    }
                } else {
                    let f = min(1, -el / 0.3)
                    c = s.fogColour + (s.below - s.fogColour) * f
                }
                let o = (y * w + x) * 4
                px[o] = enc(c.x); px[o + 1] = enc(c.y); px[o + 2] = enc(c.z)
            }
        }
        guard let base = LookPictures.makeImage(px, width: w, height: h) else { return UIImage() }
        // The sky picture over the horizon: its bottom row on the horizon, its top `height` degrees up.
        guard let data = s.skyTexture, let pic = LookPictures.image(data) else { return UIImage(cgImage: base) }
        let r = UIGraphicsImageRenderer(size: CGSize(width: w, height: h), format: { let f = UIGraphicsImageRendererFormat(); f.scale = 1; return f }())
        let img = r.image { ctx in
            UIImage(cgImage: base).draw(in: CGRect(x: 0, y: 0, width: w, height: h))
            ctx.cgContext.interpolationQuality = s.pixelArt ? .none : .high
            let top = CGFloat(h) / 2 - CGFloat(s.skyHeight / 180) * CGFloat(h)
            UIImage(cgImage: pic).draw(in: CGRect(x: 0, y: top, width: CGFloat(w), height: CGFloat(h) / 2 - top + 2))
        }
        return img
    }
}

// MARK: - The preview beside a form

/// The preview beside Theme and Zones: the map itself in 3D (Street View's world, at the zone or the start), or the
/// quick look, drawn at once from the theme.
struct LookPreview: View {
    let project: MapProject
    let route: String?
    let lap: Double?
    let theme: MapTheme?
    let zone: Int?
    let mars: Bool
    @State private var state3D = LookPreviewChoice.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Preview").font(.headline)
                Spacer()
                Picker("Preview", selection: $state3D.threeD) {
                    Text("Quick look").tag(false)
                    Text("The map in 3D").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                .help("The quick look draws the theme at once on a test road; the map in 3D is Street View's world, rebuilt a moment after each change")
            }
            Group {
                if state3D.threeD {
                    MapPreview3D(project: project, route: route ?? zoneRoute, lap: lap)
                } else {
                    LookSwatch(look: SwatchLook.make(project: project, theme: theme, zone: zone, mars: mars))
                }
            }
            .aspectRatio(4 / 3, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.separator))
            Text(caption).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(12)
    }

    private var zoneRoute: String? { zone.flatMap { theme?.zones.indices.contains($0) == true ? theme!.zones[$0].route : nil } }

    private var caption: String {
        if state3D.threeD {
            return zone == nil ? "The map from the start line. Changes show a moment after you make them." : "The map from the middle of the zone."
        }
        return zone == nil
            ? "The theme on a test road, with the country's trees (or the map's own plants) and a rider in the kit you wear here. A time the rider chooses is shown as day."
            : "Inside the zone, on a test road."
    }
}

/// Which preview Look shows, kept for the session.
@MainActor @Observable
final class LookPreviewChoice {
    static let shared = LookPreviewChoice()
    var threeD = UserDefaults.standard.string(forKey: "maps-look-preview") != "quick"
}
