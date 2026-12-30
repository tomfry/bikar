import Foundation
import Testing
@testable import BikarApp
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// Settings' Automatic while you ride (`FrameGovernor`): what's given up when frames are slow, in what order, and how
/// it comes back.
struct FrameGovernorTests {
    /// Detailed: anti-aliasing and the full shadows.
    private func detailed() -> FrameGovernor { FrameGovernor(antialiasing: true, shadows: .full, minScale: 0.6) }

    private func run(_ g: inout FrameGovernor, seconds: Int, fps: Int, hot: Bool = false) {
        for _ in 0..<seconds { _ = g.second(framesPerSecond: fps, hot: hot) }
    }

    @Test func theLadderGivesUpWhatShowsLeastFirst() throws {
        let g = detailed()
        #expect(g.steps.first == .antialiasingOff)
        #expect(g.steps[1] == .lightShadows)
        #expect(g.steps.last == .thirtyFPS)
        // The shadows go only after two steps of resolution, and the resolution ends at the level's floor.
        let off = try #require(g.steps.firstIndex(of: .shadowsOff))
        #expect(g.steps[2..<off].count == 2)
        let scales = g.steps.compactMap { if case .scale(let q) = $0 { q } else { nil } }
        #expect(scales == scales.sorted(by: >))
        #expect(scales.last == 0.6)
        // Basic has neither anti-aliasing nor shadows: only the resolution, then 30 frames a second.
        let basic = FrameGovernor(antialiasing: false, shadows: .none, minScale: 0.7)
        #expect(basic.steps == [.scale(0.85), .scale(0.85 * 0.85), .scale(0.7), .thirtyFPS])
        // Moderate's light shadows are never "lightened", only turned off.
        let moderate = FrameGovernor(antialiasing: false, shadows: .light, minScale: 0.6)
        #expect(!moderate.steps.contains(.lightShadows))
        #expect(moderate.steps.contains(.shadowsOff))
    }

    @Test func aSteadyRideChangesNothing() {
        var g = detailed()
        run(&g, seconds: 600, fps: 60)
        #expect(g.level == 0)
        #expect(g.look == FrameGovernor.Look())
    }

    @Test func slowFramesTakeAStepAfterThreeSeconds() {
        var g = detailed()
        run(&g, seconds: 2, fps: 44)
        #expect(g.level == 0)
        let changed = g.second(framesPerSecond: 44, hot: false)
        #expect(changed)
        #expect(g.level == 1)
        #expect(!g.look.antialiasing)
        #expect(g.look.shadows == .full)
        #expect(g.look.scale == 1)
        // A single slow second (a tile going in) is not three.
        var h = detailed()
        for _ in 0..<20 { run(&h, seconds: 1, fps: 40); run(&h, seconds: 2, fps: 60) }
        #expect(h.level == 0)
    }

    @Test func aDeviceThatCannotKeepUpGoesAllTheWayDownAndStays() {
        var g = detailed()
        run(&g, seconds: 400, fps: 38)
        #expect(g.level == g.steps.count)
        #expect(g.look.framesPerSecond == 30)
        #expect(g.look.shadows == .none)
        #expect(g.look.scale == 0.6)
        // At 30 it's steady: it tries a step back up now and then, never more.
        run(&g, seconds: 10, fps: 30)
        #expect(g.level >= g.steps.count - 1)
    }

    @Test func thirtyFramesASecondOnlyWhenWellUnderSixty() {
        var g = detailed()
        // 47 to 49 frames a second: every step but the last.
        run(&g, seconds: 400, fps: 48)
        #expect(g.level == g.steps.count - 1)
        #expect(g.look.framesPerSecond == 60)
    }

    @Test func briefDipsAfterUnevenFramesDoNotHalveTheFrameRate() {
        var g = detailed()
        run(&g, seconds: 100, fps: 48)
        for _ in 0..<10 {
            for _ in 0..<8 { _ = g.second(framesPerSecond: 54, hot: false, uneven: true) }
            run(&g, seconds: 5, fps: 42)
            #expect(g.look.framesPerSecond == 60)
        }
        run(&g, seconds: 1, fps: 42)
        #expect(g.look.framesPerSecond == 30)
    }

    @Test func aStepComesBackOnceTheFrameRateHasHeld() {
        var g = detailed()
        run(&g, seconds: 3, fps: 44)
        #expect(g.level == 1)
        run(&g, seconds: FrameGovernor.firstWait - 1, fps: 60)
        #expect(g.level == 1)
        run(&g, seconds: 1, fps: 60)
        #expect(g.level == 0)
        #expect(g.look.antialiasing)
    }

    @Test func aFailedTrialWaitsTwiceAsLongForTheNext() {
        var g = detailed()
        run(&g, seconds: 3, fps: 44)
        // Given back after the first wait; slow again at once, so it's taken again.
        run(&g, seconds: FrameGovernor.firstWait, fps: 60)
        #expect(g.level == 0)
        run(&g, seconds: 10, fps: 44)
        #expect(g.level == 1)
        // Now the first wait isn't enough: it takes twice as long.
        run(&g, seconds: FrameGovernor.firstWait + 5, fps: 60)
        #expect(g.level == 1)
        run(&g, seconds: FrameGovernor.firstWait, fps: 60)
        #expect(g.level == 0)
        // That one held, so the wait is back to the first.
        run(&g, seconds: FrameGovernor.trialLength + 1, fps: 60)
        run(&g, seconds: 3, fps: 44)
        run(&g, seconds: 3, fps: 60)   // the seconds of grace after a change
        #expect(g.level == 1)
        run(&g, seconds: FrameGovernor.firstWait, fps: 60)
        #expect(g.level == 0)
    }

    @Test func intermittentHitchesDoNotLowerQualityButSustainedMissesDo() {
        var g = detailed()
        for _ in 0..<8 {
            let down = g.second(framesPerSecond: 56, hot: false, uneven: true)
            let up = g.second(framesPerSecond: 60, hot: false)
            #expect(!down && !up)
        }
        for _ in 0..<3 { _ = g.second(framesPerSecond: 56, hot: false, uneven: true) }
        #expect(!g.look.antialiasing)
        #expect(g.look.framesPerSecond == 60)
    }

    @Test func anUpscaledPictureGivesUpAStepOfResolutionBeforeItsAntiAliasing() {
        let g = FrameGovernor(antialiasing: true, shadows: .full, minScale: 0.6, upscaled: true)
        #expect(Array(g.steps.prefix(3)) == [.scale(0.85), .antialiasingOff, .lightShadows])
        #expect(g.steps.count == detailed().steps.count)
    }

    @Test func aStepThatWouldChangeNothingIsLeftOut() {
        // A 12.9-inch iPad on Basic renders at 0.68, and never under 0.6.
        let g = FrameGovernor(antialiasing: false, shadows: .none, minScale: 0.6 / 0.68)
        #expect(g.steps == [.scale(0.6 / 0.68), .thirtyFPS])
        #expect(FrameGovernor(antialiasing: false, shadows: .none, minScale: 1).steps == [.thirtyFPS])
    }

    @Test func theViewShortensAfterTwoStepsOfResolution() throws {
        var g = FrameGovernor(antialiasing: false, shadows: .light, minScale: 0.6, shorterView: true)
        let i = try #require(g.steps.firstIndex(of: .shorterView(0.7)))
        #expect(g.steps[i - 1] == .scale(0.85 * 0.85))
        #expect(g.steps[i + 1] == .shadowsOff)
        #expect(g.look.view == 1)
        run(&g, seconds: 400, fps: 38)
        #expect(g.look.view == 0.7)
    }

    @Test func theNextRideStartsWhereTheLastSettled() throws {
        var g = detailed()
        run(&g, seconds: 60, fps: 48)
        #expect(g.settled == nil, "too soon to tell")
        run(&g, seconds: 340, fps: 48)
        let settled = try #require(g.settled)
        #expect(settled == g.level)
        var next = detailed()
        next.start(at: settled)
        #expect(next.look == g.look)
        // And climbs back as from any step.
        run(&next, seconds: FrameGovernor.firstWait, fps: 60)
        #expect(next.level == settled - 1)
        next.start(at: 99)
        #expect(next.level == next.steps.count)
        // Kept on the device, by level.
        let store = try #require(UserDefaults(suiteName: "FrameGovernorTests"))
        defer { store.removePersistentDomain(forName: "FrameGovernorTests") }
        SettledSteps.keep(.smooth, g, in: store)
        #expect(SettledSteps.of(.smooth, detailed(), in: store) == settled)
        #expect(SettledSteps.of(.balanced, detailed(), in: store) == nil)
        var steady = detailed()
        run(&steady, seconds: 200, fps: 60)
        SettledSteps.keep(.smooth, steady, in: store)
        #expect(SettledSteps.of(.smooth, detailed(), in: store) == nil)
    }

    @Test func whatTheHeatTookIsNotRemembered() {
        var g = detailed()
        run(&g, seconds: 200, fps: 60, hot: true)
        #expect(g.level == FrameGovernor.hotSteps)
        #expect(g.settled == nil)
    }

    @Test func aDeviceThatHeatsUpAgainWaitsLongerForItsSteps() {
        var g = detailed()
        run(&g, seconds: 10, fps: 60, hot: true)
        run(&g, seconds: FrameGovernor.firstWait, fps: 60)
        #expect(g.level == FrameGovernor.hotSteps - 1)
        run(&g, seconds: 10, fps: 60, hot: true)
        run(&g, seconds: FrameGovernor.firstWait + 5, fps: 60)
        #expect(g.level == FrameGovernor.hotSteps)
        run(&g, seconds: FrameGovernor.firstWait, fps: 60)
        #expect(g.level == FrameGovernor.hotSteps - 1)
    }

    @Test func aCriticallyHotDeviceGivesUpMoreButNotItsFrameRate() {
        var g = detailed()
        _ = g.second(framesPerSecond: 60, hot: true, critical: true)
        #expect(g.level == FrameGovernor.criticalSteps)
        var basic = FrameGovernor(antialiasing: false, shadows: .none, minScale: 0.7)
        _ = basic.second(framesPerSecond: 60, hot: true, critical: true)
        #expect(basic.look.framesPerSecond == 60)
    }

    // MARK: Heat

    private func hot(_ w: inout HeatWatch, _ t: ProcessInfo.ThermalState, lowPower: Bool = false) -> Bool {
        w.second(HeatWatch.State(thermal: t, lowPower: lowPower)).hot
    }

    @Test func aRideThatStartsSavingPowerStillFeelsTheHeat() {
        var w = HeatWatch(start: .init(thermal: .nominal, lowPower: true), lowered: true)
        #expect(!hot(&w, .nominal, lowPower: true), "it's drawn a level lower for it already")
        #expect(!hot(&w, .fair, lowPower: true))
        #expect(hot(&w, .serious, lowPower: true))
        // On Basic there's no lower level, but saving power all ride takes nothing more by itself.
        var basic = HeatWatch(start: .init(thermal: .nominal, lowPower: true), lowered: false)
        #expect(!hot(&basic, .nominal, lowPower: true))
        #expect(!hot(&basic, .nominal))
        #expect(hot(&basic, .nominal, lowPower: true), "turned on again since")
    }

    @Test func aRideThatStartsHotFeelsItGetWorseOrComeBack() {
        var w = HeatWatch(start: .init(thermal: .serious), lowered: true)
        #expect(!hot(&w, .serious))
        let worse = w.second(.init(thermal: .critical))
        #expect(worse.hot && worse.critical)
        #expect(!hot(&w, .serious))
        #expect(!hot(&w, .nominal))
        #expect(hot(&w, .serious), "cooled, and hot again")
        // With no lower level to begin on, it counts from the start.
        var basic = HeatWatch(start: .init(thermal: .serious), lowered: false)
        #expect(hot(&basic, .serious))
    }

    // MARK: The shorter view

    @Test func theFogClosesBeforeTheHillsGoAndOpensAfterTheyreBack() {
        var v = ViewEase()
        let still = v.step(to: 1, dt: 0.1)
        #expect(!still)
        while v.fog > 0.7 {
            #expect(v.reach == 1)
            _ = v.step(to: 0.7, dt: 0.1)
        }
        #expect(v.reach == 0.7)
        let settled = v.step(to: 0.7, dt: 0.1)
        #expect(!settled)
        _ = v.step(to: 1, dt: 0.1)
        #expect(v.reach == 1)
        #expect(v.fog == 0.7)
        for _ in 0..<100 { _ = v.step(to: 1, dt: 0.1) }
        #expect(v.fog == 1)
    }

    @Test func aFastScreenGivesUpItsExtraFramesFirst() {
        var g = FrameGovernor(top: 120, antialiasing: true, shadows: .full, minScale: 0.6)
        #expect(g.steps.first == .sixtyFPS)
        #expect(g.look.framesPerSecond == 120)
        run(&g, seconds: 600, fps: 119)
        #expect(g.level == 0)
        // 90 frames a second isn't 120: it settles for 60, and at 60 that's steady.
        run(&g, seconds: 3, fps: 90)
        #expect(g.look.framesPerSecond == 60)
        #expect(g.look.antialiasing)
        run(&g, seconds: 10, fps: 60)
        #expect(g.level == 1)
    }

    @Test func aHotDeviceGivesUpTheFirstStepsAtOnceAndKeepsThemUntilItCools() {
        var g = detailed()
        let changed = g.second(framesPerSecond: 60, hot: true)
        #expect(changed)
        #expect(g.level == FrameGovernor.hotSteps)
        #expect(!g.look.antialiasing)
        #expect(g.look.shadows == .light)
        #expect(g.look.scale == 1)
        run(&g, seconds: 600, fps: 60, hot: true)
        #expect(g.level == FrameGovernor.hotSteps)
        // Cooled: they come back a step at a time.
        run(&g, seconds: FrameGovernor.firstWait, fps: 60)
        #expect(g.level == FrameGovernor.hotSteps - 1)
        run(&g, seconds: 600, fps: 60)
        #expect(g.level == 0)
    }
}
