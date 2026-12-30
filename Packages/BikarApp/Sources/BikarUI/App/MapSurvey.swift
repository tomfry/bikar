import Foundation
import BikarCore
import BikarApp

/// Reviewing a map (`-bikar-survey <json>`): rides the course to each stop in turn and writes a picture of it, so one
/// launch, one built world, gives a whole tour. The file: `{"out": "<folder>", "settle": 4, "stops": [{"name": "a",
/// "at": 1200, "cam": "high"}]}`, `at` in metres from the start (going up) and `cam` as `LaunchFlags.surveyCamera`
/// (left out, the rider's own camera).
@MainActor
enum MapSurvey {
    struct Plan: Decodable {
        struct Stop: Decodable { let name: String; let at: Double; var cam: String?; var settle: Double? }
        let out: String
        var settle: Double?
        let stops: [Stop]
    }

    static func run(_ file: String, engine: RideEngine) {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: file)), let plan = try? JSONDecoder().decode(Plan.self, from: data) else {
            log("can't read \(file)"); return
        }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(4))
            for stop in plan.stops {
                let far = stop.at - engine.distance
                engine.fastForward(to: stop.at)
                LaunchFlags.surveyCamera.withLock { $0 = stop.cam }
                // Time for the ground and the dressing round the new place to stream in; less where only the camera moved.
                try? await Task.sleep(for: .seconds(stop.settle ?? (far > 30 ? plan.settle ?? 4 : 1)))
                DebugSnapshot.write(to: plan.out + "/" + stop.name + ".png")
            }
            log("done")
        }
    }

    static func addMap(_ path: String, to app: AppModel) {
        do {
            let report = MapValidation.check(wad: try MapWad.read(contentsOf: URL(fileURLWithPath: path)))
            guard report.ok else { log("map: \(report.errors.map(\.message))"); return }
            let m = try app.customMaps.install(report)
            let want = LaunchFlags.map
            if let r = m.routes.first(where: { $0.id.prefix { $0 != "@" } == want ?? "" }) ?? m.routes.first {
                app.setup.request.mapID = r.id
            }
        } catch { log("map: \(error)") }
    }

    private static func log(_ line: String) { FileHandle.standardError.write(Data("bikar-survey: \(line)\n".utf8)) }
}
