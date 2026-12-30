import SwiftUI
import Testing
import UIKit
import simd
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarUI

/// The map table and the home screen at rest (MapTable/MapPace.swift, OpenPages), and the rider's own settings for text
/// and words.
@MainActor
struct HomeRestTests {
    private func pose(_ yaw: Float = 0, dist: Float = 10) -> MapPace.Pose { .init(yaw: yaw, pitch: 48, dist: dist, vert: 1, target: .zero) }

    @Test func theMapSlowsOnceItsStillAndWakesAtATouch() {
        var p = MapPace()
        #expect(MapPace.rate(still: p.still(pose(), busy: false, now: 100)) == 0)
        #expect(MapPace.rate(still: p.still(pose(), busy: false, now: 101)) == 0, "not straight away")
        #expect(MapPace.rate(still: p.still(pose(), busy: false, now: 102.1)) == MapPace.resting)
        #expect(MapPace.rate(still: p.still(pose(3), busy: false, now: 103)) == 0, "it moved")
        #expect(MapPace.rate(still: p.still(pose(3), busy: true, now: 106)) == 0, "a finger's down")
        #expect(MapPace.rate(still: p.still(pose(3), busy: false, now: 109)) == MapPace.resting)
        p.wake(110)
        #expect(MapPace.rate(still: p.still(pose(3), busy: false, now: 110.1)) == 0)
    }

    @Test func theLapsLightNeverStepsAtHalfPaceUnlessTheMapIsLight() {
        #expect(MapPace.rate(still: 60) == 60)
        #expect(MapPace.rate(still: 60, light: true) == 30)
        #expect(MapPace.rate(still: 0, light: true) == 0)
    }

    // MARK: Zooming

    private let screens = [CGSize(width: 1400, height: 800), CGSize(width: 390, height: 844)]

    /// Where the camera shows a point, as SceneKit draws it.
    private func shown(_ p: SIMD3<Float>, _ c: MapCamera, _ size: CGSize) -> CGPoint {
        let d = c.orientation.inverse.act(p - c.position), s = Float(min(size.width, size.height)) / (2 * tan(MapCamera.view * .pi / 360))
        return CGPoint(x: size.width / 2 + CGFloat(d.x / -d.z * s), y: size.height / 2 - CGFloat(d.y / -d.z * s))
    }

    @Test func zoomingHoldsTheGroundUnderThePointer() throws {
        for size in screens {
            var c = MapCamera(target: SIMD3(0.4, 0.2, -0.3), yaw: 25, pitch: 48, dist: 12)
            let p = CGPoint(x: size.width * 0.8, y: size.height * 0.7)
            let anchor = try #require(c.ground(at: p, in: size))
            for _ in 0..<40 {
                c.dist = MapCamera.zoomed(c.dist, to: 1.5, by: 0.18)
                c.keep(anchor, under: p, in: size)
                let q = shown(anchor, c, size)
                #expect(hypot(q.x - p.x, q.y - p.y) < 1)
            }
            #expect(c.dist < 1.6)
        }
    }

    @Test func aPointByTheHorizonIsntHeld() {
        let c = MapCamera(target: .zero, yaw: 0, pitch: 12, dist: 10)
        #expect(c.ground(at: CGPoint(x: 700, y: 2), in: screens[0]) == nil)
        #expect(c.ground(at: CGPoint(x: 700, y: 400), in: screens[0]) != nil)
    }

    /// A zoom goes by ratio: the same pace in as out, at any frame rate, and it gets there.
    @Test func aZoomRunsEvenlyAtAnyFrameRate() {
        func after(_ hz: Int, _ from: Float, _ to: Float) -> Float {
            var d = from
            for _ in 0..<(hz / 5) { d = MapCamera.zoomed(d, to: to, by: 1 - exp(-12 / Float(hz))) }
            return d
        }
        for hz in [30, 60, 120] {
            #expect(abs(log(after(hz, 10, 0.5) / after(60, 10, 0.5))) < 0.01)
            #expect(abs(log(after(hz, 10, 0.5) / 10) + log(after(hz, 0.5, 10) / 0.5)) < 0.01)
        }
        #expect(MapCamera.zoomed(1.0005, to: 1, by: 0.1) == 1)
    }

    // MARK: The route and the light that runs round it

    @Test func theLapsLightRunsOnTheRoutesLine() async throws {
        for id in ["highway", "geant"] {
            let world = WarpGateTests.world(id)
            let data = MapData.build(world, full: false)
            #expect(data.routeAt.count == data.routeLine.count)
            #expect(data.routeAt.first == 0 && data.routeAt.last == 1)
            #expect(zip(data.routeAt, data.routeAt.dropFirst()).allSatisfy { $0 < $1 })
            let first = try #require(data.routeLine.first).p, last = try #require(data.routeLine.last).p
            #expect(simd_distance(first, last) < 0.002, "the lap closes")
        }
    }

    @Test func theRoutesTubeHasNoSlitsAtItsBends() {
        var m = MeshData()
        let line: [SIMD3<Float>] = [SIMD3(0, 0, 0), SIMD3(1, 0, 0), SIMD3(1.7, 0, 0.7), SIMD3(1.7, 0, 1.7), SIMD3(0, 0, 0)]
        m.ribbon(line, width: 0.2, height: 0.1) { _ in SIMD3(repeating: 1) }
        // Five rings of five corners, each shared by the stretches either side: nothing to open between them.
        #expect(m.positions.count == 25)
        #expect(simd_distance(m.positions[0], m.positions[20]) < 1e-5, "the last meets the first")
    }

    /// A slow drift is movement, however little each frame is; an ease that's all but there isn't.
    @Test func aSlowMoveIsStillAMove() {
        var p = MapPace()
        var still = 0.0
        for i in 0..<600 { still = p.still(pose(Float(i) * 0.004), busy: false, now: Double(i) / 60) }
        #expect(still < 0.2)
    }

    @Test func theFloorGoesOnlyWhenTheTableFillsTheView() {
        func fills(_ dist: Float, pitch: Float, x: Float = 0) -> Bool {
            let p = pitch * .pi / 180
            let q = simd_quatf(angle: -p, axis: SIMD3(1, 0, 0))
            return MapScene.tableFills(from: SIMD3(x, 0, 0) + SIMD3(0, sin(p), cos(p)) * dist, facing: q, halfWidth: 0.5, halfHeight: 0.325)
        }
        #expect(!fills(60, pitch: 48), "the overview shows the room round the table")
        #expect(fills(3, pitch: 60), "close in, only the table")
        #expect(!fills(3, pitch: 14), "looking along it, the far side shows")
        #expect(!fills(3, pitch: 60, x: 11.5), "at the edge")
    }

    @Test func aCoveredMapStopsAndComesBack() async throws {
        let pages = OpenPages()   // (the app's own has "What's today's ride?" up)
        let app = AppModel()
        #expect(!pages.cover(app))
        pages.sheet = true
        #expect(pages.cover(app), "a sheet holds the home screen's map still")
        pages.sheet = false
        #expect(!pages.cover(app))
        #expect(!OpenPages.closesPages(for: URL(string: "https://example.com")!, app: app))
    }

    @Test func textGrowsWithTheRidersSizeButNotOnARide() {
        #expect(TextSize.scale(for: .large) == 1 && TextSize.scale(for: .extraSmall) == 1)
        #expect(TextSize.scale(for: .extraExtraExtraLarge) > 1.1)
        #expect(TextSize.scale(for: .accessibilityExtraExtraExtraLarge) == TextSize.most)
        let t = TextSize()
        t.update(.accessibilityExtraExtraExtraLarge)
        #expect(t.scale == TextSize.most)
        t.riding(true)
        #expect(t.scale == 1)
        t.riding(false)
        #expect(t.scale == TextSize.most)
    }

    @Test func theSmallestLabelsGrowButNeverPastABiggerOne() {
        let t = TextSize(), sizes: [CGFloat] = [7, 8, 9, 10, 11, 12, 20]
        #expect(sizes.map(t.label) == sizes, "at the standard size they're as they were")
        t.update(.accessibilityExtraExtraExtraLarge)
        #expect(t.label(8) == TextSize.label && t.label(12) == 12)
        #expect(sizes.map(t.label) == sizes.map(t.label).sorted())
        t.riding(true)
        #expect(t.label(8) == TextSize.rideLabel && t.label(10) == 10)
        #expect(sizes.map(t.label) == sizes.map(t.label).sorted())
    }

    @Test func capitalsFollowTheRidersLanguage() {
        let before = Localizer.shared.language
        defer { Localizer.shared.language = before }
        Localizer.shared.language = AppLanguage.named("tr")!
        #expect("istatistik".inCapitals == "İSTATİSTİK")
        Localizer.shared.language = .english
        #expect("intervals".inCapitals == "INTERVALS")
    }

    /// The little map's shapes made ahead land where the points did.
    @Test func theLittleMapsShapesAreMadeOnce() {
        let ring = [SIMD2(0.1, 0.2), SIMD2(0.5, 0.2), SIMD2(0.5, 0.8)]
        let s = RideMap.Shape(ring)
        #expect(abs(s.box.minX - 0.1) < 1e-6 && abs(s.box.maxY - 0.8) < 1e-6)
        #expect(!s.box.intersects(CGRect(x: 0.6, y: 0, width: 0.3, height: 1)), "left out when the window doesn't reach it")
    }

    /// 2× and no mirrored floor on Moderate and Basic, and whatever the level when the device is hot or saving power.
    @Test func theFullMapIsLighterOnTheLowerLevelsAndUnderStrain() {
        for (level, light) in [(GraphicsQuality.ultra, false), (.spectacular, false), (.balanced, true), (.smooth, true)] {
            #expect(GraphicsProfile.lightMap(level, strained: false) == light)
            #expect(GraphicsProfile.lightMap(level, strained: true))
        }
    }

    /// The card turns by the clock: a second is the same turn at 30 frames as at 60 or 120.
    @Test func theCardTurnsAsFastAtAnyFrameRate() {
        let turns = [30, 60, 120].map { rate in (0..<rate).reduce(Float(0)) { yaw, _ in MapView.turned(yaw, by: 1 / Float(rate)) } }
        for t in turns { #expect(abs(t - turns[0]) < 0.001) }
        #expect(turns[0] > 0)
    }
}
