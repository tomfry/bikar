import Foundation
import Testing
import BikarCore

/// The material panel's saves into a materials.json other things write too: only its own changes go in, and a file that
/// can't be added to is left as it was.
struct MaterialsSaveTests {
    private let url = FileManager.default.temporaryDirectory.appendingPathComponent("materials-\(UUID().uuidString).json")
    private let two = ##"{"materials":{"wood":{"color":"#111111"},"stone":{"color":"#222222"}}}"##

    private func put(_ s: String) throws { try Data(s.utf8).write(to: url) }
    private func materials(_ s: String) throws -> ModelMaterials { try ModelMaterials.read(Data(s.utf8)) }

    @Test func keepsWhatOthersAdded() throws {
        defer { try? FileManager.default.removeItem(at: url) }
        try put(two)
        let before = try #require(try MaterialsSave.read(url))
        var after = before
        after.materials["wood"]?.glow = 2
        after.materials["stone"] = nil
        try put(##"{"materials":{"wood":{"color":"#111111"},"stone":{"color":"#222222"},"new":{"color":"#333333"}}}"##)
        let now = try MaterialsSave.save(before: before, after: after, to: url)
        #expect(now.materials.keys.sorted() == ["new", "wood"])
        #expect(now.materials["wood"]?.glow == 2)
        #expect(try MaterialsSave.read(url) == now)
    }

    @Test func leavesAFileThatsBrokenGoneOrChangedToo() throws {
        defer { try? FileManager.default.removeItem(at: url) }
        let before = try materials(two)
        var after = before
        after.materials["wood"]?.glow = 2
        #expect(throws: MaterialsSave.Refusal.gone) { try MaterialsSave.save(before: before, after: after, to: url) }
        #expect(!FileManager.default.fileExists(atPath: url.path))
        let broken = #"{"materials":{},}"#
        try put(broken)
        #expect(throws: MaterialsSave.Refusal.self) { try MaterialsSave.save(before: before, after: after, to: url) }
        #expect(try Data(contentsOf: url) == Data(broken.utf8))
        let other = ##"{"materials":{"wood":{"color":"#999999"}}}"##
        try put(other)
        #expect(throws: MaterialsSave.Refusal.changedToo(["wood"])) { try MaterialsSave.save(before: before, after: after, to: url) }
        #expect(try Data(contentsOf: url) == Data(other.utf8))
    }

    @Test func startsAFileWhereThereWasNone() throws {
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(try MaterialsSave.save(before: nil, after: materials(two), to: url).materials.count == 2)
    }

    /// Quitting saves every materials.json with changes, and says which couldn't be.
    @Test func savesThemAllAndSaysWhichItCouldnt() throws {
        let other = url.deletingPathExtension().appendingPathExtension("other.json")
        defer { for u in [url, other] { try? FileManager.default.removeItem(at: u) } }
        try put(two)
        try Data("not json".utf8).write(to: other)
        let before = try materials(two)
        var after = before
        after.materials["wood"]?.glow = 2
        let (saved, failed) = MaterialsSave.saveAll([.init(file: other, before: before, after: after), .init(file: url, before: before, after: after)])
        #expect(saved.keys.map(\.path) == [url.path])
        #expect(failed.count == 1 && failed[0].contains(other.lastPathComponent))
        #expect(try MaterialsSave.read(url) == after)
        #expect(try Data(contentsOf: other) == Data("not json".utf8), "left as it was")
    }

    @Test func aFailedRebuildSaysWhy() {
        #expect(BuildReport.failure("Pine", status: 0, log: "Error: nothing really") == nil)
        let why = BuildReport.failure("Pine", status: 1, log: "Blender 4\nNameError: no such mesh\n\nBlender quit\n")
        #expect(why?.contains("NameError: no such mesh") == true)
        #expect(BuildReport.failure("Pine", status: 127, log: "")?.contains("127") == true)
    }
}
