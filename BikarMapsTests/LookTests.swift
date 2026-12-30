import Foundation
import Testing
import CoreGraphics
import BikarCore
@testable import Bikar_Maps
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// Look: editing theme.json and the other files by path, the presets, pictures fitted to the rules, models imported
/// from OBJ, and the text rules the cast's words are judged by.
@MainActor
struct LookTests {
    private func project(_ files: [String: Data] = [:]) -> (MapProject, URL) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("bikar-look-test-\(UUID().uuidString)")
        return (MapProject(source: .folder(folder), files: files), folder)
    }

    // MARK: JSON by path

    @Test func settingAValueMakesTheObjectsOnTheWay() {
        var v: JSONValue = .object([:])
        v.set(["sky", "zenith"], .string("#102030"))
        #expect(v[["sky", "zenith"]] == .string("#102030"))
        v.set(["zones", .index(0)], .object(["route": .string("loop")]))
        v.set(["zones", .index(0), "fog", "far"], .number(300))
        #expect(v[["zones", .index(0), "fog", "far"]] == .number(300))
        #expect(v[["zones", .index(0), "route"]] == .string("loop"))
    }

    @Test func removingTheLastFieldRemovesItsObjectButNotAListItem() {
        var v: JSONValue = .object(["fog": .object(["far": .number(900)]), "zones": .array([.object(["fog": .object(["near": .number(5)])])])])
        v.set(["fog", "far"], nil)
        #expect(v[["fog"]] == nil)
        v.set(["zones", .index(0), "fog", "near"], nil)
        // The zone stays (an empty object), the list stays.
        #expect(v[["zones"]]?.arrayValue?.count == 1)
        v.set(["zones", .index(0)], nil)
        #expect(v[["zones"]]?.arrayValue?.isEmpty == true)
        // Removing something that isn't there makes nothing.
        v.set(["sun", "height"], nil)
        #expect(v[["sun"]] == nil)
    }

    @Test func draftsWriteOneUndoableStep() async throws {
        let (p, folder) = project(["map.json": Data("{}".utf8)])
        defer { try? FileManager.default.removeItem(at: folder) }
        let d = JSONDraft(project: p, path: "theme.json")
        // A slider's sweep: many changes, one step.
        for h in stride(from: 10.0, through: 40, by: 5) { d.set(["sun", "height"], .number(h), "Change Sun Height") }
        #expect(d.value[["sun", "height"]] == .number(40))
        #expect(p.data("theme.json") == nil)
        d.commit()
        #expect(p.json("theme.json")?[["sun", "height"]] == .number(40))
        p.undo.undo()
        #expect(p.data("theme.json") == nil)
        #expect(d.value[["sun", "height"]] == nil)
    }

    @Test func aDraftWontWriteOverAFileThatDoesntRead() {
        let (p, folder) = project(["theme.json": Data("{ broken".utf8)])
        defer { try? FileManager.default.removeItem(at: folder) }
        let d = JSONDraft(project: p, path: "theme.json")
        #expect(d.parseError != nil)
        d.set(["time"], .string("night"), "Night")
        d.commit()
        #expect(p.data("theme.json") == Data("{ broken".utf8))
    }

    // MARK: Presets

    @Test func everyPresetReadsCleanly() throws {
        for preset in LookPreset.all {
            let theme = preset.applied(to: nil)
            let (t, issues) = MapTheme.read(theme.canonicalData, textures: [])
            #expect(t != nil, "\(preset.id)")
            #expect(issues.filter(\.isError).isEmpty, "\(preset.id): \(issues)")
        }
    }

    @Test func presetsKeepTheMapsPixelArtTexturesAndZones() throws {
        let theme: JSONValue = .object(["pixelArt": .bool(true), "ground": .object(["texture": .string("dust.png"), "color": .string("#ff0000")]),
                                        "zones": .array([.object(["route": .string("loop"), "from": .number(0), "to": .number(0.5)])])])
        let night = try #require(LookPreset.named("night"))
        let v = LookPresetStrip.applying(night, to: theme)
        #expect(v[["pixelArt"]] == .bool(true))
        #expect(v[["ground", "texture"]] == .string("dust.png"))
        #expect(v[["ground", "color"]] == nil)
        #expect(v[["zones"]]?.arrayValue?.count == 1)
        #expect(v[["time"]] == .string("night"))
    }

    @Test func presetsOnAZoneGiveItsLookAndKeepItsStretch() throws {
        let zone: JSONValue = .object(["route": .string("loop"), "from": .number(0.2), "to": .number(0.4), "blend": .number(6),
                                       "gate": .object(["at": .string("both")]), "road": .object(["texture": .string("tiles.png"), "color": .string("#ff0000")])])
        let hell = try #require(LookPreset.named("hell"))
        let z = LookZonePresets.applying(hell, to: zone)
        #expect(z[["route"]] == .string("loop"))
        #expect(z[["gate", "at"]] == .string("both"))
        #expect(z[["road", "texture"]] == .string("tiles.png"))
        #expect(z[["road", "color"]] == nil)
        #expect(z[["time"]] == nil)
        #expect(z[["water", "glow"]] == .number(1.5))
        // A time of day becomes the zone's own sky and light.
        let night = try #require(LookPreset.named("night"))
        let n = LookZonePresets.applying(night, to: zone)
        #expect(n[["sky", "zenith"]] != nil)
        #expect(n[["sun", "height"]] != nil)
        let theme: JSONValue = .object(["zones": .array([n])])
        let (t, issues) = MapTheme.read(theme.canonicalData, textures: ["tiles.png"], routes: ["loop"])
        #expect(t?.zones.count == 1)
        #expect(issues.filter(\.isError).isEmpty, "\(issues)")
    }

    @Test func theInheritedSunIsTheTimeOfDays() {
        var t = MapTheme()
        t.time = .sunset
        let a = LookAtmosphere.base(t, mars: false)
        #expect(LookAtmosphere.sunHeight(a) < 10)
        var b = MapTheme()
        b.sun.height = 45
        b.sun.from = 90
        let x = LookAtmosphere.outside(b, mars: false)
        #expect(abs(LookAtmosphere.sunHeight(x) - 45) < 0.5)
        #expect(abs(LookAtmosphere.sunFrom(x) - 90) < 0.5)
    }

    @Test func coloursGoToSRGBAndBack() {
        for c: UInt32 in [0x000000, 0xFFFFFF, 0x7A1A08, 0x2C78E0] {
            #expect(LookColour.srgb(Atmosphere.lin(c)) == c)
        }
    }

    // MARK: Pictures

    private func picture(_ w: Int, _ h: Int, colours: Int = 0) -> CGImage {
        var px = [UInt8](repeating: 255, count: w * h * 4)
        for y in 0..<h { for x in 0..<w { let o = (y * w + x) * 4; px[o] = UInt8(x * 255 / max(w - 1, 1)); px[o + 1] = UInt8(y * 255 / max(h - 1, 1)); px[o + 2] = 90 } }
        return LookPictures.makeImage(px, width: w, height: h)!
    }

    @Test func picturesAreFittedToPowersOfTwo() throws {
        #expect(LookPictures.powerOfTwo(near: 1000) == 1024)
        #expect(LookPictures.powerOfTwo(near: 700) == 512)
        #expect(LookPictures.powerOfTwo(near: 3000) == 1024)
        #expect(LookPictures.powerOfTwo(near: 3000, cap: 2048) == 2048)
        #expect(LookPictures.powerOfTwo(near: 5) == 16)
        let fitted = try #require(LookPictures.resize(picture(300, 200), width: 256, height: 256, fit: .crop))
        let png = try #require(LookPictures.png(fitted))
        let size = try #require(PNGHeader.size(png))
        #expect(size.width == 256 && size.height == 256)
        #expect(MapTextureBudget.problem(width: size.width, height: size.height) == nil)
        var budget = MapTextureBudget()
        #expect(throws: Never.self) { try budget.admit(png, name: "x.png") }
    }

    @Test func pixelArtHasFewColoursAndHardPixels() throws {
        let art = try #require(LookPictures.pixelArt(picture(200, 200), pixels: 16, colours: 6, side: 64))
        #expect(art.width == 64)
        let px = LookPictures.rgba(art)
        var colours = Set<UInt32>()
        for i in stride(from: 0, to: px.count, by: 4) { colours.insert(UInt32(px[i]) << 16 | UInt32(px[i + 1]) << 8 | UInt32(px[i + 2])) }
        #expect(colours.count <= 6)
        // Each of the 16 pixels across is a block of 4 × 4 the same colour.
        #expect(px[0..<4] == px[12..<16])
    }

    @Test func namesAreMadeLegal() {
        #expect(LookPictures.name(from: "Lava Rock 2") == "lava-rock-2")
        #expect(LookPictures.name(from: "Crème brûlée!!") == "creme-brulee")
        #expect(LookPictures.name(from: "___") == "texture")
        #expect(MapWad.isName(LookPictures.name(from: String(repeating: "a", count: 90))))
        #expect(LookPictures.unique("gate", taken: ["gate", "gate-2"]) == "gate-3")
    }

    @Test func usesAreFoundEverywhere() {
        let files: [String: Data] = [
            "theme.json": Data(#"{"ground":{"texture":"lava.png"},"zones":[{"route":"a","from":0,"to":0.5,"road":{"texture":"lava.png"}}]}"#.utf8),
            "materials.json": Data(#"{"materials":{"rock":{"texture":"lava.png"}}}"#.utf8),
            "models/crag.obj": Data("v 0 0 0\nv 1 0 0\nv 0 1 0\nusemtl rock\nf 1 2 3\n".utf8),
            "skins/ash.json": Data(##"{"name":"Ash","color":"#000000","jerseyTexture":"lava.png"}"##.utf8),
        ]
        let uses = LookPictures.uses(of: "lava.png", in: files, texture: true)
        #expect(uses.contains { $0.file == "theme.json" && $0.at == "ground.texture" })
        #expect(uses.contains { $0.file == "theme.json" && $0.at == "zones[0].road.texture" })
        #expect(uses.contains { $0.file == "materials.json" })
        #expect(uses.contains { $0.file == "skins/ash.json" && $0.at == "jerseyTexture" })
        #expect(uses.contains { $0.file == "models/crag.obj" })
    }

    /// A rename's changes, as JSON.
    private func json(_ out: [String: Data?], _ path: String) -> JSONValue? { (out[path] ?? nil).flatMap { try? JSONValue.parse($0) } }

    @Test func renamingChangesEveryReference() {
        let files: [String: Data] = ["props.json": Data(#"{"props":[{"model":"gate","at":[0,0]}]}"#.utf8)]
        let out = LookRename.model("gate", to: "arch", in: files)
        #expect(json(out, "props.json")?[["props", .index(0), "model"]] == .string("arch"))
    }

    @Test func renamingAModelLeavesTheSameWordElsewhereAlone() {
        let files: [String: Data] = [
            "models/box.obj": triangle, "models/box.far.obj": triangle, "models/box--loop.obj": triangle, "models/boxer.obj": triangle,
            "map.json": Data(#"{"routes":[{"id":"box","name":"box"}],"world":{"regions":[{"biome":"box"}]}}"#.utf8),
            "materials.json": Data(##"{"materials":{"box":{"color":"#ffffff"},"box/wood":{"texture":"box.png","project":"box"}}}"##.utf8),
            "props.json": Data(#"{"props":[{"model":"box","along":{"route":"box"}},{"scene":"box","at":[0,0]}]}"#.utf8),
            "scenes/yard.json": Data(#"{"pieces":[{"model":"box","at":[0,0]}]}"#.utf8),
            "skins/ash.json": Data(#"{"name":"box","pattern":"box","attach":{"torso":"box"}}"#.utf8),
            "landmarks.json": Data(#"{"landmarks":{"box":{"model":"box","from":"box","fitted":{"box":["box--loop"]}}}}"#.utf8),
            "theme.json": Data(#"{"plants":{"pine":"box"},"music":"box"}"#.utf8),
        ]
        let out = LookRename.model("box", to: "crate", in: files)
        #expect(out["map.json"] == nil, "routes, names and countries aren't models")
        let mats = json(out, "materials.json")
        #expect(mats?[["materials", "crate/wood", "project"]] == .string("box"))
        #expect(mats?[["materials", "box"]] != nil, "a shared material of the same name")
        let props = json(out, "props.json")
        #expect(props?[["props", .index(0), "model"]] == .string("crate"))
        #expect(props?[["props", .index(0), "along", "route"]] == .string("box"))
        #expect(props?[["props", .index(1), "scene"]] == .string("box"))
        #expect(json(out, "scenes/yard.json")?[["pieces", .index(0), "model"]] == .string("crate"))
        let skin = json(out, "skins/ash.json")
        #expect(skin?[["attach", "torso"]] == .string("crate"))
        #expect(skin?[["name"]] == .string("box") && skin?[["pattern"]] == .string("box"))
        let mark = json(out, "landmarks.json")?[["landmarks", "box"]]
        #expect(mark?[["model"]] == .string("crate") && mark?[["from"]] == .string("box"))
        #expect(mark?[["fitted", "box", .index(0)]] == .string("crate--loop"))
        let theme = json(out, "theme.json")
        #expect(theme?[["plants", "pine"]] == .string("crate") && theme?[["music"]] == .string("box"))
        // Its versions and its bakes come with it; another model whose name starts the same doesn't.
        #expect(out["models/crate.obj"] == triangle && out["models/crate.far.obj"] == triangle && out["models/crate--loop.obj"] == triangle)
        #expect(out["models/box--loop.obj"] == .some(nil))
        #expect(out["models/boxer.obj"] == nil)
        #expect(!LookRename.isFree("box", in: files) && LookRename.isFree("crate", in: files))
        #expect(LookPictures.uses(of: "box", in: files).allSatisfy { !$0.at.contains("project") && $0.file != "map.json" })
    }

    @Test func renamingATextureLeavesTheMapsPictureAlone() {
        let files: [String: Data] = [
            "textures/chart.png": Data([1]), "chart.json": Data(#"{"title":"MAP","picture":"chart.png"}"#.utf8),
            "materials.json": Data(#"{"materials":{"wall":{"texture":"chart.png","normal":"chart.png"}}}"#.utf8),
            "theme.json": Data(#"{"ground":{"blocks":{"side":"chart.png","stone":{"top":"chart.png"}}}}"#.utf8),
        ]
        let out = LookRename.texture("chart.png", to: "wall.png", in: files)
        #expect(out["chart.json"] == nil)
        #expect(json(out, "materials.json")?[["materials", "wall", "normal"]] == .string("wall.png"))
        #expect(json(out, "theme.json")?[["ground", "blocks", "stone", "top"]] == .string("wall.png"))
        #expect(out["textures/chart.png"] == .some(nil) && out["textures/wall.png"] == Data([1]))
    }

    // MARK: Models

    @Test func theMostDetailedVersionComesWithItsModel() {
        let (stem, level) = LookModelImport.level(of: "tree.hi")
        #expect(stem == "tree" && level == .hi)
        #expect(LookModelImport.level(of: "sky-hi").1 == .near)
        let plan = LookModelImport.plan([.init(name: "tree.obj", data: triangle), .init(name: "tree.hi.obj", data: triangle)], taken: [])
        #expect(plan.count == 1 && plan[0].ok)
        #expect(plan[0].files(named: "tree").keys.sorted() == ["models/tree.hi.obj", "models/tree.obj"])
    }

    private let triangle = Data("o body\nv 0 0 0\nv 1 0 0\nv 0 1 0\nusemtl Paint_Red\nf 1 2 3\n".utf8)

    @Test func modelsAreGroupedWithTheirLighterVersions() {
        let sources: [LookModelImport.Source] = [
            .init(name: "Watch Tower.obj", data: triangle), .init(name: "Watch Tower.far.obj", data: triangle),
            .init(name: "Watch Tower_distant.obj", data: triangle), .init(name: "gate.obj", data: triangle),
            .init(name: "broken.obj", data: Data("f 1 2 3\n".utf8)),
        ]
        let plan = LookModelImport.plan(sources, taken: ["gate"])
        #expect(plan.map(\.name) == ["watch-tower", "gate-2", "broken"])
        #expect(Set(plan[0].versions.keys) == [.near, .far, .distant])
        #expect(plan[0].ok)
        #expect(plan[0].triangles[.near] == 1)
        #expect(plan[0].files(named: "watch-tower").keys.sorted() == ["models/watch-tower.distant.obj", "models/watch-tower.far.obj", "models/watch-tower.obj"])
        #expect(!plan[2].ok)
    }

    @Test func mtlColoursBecomeMaterials() {
        let mtl = LookModelImport.mtl(Data("newmtl Paint_Red\nKd 1.0 0.0 0.0\nKe 0 0 0\nnewmtl Lamp\nKd 1 1 0.5\nKe 4 4 2\nmap_Kd C:\\art\\lamp.png\n".utf8))
        #expect(mtl["Paint_Red"]?.colour == 0xFF0000)
        #expect(mtl["Lamp"]?.glow == true)
        #expect(mtl["Lamp"]?.picture == "lamp.png")
        let plan = LookModelImport.plan([.init(name: "box.obj", data: triangle)], taken: [])
        let mats = LookModelImport.materials(for: plan, mtl: mtl, existing: [])
        #expect(mats["Paint_Red"]?[["color"]] == .string("#ff0000"))
        let read = try? ModelMaterials.read(JSONValue.object(["materials": .object(mats)]).prettyData)
        #expect(read?.materials["Paint_Red"] != nil)
    }

    @Test func aModelConvertsAsTheRideReadsIt() throws {
        let mats = try ModelMaterials.read(Data(##"{"materials":{"Paint_Red":{"color":"#ff0000","glow":2}}}"##.utf8))
        let m = try LookModels.model(triangle, name: "box", materials: mats)
        #expect(m.triangles == 1)
        #expect(m.parts.first?.pieces.first?.glow == 2)
    }

    // MARK: The cast's words

    @Test func theCastsTextIsJudgedAsTheCheckJudgesIt() {
        #expect(CastText.nameProblem("Gorehound") == nil)
        #expect(CastText.nameProblem("x") != nil)
        #expect(CastText.emojiProblem("🔥") == nil)
        #expect(CastText.emojiProblem("🔥🔥") != nil)
        #expect(CastText.emojiProblem("\u{1F595}") != nil)
        #expect(CastText.lineProblem("Heat's rising, {user}.") == nil)
        #expect(CastText.lineProblem("See bikar.app for more") != nil)
        #expect(CastText.lineProblem("Mind the {gape}") != nil)
        #expect(CastText.bioProblem(String(repeating: "a", count: 201)) != nil)
        #expect(CastText.idProblem("rivet", others: ["rivet"]) != nil)
        #expect(CastText.idProblem("new-one", others: ["rivet"]) == nil)
        // Every event Look offers is one the map's check knows.
        #expect(Set(CastText.events.map(\.0)) == MapCastRider.events)
    }

    // MARK: Opening what another mode asks for

    @Test func checksShowOpensTheRightTab() {
        let s = LookState()
        #expect(s.show(path: "theme.json#zones[2]"))
        #expect(s.tab == .zones && s.zone == 2)
        #expect(s.show(path: "textures/lava.png"))
        #expect(s.tab == .textures && s.texture == "lava.png")
        #expect(s.show(path: "models/gate.far.obj"))
        #expect(s.tab == .models && s.model == "gate")
        #expect(s.show(path: "cast.json#riders[3]"))
        #expect(s.tab == .cast && s.rider == 3)
        #expect(s.show(path: "crowds.json"))
        #expect(s.showCrowd)
        #expect(s.show(path: "skins/ash.json"))
        #expect(s.tab == .skins && s.skin == "ash")
        #expect(!s.show(path: "map.json"))
    }
}
