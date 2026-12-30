import Metal
import SceneKit
import simd
import Testing
import UIKit
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// Faces turned from the sun (theme.json's `shading.shade`): given back some of the sky's light where the sun's shadows
/// are laid, and nothing else is touched.
@MainActor
struct ShadeTests {
    /// A wall `away` metres off, filling the view, facing you, the sun `behind` it or behind you (or level ground, from as
    /// far above).
    private static func scene(lift: Double, away: Float, behind: Bool, reach: Float, time: TimeOfDay, floor: Bool, covered: Bool = false) throws -> (SCNScene, SCNNode, WorldMaterials) {
        var a = Atmosphere.make(time, .clear, azimuth: 0, snowy: false)
        a.sunDir = simd_normalize(SIMD3(0.1, max(a.sunDir.y, 0.4), behind ? -1 : 1))
        a.clouds = 0
        a.fogDensity = 0
        let mats = WorldMaterials(a, fogBase: 0, grid: false, cloudShadows: false, sunReach: reach, shade: .init(lift: lift, bounce: 0.3))
        mats.props.set("wMisc", SIMD4(0, 0, 0, 0))
        let r = away * 2
        var m = MeshData()
        for (x, y) in [(-r, -r), (r, -r), (r, r), (-r, r)] { m.vertex(floor ? SIMD3(x, 0, -y) : SIMD3(x, y, 0), SIMD3(0.3, 0.3, 0.3)) }
        m.tri(0, 1, 2)
        m.tri(0, 2, 3)
        if covered { m.cover(from: 0) }
        let scene = SCNScene()
        scene.rootNode.addChildNode(try #require(m.makeGeometry()).node(mats.props))
        let camera = SCNNode()
        camera.camera = SCNCamera()
        camera.camera?.zNear = 0.1
        camera.camera?.zFar = 2000
        camera.simdPosition = floor ? SIMD3(0, away, 0) : SIMD3(0, 0, away)
        camera.simdLook(at: .zero, up: floor ? SIMD3(0, 0, -1) : SIMD3(0, 1, 0), localFront: SIMD3(0, 0, -1))
        scene.rootNode.addChildNode(camera)
        return (scene, camera, mats)
    }

    /// How bright the wall's middle is drawn.
    private static func wall(lift: Double, away: Float, behind: Bool, reach: Float = 90, time: TimeOfDay = .day, floor: Bool = false, covered: Bool = false) throws -> Int {
        let (scene, camera, mats) = try scene(lift: lift, away: away, behind: behind, reach: reach, time: time, floor: floor, covered: covered)
        let renderer = SCNRenderer(device: try #require(MTLCreateSystemDefaultDevice()), options: nil)
        renderer.scene = scene
        renderer.pointOfView = camera
        let side = 32, bytes = try OwnNormalTests.bytes(renderer.snapshot(atTime: 0, with: CGSize(width: side, height: side), antialiasingMode: .none))
        withExtendedLifetime(mats) {}
        return Int(bytes[side * (side / 2) + side / 2])
    }

    /// A city's walls take less of the sky's blue at noon and are as bright; its ground, and every other time, are left
    /// alone.
    @Test func aCitysWallsKeepTheirColourInTheShade() {
        func light(_ c: SIMD3<Float>) -> Float { simd_dot(c, SIMD3(0.2126, 0.7152, 0.0722)) }
        for time in [TimeOfDay.day, .night, .sunset] {
            let a = Atmosphere.make(time, .clear, azimuth: 0, snowy: false)
            let city = WorldMaterials(a, fogBase: 0, grid: false, walls: 0.7), country = WorldMaterials(a, fogBase: 0, grid: false)
            let wall = city.skyLight(a, on: city.windows)
            #expect(abs(light(wall) - light(a.ambSky)) < 0.002)
            #expect(city.skyLight(a, on: city.terrain) == a.ambSky && country.skyLight(a, on: country.windows) == a.ambSky)
            if time == .day { #expect(wall.z / wall.x < 0.6 * a.ambSky.z / a.ambSky.x) }
            if time == .night { #expect(wall == a.ambSky) }
        }
    }

    @Test func onlyFacesTurnedFromTheSunNearEnoughToBeShadowed() throws {
        let was = try Self.wall(lift: 0, away: 40, behind: true), now = try Self.wall(lift: 1.6, away: 40, behind: true)
        print("[shade] a wall turned from the sun: \(was), lifted \(now)")
        #expect(now > was + 20)
        #expect(try Self.wall(lift: 0, away: 40, behind: false) == Self.wall(lift: 1.6, away: 40, behind: false), "a wall in the sun")
        #expect(try Self.wall(lift: 0, away: 40, behind: true, floor: true) == Self.wall(lift: 1.6, away: 40, behind: true, floor: true), "level ground")
        #expect(try Self.wall(lift: 0, away: 40, behind: true, reach: 0) == Self.wall(lift: 1.6, away: 40, behind: true, reach: 0), "no shadows are drawn")
        #expect(try Self.wall(lift: 0, away: 40, behind: true, time: .night) == Self.wall(lift: 1.6, away: 40, behind: true, time: .night), "night")
    }

    /// A tunnel's wall, or a gallery's inside, gets only the theme's share of it (`shade.cover`), and none where the sun's
    /// shadows aren't drawn (Smooth); unlifted, it's drawn as it is unmarked, but for rounding.
    @Test func littleUnderCover() throws {
        let was = try Self.wall(lift: 0, away: 20, behind: true, covered: true)
        let share = try #require(MapTheme.bundledBase).shading.shade.cover
        #expect(share > 0 && share <= 0.5)
        let under = try Self.wall(lift: 1.6, away: 20, behind: true, covered: true)
        #expect(try Self.wall(lift: 1.6, away: 20, behind: true, reach: 0, covered: true) == Self.wall(lift: 0, away: 20, behind: true, reach: 0, covered: true))
        #expect(try abs(Self.wall(lift: 0, away: 20, behind: true) - was) <= 1)
        let gone = try Self.wall(lift: 1.6, away: 20, behind: true)
        #expect(gone > was + 20)
        #expect(under > was && under - was < (gone - was) * 3 / 4, "\(was), \(under) under cover, \(gone) in the open")
    }

    /// A house stands in a band of shade that lies on the ground as it slopes, dark at the wall and gone a stride out; a
    /// garden wall has a strip either side; and neither is laid where nobody says how the ground lies.
    @Test func housesAndWallsAreGrounded() throws {
        let house = Footprint.oblong(.village, "house", SIMD3(10, 0, 20), SIMD3(8, 6, 12), yaw: 0.6)
        let wall = Footprint.run(.street, "wall", from: SIMD2(40, 20), to: SIMD2(40, 24), thick: 0.4, y0: 0, y1: 1)
        let ground: (Float, Float) -> Float = { x, z in 10 + x * 0.1 - z * 0.05 }
        #expect(ContactShade.lay([], rails: [], solids: [house, wall]).isEmpty)
        for (solid, reach) in [(house, Float(2)), (wall, 1)] {
            let made = ContactShade.lay([], rails: [], solids: [solid], on: ground)
            let shade = try #require(made.first)
            #expect(made.count == 1 && shade.shade)
            let lo = shade.bounds.lo, hi = shade.bounds.hi
            let far = solid.corners.map { simd_distance($0, solid.centre) }.max()! + reach
            #expect(simd_distance(SIMD2(lo.x, lo.z), solid.centre) < far * 1.5 && simd_distance(SIMD2(hi.x, hi.z), solid.centre) < far * 1.5)
            // On the slope, not flat at the house's foot.
            #expect(lo.y > 8 && hi.y - lo.y > 0.1)
            #expect(shade.box.geometry.elements.reduce(0) { $0 + $1.primitiveCount } <= 40)
        }
    }

    /// The shade at people's feet lies on the ground as it slopes, all of it clear of the ground, though they stand a little way into it.
    @Test func peoplesShadeIsOnTheGround() throws {
        for slope in [SIMD2<Float>(0, 0), SIMD2(0.3, -0.2), SIMD2(-0.5, 0.1)] {
            let ground: (Float, Float) -> Float = { x, z in 5 + x * slope.x + z * slope.y }
            var ch = RouteDressing.Chunk(), rng = SeededRNG(seed: 4)
            _ = RouteDressing.crowdPerson(&ch, SIMD3(3, ground(3, 2) - 0.03, 2), toRoad: SIMD3(1, 0, 0), along: SIMD3(0, 0, 1), rng: &rng, dog: false)
            ch.people[0].slope = slope
            let made = ContactShade.lay(ch.people, rails: [], solids: [], on: ground)
            let shade = try #require(made.first?.box.geometry.sources(for: .vertex).first)
            #expect(shade.vectorCount >= 7)
            shade.data.withUnsafeBytes { raw in
                for i in 0..<shade.vectorCount {
                    let at = shade.dataOffset + i * shade.dataStride
                    func f(_ k: Int) -> Float { raw.loadUnaligned(fromByteOffset: at + k * 4, as: Float.self) }
                    let over = f(1) - ground(f(0), f(2))
                    #expect(over > 0.03 && over < 0.06, "\(slope): \(over) m over the ground")
                }
            }
        }
    }

    /// The tunnels' and the galleries' insides are marked, as the ride builds them, and what stands in the open isn't.
    @Test func tunnelsAndGalleriesAreCovered() throws {
        var tunnels = 0, galleries = 0
        for id in ["tour", "geant"] {
            let w = try #require(Atlas.world(id))
            for road in RouteDressing.roads(w) {
                let hills = RouteDressing.Galleries(w, road, 0, road.line.length)
                for s in stride(from: 0.0, to: road.line.length - 8, by: 40) {
                    let f = road.frame(s)
                    if tunnels == 0, RouteDressing.tube(w, road, s) != nil {
                        var ch = RouteDressing.Chunk()
                        RouteDressing.warpTunnel(&ch, road, s, f, toEnd: 100)
                        tunnels = ch.props.colors.count
                        #expect(tunnels > 0 && ch.props.colors.allSatisfy { $0.w == WorldSurfaces.covered })
                    }
                    if galleries == 0, let hill = hills.side(s) {
                        var ch = RouteDressing.Chunk()
                        RouteDressing.galleryStep(&ch, w, road, s, f, hill: hill, first: false, last: false)
                        galleries = ch.props.colors.count { $0.w == WorldSurfaces.roofed }
                        // Four panels (the wall, the soffit, the beam's inside and underside) and a pilaster.
                        #expect(galleries > 16 && galleries < ch.props.colors.count)
                    }
                }
            }
        }
        #expect(tunnels > 0 && galleries > 0)
    }

    /// The ground in a hill's shade keeps a cast shadow's light or a little more, so its grass is never black, and it's shade
    /// all the same.
    @Test func aHillsShadeIsShadeAndNeverBlack() throws {
        let look = try #require(MapTheme.bundledBase).shading.shade, a = Atmosphere.make(.day, .clear, azimuth: 0, snowy: false)
        let held = WorldMaterials(a, fogBase: 0, grid: false).environment(a).z
        #expect(abs(held - a.shadowBake * Float(look.hill)) < 1e-5)
        func light(_ sun: Float) -> Float { a.sunColor.y * a.lightDir.y * sun + a.ambSky.y }
        let left = light(1 - held) / light(1)
        print("[shade] a hill's shade leaves \(left), a shadow \(1 - look.strength)")
        // (Lighter than a cast shadow, as the theme has it: whole hillsides in the shade look dead at a shadow's
        // depth.)
        #expect(left > 0.25 && left < 0.6)
    }

    /// Far peaks' warm light is Spectacular's and Ultra's: the ground's shader is what it was on Smooth and Balanced.
    @Test func farPeaksCostSmoothAndBalancedNothing() throws {
        #expect(!WorldShaders.terrain.contains("bkPeak") && !WorldShaders.lit.contains("bkPeak"))
        for quality in GraphicsQuality.allCases {
            guard let level = GraphicsProfile(quality).groundPhotos else { continue }
            #expect(WorldShaders.terrainKinds(level).contains("bkPeak") == (quality == .spectacular || quality == .ultra), "\(quality)")
        }
    }

    /// A low sun's shadows are as deep as the theme says for one, and every one leaves riders light to be seen by.
    @Test func aLowSunsShadowsAreTheThemes() throws {
        let look = try #require(MapTheme.bundledBase).shading.shade
        let sunset = Atmosphere.make(.sunset, .clear, azimuth: 0, snowy: false), low = Float(try #require(look.lowStrength))
        let day = RiderLights.shadowAlpha(.make(.day, .clear, azimuth: 0, snowy: false)), evening = RiderLights.shadowAlpha(sunset)
        #expect(abs(day - Float(look.strength)) < 0.03 && abs(evening - low * RiderLights.sunShadow(sunset)) < 0.02, "\(day) \(evening)")
        #expect(evening > 0.25 && evening < 0.6, "\(evening)")
    }

    /// Indoors (theme.json's zones) there's no sun, so no shadows are laid and nothing is lifted.
    @Test func indoorsHasNoSun() throws {
        let (theme, _) = MapTheme.read(Data(##"{"zones":[{"route":"loop","from":0,"to":1,"indoors":{"light":"#aeb8c0","strength":0.8}}]}"##.utf8), textures: [], routes: ["loop"])
        var a = Atmosphere.make(.day, .clear, azimuth: 0, snowy: false)
        #expect(RiderLights.sunShadow(a) > 0)
        try #require(theme?.zones.first).apply(to: &a)
        #expect(RiderLights.sunShadow(a) == 0)
    }

    /// Riding up to a wall, its light comes in little by little and never turns back; past the shadows' end nothing's changed.
    @Test func itComesInSteadilyAsYouRideUp() throws {
        var last = 0, most = 0, steps: [Int] = []
        for d in stride(from: Float(150), through: 30, by: -2) {
            let b = try Self.wall(lift: 1.6, away: d, behind: true)
            if last > 0 { #expect(b >= last - 1, "\(d) m: darker again"); most = max(most, b - last) }
            last = b
            steps.append(b)
        }
        print("[shade] from 150 m to 30 m, each 2 m: \(steps); most at a step \(most)")
        #expect(most <= 6)
        #expect(try Self.wall(lift: 1.6, away: 145, behind: true) == Self.wall(lift: 0, away: 145, behind: true))
    }
}
