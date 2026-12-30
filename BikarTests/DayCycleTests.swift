import Foundation
import Testing
import simd
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

struct DayCycleTests {
    private func cycle(_ time: TimeOfDay = .day, weather: Weather = .clear, mars: Bool = false, shared: Bool = false) -> DayCycle {
        DayCycle(time: time, weather: weather, azimuth: 0.4, snowy: false, mars: mars, shared: shared,
                 bakedSun: Atmosphere.make(time, .clear, azimuth: 0.4, snowy: false, mars: mars).sunDir)
    }

    @Test func sixtyMinutesOfDaylightAndFifteenOfNight() {
        for m in stride(from: 0.5, to: 59.5, by: 0.5) { #expect(DayCycle.sunElevation(m) > 0, "sun down at \(m)") }
        for m in stride(from: 60.5, to: 75, by: 0.5) { #expect(DayCycle.sunElevation(m) < 0, "sun up at \(m)") }
        #expect(DayCycle.wrap(75) == 0 && DayCycle.wrap(-1) == 74 && DayCycle.wrap(152) == 2)
    }

    @Test func sunriseAndSunsetHold() {
        // The hero looks hold for minutes, not moments.
        // Sunrise: from late in the dawn blend (minute 74) to minute 6, over seven minutes.
        for m in stride(from: 74.0, through: 81, by: 0.5) { #expect(DayCycle.weights(DayCycle.wrap(m)).x > 0.75, "sunrise at \(m)") }
        for m in stride(from: 50.0, through: 61.5, by: 0.5) { #expect(DayCycle.weights(m).z > 0.7, "sunset at \(m)") }
        for m in stride(from: 13.0, through: 41, by: 1) { #expect(DayCycle.weights(m).y > 0.99, "day at \(m)") }
        for m in stride(from: 64.0, through: 71.5, by: 0.5) { #expect(DayCycle.weights(m).w > 0.99, "night at \(m)") }
        for m in stride(from: 0.0, to: 75, by: 0.25) { #expect(abs(DayCycle.weights(m).sum() - 1) < 1e-5) }
    }

    @Test func nothingJumps() {
        for c in [cycle(), cycle(.night, weather: .rain), cycle(.sunset, mars: true), cycle(.day, mars: true, shared: true)] {
            var prev = c.atmosphere(at: 0)
            for i in 1...3000 {
                let m = Double(i) * 0.025
                let a = c.atmosphere(at: m)
                let jump = max(simd_reduce_max(simd_abs(a.horizon - prev.horizon)), simd_reduce_max(simd_abs(a.zenith - prev.zenith)),
                               simd_reduce_max(simd_abs(a.sunColor - prev.sunColor)), simd_reduce_max(simd_abs(a.glow - prev.glow)),
                               simd_reduce_max(simd_abs(a.ambSky - prev.ambSky)), abs(a.night - prev.night), abs(a.stars - prev.stars))
                #expect(jump < 0.05, "jump of \(jump) at minute \(m)")
                prev = a
            }
            // Where the sun hands over to the moon (and back), neither is lighting anything.
            for m in [DayCycle.moonrise, DayCycle.moonset] {
                #expect(simd_length(c.atmosphere(at: m - 0.01).sunColor) < 0.05)
                #expect(simd_length(c.atmosphere(at: m + 0.01).sunColor) < 0.05)
            }
        }
    }

    @Test func soloStartsLookLikeTheirPresets() {
        for t in TimeOfDay.allCases {
            let c = cycle(t)
            let a = c.atmosphere(at: DayCycle.startMinute(t))
            let p = Atmosphere.make(t, .clear, azimuth: 0.4, snowy: false)
            // Same direction round the compass for the sun (or moon) as the preset.
            let az = atan2(a.sunDir.x, -a.sunDir.z), pz = atan2(p.sunDir.x, -p.sunDir.z)
            #expect(abs(remainder(az - pz, 2 * .pi)) < 0.01, "\(t)")
            #expect(abs(a.night - p.night) < 0.25, "\(t): night \(a.night) vs \(p.night)")
        }
        #expect(cycle(.night).atmosphere(at: DayCycle.startMinute(.night)).discStyle == 2)
        #expect(cycle(.day).atmosphere(at: DayCycle.startMinute(.day)).night == 0)
    }

    @Test func lampsComeOnAtDuskAndGoOffAtDawn() {
        let c = cycle()
        #expect(c.atmosphere(at: 27).night == 0)
        #expect(c.atmosphere(at: 27).headlight == 0)
        #expect(c.atmosphere(at: 66).night > 0.99)
        #expect(c.atmosphere(at: 66).headlight > 1.3)
        #expect(c.atmosphere(at: 56).night > 0.5)
        #expect(c.atmosphere(at: 12).night < 0.1)
    }

    @Test func weatherStaysForTheWholeDay() {
        let c = cycle(weather: .rain)
        for m in stride(from: 0.0, to: 75, by: 2.5) {
            let a = c.atmosphere(at: m)
            #expect(a.rain == 1 && a.wet == 1 && a.night >= 0.6)
        }
        #expect(!c.atmosphere(at: 27).lightning)
        #expect(c.atmosphere(at: 66).lightning)
        let dust = cycle(weather: .rain, mars: true)
        #expect(dust.atmosphere(at: 30).dust == 1 && dust.atmosphere(at: 66).dust == 1)
    }

    @Test func presetsUnchangedByTheWeatherRefactor() {
        #expect(Atmosphere.make(.night, .rain, azimuth: 0, snowy: false).lightning)
        #expect(Atmosphere.make(.sunset, .rain, azimuth: 0, snowy: false).lightning)
        #expect(!Atmosphere.make(.day, .rain, azimuth: 0, snowy: false).lightning)
        #expect(!Atmosphere.make(.sunrise, .rain, azimuth: 0, snowy: false).lightning)
        let n = Atmosphere.make(.night, .rain, azimuth: 0, snowy: false)
        #expect(simd_distance(n.cloudDark, Atmosphere.lin(0x0C1020) * 0.55) < 1e-5)
        let d = Atmosphere.make(.day, .rain, azimuth: 0, snowy: false)
        #expect(simd_distance(d.cloudDark, Atmosphere.lin(0x5E6678) * 0.55) < 1e-5)
        #expect(Atmosphere.make(.day, .clear, azimuth: 0, snowy: false).shadowBake == 1)
    }

    @Test func sharedClockIsTheSameForEveryone() {
        let t = 1_794_162_600.0  // 18:30 UTC, 8 Nov 2026
        #expect(abs(DayCycle.sharedMinute(unixTime: t) - 20) < 1e-9)
        #expect(abs(DayCycle.sharedMinute(unixTime: t + 4500) - 20) < 1e-9)
        // A day later the same clock time is 15 minutes further on.
        #expect(abs(DayCycle.sharedMinute(unixTime: t + 86_400) - 35) < 1e-9)
        // Everyone on a map gets the same sky whatever they picked.
        let a = cycle(.night, shared: true).atmosphere(at: 40), b = cycle(.sunrise, shared: true).atmosphere(at: 40)
        #expect(simd_distance(a.sunDir, b.sunDir) < 1e-6)
        #expect(simd_distance(a.horizon, b.horizon) < 1e-6)
    }

    @Test func settingsDefaultToAChangingDay() throws {
        #expect(AppSettings().dayCycle)
        let old = try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8))
        #expect(old.dayCycle)
    }
}
