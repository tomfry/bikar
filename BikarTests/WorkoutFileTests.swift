import Foundation
import Testing
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// Finds this test bundle's own resources (the plan reference).
private final class FixtureAnchor {}

/// Workout files: the app's own load, read back exactly, and plan word for word as recorded in
/// `Fixtures/coach-plans.txt`; the docs' examples and schema stay in step with the reader; bad files are turned away
/// with a reason; and riders' own files are found, checked and kept in their folder.
@MainActor
struct WorkoutFileTests {
    /// The repository, for the docs (the simulator can read the Mac's disk).
    private static let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()

    /// The ```json blocks in a Markdown file that are whole workouts.
    private func workouts(in doc: String) throws -> [String] {
        try blocks(in: doc).filter { $0.contains("\"format\": \"bikar-workout\"") }
    }

    private func blocks(in doc: String) throws -> [String] {
        let text = try String(contentsOf: Self.repo.appendingPathComponent(doc), encoding: .utf8)
        return text.components(separatedBy: "```json\n").dropFirst().compactMap { $0.components(separatedBy: "\n```").first }
    }

    private func line(_ id: String, _ c: WorkoutCoach.Cue) -> String {
        [id, String(format: "%.1f", c.at), c.call.style.rawValue, c.call.text, c.call.detail ?? "", c.call.spoken ?? ""].joined(separator: "\t")
    }

    // MARK: The app's own

    @Test func everyBundledFileLoads() throws {
        let folder = try #require(WorkoutCatalog.bundledFolder)
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).filter { $0.pathExtension == "json" }
        #expect(files.count == 108)
        for f in files {
            let entry = try WorkoutFile.decode(Data(contentsOf: f), origin: .library)
            #expect(f.deletingPathExtension().lastPathComponent == entry.workout.id, "a file is named after its workout")
        }
        #expect(WorkoutCatalog.bundled.problems.isEmpty, "\(WorkoutCatalog.bundled.problems)")
        #expect(Workout.library.count == 107)
        #expect(Workout.rampTest.isTest && Workout.rampTest.steps.filter { $0.role == .ramp }.count == 26)
        // Shortest first, and the first 34 in their own order among themselves (the rest, written by
        // Tools/workouts/make_library.py, come after them at each length).
        let first = ["spin-20", "vo2-20", "sprint-20", "ss-30", "hills-30", "recovery-30", "ou-30",
                     "cadence-30", "surges-30", "builds-30", "vo2-30", "faststart-30", "tabata-30",
                     "sprint-30", "crit-30",
                     "thr-45","micro-45", "tempo-45", "pyramid-45", "climb-45", "ss-60", "vo2-60",
                     "endurance-60", "ou-60", "race-60", "thr-75", "ladder-75", "tempo-75", "ss-90",
                     "endurance-90", "hard-90", "endurance-120", "ss-120", "mountain-120"]
        #expect(Workout.library.map(\.id).filter(first.contains) == first)
        #expect(Workout.library.map(\.minutes) == Workout.library.map(\.minutes).sorted())
    }

    @Test func writingAWorkoutAndReadingItBackGivesTheSameWorkout() throws {
        for w in Workout.library + [Workout.rampTest] {
            let back = try WorkoutFile.decode(WorkoutFile.encode(w), origin: w.origin).workout
            #expect(back == w, "\(w.id)")
        }
        // The app's files are written exactly as the writer writes them.
        let folder = try #require(WorkoutCatalog.bundledFolder)
        for (file, entry) in WorkoutCatalog.read(folder, origin: .library).entries {
            #expect(WorkoutFile.encode(entry.workout, order: entry.order) == (try Data(contentsOf: file)), "\(file.lastPathComponent)")
        }
    }

    /// Every workout's calls are word for word and second for second what's recorded in `Fixtures/coach-plans.txt`.
    @Test func plansAreUnchangedFromTheSwiftScripts() throws {
        let url = try #require(Bundle(for: FixtureAnchor.self).url(forResource: "coach-plans", withExtension: "txt"))
        let reference = try String(contentsOf: url, encoding: .utf8).split(separator: "\n").map(String.init)
        var ids: [String] = []
        for l in reference {
            let id = String(l.prefix { $0 != "\t" })
            if ids.last != id { ids.append(id) }
        }
        #expect(ids.count == 27)
        var lines: [String] = []
        for id in ids {
            let w = try #require(Workout.find(id))
            lines += WorkoutCoach(w).cues.map { line(id, $0) }
        }
        #expect(lines.count == reference.count)
        if let k = Array(zip(lines, reference)).firstIndex(where: { $0.0 != $0.1 }) {
            Issue.record("first difference, call \(k): \(lines[k]) ≠ \(reference[k])")
        }
    }

    // MARK: The docs

    @Test func theDocsExamplesLoadAndPlanCleanly() throws {
        let people = try workouts(in: "docs/workout-format.md")
        let agents = try workouts(in: "docs/agents/writing-workouts.md")
        #expect(people.count == 1)
        #expect(agents.count == 3)
        for json in people + agents {
            let w = try WorkoutFile.decode(Data(json.utf8)).workout
            let said = WorkoutCoach(w).cues
            if w.steps.allSatisfy({ $0.calls != nil }) {
                #expect(said == WorkoutScripts.lines(for: w), "\(w.id): a call was crowded out, or a silence filled")
            }
            for (a, b) in zip(said, said.dropFirst()) {
                #expect(b.at - a.at >= 12, "\(w.id): \(a.call.text) and \(b.call.text) \(b.at - a.at) s apart")
            }
            let times = [0] + said.map(\.at) + [w.duration]
            for (a, b) in zip(times, times.dropFirst()) { #expect(b - a <= 150, "\(w.id): quiet for \(Int(b - a)) s") }
            for c in said {
                #expect(c.call.text.count <= 22, "\(w.id): \(c.call.text)")
                #expect((c.call.detail ?? "").count <= 48, "\(w.id): \(c.call.detail ?? "")")
            }
            let last = try #require(w.steps.lastIndex { $0.role == .work })
            let go = said.first { $0.step == last && $0.at == w.starts[last] }
            #expect(go?.call.text.contains("LAST") == true, "\(w.id): the last effort starts with \(go?.call.text ?? "nothing")")
        }
    }

    @Test func theSchemaMatchesTheReader() throws {
        let url = Self.repo.appendingPathComponent("docs/agents/workout.schema.json")
        let schema = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let defs = try #require(schema["$defs"] as? [String: Any])
        func properties(_ o: Any?) -> [String: Any] { ((o as? [String: Any])?["properties"] as? [String: Any]) ?? [:] }
        func values(_ o: Any?, _ key: String) -> [String] { (properties(o)[key] as? [String: Any])?["enum"] as? [String] ?? [] }
        // The same fields in the same places.
        #expect(Set(properties(schema).keys) == WorkoutFile.fields["workout"])
        for kind in ["step", "set", "call", "finish"] {
            #expect(Set(properties(defs[kind]).keys) == WorkoutFile.fields[kind], "\(kind)")
        }
        // The same values.
        #expect(values(defs["step"], "type") == WorkoutFile.stepTypes.filter { $0 != "set" })
        #expect(values(defs["step"], "cue") == WorkoutFile.cues)
        #expect(values(defs["call"], "style") == WorkoutCoach.Call.Style.allCases.map(\.rawValue))
        #expect(values(schema, "focus") == Workout.Focus.allCases.map(WorkoutFile.focusName))
        // The guide shows the same schema.
        let shown = try #require(try blocks(in: "docs/agents/writing-workouts.md").first { $0.contains("\"$schema\"") })
        let parsed = try #require(try JSONSerialization.jsonObject(with: Data(shown.utf8)) as? [String: Any])
        #expect(NSDictionary(dictionary: parsed) == NSDictionary(dictionary: schema))

        // A file with every field the schema lists is read, every field doing its part.
        let all = """
        { "format": "bikar-workout", "version": 1, "id": "every-field", "name": "Every Field", "focus": "mixed",
          "summary": "All of it", "note": "Why", "order": 3,
          "steps": [
            { "type": "warmup", "duration": 300, "from": 45, "to": 70, "cue": "steady", "cadence": 90, "label": "Roll out", "free": false,
              "calls": [ { "at": 3, "text": "HELLO", "detail": "Detail", "say": "Hello.", "style": "info" } ] },
            { "type": "set", "repeat": 2,
              "steps": [ { "type": "work", "duration": "1:00", "power": 110, "cue": "climb",
                           "calls": [ { "before": 15, "text": "READY" } ],
                           "firstCalls": [ { "at": 0, "text": "FIRST {rep}" } ],
                           "lastCalls": [ { "toGo": 10, "text": "LAST OF {reps}" } ] } ],
              "between": [ { "type": "rest", "duration": "1:00", "power": 50 } ] },
            { "type": "cooldown", "duration": "3:00", "from": 60, "to": 40, "calls": [] } ],
          "finish": { "text": "DONE", "detail": "Detail", "say": "Done." } }
        """
        let w = try WorkoutFile.decode(Data(all.utf8)).workout
        #expect(w.steps.map(\.role) == [.warmup, .work, .rest, .work, .cooldown])
        #expect(w.steps[1].calls?.first?.call.text == "FIRST 1" && w.steps[3].calls?.first?.call.text == "LAST OF 2")
        #expect(w.steps[1].set == w.steps[3].set && w.steps[3].rep == 2 && w.steps[3].repCount == 2)
        #expect(w.steps[2].calls == nil && w.steps[4].calls == [])
        #expect(w.steps[0].from == 0.45 && w.steps[0].cadence == 90 && w.steps[0].label == "Roll out")
        #expect(w.finish?.text == "DONE" && w.note == "Why" && w.summary == "All of it")
        // The ramp test's own marker.
        let ramp = try WorkoutFile.decode(Data(#"{ "format": "bikar-workout", "version": 1, "id": "ramp-x", "name": "Ramp", "test": "ramp", "steps": [ { "type": "ramp", "duration": 60, "power": 50 } ] }"#.utf8)).workout
        #expect(ramp.isTest && ramp.focus == .test && ramp.steps[0].label == "Step 1")
    }

    // MARK: Bad files

    @Test func badFilesAreTurnedAwayWithAReason() {
        let head = #""format": "bikar-workout", "version": 1, "id": "bad-one", "name": "Bad One""#
        func file(_ steps: String) -> String { "{ \(head), \"steps\": [ \(steps) ] }" }
        let cases: [(String, String)] = [
            ("{ nope", "Not valid JSON"),
            ("[]", "one JSON object"),
            ("{}", "Not a Bikar workout"),
            (#"{ "format": "bikar-workout", "version": 2, "id": "x", "name": "X", "steps": [] }"#, "newer Bikar"),
            (#"{ "format": "bikar-workout", "version": 1, "id": "My Hills", "name": "X", "steps": [] }"#, "lowercase letters, digits and single hyphens"),
            (#"{ "format": "bikar-workout", "version": 1, "id": "x", "steps": [] }"#, "Needs a \"name\""),
            (file(""), "Needs \"steps\""),
            (file(#"{ "type": "wrk", "duration": 60, "power": 50 }"#), "step 1: unknown type \"wrk\""),
            (file(#"{ "type": "work", "power": 100 }"#), "step 1: needs a \"duration\""),
            (file(#"{ "type": "work", "duration": "1:75", "power": 100 }"#), "step 1: \"duration\" should be seconds"),
            (file(#"{ "type": "work", "duration": 60, "power": 0.95 }"#), "95 not 0.95"),
            (file(#"{ "type": "work", "duration": 60, "power": 95, "from": 50, "to": 60 }"#), "give either \"power\""),
            (file(#"{ "type": "work", "duration": 60, "pwr": 95 }"#), "step 1: give either"),
            (file(#"{ "type": "work", "duration": 60, "power": 95, "pwr": 95 }"#), "step 1: unknown field \"pwr\""),
            (file(#"{ "type": "work", "duration": 60, "power": 95, "cue": "fast" }"#), "unknown cue \"fast\""),
            (file(#"{ "type": "work", "duration": 60, "power": 95, "calls": [ { "text": "GO" } ] }"#), "step 1, call 1: give exactly one of \"at\""),
            (file(#"{ "type": "work", "duration": 60, "power": 95, "calls": [ { "at": 0 } ] }"#), "step 1, call 1: needs \"text\""),
            (file(#"{ "type": "work", "duration": 60, "power": 95, "calls": [ { "at": 0, "text": "THIS TITLE IS FAR TOO LONG FOR THE SCREEN" } ] }"#), "keep it to about 22"),
            (file(#"{ "type": "work", "duration": 60, "power": 95, "lastCalls": [] }"#), "belong to steps in a set"),
            (file(#"{ "type": "ramp", "duration": 60, "power": 95 }"#), "belong to the ramp test"),
            (file(#"{ "type": "set", "repeat": 3, "steps": [ { "type": "rest", "duration": 60, "power": 50 } ] }"#), "at least one \"work\" step"),
            (file(#"{ "type": "set", "steps": [ { "type": "set", "steps": [] } ] }"#), "a set can't hold another set"),
        ]
        for (json, expected) in cases {
            do {
                _ = try WorkoutFile.decode(Data(json.utf8))
                Issue.record("read without complaint: \(json)")
            } catch {
                let message = (error as? WorkoutFile.Problem)?.message ?? "\(error)"
                #expect(message.contains(expected), "\(json)\n→ \(message)")
            }
        }
    }

    // MARK: Riders' own files

    @Test func ridersOwnFilesAreFoundCheckedAndKept() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("workout-files-\(UUID().uuidString)")
        let store = WorkoutStore(url: dir.appendingPathComponent("workouts.json"))
        let folder = store.folder
        #expect(folder.lastPathComponent == "Workouts" && FileManager.default.fileExists(atPath: folder.path))
        let lunch = try #require(try workouts(in: "docs/workout-format.md").first)
        let borrowed = lunch.replacingOccurrences(of: "\"id\": \"lunchtime-threes\"", with: "\"id\": \"thr-45\"")
        try Data(lunch.utf8).write(to: folder.appendingPathComponent("lunch.json"))
        try Data(lunch.utf8).write(to: folder.appendingPathComponent("lunch-copy.json"))
        try Data(borrowed.utf8).write(to: folder.appendingPathComponent("borrowed.json"))
        try Data("{ nope".utf8).write(to: folder.appendingPathComponent("broken.json"))
        try Data("Notes to self".utf8).write(to: folder.appendingPathComponent("README.txt"))
        store.rescan()
        // The good one is there once; each of the others is named, with what's wrong.
        #expect(store.files.map(\.id) == ["lunchtime-threes"])
        #expect(store.files.first?.origin == .imported)
        #expect(store.fileProblems.contains { $0.hasPrefix("broken.json: Not valid JSON") })
        #expect(store.fileProblems.contains { $0.hasPrefix("borrowed.json: The id \"thr-45\" belongs to a workout that comes with Bikar") })
        #expect(store.fileProblems.contains { $0.hasPrefix("lunch.json: The id \"lunchtime-threes\" is already used by lunch-copy.json") })
        #expect(store.fileProblems.count == 3, "\(store.fileProblems)")

        // Importing one copies it in as <id>.json, and it's chosen like any workout of your own.
        let five = try #require(try workouts(in: "docs/agents/writing-workouts.md").first)
        let picked = dir.appendingPathComponent("from-my-coach.json")
        try Data(five.utf8).write(to: picked)
        let w = try store.importFile(picked, ftp: 250)
        #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("five-by-four.json").path))
        #expect(store.files.contains(w) && store.isFile(w.id))
        var plan = SoloPlan()
        plan.mode = .workout
        plan.choose(w)
        #expect(plan.workout == w)
        // A file can't take a built-in workout's id.
        #expect(throws: WorkoutFile.Problem.self) { try store.addFile(Data(borrowed.utf8)) }
        // Deleting it deletes the file.
        store.delete(w.id)
        #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("five-by-four.json").path))
        #expect(!store.files.contains { $0.id == w.id })
        try? FileManager.default.removeItem(at: dir)
    }

    /// One damaged entry in workouts.json mustn't cost you the rest: the readable ones load, and the file is set
    /// aside before anything is written over it.
    @Test func aDamagedEntryDoesNotWipeYourWorkouts() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("workout-list-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("workouts.json")
        let good = SavedWorkout(workout: Workout.library[0], draft: nil)
        let goodJSON = try #require(String(data: JSONEncoder().encode(good), encoding: .utf8))
        try Data("[\(goodJSON), {\"workout\": {\"id\": 7}}]".utf8).write(to: url)
        let store = WorkoutStore(url: url)
        #expect(store.saved.map(\.id) == [good.id])
        let aside = try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.contains("unreadable") }
        #expect(aside.count == 1, "the file as it was is kept: \(aside)")
        // Saving keeps the one that read.
        store.save(Workout.library[1])
        #expect(WorkoutStore(url: url).saved.map(\.id).sorted() == [Workout.library[0].id, Workout.library[1].id].sorted())
    }
}
