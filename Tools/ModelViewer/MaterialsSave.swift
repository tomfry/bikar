import Foundation
import BikarCore

/// Saving the material panel's changes into a materials.json that other things write too (Bikar Maps' Add to Your
/// Models, a script, git): the file is read again each time and only the materials the panel changed are put in, so
/// nothing else in it goes back to how it was when the panel read it.
enum MaterialsSave {
    /// Why the panel's changes weren't written. The file is left as it was.
    enum Refusal: Error, Equatable, CustomStringConvertible {
        /// It's there and doesn't read: what's in it would be lost.
        case unreadable(String)
        /// It was there when the panel read it.
        case gone
        /// These materials were changed in the file as well as in the panel.
        case changedToo([String])

        var description: String {
            switch self {
            case .unreadable(let why): "materials.json doesn't read, and saving would lose what's in it (\(why))"
            case .gone: "materials.json isn't there any more"
            case .changedToo(let names):
                "\(names.joined(separator: ", ")) changed in materials.json since it was read here. Revert takes that in; then make your change again"
            }
        }
    }

    /// A materials.json's materials: nil if there's no such file. Throws `Refusal.unreadable` if it doesn't read.
    static func read(_ url: URL) throws -> ModelMaterials? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        do { return try ModelMaterials.read(Data(contentsOf: url)) } catch { throw Refusal.unreadable("\(error)") }
    }

    /// `now` with what changed from `before` to `after` put in (a material taken out goes).
    static func merge(before: ModelMaterials, after: ModelMaterials, into now: ModelMaterials) throws -> ModelMaterials {
        var out = now
        var both: [String] = []
        for name in Set(before.materials.keys).union(after.materials.keys) {
            let was = before.materials[name], want = after.materials[name], have = now.materials[name]
            guard was != want, have != want else { continue }
            if have == was { out.materials[name] = want } else { both.append(name) }
        }
        if !both.isEmpty { throw Refusal.changedToo(both.sorted()) }
        return out
    }

    /// Writes what changed from `before` (as the panel read it; nil if there was no file) to `after`, and returns the
    /// file's materials as they are now.
    static func save(before: ModelMaterials?, after: ModelMaterials, to url: URL) throws -> ModelMaterials {
        let now = try read(url)
        if now == nil, before != nil { throw Refusal.gone }
        let merged = try merge(before: before ?? ModelMaterials(), after: after, into: now ?? ModelMaterials())
        let data = merged.encoded()
        let checked = try ModelMaterials.read(data)
        try data.write(to: url, options: .atomic)
        return checked
    }

    /// One materials.json's changes: as it was read (nil if there was no file), and as the panel has it.
    struct Change {
        var file: URL
        var before: ModelMaterials?
        var after: ModelMaterials
    }

    /// Saves each on its own, so one that can't be doesn't stop the rest. What was saved, as the files are now, and why
    /// the others weren't.
    static func saveAll(_ changes: [Change]) -> (saved: [URL: ModelMaterials], failed: [String]) {
        var saved: [URL: ModelMaterials] = [:], failed: [String] = []
        for c in changes {
            do { saved[c.file] = try save(before: c.before, after: c.after, to: c.file) } catch { failed.append("\(name(c.file)): \(error)") }
        }
        return (saved, failed)
    }

    /// "Base/materials.json and london/materials.json": whose they are, for a question about them.
    static func names(_ changes: [Change]) -> String { ListFormatter.localizedString(byJoining: changes.map { name($0.file) }) }
    private static func name(_ file: URL) -> String { file.deletingLastPathComponent().lastPathComponent + "/" + file.lastPathComponent }
}
