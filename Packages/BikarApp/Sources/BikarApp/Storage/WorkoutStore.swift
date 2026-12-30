import Foundation
import Observation
import BikarCore

/// A workout of your own, with the blocks it was built from when you built it here (so it can be edited).
public struct SavedWorkout: Codable, Identifiable, Hashable, Sendable {
    public var workout: Workout
    public var draft: WorkoutDraft?
    var added = Date()
    public var id: String { workout.id }
}

/// Your own workouts. Those imported from `.zwo`, `.erg` and `.mrc` files or built in the app are kept in one JSON file;
/// Bikar workout files (`.json`, docs/workout-format.md) live as they are in the workouts folder, `Documents/Workouts`,
/// which the Files app shows as Bikar › Workouts. The folder is read afresh whenever the workouts menu opens.
@MainActor @Observable
public final class WorkoutStore {
    public private(set) var saved: [SavedWorkout] = []
    /// The workouts in the workouts folder, in file-name order.
    public private(set) var files: [Workout] = []
    /// The files in the workouts folder that couldn't be used, each with what's wrong: "my-hills.json: step 3: …".
    public private(set) var fileProblems: [String] = []
    /// The workouts folder.
    public let folder: URL
    @ObservationIgnored private let url: URL
    @ObservationIgnored private var fileURLs: [String: URL] = [:]

    /// The app uses Application Support for its own list and Documents for the folder; tests pass their own file, and
    /// the folder sits next to it unless they say otherwise.
    init(url: URL? = nil, folder: URL? = nil) {
        if let url {
            self.url = url
        } else {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
            self.url = base.appendingPathComponent("workouts.json")
        }
        if let folder {
            self.folder = folder
        } else if let url {
            self.folder = url.deletingLastPathComponent().appendingPathComponent("Workouts", isDirectory: true)
        } else {
            let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            self.folder = docs.appendingPathComponent("Workouts", isDirectory: true)
        }
        try? FileManager.default.createDirectory(at: self.folder, withIntermediateDirectories: true)
        saved = Self.load(self.url)
        rescan()
    }

    /// One entry of the list, or nil if it won't read (damaged, or from a newer version): the rest still load.
    private struct Lossy: Decodable {
        let value: SavedWorkout?
        init(from decoder: Decoder) throws { value = try? SavedWorkout(from: decoder) }
    }

    /// The list, entry by entry: whatever reads is kept. A file with entries that don't read is set aside first (as
    /// `SafeFile` does), so the next save, which writes only what was kept, can't cost you them for good.
    private static func load(_ url: URL) -> [SavedWorkout] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        let list = try? JSONDecoder().decode([Lossy].self, from: data)
        let kept = list?.compactMap(\.value) ?? []
        if kept.count < (list?.count ?? .max) {
            let aside = url.deletingPathExtension().appendingPathExtension("unreadable-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.copyItem(at: url, to: aside)
        }
        return kept
    }

    func find(_ id: String) -> SavedWorkout? { saved.first { $0.id == id } }

    /// Whether this workout is a file in the workouts folder.
    func isFile(_ id: String) -> Bool { fileURLs[id] != nil }

    /// Adds a workout, or replaces the one with the same id (the same file imported again, or an edit).
    public func save(_ w: Workout, draft: WorkoutDraft? = nil) {
        let entry = SavedWorkout(workout: w, draft: draft, added: find(w.id)?.added ?? Date())
        if let i = saved.firstIndex(where: { $0.id == w.id }) { saved[i] = entry } else { saved.insert(entry, at: 0) }
        write()
    }

    /// Deletes one of your workouts; a workout file goes from the folder too.
    public func delete(_ id: String) {
        if let file = fileURLs[id] {
            try? FileManager.default.removeItem(at: file)
            rescan()
            return
        }
        saved.removeAll { $0.id == id }
        write()
    }

    /// Reads a workout file and keeps it: a Bikar `.json` workout is copied into the workouts folder, any other kind
    /// is converted and kept in the list.
    @discardableResult
    public func importFile(_ file: URL, ftp: Double) throws -> Workout {
        let scoped = file.startAccessingSecurityScopedResource()
        defer { if scoped { file.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: file) else { throw WorkoutImport.Failure.unreadable }
        if file.pathExtension.lowercased() == "json" { return try addFile(data) }
        let w = try WorkoutImport.read(data, filename: file.lastPathComponent, ftp: ftp)
        save(w)
        return w
    }

    /// Keeps a Bikar workout file in the workouts folder, as `<id>.json` (replacing an earlier copy of the same workout).
    @discardableResult
    func addFile(_ data: Data) throws -> Workout {
        let w = try WorkoutFile.decode(data, origin: .imported).workout
        if let clash = clash(w, file: nil) { throw WorkoutFile.Problem(clash) }
        let target = folder.appendingPathComponent("\(w.id).json")
        if let old = fileURLs[w.id], old.standardizedFileURL != target.standardizedFileURL { try? FileManager.default.removeItem(at: old) }
        try data.write(to: target, options: .atomic)
        rescan()
        return w
    }

    /// Reads the workouts folder again: files added in the Files app or the Finder appear, deleted ones go, and a file
    /// that can't be used says why.
    public func rescan() {
        let found = WorkoutCatalog.read(folder, origin: .imported)
        var problems = found.problems
        var list: [Workout] = []
        var urls: [String: URL] = [:]
        for (file, entry) in found.entries {
            if let clash = clash(entry.workout, file: file) ?? urls[entry.workout.id].map({ tr("The id \"\(entry.workout.id)\" is already used by \($0.lastPathComponent).", comment: "Workouts: a workout file's problem: %1$@ is its id, %2$@ another file's name.") }) {
                problems.append("\(file.lastPathComponent): \(clash)")
                continue
            }
            urls[entry.workout.id] = file
            list.append(entry.workout)
        }
        if files != list { files = list }
        if fileProblems != problems { fileProblems = problems }
        fileURLs = urls
    }

    /// Why a workout file can't be one of yours, if it can't: its id is taken, or it's a test.
    private func clash(_ w: Workout, file: URL?) -> String? {
        if w.isTest { return tr("Only Bikar's own ramp test can be a test; take out \"test\": \"ramp\".", comment: "Workouts: a workout file's problem. Keep \"test\": \"ramp\" exactly as it is (it's what's in the file).") }
        if w.id == Workout.rampTest.id || Workout.library.contains(where: { $0.id == w.id }) {
            return tr("The id \"\(w.id)\" belongs to a workout that comes with Bikar. Give yours an id of its own.", comment: "Workouts: a workout file's problem: %@ is its id.")
        }
        if find(w.id) != nil { return tr("The id \"\(w.id)\" is already used by one of your imported or built workouts.", comment: "Workouts: a workout file's problem: %@ is its id.") }
        return nil
    }

    private func write() {
        if let data = try? JSONEncoder().encode(saved) { try? data.write(to: url, options: .atomic) }
    }
}

extension WorkoutStore {
    /// A workout as files to share: Bikar's own `.json` (with the coach's words) and a Zwift `.zwo`.
    public struct ShareFiles: Equatable {
        public var json: URL
        public var zwo: URL
    }

    /// Writes the workout's share files into a temporary folder, each named after the workout's id; nil if they
    /// couldn't be written.
    public nonisolated static func shareFiles(_ w: Workout) -> ShareFiles? {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("Shared workouts", isDirectory: true)
        let files = ShareFiles(json: dir.appendingPathComponent("\(w.id).json"), zwo: dir.appendingPathComponent(WorkoutZWO.fileName(w)))
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try WorkoutFile.encode(w).write(to: files.json, options: .atomic)
            try WorkoutZWO.encode(w).write(to: files.zwo, options: .atomic)
        } catch {
            return nil
        }
        return files
    }
}
