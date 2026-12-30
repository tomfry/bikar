import Foundation
import Testing
import BikarCore
@testable import Bikar_Maps
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// Put Its Feet on the Ground (`ModelFeet`): the fix for a model the check warns stands sunk into the ground or floats
/// over it. The rewrite is exact, moves a part with a pivot by its pivot, leaves every other byte alone, keeps the
/// lighter versions in line, and goes through the project's undo.
@MainActor
struct FeetTests {
    typealias Number = ModelFeet.Number

    static func number(_ s: String) throws -> Number { try #require(Number(Substring(s)), "\(s) reads") }

    /// Each line's words (as the OBJ reader splits them), for comparing a rewrite line by line.
    static func lines(_ data: Data) -> [String] { String(decoding: data, as: UTF8.self).components(separatedBy: "\n") }

    // MARK: Numbers

    @Test func numbersAreReadAndWrittenExactly() throws {
        #expect(try Self.number("-1.22") == Number(value: Decimal(string: "-1.22")!, places: 2))
        #expect(try Self.number("3e-4") == Number(value: Decimal(string: "0.0003")!, places: 4))
        #expect(try Self.number("1.5e2").text == "150")
        #expect(try Self.number(".5").text == "0.5")
        #expect(try Self.number("+2").text == "2")
        // Blender's "-0.000000" is zero, not a Decimal's negative zero (its NaN).
        let zero = try Self.number("-0.000000")
        #expect(zero.value == 0 && !zero.value.isNaN)
        #expect(zero.text == "0.000000")
        #expect((try Self.number("0.8826") + Self.number("1.22")).text == "2.1026")
        #expect((try Self.number("2.5") + Self.number("-1.22")).text == "1.28")
        #expect((try Self.number("-1.22") + Self.number("1.22")).text == "0.00")
        #expect((try Self.number("-0.0051") + Self.number("-1.22")).text == "-1.2251")
        #expect((try Self.number("0.1") + Self.number("0.2")).text == "0.3", "decimal, not binary: no 0.30000000000000004")
        for bad in ["", "-", "abc", "1.2.3", "1e", "nan", "inf", "0x10"] { #expect(Number(Substring(bad)) == nil, "\(bad)") }
    }

    // MARK: The rewrite

    /// A creature whose feet are 1.22 m under its origin: its body (in the model's frame), and an arm modelled round
    /// its shoulder (its part's own frame, pivot 1.78 m up), with comments, colours, a tab, a line ending in \r\n and
    /// an inline comment that must come through as they are.
    static let creature = """
        # a creature: its feet 1.22 m under its origin\r
        mtllib creature.mtl
        usemtl skin
        v -0.5 -1.22 0.3 0.64 0.64 0.64
        v 0.5 -1.22 0.3   # a foot
        \tv 0 2.5 0
        v 9 9 9
        vt 0 0
        vn 0 1 0
        f 1 2 3
        o arm-left
        # pivot -0.66 1.78 -0.08
        # opens up 1
        usemtl skin-arm
        v -0.1 -1.22 0
        v 0.1 -1.22 0
        v 0 0 0
        v 7 7 7
        f -4 -3 -2
        o glow
        usemtl halo
        v 0 -5 0
        v 1 -5 0
        v 0 -5 1
        f 9 10 11

        """

    @Test func theRewriteMovesExactlyTheYsItMust() throws {
        let data = Data(Self.creature.utf8)
        // The lowest point stands: the body's feet (the arm hangs from 0.56 m; the halo's −5 isn't a thing).
        #expect(try ModelFeet.lowest(data) == Self.number("-1.22"))
        let out = try ModelFeet.raised(data, by: Self.number("1.22"))
        let before = Self.lines(data), after = Self.lines(out)
        #expect(after.count == before.count)
        var changed: [Int: String] = [:]
        for (i, (a, b)) in zip(before, after).enumerated() where a != b { changed[i + 1] = b }
        #expect(changed == [
            4: "v -0.5 0.00 0.3 0.64 0.64 0.64",
            5: "v 0.5 0.00 0.3   # a foot",
            6: "\tv 0 3.72 0",
            // Written in the body's part and used by no face: it moves with the body.
            7: "v 9 10.22 9",
            // The arm's pivot rises; its vertices, in its own frame, don't.
            12: "# pivot -0.66 3.00 -0.08",
            // The halo's part has no pivot: it moves with the body, though it isn't a lowest point.
            22: "v 0 -3.78 0", 23: "v 1 -3.78 0", 24: "v 0 -3.78 1",
        ], "\(changed)")
        // Line 1 kept its \r, and everything else is byte for byte.
        #expect(after[0].hasSuffix("\r"))
        #expect(try ModelFeet.lowest(out) == Self.number("0.00"))
        // As the check reads it: the body's feet at 0, the arm where it was in the model, 1.22 m higher.
        let obj = try OBJModel.read(out), was = try OBJModel.read(data)
        let shape = try #require(ModelGround.shape(obj))
        #expect(abs(shape.lo.y) < 1e-6)
        let arm = try #require(obj.parts.first { $0.name == "arm-left" }), armWas = try #require(was.parts.first { $0.name == "arm-left" })
        #expect(arm.meshes.map(\.positions) == armWas.meshes.map(\.positions))
        #expect(abs(arm.pivot.y - armWas.pivot.y - 1.22) < 1e-6)
        #expect(arm.opens == armWas.opens)
    }

    @Test func everyYMovesByExactlyTheAmount() throws {
        // Inferno Run's cinderhulk: hundreds of vertices in four- to zero-place decimals, two arms with pivots.
        let files = try CheckTests.inferno()
        let data = try #require(files["models/cinderhulk.obj"])
        let amount = try Self.number("-1.22")
        let out = try ModelFeet.raised(data, by: amount)
        var moved = 0
        for (a, b) in zip(Self.lines(data), Self.lines(out)) where a != b {
            let wa = a.split(separator: " "), wb = b.split(separator: " ")
            #expect(wa.count == wb.count && wa[0] == wb[0], "\(a) → \(b)")
            // Only the y changes, by exactly the amount.
            let y = wa[0] == "#" ? 3 : 2
            for k in wa.indices where k != y { #expect(wa[k] == wb[k], "\(a) → \(b)") }
            #expect(try Self.number(String(wb[y])).value == Self.number(String(wa[y])).value + amount.value, "\(a) → \(b)")
            moved += 1
        }
        let obj = try OBJModel.read(data)
        let bodyVertices = Set(try #require(obj.parts.first { $0.name == nil }).meshes.flatMap(\.positions).map { "\($0)" }).count
        #expect(moved > bodyVertices / 2, "the body's vertices and the arms' two pivots moved (\(moved))")
        #expect(try ModelFeet.lowest(out)?.value == Decimal(string: "-1.22")!)
    }

    @Test func aVertexSharedByAPivotedPartAndAPlainOneIsRefused() throws {
        let text = "v 0 -1 0\nv 1 -1 0\nv 0 1 0\nf 1 2 3\no door\n# pivot 0 1 0\nf 1 2 3\n"
        #expect(throws: ModelFeet.Failure.self) { try ModelFeet.raised(Data(text.utf8), by: try Self.number("1")) }
    }

    @Test func theLighterVersionsMoveWithIt() throws {
        var files = try CheckTests.inferno()
        let versions = MapWad.ModelLevel.allCases.map { "models/cinderhulk\($0.rawValue).obj" }.filter { files[$0] != nil }
        #expect(versions.count == 3, "the full model, its far and its mid version")
        // Sink every version 1.22 m, as a model made wrongly would be, and the far one a little less (its feet 6 cm higher).
        for v in versions { files[v] = try ModelFeet.raised(files[v]!, by: Self.number("-1.22")) }
        files["models/cinderhulk.far.obj"] = try ModelFeet.raised(files["models/cinderhulk.far.obj"]!, by: Self.number("0.0625"))
        let sunk = files
        let changes = try ModelFeet.fix("cinderhulk", files: files)
        #expect(Set(changes.keys) == Set(versions), "the model and its lighter versions, and nothing else")
        func changed(_ path: String) throws -> Data { try #require(changes[path] ?? nil, "\(path) changed") }
        for v in versions {
            let was = try #require(ModelGround.shape(try OBJModel.read(sunk[v]!)))
            let now = try #require(ModelGround.shape(try OBJModel.read(try changed(v))))
            #expect(abs(now.lo.y - was.lo.y - 1.22) < 1e-5, "\(v) moved by the full model's 1.22 m")
            #expect(abs(now.hi.y - was.hi.y - 1.22) < 1e-5, "\(v)")
        }
        // The far version had its own lowest point (its feet a little higher): it's still that far above the full one's.
        let full = try #require(try ModelFeet.lowest(try changed(versions[0])))
        let far = try #require(try ModelFeet.lowest(try changed("models/cinderhulk.far.obj")))
        #expect(full.value == 0)
        let made = try CheckTests.inferno()
        let own = try #require(try ModelFeet.lowest(made["models/cinderhulk.far.obj"]!)).value - #require(try ModelFeet.lowest(made[versions[0]]!)).value
        #expect(far.value == own + Decimal(string: "0.0625")!, "\(far.text)")
        // On the ground already: nothing to change.
        #expect(try ModelFeet.fix("cinderhulk", files: try CheckTests.inferno()).isEmpty)
    }

    // MARK: In the map

    @Test func theCheckWarnsAndOneClickPutsItRightAsOneUndoableStep() async throws {
        let files = try CheckTests.inferno()
        // Inferno Run's cinderhulk stands on its feet: its arms are modelled round their shoulders.
        #expect(MapValidation.check(wad: MapWad(files: files)).offGround["cinderhulk"] == nil)
        var sunk = files
        for level in MapWad.ModelLevel.allCases {
            let p = "models/cinderhulk\(level.rawValue).obj"
            if let d = sunk[p] { sunk[p] = try ModelFeet.raised(d, by: Self.number("-1.22")) }
        }
        let report = MapValidation.check(wad: MapWad(files: sunk))
        let warning = try #require(report.warnings.first { ModelGround.model(of: $0) == "cinderhulk" })
        #expect(warning.path == "models/cinderhulk.obj")
        #expect(warning.message.hasPrefix("its lowest point is 1.22 m under its origin, so it stands 1.22 m into the ground wherever it's placed (props.json props["), "\(warning.message)")
        #expect(abs((report.offGround["cinderhulk"] ?? 0) + 1.22) < 1e-5)

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("bikar-maps-feet-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let project = MapProject(source: .folder(folder), files: sunk)
        project.autosaves = false
        try ModelFeet.apply("cinderhulk", to: project)
        #expect(project.undo.undoActionName == ModelFeet.title)
        let fixed = MapValidation.check(wad: project.wad)
        #expect(fixed.offGround.isEmpty)
        #expect(!fixed.warnings.contains { ModelGround.model(of: $0) != nil })
        // Where every vertex was: the same model as Inferno Run's, number for number.
        for level in MapWad.ModelLevel.allCases {
            let p = "models/cinderhulk\(level.rawValue).obj"
            guard let original = files[p] else { continue }
            let a = try OBJModel.read(original), b = try OBJModel.read(try #require(project.data(p)))
            #expect(a.parts.map(\.pivot) == b.parts.map(\.pivot), "\(p)")
            #expect(a.parts.map { $0.meshes.map(\.positions) } == b.parts.map { $0.meshes.map(\.positions) }, "\(p)")
        }
        // Nothing else changed but the signatures (over the old ID, so a changed map drops them), and one undo puts it
        // all back.
        #expect(sunk[MapWad.signaturesEntry] != nil && project.data(MapWad.signaturesEntry) == nil)
        #expect(Set(project.files.keys) == Set(sunk.keys).subtracting([MapWad.signaturesEntry]))
        for (p, d) in sunk where !p.hasPrefix("models/cinderhulk") && p != MapWad.signaturesEntry { #expect(project.data(p) == d, "\(p)") }
        project.undo.undo()
        #expect(project.files == sunk)
    }

    @Test func aReadOnlyMapIsntChanged() throws {
        var files = try CheckTests.inferno()
        files["models/cinderhulk.obj"] = try ModelFeet.raised(files["models/cinderhulk.obj"]!, by: Self.number("0.5"))
        let project = MapProject(source: .file(URL(fileURLWithPath: "/nowhere/inferno-run.bikarwad")), files: files)
        try ModelFeet.apply("cinderhulk", to: project)
        #expect(project.files == files)
    }
}
