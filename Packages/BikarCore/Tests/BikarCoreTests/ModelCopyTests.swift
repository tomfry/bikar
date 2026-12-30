import Foundation
import XCTest
@testable import BikarCore

/// Copying a model between folders of models (`ModelCopy`, the way Your Models links Bikar Models and Bikar Maps): every
/// version comes across, with the materials its faces name and the textures those use, so the copy looks the same;
/// nothing the other folder already has is changed under its other models.
final class ModelCopyTests: XCTestCase {
    static func obj(_ materials: [String]) -> Data {
        Data((materials.map { "usemtl \($0)\nv 0 0 0\nv 1 0 0\nv 0 1 0\nf 1 2 3\n" }.joined()).utf8)
    }

    static func materials(_ m: [String: JSONValue]) -> Data { JSONValue.object(["materials": .object(m)]).prettyData }

    static func read(_ data: Data??) -> [String: JSONValue] { ModelCopy.materialsObject(data.flatMap { $0 }) }

    let bark: JSONValue = .object(["texture": .string("bark.png"), "normal": .string("bark-n.png"), "project": .string("world"), "tile": .number(1)])
    let leaves: JSONValue = .object(["color": .string("#3a6a2a")])

    var source: [String: Data] {
        ["models/oak.obj": Self.obj(["bark", "leaves", "kit"]), "models/oak.far.obj": Self.obj(["leaves"]),
         "models/oak.hi.obj": Self.obj(["bark"]), "models/oak--loop.obj": Self.obj(["bark"]),
         "materials.json": Self.materials(["bark": bark, "oak/leaves": leaves, "stone": .object(["color": .string("#808080")])]),
         "textures/bark.png": Data("bark picture".utf8), "textures/bark-n.png": Data("bark normals".utf8)]
    }

    func testCopiesEveryVersionTheMaterialsAndTheirTextures() throws {
        let plan = try XCTUnwrap(ModelCopy.plan("oak", from: .files(source), into: .files([:])))
        XCTAssertEqual(plan.name, "oak")
        XCTAssertEqual(Set(plan.files.keys), ["models/oak.obj", "models/oak.far.obj", "models/oak.hi.obj", "materials.json",
                                              "textures/bark.png", "textures/bark-n.png"], "a bake for a route stays behind")
        let m = Self.read(plan.files["materials.json"])
        XCTAssertEqual(m["bark"], bark, "copied whole, its projection and normal map too")
        XCTAssertEqual(m["oak/leaves"], leaves, "the model's own stays its own")
        XCTAssertNil(m["stone"], "a material its faces don't name stays behind")
        XCTAssertNil(m["kit"], "a tint isn't in materials.json")
    }

    func testANameTakenGetsANumberAndItsOwnMaterialsFollow() throws {
        let target = ["models/oak.obj": Self.obj(["x"])]
        let plan = try XCTUnwrap(ModelCopy.plan("oak", from: .files(source), into: .files(target)))
        XCTAssertEqual(plan.name, "oak-2")
        XCTAssertNotNil(plan.files["models/oak-2.far.obj"] ?? nil)
        XCTAssertNil(plan.files["models/oak.obj"], "the target's own oak is left alone")
        XCTAssertEqual(Self.read(plan.files["materials.json"])["oak-2/leaves"], leaves)
    }

    func testASharedMaterialTheTargetHasDifferentlyBecomesTheCopysOwn() throws {
        let theirs: JSONValue = .object(["color": .string("#ff0000")])
        let target = ["materials.json": Self.materials(["bark": theirs])]
        let m = Self.read(try XCTUnwrap(ModelCopy.plan("oak", from: .files(source), into: .files(target))).files["materials.json"])
        XCTAssertEqual(m["bark"], theirs, "the target's other models keep theirs")
        XCTAssertEqual(m["oak/bark"], bark, "the copy keeps its look")
    }

    func testASharedMaterialTheTargetHasTheSameIsLeftShared() throws {
        let target = ["materials.json": Self.materials(["bark": bark]), "textures/bark.png": Data("bark picture".utf8),
                      "textures/bark-n.png": Data("bark normals".utf8)]
        let plan = try XCTUnwrap(ModelCopy.plan("oak", from: .files(source), into: .files(target)))
        let m = Self.read(plan.files["materials.json"])
        XCTAssertNil(m["oak/bark"])
        XCTAssertNil(plan.files["textures/bark.png"], "the same picture is already there")
    }

    func testATextureNameTakenByAnotherPictureComesAcrossRenamed() throws {
        let target = ["textures/bark.png": Data("someone else's bark".utf8)]
        let plan = try XCTUnwrap(ModelCopy.plan("oak", from: .files(source), into: .files(target)))
        XCTAssertNil(plan.files["textures/bark.png"], "theirs isn't overwritten")
        XCTAssertEqual(plan.files["textures/bark-2.png"], Data("bark picture".utf8))
        guard case .object(let b)? = Self.read(plan.files["materials.json"])["bark"] else { return XCTFail("no bark") }
        XCTAssertEqual(b["texture"], .string("bark-2.png"))
        XCTAssertEqual(b["normal"], .string("bark-n.png"))
    }

    func testBikarsOwnTexturesAreNamedNotCopied() throws {
        var s = source
        s["materials.json"] = Self.materials(["bark": .object(["texture": .string("base:bark.png"), "project": .string("world")])])
        let plan = try XCTUnwrap(ModelCopy.plan("oak", from: .files(s), into: .files([:])))
        XCTAssertFalse(plan.files.keys.contains { $0.hasPrefix("textures/") })
    }

    func testReplacingPutsTheNewVersionInPlace() throws {
        let target: [String: Data] = ["models/oak.obj": Self.obj(["old"]), "models/oak.mid.obj": Self.obj(["old"]),
                                      "materials.json": Self.materials(["oak/old": .object([:]), "pine/old": .object([:])])]
        let plan = try XCTUnwrap(ModelCopy.plan("oak", from: .files(source), into: .files(target), replace: true))
        XCTAssertEqual(plan.name, "oak")
        XCTAssertEqual(plan.files["models/oak.obj"], Self.obj(["bark", "leaves", "kit"]))
        XCTAssertTrue(plan.files.keys.contains("models/oak.mid.obj") && plan.files["models/oak.mid.obj"]! == nil,
                      "a version the source hasn't got is removed")
        let m = Self.read(plan.files["materials.json"])
        XCTAssertNil(m["oak/old"], "its old own materials go")
        XCTAssertNotNil(m["pine/old"], "another model's stay")
    }

    func testOtherFieldsOfTheTargetsMaterialsFileAreKept() throws {
        let target = ["materials.json": Data(#"{"note": "mine", "materials": {}}"#.utf8)]
        let plan = try XCTUnwrap(ModelCopy.plan("oak", from: .files(source), into: .files(target)))
        guard case .object(let root)? = try? JSONValue.parse(XCTUnwrap(plan.files["materials.json"] ?? nil)) else { return XCTFail() }
        XCTAssertEqual(root["note"], .string("mine"))
    }

    func testAModelTheSourceHasntGotIsNil() throws {
        XCTAssertNil(try ModelCopy.plan("elm", from: .files(source), into: .files([:])))
    }

    func testATargetsMaterialsThatDontReadAreNeverStartedAgain() throws {
        for broken in [#"{"materials": {"stone": {}},}"#, #"{"materials": {}, "materials": {}}"#, "[]", #"{"materials": []}"#] {
            for replace in [false, true] {
                XCTAssertThrowsError(try ModelCopy.plan("oak", from: .files(source), into: .files(["materials.json": Data(broken.utf8)]), replace: replace), broken) {
                    XCTAssertTrue($0 is ModelCopy.UnreadableMaterials, "\($0)")
                }
            }
        }
        // None, or an empty file: there's nothing to lose.
        XCTAssertNotNil(try ModelCopy.plan("oak", from: .files(source), into: .files(["materials.json": Data()])))
    }

    func testAFolderOnDiskFindsBikarsModelsInTheirFoldersByKind() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("model-copy-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let kind = root.appendingPathComponent("models/trees-and-plants")
        try FileManager.default.createDirectory(at: kind, withIntermediateDirectories: true)
        try Self.obj(["leaves"]).write(to: kind.appendingPathComponent("oak.obj"))
        try Self.obj(["leaves"]).write(to: kind.appendingPathComponent("oak.far.obj"))
        try Self.materials(["leaves": leaves]).write(to: root.appendingPathComponent("materials.json"))
        let folder = ModelCopy.Folder.disk(root)
        XCTAssertEqual(folder.models, ["oak"])
        let plan = try XCTUnwrap(ModelCopy.plan("oak", from: folder, into: .files([:])))
        XCTAssertEqual(Set(plan.files.keys), ["models/oak.obj", "models/oak.far.obj", "materials.json"])

        // Written into a folder of its own (Your Models), it reads back as a model there.
        let yours = root.appendingPathComponent("yours")
        try YourModels.write(plan.files, to: yours)
        XCTAssertEqual(YourModels.list(YourModels.models(in: yours)), ["oak"])
        let again = try XCTUnwrap(ModelCopy.plan("oak", from: folder, into: .disk(yours)))
        XCTAssertEqual(again.name, "oak-2")
    }
    /// Every one of Bikar's own models copied into an empty Your Models, one after another as a modeller would, reads
    /// there as it reads in Bikar: each face's material the same, whichever name it ends up under.
    func testEveryOneOfBikarsModelsCopiesAndLooksTheSame() throws {
        let content = CityKitTests.content
        let base = BaseFolder.url(in: content)
        try XCTSkipUnless(FileManager.default.fileExists(atPath: base.path), "Content isn't checked out")
        let baseMaterials = try ModelMaterials.read(Data(contentsOf: BaseFolder.book("materials.json", in: content)))
        let source = ModelCopy.Folder.disk(base)
        XCTAssertGreaterThan(source.models.count, 300)
        let yours = FileManager.default.temporaryDirectory.appendingPathComponent("your-models-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: yours) }
        for model in source.models.sorted() {
            let plan = try XCTUnwrap(ModelCopy.plan(model, from: source, into: .disk(yours)), model)
            XCTAssertEqual(plan.name, model, "an empty folder takes every name as it is")
            try YourModels.write(plan.files, to: yours)
        }
        XCTAssertEqual(Set(YourModels.list(YourModels.models(in: yours))), source.models)
        let copied = try ModelMaterials.read(Data(contentsOf: YourModels.materials(in: yours)))
        let textures = (try? FileManager.default.contentsOfDirectory(atPath: YourModels.textures(in: yours).path)) ?? []
        XCTAssertEqual(textures, [], "Bikar's own textures are named (base:), not copied")
        for model in source.models.sorted() {
            for level in MapWad.ModelLevel.allCases {
                guard let data = source.file("models/" + model + level.rawValue + ".obj") else { continue }
                XCTAssertEqual(try Data(contentsOf: YourModels.models(in: yours).appendingPathComponent(model + level.rawValue + ".obj")), data)
                for m in ModelCopy.usemtl(data) {
                    XCTAssertEqual(copied.material(m, model: model), baseMaterials.material(m, model: model), "\(model)\(level.rawValue): \(m)")
                }
            }
        }
    }
}
