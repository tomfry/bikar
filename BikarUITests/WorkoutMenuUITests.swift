import XCTest

/// The workouts menu: a card in the library opens the workout's page, and choosing it there makes it your workout.
final class WorkoutMenuUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testChooseAWorkoutFromTheLibrary() {
        let app = XCUIApplication()
        app.launchArguments = ["-bikar-language", "en", "-bikar-mute", "-bikar-demo", "-bikar-solo", "-bikar-mode", "workout", "-bikar-sheet", "workouts"]
        app.launch()

        let libraryTab = app.buttons["workoutTab_library"]
        XCTAssertTrue(libraryTab.waitForExistence(timeout: 20), "the workouts menu should open")
        libraryTab.tap()

        // The second card in the library, so it isn't already the chosen workout.
        let cards = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'workout_'"))
        XCTAssertTrue(cards.element(boundBy: 1).waitForExistence(timeout: 5), "the library should list workouts")
        let card = cards.element(boundBy: 1)
        let id = card.identifier
        card.tap()

        let choose = app.buttons["chooseWorkout"]
        XCTAssertTrue(choose.waitForExistence(timeout: 5), "tapping \(id) should open its page")
        choose.tap()
        XCTAssertFalse(choose.waitForExistence(timeout: 2), "choosing should close the page")
    }

    /// The library browses by kind and by length: a kind's chip shows only that kind, and a length chip narrows it.
    func testBrowseTheLibraryByKindAndLength() {
        let app = XCUIApplication()
        app.launchArguments = ["-bikar-language", "en", "-bikar-mute", "-bikar-demo", "-bikar-solo", "-bikar-mode", "workout", "-bikar-sheet", "workouts",
                               "-bikar-workout-tab", "library"]
        app.launch()
        XCTAssertTrue(app.otherElements["kind_threshold"].waitForExistence(timeout: 20) || app.buttons["focus_threshold"].waitForExistence(timeout: 5),
                      "the library should open with a section for each kind")
        attach(app, "library-all")
        let threshold = app.buttons["focus_threshold"]
        XCTAssertTrue(threshold.waitForExistence(timeout: 5))
        threshold.tap()
        // The first of them: the grid is lazy, and with fourteen threshold workouts the hour-long ones are further down.
        XCTAssertTrue(app.buttons["workout_thr-30"].waitForExistence(timeout: 5), "threshold workouts should show")
        XCTAssertTrue(app.buttons["workout_ss-60"].waitForNonExistence(timeout: 5), "a sweet spot workout shouldn't, once the others have faded out")
        attach(app, "library-threshold")
        let hour = app.buttons["length_2"]
        XCTAssertTrue(hour.exists)
        hour.tap()
        XCTAssertTrue(app.buttons["workout_thr-60"].waitForExistence(timeout: 5), "an hour of threshold")
        XCTAssertFalse(app.buttons["workout_thr-45"].exists, "45 minutes isn't an hour")
        // A workout's page offers to share it.
        app.buttons["workout_thr-60"].tap()
        XCTAssertTrue(app.buttons["chooseWorkout"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["shareWorkout"].waitForExistence(timeout: 5), "the page should offer to share the workout")
        attach(app, "workout-page")
    }

    /// The builder: add a steady block, set it by heart-rate zone, save, and it's in My workouts.
    func testBuildAWorkout() {
        let app = XCUIApplication()
        app.launchArguments = ["-bikar-language", "en", "-bikar-mute", "-bikar-demo", "-bikar-solo", "-bikar-mode", "workout", "-bikar-sheet", "workouts",
                               "-bikar-workout-build"]
        app.launch()
        let save = app.buttons["builderSave"]
        XCTAssertTrue(save.waitForExistence(timeout: 20), "the builder should open")
        attach(app, "builder")
        app.buttons["builderAdd"].tap()
        let steady = app.buttons["Steady block"]
        XCTAssertTrue(steady.waitForExistence(timeout: 5), "the add menu should list the kinds of block")
        steady.tap()
        let heart = app.buttons.matching(identifier: "builderTarget_heart").element(boundBy: 1)
        XCTAssertTrue(heart.waitForExistence(timeout: 5), "the steady block can be set by heart rate")
        heart.tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'heart zone'")).firstMatch.waitForExistence(timeout: 5))
        attach(app, "builder-heart-zone")
        save.tap()
        let mine = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'workout_built-'")).firstMatch
        XCTAssertTrue(mine.waitForExistence(timeout: 5), "the saved workout should be in My workouts")
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// Workout files in the app's Workouts folder show under My workouts, and a broken one is named with what's wrong.
    /// Needs the files put in the folder first (`TEST_RUNNER_BIKAR_FOLDER_TEST=1`), so it's skipped otherwise.
    func testFolderWorkoutsShowUnderMyWorkouts() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["BIKAR_FOLDER_TEST"] == "1", "needs files in the Workouts folder")
        let app = XCUIApplication()
        app.launchArguments = ["-bikar-language", "en", "-bikar-mute", "-bikar-demo", "-bikar-solo", "-bikar-mode", "workout", "-bikar-sheet", "workouts"]
        app.launch()
        let mine = app.buttons["workoutTab_mine"]
        XCTAssertTrue(mine.waitForExistence(timeout: 20))
        mine.tap()
        XCTAssertTrue(app.buttons["workout_lunchtime-threes"].waitForExistence(timeout: 5), "the folder's workout should be listed")
        let problem = app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'broken.json'")).firstMatch
        XCTAssertTrue(problem.exists, "the broken file should be named with its problem")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "my-workouts"
        shot.lifetime = .keepAlways
        add(shot)
        app.buttons["workout_lunchtime-threes"].tap()
        XCTAssertTrue(app.buttons["chooseWorkout"].waitForExistence(timeout: 5), "its page should open")
        let page = XCTAttachment(screenshot: app.screenshot())
        page.name = "folder-workout-page"
        page.lifetime = .keepAlways
        add(page)
    }
}
