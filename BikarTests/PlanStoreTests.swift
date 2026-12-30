import Foundation
import Testing
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// The training plan you're on: started, changed, kept between launches and left; plan files of your own read from the
/// plans folder; and the calendar worked out once until something it depends on changes.
@MainActor
struct PlanStoreTests {
    private func store(_ name: String) -> (PlanStore, UserDefaults, URL) {
        let suite = "bikar.plan-tests.\(name).\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite, isDirectory: true)
        return (PlanStore(defaults: defaults, folder: folder, iCloud: false), defaults, folder)
    }

    @Test func aPlanIsKeptBetweenLaunchesUntilLeft() throws {
        let (plans, defaults, folder) = store("kept")
        #expect(plans.enrolment == nil)
        let ftp = try #require(PlanCatalog.library.first { $0.id == "ftp-builder" })
        plans.start(ftp, days: [7, 2, 4], hours: 5, longDay: nil, start: Date(), rideHour: 19, ftp: 260)
        #expect(plans.plan?.id == "ftp-builder")
        #expect(plans.enrolment?.days == [2, 4, 7])

        let again = PlanStore(defaults: defaults, folder: folder, iCloud: false)
        #expect(again.enrolment == plans.enrolment, "kept for the next launch")

        again.update(days: [1, 3, 6], hours: 8, longDay: 6, rideHour: 7)
        #expect(again.enrolment?.days == [1, 3, 6])
        #expect(again.enrolment?.planID == "ftp-builder")
        let tomorrow = Date().addingTimeInterval(86_400)
        again.change(tomorrow, .skip)
        #expect(again.changeOn(tomorrow) == .skip)
        again.change(tomorrow, nil)
        #expect(again.changeOn(tomorrow) == nil)

        again.leave()
        #expect(PlanStore(defaults: defaults, folder: folder, iCloud: false).enrolment == nil)
    }

    @Test func plansOfYourOwnAreReadFromTheFolder() throws {
        let (plans, _, folder) = store("folder")
        let mine = #"{ "format": "bikar-plan", "version": 1, "id": "my-two", "name": "My Two", "goal": "base", "weeks": [ { "phase": "Base", "load": 0.8, "sessions": [ { "kind": "endurance" } ] } ] }"#
        try Data(mine.utf8).write(to: folder.appendingPathComponent("my-two.json"))
        try Data("{ \"format\": \"bikar-plan\" }".utf8).write(to: folder.appendingPathComponent("broken.json"))
        plans.rescan()
        #expect(plans.own.map(\.id) == ["my-two"])
        #expect(plans.plans.last?.id == "my-two")
        #expect(plans.fileProblems.count == 1)
        #expect(plans.fileProblems.first?.hasPrefix("broken.json: ") == true)
    }

    @Test func theCalendarIsWorkedOutAgainOnlyWhenSomethingChanges() throws {
        let (plans, _, _) = store("cache")
        #expect(plans.schedule(rides: [], ftp: 250, fitness: { RideFitness(rides: [], ftp: 250) }, races: false) == nil, "no plan, no calendar")
        let base = try #require(PlanCatalog.library.first { $0.id == "base-builder" })
        plans.start(base, days: [2, 4, 6, 7], hours: 6, longDay: nil, start: Date(), rideHour: 18, ftp: 250)
        var built = 0
        func schedule(_ rides: [TrainingRide]) -> PlanSchedule? {
            plans.schedule(rides: rides, ftp: 250, fitness: { built += 1; return RideFitness(rides: rides, ftp: 250) }, races: false)
        }
        #expect(schedule([])?.plan.id == "base-builder")
        _ = schedule([])
        #expect(built == 1, "the same inputs: the same calendar")
        _ = schedule([TrainingRide(date: Date(), tss: 50, minutes: 60)])
        #expect(built == 2, "a new ride: worked out again")
    }
}
