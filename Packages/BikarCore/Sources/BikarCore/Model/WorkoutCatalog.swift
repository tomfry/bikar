import Foundation

/// Where the workouts come from: every `.json` workout file in a folder (`WorkoutFile`). The app's own are bundled in
/// `Workouts/` (the library and the ramp test), so adding one is adding a file; a rider's own go in `Documents/Workouts`
/// (`WorkoutStore`), where the Files app can reach them.
public enum WorkoutCatalog {
    /// What a folder held: the workouts it could read, in file-name order, and a line for each file it couldn't.
    public struct Folder: Sendable {
        public var entries: [(file: URL, entry: WorkoutFile.Entry)] = []
        /// "my-hills.json: step 3: unknown type "wrk". Use warmup, work, …"
        public var problems: [String] = []
    }

    /// Reads every `.json` file in `folder`. A file that isn't a workout is skipped, and says why.
    public static func read(_ folder: URL, origin: Workout.Origin) -> Folder {
        var out = Folder()
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for url in files.filter({ $0.pathExtension.lowercased() == "json" }).sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            do {
                out.entries.append((url, try WorkoutFile.decode(try Data(contentsOf: url), origin: origin)))
            } catch let p as WorkoutFile.Problem {
                out.problems.append("\(url.lastPathComponent): \(p.message)")
            } catch {
                out.problems.append("\(url.lastPathComponent): Couldn't be read.")
            }
        }
        return out
    }

    /// The app's own workouts: the library, shortest first (then in each file's `order`), and the ramp test.
    public struct Bundled: Sendable {
        public var library: [Workout]
        public var rampTest: Workout?
        public var problems: [String]
    }

    public static let bundled: Bundled = {
        guard let folder = bundledFolder else { return Bundled(library: [], rampTest: nil, problems: ["There's no Workouts folder in the app."]) }
        let found = read(folder, origin: .library)
        var problems = found.problems
        var seen: Set<String> = []
        var library: [(workout: Workout, order: Int?)] = []
        var ramp: Workout?
        for (file, entry) in found.entries {
            let w = entry.workout
            guard seen.insert(w.id).inserted else {
                problems.append("\(file.lastPathComponent): the id \"\(w.id)\" is already taken by another workout.")
                continue
            }
            if w.isTest { ramp = ramp ?? w } else { library.append((w, entry.order)) }
        }
        library.sort { a, b in
            if a.workout.minutes != b.workout.minutes { return a.workout.minutes < b.workout.minutes }
            if a.order != b.order { return (a.order ?? .max) < (b.order ?? .max) }
            return a.workout.id < b.workout.id
        }
        return Bundled(library: library.map(\.workout), rampTest: ramp, problems: problems)
    }()

    /// The app's `Workouts` folder: a resource of this package (`Resources/Workouts`), so the app and every test or
    /// tool that links BikarCore carries the same copy.
    public static var bundledFolder: URL? {
        Bundle.module.url(forResource: "Workouts", withExtension: nil)
    }
}
