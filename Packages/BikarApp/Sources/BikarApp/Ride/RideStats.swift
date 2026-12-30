import Foundation

/// Running totals for a ride, fed one second at a time.
public struct RideStats: Sendable, Equatable {
    private(set) var seconds = 0
    private(set) var energy = 0.0
    private(set) var maxPower = 0.0
    private(set) var maxHR = 0.0
    private var powerSum = 0.0
    private var cadenceSum = 0.0
    private var cadenceCount = 0
    private var hrSum = 0.0
    private var hrCount = 0
    private var window: [Double] = []
    private var windowSum = 0.0
    private var np4Sum = 0.0
    private var npCount = 0

    mutating func addSecond(power: Double, cadence: Double, heartRate: Double?) {
        seconds += 1
        energy += power
        powerSum += power
        maxPower = max(maxPower, power)
        if cadence > 0 { cadenceSum += cadence; cadenceCount += 1 }
        if let hr = heartRate, hr > 0 { hrSum += hr; hrCount += 1; maxHR = max(maxHR, hr) }
        window.append(power)
        windowSum += power
        if window.count > 30 { windowSum -= window.removeFirst() }
        if window.count == 30 {
            np4Sum += pow(windowSum / 30, 4)
            npCount += 1
        }
    }

    public var avgPower: Double { seconds > 0 ? powerSum / Double(seconds) : 0 }
    public var normalizedPower: Double { npCount > 0 ? pow(np4Sum / Double(npCount), 0.25) : avgPower }
    var avgCadence: Double { cadenceCount > 0 ? cadenceSum / Double(cadenceCount) : 0 }
    var avgHR: Double? { hrCount > 0 ? hrSum / Double(hrCount) : nil }
    public var kilojoules: Double { energy / 1000 }

    func intensityFactor(ftp: Double) -> Double { ftp > 0 ? normalizedPower / ftp : 0 }

    func tss(ftp: Double) -> Double {
        guard ftp > 0 else { return 0 }
        let factor = intensityFactor(ftp: ftp)
        return Double(seconds) * normalizedPower * factor / (ftp * 3600) * 100
    }
}
