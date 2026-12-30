import Foundation
import simd
import Testing
import UIKit
@testable import BikarApp
@testable import BikarCore
@testable import BikarEngine
@testable import BikarModelKit
@testable import BikarWorld

/// What goes to Strava: a FIT file with the track and the heights (so Strava draws the map and counts the climbing),
/// Zwift-style titles, and the screenshots kept for adding in Strava's app.
struct StravaUploadTests {
    static func record(_ name: String = "London Loop", workout: String? = nil, seconds: Double = 600) -> RideRecord {
        var r = RideRecord(id: UUID(), date: Date(timeIntervalSince1970: 1_800_000_000), courseName: name,
                           courseSubtitle: "Test", courseType: .flat, movingTime: seconds, distance: 5400, ascent: 61,
                           avgPower: 224, normalizedPower: 231, maxPower: 249, avgCadence: 88, avgHR: 150, maxHR: 159,
                           kilojoules: 134, tss: 15.2, intensityFactor: 0.82, ftp: 280, placing: nil, fieldSize: 1,
                           raceTime: nil, results: [], completed: true, stravaActivityID: nil)
        r.workoutID = workout
        return r
    }

    static func samples(_ n: Int = 600) -> [RideSample] {
        var out: [RideSample] = []
        var d = 0.0
        for i in 0..<n {
            d += 9
            var s = RideSample(t: Double(i + 1), p: 200 + i % 50, c: 88, hr: i < 5 ? nil : 140 + i % 20, v: 9, d: d,
                               e: 20 + 15 * sin(Double(i) / 60), tw: 200)
            // A second or two without a position, as while the map is laid out.
            if i >= 2 { (s.lat, s.lon) = (51.5 - Double(i) * 0.00005, -0.12 + Double(i) * 0.00008) }
            out.append(s)
        }
        return out
    }

    // MARK: FIT

    @Test func theFileIsAVirtualRideWithTheTrack() throws {
        let samples = Self.samples()
        let data = FIT.activity(Self.record(), samples: samples)
        // The header, and a CRC over the whole file that comes out at zero.
        #expect(data[0] == 14 && data.subdata(in: 8..<12) == Data(".FIT".utf8))
        #expect(FIT.crc(data) == 0)
        let file = try FITReader.read(data)
        #expect(file.count(of: 20) == samples.count)
        let session = try #require(file.first(18))
        #expect(session[5] == 2 && session[6] == 58)          // cycling, virtual activity
        #expect(session[22] == 61)                             // total ascent, m
        #expect(session[9] == 540_000)                         // distance, cm
        let records = file.all(20)
        // No position, no heart rate: FIT's invalid values.
        #expect(records[0][0] == Int(Int32.max) && records[0][3] == 0xFF)
        let lat = Double(try #require(records[100][0])) * 180 / 2_147_483_648
        let lon = Double(try #require(records[100][1])) * 180 / 2_147_483_648
        #expect(abs(lat - samples[100].lat!) < 1e-6 && abs(lon - samples[100].lon!) < 1e-6)
        let alt = Double(try #require(records[100][2])) / 5 - 500
        #expect(abs(alt - samples[100].e) <= 0.1)
        #expect(records[100][7] == samples[100].p)
    }

    @Test func aRideWithoutPositionsStillMakesAFile() throws {
        var samples = Self.samples(30)
        for i in samples.indices { (samples[i].lat, samples[i].lon) = (nil, nil) }
        let file = try FITReader.read(FIT.activity(Self.record(), samples: samples))
        #expect(file.count(of: 20) == 30)
        #expect(file.all(20).allSatisfy { $0[0] == Int(Int32.max) })
        #expect(try FITReader.read(FIT.activity(Self.record(), samples: [])).count(of: 18) == 1)
    }

    /// A ride that began near the end of a second, its samples a little late as a ride's are, one tick a slow one: every
    /// second of the file is there once.
    @Test func everySecondIsInTheFileOnce() throws {
        var r = Self.record()
        r.date = Date(timeIntervalSince1970: 1_800_000_000.95)
        var samples = Self.samples()
        for i in samples.indices { samples[i].t += Double((i * 37) % 11) / 100 }
        samples[300].t = samples[301].t   // two seconds completed by one tick
        let times = try FITReader.read(FIT.activity(r, samples: samples)).all(20).compactMap { $0[253] }
        #expect(times.count == 600)
        #expect(zip(times.dropFirst(), times).allSatisfy { $0 - $1 == 1 })
        #expect(times.first == Int(FIT.time(r.date)) + 1)
        // With seconds really missing, the times are kept, each later than the last.
        samples.removeSubrange(100..<200)
        let gap = RideSample.seconds(samples)
        #expect(gap[99] == 100 && gap[100] == 201 && zip(gap.dropFirst(), gap).allSatisfy { $0 > $1 })
        #expect(RideSample.seconds([]).isEmpty)
    }

    @Test func olderSamplesDecodeWithoutAPlace() throws {
        let old = #"[{"t":1,"p":200,"c":90,"v":9,"d":9,"e":3,"tw":200}]"#
        let s = try JSONDecoder().decode([RideSample].self, from: Data(old.utf8))
        #expect(s[0].lat == nil && s[0].lon == nil)
        let tcx = TCX.document(Self.record(), samples: Self.samples(5))
        #expect(tcx.contains("<LatitudeDegrees>") && XMLParser(data: Data(tcx.utf8)).parse())
    }

    // MARK: Where the maps are

    @Test func londonIsOnLondonsStreetsAndVeloraIsAtSea() throws {
        let url = try #require(Bundle.main.url(forResource: "london", withExtension: "json")
            ?? Bundle.main.url(forResource: "london", withExtension: "json", subdirectory: "London"))
        struct Box: Decodable { let origin: [Double] }
        let origin = try JSONDecoder().decode(Box.self, from: Data(contentsOf: url)).origin
        // London's routes are measured from london.json's origin, as their map.json's `world.geo` says.
        let london = try #require(MapLibrary.find("london")?.geoOrigin)
        #expect(origin == [london.x, london.y])
        #expect(london.x == 51.495 && london.y == -0.133)
        // Velora sits in the open North Atlantic: its map.json's `world.geo`.
        let velora = SIMD2(36.0, -42.0)

        for d in MapLibrary.all {
            let route = RouteMap.build(base: Climbs.ride(d), design: d)
            let geo = MapGeo(design: d, route: route)
            for s in stride(from: 0.0, to: route.main.length, by: route.main.length / 7) {
                let p = route.main.position(s)
                let c = geo.coordinate(p)
                if d.dataFile == "london" {
                    // Central London, from Battersea and Clapham up to Regent's Park, and east to the City and Tower Bridge
                    // (the City Loop reaches 0.074° W at Minories).
                    #expect((51.44...51.55).contains(c.x) && (-0.21 ... -0.06).contains(c.y), "\(d.id) at \(s) m: \(c)")
                } else if d.dataFile == "velora" {
                    let at = try #require(d.geoOrigin, "\(d.id) has a place on the Earth")
                    #expect(at.x == velora.x && at.y == velora.y, "\(d.id) is at Velora's spot at sea")
                    #expect(abs(c.x - velora.x) < 1 && abs(c.y - velora.y) < 1, "\(d.id) at \(s) m: \(c)")
                } else {
                    // Another real place (Richmond Park): within about 20 km of its data's origin.
                    let real = try #require(d.geoOrigin, "\(d.id) has a place on the Earth")
                    #expect(abs(c.x - real.x) < 0.2 && abs(c.y - real.y) < 0.3, "\(d.id) at \(s) m: \(c)")
                }
            }
            // A kilometre along the road is about a kilometre on the Earth (the map's scale is right): measured along the
            // road in 5 m steps, since a straight line across a bend is shorter. London's ridden laps are drawn a few per
            // cent longer than its real streets (a kilometre ridden is 940–1000 m of street; Regent's Park's Outer Circle,
            // smooth all the way round, 1000.4); the track keeps to the real streets, and the file carries the distance ridden.
            var along = 0.0
            for s in stride(from: 1000.0, to: 2000, by: 5) {
                along += simd_distance(geo.metres(route.main.position(s)), geo.metres(route.main.position(s + 5)))
            }
            let range = d.dataFile == "london" ? 925.0...1005 : 985...1015
            #expect(range.contains(along), "\(d.id): \(along) m")
        }
    }

    @Test func everyRouteLiesInsideItsMapsData() {
        // The way back from the 3D world to the map data's metres (`MapGeo.metres`) lands every road inside the data's
        // square: one island, one set of coordinates, whichever Velora route it is.
        for d in MapLibrary.all where d.dataFile != nil {
            let route = RouteMap.build(base: Climbs.ride(d), design: d)
            let geo = MapGeo(design: d, route: route)
            let lo = d.dataLo - 200, hi = d.dataLo + d.dataSize + 200
            for s in stride(from: 0.0, to: route.main.length, by: 250) {
                let m = geo.metres(route.main.position(s))
                #expect(m.x > lo.x && m.y > lo.y && m.x < hi.x && m.y < hi.y, "\(d.id) at \(s) m: \(m)")
            }
        }
    }

    // MARK: Titles

    @Test func titlesAreZwiftStyle() {
        #expect(StravaService.title(Self.record("London Loop")) == "Bikar - London Loop")
        #expect(StravaService.title(Self.record("Sweet Spot 3x10", workout: "sweet-spot-3x10")) == "Bikar - Workout: Sweet Spot 3x10")
        #expect(StravaService.title(Self.record("Scratch race · London Loop")) == "Bikar - Scratch race: London Loop")
        #expect(StravaService.title(Self.record("Race · Cat B · Clapham Circuit")) == "Bikar - Race · Cat B: Clapham Circuit")
        #expect(StravaService.title(Self.record("Group ride · Hyde Park Loop")) == "Bikar - Group ride: Hyde Park Loop")
    }

    @Test func theUploadIsAFITFileNotATrainerRide() {
        let body = StravaService.multipart(boundary: "b", fields: ["data_type": "fit"], file: Data([1, 2]), fileName: "x.fit",
                                           contentType: "application/octet-stream")
        let text = String(decoding: body, as: UTF8.self)
        #expect(text.contains("Content-Type: application/octet-stream") && text.contains("name=\"data_type\"\r\n\r\nfit"))
    }

    // MARK: Screenshots

    @Test func threeShotsAreKeptFirstMiddleAndLast() {
        #expect(RideShots.pick([1, 2]) == [1, 2])
        #expect(RideShots.pick([1, 2, 3, 4, 5, 6, 7]) == [1, 4, 7])
        #expect(RideShots.pick([Int]()) == [])
    }

    @Test func shotsAreStoredWithTheirRideAndGoWithIt() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let id = UUID(), other = UUID()
        let when = Date(timeIntervalSince1970: 1_800_000_000)
        let shots = (0..<3).map { RideShots.Shot(jpeg: Data([0xFF, 0xD8, UInt8($0)]), at: when.addingTimeInterval(Double($0) * 60)) }
        #expect(RideShotStore.save(shots, for: id, in: folder).count == 3)
        RideShotStore.save(Array(shots.prefix(1)), for: other, in: folder)
        let urls = RideShotStore.urls(for: id, in: folder)
        #expect(urls.map(\.lastPathComponent) == ["\(id.uuidString)-1.jpg", "\(id.uuidString)-2.jpg", "\(id.uuidString)-3.jpg"])
        let date = try FileManager.default.attributesOfItem(atPath: urls[2].path)[.creationDate] as? Date
        #expect(date.map { abs($0.timeIntervalSince(when.addingTimeInterval(120))) < 1 } == true)
        RideShotStore.remove(id, in: folder)
        #expect(RideShotStore.urls(for: id, in: folder).isEmpty)
        #expect(RideShotStore.urls(for: other, in: folder).count == 1)
    }

    @Test func aShotIsAJPEGNoBiggerThan2048() throws {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 1600, height: 1200), format: {
            let f = UIGraphicsImageRendererFormat(); f.scale = 2; return f
        }()).image { ctx in UIColor.orange.setFill(); ctx.fill(CGRect(x: 0, y: 0, width: 1600, height: 1200)) }
        let jpeg = try #require(ScenePhoto(image: image).jpeg(longestSide: RideShots.longestSide))
        let back = try #require(UIImage(data: jpeg))
        #expect(back.size.width * back.scale == 2048 && back.size.height * back.scale == 1536)
    }
}

/// Just enough of a FIT reader to check what `FIT` writes: each data message's fields as integers, by field number.
struct FITReader {
    var messages: [(global: Int, fields: [Int: Int])] = []

    func count(of global: Int) -> Int { messages.filter { $0.global == global }.count }
    func all(_ global: Int) -> [[Int: Int]] { messages.filter { $0.global == global }.map(\.fields) }
    func first(_ global: Int) -> [Int: Int]? { all(global).first }

    struct Bad: Error {}

    static func read(_ data: Data) throws -> FITReader {
        let b = [UInt8](data)
        guard b.count >= 16, b[0] == 14 else { throw Bad() }
        let size = Int(b[4]) | Int(b[5]) << 8 | Int(b[6]) << 16 | Int(b[7]) << 24
        guard 14 + size + 2 == b.count else { throw Bad() }
        var i = 14
        var defs: [Int: (global: Int, fields: [(num: Int, size: Int, base: UInt8)])] = [:]
        var out = FITReader()
        while i < 14 + size {
            let h = b[i]; i += 1
            let local = Int(h & 0x0F)
            if h & 0x40 != 0 {
                let global = Int(b[i + 2]) | Int(b[i + 3]) << 8
                let n = Int(b[i + 4]); i += 5
                var fields: [(Int, Int, UInt8)] = []
                for _ in 0..<n { fields.append((Int(b[i]), Int(b[i + 1]), b[i + 2])); i += 3 }
                defs[local] = (global, fields)
            } else {
                guard let def = defs[local] else { throw Bad() }
                var values: [Int: Int] = [:]
                for f in def.fields {
                    var v = 0
                    for k in 0..<min(f.size, 8) { v |= Int(b[i + k]) << (8 * k) }
                    if f.base == 0x85 { v = Int(Int32(truncatingIfNeeded: v)) }
                    values[f.num] = v
                    i += f.size
                }
                out.messages.append((def.global, values))
            }
        }
        return out
    }
}
