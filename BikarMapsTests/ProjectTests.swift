import Foundation
import Testing
import BikarCore
@testable import Bikar_Maps
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// The map project: changes, undo and saving.
@MainActor
struct ProjectTests {
    @Test func editingAFileMarksItChangedAndUndoes() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("bikar-maps-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let files = ["map.json": Data("{}".utf8)]
        try MapProject.write(files, to: folder)
        let p = MapProject(source: .folder(folder), files: files)
        p.set("theme.json", Data(#"{"time":"night"}"#.utf8), action: "Night")
        #expect(p.dirty)
        #expect(p.data("theme.json") != nil)
        p.undo.undo()
        #expect(p.data("theme.json") == nil)
        p.undo.redo()
        try p.save()
        #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("theme.json").path))
    }
}
