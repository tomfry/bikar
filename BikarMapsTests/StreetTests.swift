import Foundation
import Testing
import simd
import BikarCore
@testable import Bikar_Maps
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// Street View: its arithmetic (the cameras, finding what a click points at, the map's metres and the world's), its
/// changes to props.json, and a map's working copy built into a world by Bikar's own builder, its placed model found
/// where the map puts it.
struct StreetGeometryTests {
    @Test func headingsAndDirectionsAgree() {
        // North is −z, east +x.
        #expect(simd_distance(StreetGeometry.direction(heading: 0, pitch: 0), SIMD3(0, 0, -1)) < 1e-5)
        #expect(simd_distance(StreetGeometry.direction(heading: .pi / 2, pitch: 0), SIMD3(1, 0, 0)) < 1e-5)
        for h in stride(from: -3.0 as Float, through: 3, by: 0.5) {
            let d = StreetGeometry.direction(heading: h, pitch: 0)
            let back = StreetGeometry.heading(of: SIMD2(d.x, d.z))
            #expect(abs(sin(back - h)) < 1e-4 && cos(back - h) > 0)
        }
        #expect(StreetGeometry.direction(heading: 0, pitch: .pi / 2).y > 0.999)
    }

    /// props.json's yaw (degrees clockwise from north) and the world's turn are the same as the engine's: a copy at 90°
    /// faces east, as `MapProps.copies` and `simd_float4x4.place` lay it.
    @Test func propsYawMatchesTheEngine() {
        let yaw = StreetGeometry.worldYaw(fromProps: 90)
        let t = simd_float4x4.place(.zero, yaw: yaw)
        let front = t * SIMD4<Float>(0, 0, -1, 0)
        #expect(simd_distance(SIMD3(front.x, front.y, front.z), SIMD3(1, 0, 0)) < 1e-5)
        #expect(abs(StreetGeometry.propsYaw(fromWorld: yaw) - 90) < 1e-4)
        #expect(abs(StreetGeometry.propsYaw(fromWorld: StreetGeometry.worldYaw(fromProps: 300)) - 300) < 1e-3)
        // MapProps.copies' own conversion.
        let props = try! MapProps.read(Data(#"{"props":[{"model":"x","at":[0,0],"yaw":90}]}"#.utf8))
        let c = props.copies(world: { SIMD2(Float($0.x), Float($0.y)) }, routes: [:], onRoad: { _ in false }, segment: { _ in nil })
        #expect(abs(c[0].yaw - yaw) < 1e-5)
    }

    @Test func raysMeetBoxes() {
        let lo = SIMD3<Float>(-1, 0, -1), hi = SIMD3<Float>(1, 2, 1)
        #expect(StreetGeometry.rayBox(origin: SIMD3(0, 10, 0), direction: SIMD3(0, -1, 0), lo: lo, hi: hi).map { abs($0 - 8) < 1e-4 } == true)
        #expect(StreetGeometry.rayBox(origin: SIMD3(5, 10, 0), direction: SIMD3(0, -1, 0), lo: lo, hi: hi) == nil)
        #expect(StreetGeometry.rayBox(origin: SIMD3(-10, 1, 0), direction: SIMD3(1, 0, 0), lo: lo, hi: hi).map { abs($0 - 9) < 1e-4 } == true)
        // From inside, at once.
        #expect(StreetGeometry.rayBox(origin: SIMD3(0, 1, 0), direction: SIMD3(1, 0, 0), lo: lo, hi: hi) == 0)
    }

    /// A click on a sign inside a gateway's frame picks the sign (the smaller), then the gateway; never what's behind.
    @Test func pickingPrefersTheSmallerThingInFront() {
        let id = matrix_identity_float4x4
        let gate = StreetPicker.Box(placement: 0, transform: id, inverse: id, lo: SIMD3(-5, 0, -1), hi: SIMD3(5, 6, 1))
        let sign = StreetPicker.Box(placement: 1, transform: id, inverse: id, lo: SIMD3(-2, 4, -0.2), hi: SIMD3(2, 5, 0.2))
        let behind = StreetPicker.Box(placement: 2, transform: id, inverse: id, lo: SIMD3(-1, 4, 20), hi: SIMD3(1, 5, 21))
        let picker = StreetPicker(boxes: [gate, sign, behind])
        let hits = picker.candidates(origin: SIMD3(0, 4.5, -30), direction: SIMD3(0, 0, 1))
        #expect(hits.map(\.placement) == [1, 0])
        #expect(picker.pick(origin: SIMD3(0, 1, -30), direction: SIMD3(0, 0, 1))?.placement == 0)
    }

    @Test func raysMeetTheGround() {
        // A slope rising to the east: 0.1 m a metre.
        let ground: (Float, Float) -> Float = { x, _ in x * 0.1 }
        let d = simd_normalize(SIMD3<Float>(1, -1, 0))
        let hit = StreetGeometry.rayGround(origin: SIMD3(0, 20, 0), direction: d, ground: ground)
        #expect(hit != nil)
        if let hit { #expect(abs(hit.y - hit.x * 0.1) < 0.05) }
        // Looking up, never.
        #expect(StreetGeometry.rayGround(origin: SIMD3(0, 20, 0), direction: SIMD3(0, 1, 0), ground: ground) == nil)
    }

    @Test func flyingMovesAndKeepsOffTheGround() {
        var f = StreetGeometry.Fly(eye: SIMD3(0, 10, 0), heading: .pi / 2, pitch: 0)
        f.step(.forward, dt: 1, ground: { _, _ in 0 })
        #expect(abs(f.eye.x - StreetGeometry.Fly.speed) < 1e-3)
        f.step([.forward, .fast], dt: 1, ground: { _, _ in 0 })
        #expect(abs(f.eye.x - StreetGeometry.Fly.speed - StreetGeometry.Fly.fastSpeed) < 1e-2)
        f.step(.down, dt: 5, ground: { _, _ in 4 })
        #expect(f.eye.y >= 5.5 - 1e-4)
        let at = StreetGeometry.Fly.looking(at: SIMD3(100, 0, 100), heading: 0)
        let aim = simd_normalize(SIMD3<Float>(100, 0, 100) - at.eye)
        #expect(simd_dot(aim, at.forward) > 0.999)
    }

    @Test func orbitingLooksAtItsTarget() {
        var o = StreetGeometry.Orbit(target: SIMD3(50, 3, -20), distance: 100, heading: 1, pitch: 0.6)
        #expect(abs(simd_distance(o.eye, o.target) - 100) < 1e-3)
        #expect(o.eye.y > o.target.y)
        o.zoom(100)
        #expect(o.distance == StreetGeometry.Orbit.distances.upperBound)
    }

    @Test func nearestPointOnARoad() {
        // A circle of radius 100 round the origin, 628 m round.
        let L = 2 * Double.pi * 100
        let pos: (Double) -> SIMD2<Float> = { s in SIMD2(Float(100 * cos(s / 100)), Float(100 * sin(s / 100))) }
        let s = StreetGeometry.nearest(SIMD2(0, 150), length: L, position: pos)
        #expect(abs(s - L / 4) < 0.5)
        #expect(abs(StreetGeometry.wrap(-10, L) - (L - 10)) < 1e-9)
    }

    @Test func mapMetresAndTheWorldRoundTrip() {
        let f = StreetMapFrame(dataLo: SIMD2(-1000, -1000), dataSize: 2000, scale: 2000, centre: SIMD2(1000, 1000))
        for m in [SIMD2<Double>(0, 0), SIMD2(523.25, -311), SIMD2(-999, 999)] {
            let back = f.metres(f.world(m))
            #expect(simd_distance(back, m) < 0.01)
        }
        #expect(abs(f.worldPerMetre - 1) < 1e-12)
    }
}

struct StreetEditsTests {
    let props = try! JSONValue.parse(Data(#"""
    {"props":[{"model":"gate","at":[0,-260],"yaw":0,"clear":15},
              {"model":"brazier","along":{"route":"loop","from":0,"to":1,"every":40,"side":"both","offset":7}}],
     "other":true}
    """#.utf8))

    @Test func summariesSayWhatAPlacementIs() {
        let a = StreetEdits.summary(props, index: 0)
        #expect(a?.thing == "gate" && a?.kind == .at && a?.at == SIMD2(0, -260) && a?.clear == 15)
        let b = StreetEdits.summary(props, index: 1)
        #expect(b?.kind == .along && b?.at == nil && b?.scale == 1)
        #expect(StreetEdits.summary(props, index: 2) == nil)
    }

    @Test func movingKeepsEverythingElse() throws {
        let v = try #require(StreetEdits.moved(props, index: 0, to: SIMD2(12.3456, -7.891)))
        #expect(StreetEdits.summary(v, index: 0)?.at == SIMD2(12.35, -7.89))
        #expect(StreetEdits.summary(v, index: 0)?.clear == 15)
        guard case .object(let o) = v else { Issue.record("not an object"); return }
        #expect(o["other"] == .bool(true))
        // Only `at` placements move.
        #expect(StreetEdits.moved(props, index: 1, to: .zero) == nil)
    }

    @Test func turningWrapsAndTidies() throws {
        let v = try #require(StreetEdits.turned(props, index: 0, to: -90))
        #expect(StreetEdits.summary(v, index: 0)?.yaw == 270)
        let w = try #require(StreetEdits.turned(v, index: 0, to: 720))
        guard case .object(let o) = w, case .array(let a)? = o["props"], case .object(let p) = a[0] else { Issue.record("shape"); return }
        #expect(p["yaw"] == nil)
        #expect(StreetEdits.normalised(359.96) == 0)
    }

    @Test func addingRemovingAndDuplicating() throws {
        let (added, i) = StreetEdits.added(props, model: "base:pickup", at: SIMD2(5, 6), degrees: 45)
        #expect(i == 2)
        #expect(StreetEdits.summary(added, index: 2)?.thing == "base:pickup")
        #expect(StreetEdits.summary(added, index: 2)?.yaw == 45)
        let gone = try #require(StreetEdits.removed(added, index: 0))
        #expect(StreetEdits.placements(gone).count == 2)
        #expect(StreetEdits.summary(gone, index: 0)?.thing == "brazier")
        let (dup, j) = try #require(StreetEdits.duplicated(props, index: 0, offset: SIMD2(4, 0)))
        #expect(j == 2 && StreetEdits.summary(dup, index: 2)?.at == SIMD2(4, -260))
        // A map with no props.json gets one.
        let (fresh, k) = StreetEdits.added(nil, model: "gate", at: .zero)
        #expect(k == 0 && StreetEdits.placements(fresh).count == 1)
    }

    @Test func settingSizesLeavesDefaultsOut() throws {
        let v = try #require(StreetEdits.setting(props, index: 0, "scale", to: 2))
        #expect(StreetEdits.summary(v, index: 0)?.scale == 2)
        let w = try #require(StreetEdits.setting(v, index: 0, "scale", to: 1))
        guard case .object(let o) = w, case .array(let a)? = o["props"], case .object(let p) = a[0] else { Issue.record("shape"); return }
        #expect(p["scale"] == nil)
        // The edited placements still read as props (the fixture's own "other" key aside, which the strict reader refuses).
        var clean = o
        clean["other"] = nil
        let read = try MapProps.read(JSONValue.object(clean).prettyData)
        #expect(read.props.count == 2 && read.props[0].scale == 1)
        let turned = try #require(StreetEdits.turned(.object(clean), index: 0, to: 90))
        #expect(try MapProps.read(turned.prettyData).props[0].yaw == 90)
    }
}

@MainActor
struct StreetSessionTests {
    private func theme(_ json: String) -> MapTheme? {
        MapTheme.read(Data(json.utf8), textures: [], routes: nil).0
    }

    /// Changes to the sky, sun, light, fog, time or music are drawn without building the world again; anything else
    /// builds it.
    @Test func onlyTheSkyIsQuick() throws {
        let a = try #require(theme(##"{"time":"night","sky":{"zenith":"#101010"},"fog":{"far":900},"water":{"color":"#ff5a00"}}"##))
        let b = try #require(theme(##"{"time":"day","sky":{"zenith":"#a0c0ff"},"fog":{"far":2000},"sun":{"strength":1.2},"water":{"color":"#ff5a00"}}"##))
        let c = try #require(theme(##"{"time":"night","sky":{"zenith":"#101010"},"fog":{"far":900},"water":{"color":"#2050ff"}}"##))
        #expect(StreetSession.onlySky(a, b))
        #expect(!StreetSession.onlySky(a, c))
        #expect(StreetSession.notShown("preview.png") && StreetSession.notShown("skins/ash.json"))
        #expect(!StreetSession.notShown("props.json"))
    }
}

/// A map's working copy, found by the engine through `MapPlacements.shownFolders`, built into a world by Bikar's own
/// builder: its placed model is where the map puts it, and Street View's picker finds it there.
struct StreetWorldTests {
    @Test func aWorkingCopyBuildsAndItsModelIsFound() throws {
        var files = try MapTemplate.make(id: "street-test").files
        files["props.json"] = Data(#"{"props":[{"model":"base:pickup","at":[560,0],"yaw":90}]}"#.utf8)
        let report = MapValidation.check(wad: MapWad(files: files))
        let file = try #require(report.file)
        let key = "5717ee7e5700"
        let keyData = Data([0x57, 0x17, 0xee, 0x7e, 0x57, 0x00])
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("street-test-\(UUID().uuidString)", isDirectory: true)
        try MapWad(files: files).writeFolder(folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        let designs = file.rideDesigns(.added(contentHash: keyData), theme: report.theme)
        #expect(designs.first?.id == "loop@" + key)
        MapPlacements.shownFolders.withLock { $0[key] = folder }
        MapLibrary.addDownloaded(designs)
        defer {
            MapPlacements.shownFolders.withLock { $0[key] = nil }
            MapLibrary.removeCustom(ids: designs.map(\.id))
        }
        #expect(MapPlacements.installedFolder(designs[0].id) == folder)

        let world = WorldModel(course: MapLap.of(designs[0]).course, choice: StreetSession.scenery(time: .day, weather: .clear))
        let frame = StreetMapFrame(dataLo: designs[0].dataLo, dataSize: designs[0].dataSize, scale: world.route.scale, centre: world.route.centre)
        let plan = MapPlacements.plan(world)
        #expect(plan.copies.count == 1)
        let at = try #require(plan.copies.first?.at)
        // The engine's copy stands where Street View puts the map's metres.
        #expect(simd_distance(at, frame.world(SIMD2(560, 0))) < 0.05)
        #expect(simd_distance(frame.metres(at), SIMD2(560, 0)) < 0.05)

        let picker = StreetPicker.make(world)
        #expect(picker.boxes.count == 1)
        let y = world.ground(at.x, at.y).h
        let hit = picker.pick(origin: SIMD3(at.x, y + 50, at.y), direction: SIMD3(0, -1, 0))
        #expect(hit?.placement == 0)
        #expect(picker.pick(origin: SIMD3(at.x + 30, y + 50, at.y), direction: SIMD3(0, -1, 0)) == nil)
    }
}
