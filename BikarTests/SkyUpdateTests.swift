import SceneKit
import Testing
import BikarCore
@testable import BikarEngine
@testable import BikarWorld

/// What the ride writes on its shared materials as the day goes by (`WorldMaterials`): SceneKit makes a material's
/// constants again, for every geometry drawn in it, each time a number on it is set.
@MainActor
struct SkyUpdateTests {
    private let noon = Atmosphere.make(.day, .clear, azimuth: 0.6, snowy: false)

    private func light(_ m: SCNMaterial) -> Float { (m.value(forKey: "wSunCol") as? NSValue)?.scnVector4Value.x ?? -1 }
    private func dome(_ w: WorldMaterials) -> Float { (w.sky.value(forKey: "wZenith") as? NSValue)?.scnVector4Value.x ?? -1 }

    @Test func aStepOfTheDayTooSmallToSeeLeavesTheWorldsMaterialsAlone() {
        let w = WorldMaterials(noon, fogBase: 0, grid: false)
        var a = noon
        a.sunColor.x *= 1.001
        a.zenith.x *= 1.001
        w.setSky(a)
        #expect(w.takeSky() != nil, "the lights and the camera still get it")
        #expect(dome(w) == a.zenith.x)
        for _ in 0..<20 { _ = w.takeSky() }
        #expect(light(w.props) == noon.sunColor.x)
    }

    @Test func smallStepsAddUpAndGoOnAFewMaterialsAFrame() {
        let w = WorldMaterials(noon, fogBase: 0, grid: false)
        var a = noon
        let all = [w.terrain, w.road, w.props, w.animated, w.windows, w.boards, w.water, w.paint, w.wires]
        var most = 0
        for _ in 0..<200 {
            a.sunColor.x *= 1.001
            w.setSky(a)
            let before = all.map(light)
            _ = w.takeSky()
            most = max(most, zip(before, all).count { $0 != light($1) })
        }
        #expect(most > 0 && most <= 2, "\(most) of the world's materials changed in one frame")
        for m in all { #expect(abs(light(m) / a.sunColor.x - 1) < 0.02) }
    }

    /// The sky stops (a zone's blend ends, a slider is let go) while the one before is still going on the materials.
    @Test func theLastSkyGetsThereEvenIfItCameWhileAnotherWasGoingOn() {
        let w = WorldMaterials(noon, fogBase: 0, grid: false)
        var a = noon
        a.sunColor.x *= 1.02
        w.setSky(a)
        for _ in 0..<3 { _ = w.takeSky() }
        a.sunColor.x *= 1.02
        w.setSky(a)
        for _ in 0..<40 { _ = w.takeSky() }
        for m in [w.terrain, w.road, w.props, w.animated, w.windows, w.boards, w.water, w.paint, w.wires] {
            #expect(light(m) == a.sunColor.x)
        }
    }

    @Test func aJumpAndANewNumberGoOnEveryMaterialAtOnce() {
        let w = WorldMaterials(noon, fogBase: 0, grid: false)
        let night = Atmosphere.make(.night, .clear, azimuth: 0.6, snowy: false)
        w.setSky(night)
        _ = w.takeSky()
        for m in [w.terrain, w.props, w.animated, w.wires] { #expect(light(m) == night.sunColor.x) }
        w.setFogEnd(777)
        _ = w.takeSky()
        for m in [w.terrain, w.props, w.animated, w.glow] {
            #expect((m.value(forKey: "wHorizon") as? NSValue)?.scnVector4Value.w == 777)
        }
    }

    /// The wind and whom the crowd watches change every frame: in the shared texture, never on the foliage's material.
    @Test func nothingIsSetOnTheFoliageEachFrame() {
        for key in ["wWind", "wField"] { #expect(!WorldShaders.animate.contains("float4 \(key);")) }
        let w = WorldMaterials(noon, fogBase: 0, grid: false)
        w.update(head: SIMD3(1, 2, 3), dir: SIMD3(0, 0, -1), lamps: [], flash: 0)
        for key in ["wWind", "wField"] { #expect(w.animated.value(forKey: key) == nil) }
    }
}
