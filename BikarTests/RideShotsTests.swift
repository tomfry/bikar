import Foundation
import Testing
import UIKit
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarUI
@testable import BikarWorld

/// The ride's screenshots: taken while you're riding (never stopped with a foot down), a race's last one in the last
/// seconds before its line, and each carrying the figures the ride screen showed then (`SceneCaption`), in your units.
@MainActor
struct RideShotsTests {
    // MARK: When

    @Test func onlyAMomentOfRidingIsTaken() {
        // Pedalling along, sprinting, and on a trainer that sends power but no cadence at all.
        #expect(RideShots.isRiding(speed: 9, cadence: 88, watts: 220))
        #expect(RideShots.isRiding(speed: 15, cadence: 120, watts: 900))
        #expect(RideShots.isRiding(speed: 8, cadence: 0, watts: 200))
        // Stopped with a foot down, braking to a stop, freewheeling down a hill, and pedalling in the pen.
        #expect(!RideShots.isRiding(speed: 0, cadence: 0, watts: 0))
        #expect(!RideShots.isRiding(speed: 1.5, cadence: 0, watts: 0))
        #expect(!RideShots.isRiding(speed: 16, cadence: 0, watts: 0))
        #expect(!RideShots.isRiding(speed: 0, cadence: 85, watts: 180))
    }

    @Test func aRacesLastShotIsTheLastSecondsBeforeTheLine() {
        // Five seconds out at your speed: 60 m at 12 m/s, never further than 90 m nor nearer than 25 m.
        #expect(RideShots.lineWindow(speed: 12) == 60)
        #expect(RideShots.lineWindow(speed: 25) == RideShots.lineFurthest)
        #expect(RideShots.lineWindow(speed: 1) == RideShots.lineNearest)
    }

    /// A camera that counts its pictures; each picture's JPEG is its number and whether it had a caption.
    @MainActor final class Camera: SceneCamera {
        var taken = 0
        func picture() -> (any ScenePicture)? {
            taken += 1
            return Picture(n: taken)
        }
    }

    struct Picture: ScenePicture {
        let n: Int
        func size(longestSide: Double) -> (width: Double, height: Double) { (1024, 473) }
        func jpeg(longestSide: Double, overlay: SceneOverlay?) -> Data? { Data([UInt8(n), overlay == nil ? 0 : 1]) }
    }

    @MainActor final class Ride: ShotSubject {
        var shotRiding = false
        var shotSpeed = 12.0
        var shotToLine: Double?
        var shotCaption: SceneCaption {
            .ride(watts: 250, ftp: 250, speed: shotSpeed, cadence: 90, heartRate: nil, distance: 1000, clock: 100, place: nil, units: .metric)
        }
    }

    /// Ticks the scene's clock on in half seconds, with the ride's clock running.
    private func ride(_ shots: RideShots, from a: Double, to b: Double) {
        var t = a
        while t <= b {
            shots.tick(now: t, running: true)
            t += 0.5
        }
    }

    @Test func aDueShotWaitsForYouToRideAndTheRaceEndsAtTheLine() async {
        // The figures drawn as the app draws them (AppShell.start).
        AppPlatform.caption = { PhotoCaption.overlay($0, width: $1, height: $2) }
        let shots = RideShots(), camera = Camera(), you = Ride()
        shots.begin(you)
        shots.attach(camera)
        // Stopped at the roadside past the two minutes: nothing.
        ride(shots, from: 0, to: 199.5)
        #expect(camera.taken == 0)
        // Riding again: the shot that was due, then one kept for the end a minute on.
        you.shotRiding = true
        ride(shots, from: 200, to: 300)
        #expect(camera.taken == 2)
        // The last seconds before the line: the race's last shot, and none after it, cooling down or stopped.
        you.shotToLine = 50
        ride(shots, from: 300.5, to: 301)
        #expect(camera.taken == 3)
        you.shotToLine = nil
        ride(shots, from: 301.5, to: 900)
        #expect(camera.taken == 3)
        let kept = await shots.finish().value
        // Nothing taken at the end, and each carries the ride's figures.
        #expect(camera.taken == 3)
        #expect(kept.map { $0.jpeg[0] } == [1, 2, 3])
        #expect(kept.allSatisfy { $0.jpeg[1] == 1 })
    }

    @Test func aRideKeepsItsFirstMiddleAndLatestRiding() async {
        let shots = RideShots(), camera = Camera(), you = Ride()
        shots.begin(you)
        shots.attach(camera)
        you.shotRiding = true
        // One kept for the end a minute in (so a short ride has one), then due at 2, 6, 10 and 14 minutes, and kept
        // fresh a minute after each picture.
        ride(shots, from: 0, to: 999.5)
        #expect(camera.taken == 16)
        // Stopped, a foot down, then the ride ends: no picture of that.
        you.shotRiding = false
        ride(shots, from: 1000, to: 1100)
        let kept = await shots.finish().value
        #expect(camera.taken == 16)
        // The due ones were the 2nd, 6th, 10th and 14th; the latest the 16th (16 min in).
        #expect(kept.map { $0.jpeg[0] } == [2, 10, 16])
    }

    // MARK: What it carries

    @Test func theCaptionIsWhatTheRideScreenShowed() {
        let c = SceneCaption.ride(watts: 312.4, ftp: 250, speed: 10, cadence: 92.2, heartRate: 151.6, distance: 8210, clock: 754,
                                  place: (3, 12), units: .metric)
        #expect(c.power.value == Format.integer(312))
        #expect(c.power.label == "W")
        // 312 W on a 250 W threshold is 125%: zone 6's colour.
        #expect(c.power.tone == .zone(.z6))
        #expect(c.left.map(\.value) == [Format.clock(754), Format.distance(8210, .metric)])
        #expect(c.left.map(\.label) == ["TIME", Format.distanceUnit(.metric).uppercased()])
        #expect(c.right.map(\.value) == [Format.integer(92), Format.integer(152), Format.speed(10, .metric)])
        #expect(c.right.map(\.label) == ["RPM", "BPM", Format.speedUnit(.metric).uppercased()])
        #expect(c.place?.value == "P3")
        #expect(c.place?.label == "OF 12")
    }

    @Test func theCaptionIsInTheRidersUnits() {
        let km = SceneCaption.ride(watts: 200, ftp: 250, speed: 10, cadence: 90, heartRate: nil, distance: 16093.44, clock: 60,
                                   place: nil, units: .metric)
        let mi = SceneCaption.ride(watts: 200, ftp: 250, speed: 10, cadence: 90, heartRate: nil, distance: 16093.44, clock: 60,
                                   place: nil, units: .imperial)
        #expect(km.left[1].value == Format.number(16.09344, decimals: 1) && mi.left[1].value == Format.number(10, decimals: 1))
        #expect(km.left[1].label == "KM" && mi.left[1].label == "MI")
        #expect(km.right.last?.value == Format.number(36, decimals: 1) && mi.right.last?.value == Format.number(22.3694, decimals: 1))
        #expect(km.right.last?.label == "KM/H" && mi.right.last?.label == "MPH")
    }

    @Test func heartRateCadenceAndPlaceOnlyWhenThereIsOne() {
        // No strap, a trainer that sends no cadence, and a ride that isn't a race: power, speed, the clock and the
        // distance, and nothing made up for the rest.
        let c = SceneCaption.ride(watts: 180, ftp: 250, speed: 8, cadence: 0, heartRate: nil, distance: 1000, clock: 300,
                                  place: nil, units: .metric)
        #expect(c.right.map(\.label) == [Format.speedUnit(.metric).uppercased()])
        #expect(c.left.count == 2)
        #expect(c.place == nil)
        // Leading a race: your place in yellow, as on the ride screen.
        let lead = SceneCaption.ride(watts: 400, ftp: 250, speed: 12, cadence: 100, heartRate: 170, distance: 5000, clock: 600,
                                     place: (1, 8), units: .metric)
        #expect(lead.place?.value == "P1" && lead.place?.tone == .leader)
        #expect(lead.right.map(\.label) == ["RPM", "BPM", Format.speedUnit(.metric).uppercased()])
    }

    @Test func theCaptionSitsAlongTheTopInsideThePicture() throws {
        let c = SceneCaption.ride(watts: 1234, ftp: 250, speed: 19, cadence: 118, heartRate: 188, distance: 123_456, clock: 12_345,
                                  place: (12, 24), units: .metric)
        // A phone on its side, an iPad, and a phone held upright (the world's part of its screen).
        for size in [CGSize(width: 2048, height: 946), CGSize(width: 2048, height: 1536), CGSize(width: 1179, height: 1480)] {
            let o = try #require(PhotoCaption.overlay(c, width: size.width, height: size.height))
            let f = CGRect(x: o.x, y: o.y, width: o.width, height: o.height)
            #expect(f.minX >= 0 && f.maxX <= size.width && f.minY > 0)
            // In the top part, clear of the riders, and big enough to read when shared smaller.
            #expect(f.maxY < size.height * 0.2)
            #expect(f.height > size.height * 0.05)
        }
    }

    @Test func aShotCarriesItsCaption() throws {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 1024, height: 473), format: {
            let f = UIGraphicsImageRendererFormat(); f.scale = 2; return f
        }()).image { ctx in UIColor(red: 0.4, green: 0.7, blue: 0.95, alpha: 1).setFill(); ctx.fill(CGRect(x: 0, y: 0, width: 1024, height: 473)) }
        let c = SceneCaption.ride(watts: 300, ftp: 250, speed: 11, cadence: 95, heartRate: 160, distance: 9000, clock: 900,
                                  place: (2, 10), units: .metric)
        let plain = try #require(ScenePhoto(image: image).jpeg(longestSide: RideShots.longestSide))
        let size = ScenePhoto(image: image).size(longestSide: RideShots.longestSide)
        let overlay = try #require(PhotoCaption.overlay(c, width: size.width, height: size.height))
        let captioned = try #require(ScenePhoto(image: image).jpeg(longestSide: RideShots.longestSide, overlay: overlay))
        let back = try #require(UIImage(data: captioned))
        #expect(back.size.width * back.scale == 2048)
        // The panel darkens the sky at the top; the picture below it is as it was.
        func brightness(_ data: Data, at p: CGPoint) throws -> CGFloat {
            let cg = try #require(UIImage(data: data)?.cgImage)
            let ctx = try #require(CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            ctx.draw(cg, in: CGRect(x: -p.x, y: p.y - CGFloat(cg.height) + 1, width: CGFloat(cg.width), height: CGFloat(cg.height)))
            let px = try #require(ctx.data?.assumingMemoryBound(to: UInt8.self))
            return (CGFloat(px[0]) + CGFloat(px[1]) + CGFloat(px[2])) / 765
        }
        let panel = CGRect(x: overlay.x, y: overlay.y, width: overlay.width, height: overlay.height)
        let inside = CGPoint(x: panel.minX + 12, y: panel.midY)
        #expect(try brightness(captioned, at: inside) < brightness(plain, at: inside) - 0.2)
        let below = CGPoint(x: 1024, y: 800)
        #expect(abs(try brightness(captioned, at: below) - brightness(plain, at: below)) < 0.03)
    }
}
