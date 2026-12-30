import Foundation
import Observation
import CoreGraphics
import ImageIO
import MapKit
import UIKit
import simd
import BikarCore

/// What's drawn under Plan's map: an Apple map of the real place (maps with `world.geo`), the map's own drawn picture
/// (chart.json's), its ground's heights shaded (heights.png), or plain country coloured by the regions. Apple's imagery
/// is only ever shown here, in the editor: nothing of it goes into the map.
enum UnderlayKind: String, CaseIterable, Identifiable, Sendable {
    case appleMap, satellite, chart, terrain, plain
    var id: String { rawValue }
    var title: String {
        switch self {
        case .appleMap: "Apple Map"
        case .satellite: "Satellite"
        case .chart: "The Map's Drawn Picture"
        case .terrain: "Ground Heights"
        case .plain: "Plain Country"
        }
    }
    var symbol: String {
        switch self {
        case .appleMap: "map"
        case .satellite: "globe.americas"
        case .chart: "photo"
        case .terrain: "mountain.2"
        case .plain: "square.dashed"
        }
    }
}

/// A picture laid on the map: `image` covers `rect` (the map's metres, x east and y south, top-left first).
struct UnderlayTile: @unchecked Sendable {
    var image: CGImage
    var rect: CGRect
}

@MainActor @Observable
final class PlanUnderlay {
    private(set) var kind: UnderlayKind = .plain
    private(set) var available: [UnderlayKind] = [.plain]
    /// The pictures to draw, bottom first (the whole box, then a sharper one of where you're looking).
    private(set) var tiles: [UnderlayTile] = []
    private(set) var detail: [UnderlayTile] = []
    private(set) var busy = false
    /// Why an underlay isn't there ("no internet connection"), for the menu.
    private(set) var problem: String?
    /// How strongly it's drawn (0–1).
    var opacity: Double = 0.85

    private var geo: SIMD2<Double>?
    private var box = PlanDoc.Box(origin: .zero, size: 1)
    private var chartKey: String?
    private var gridKey: String?
    private var loadTask: Task<Void, Never>?
    private var detailTask: Task<Void, Never>?
    private var chosen = false
    private var dark = false

    /// Picks what the map can have, and the first of them in this order unless the maker chose: an Apple map
    /// for a real place, the map's drawn picture, its ground heights, plain country.
    func configure(doc: PlanDoc, project: MapProject, dark: Bool) {
        var a: [UnderlayKind] = []
        if doc.geo != nil { a += [.appleMap, .satellite] }
        if let pic = doc.chartPicture, project.data(pic) != nil { a.append(.chart) }
        if doc.heightGrid != nil, project.data(HeightGrid.fileName) != nil { a.append(.terrain) }
        a.append(.plain)
        let changed = a != available || geo != doc.geo || box != doc.box || self.dark != dark
            || chartKey != doc.chartPicture.flatMap { project.data($0).map { "\($0.count)" } }
            || gridKey != (project.data(HeightGrid.fileName).map { "\($0.count)" })
        available = a
        geo = doc.geo
        box = doc.box
        self.dark = dark
        guard changed || tiles.isEmpty && kind != .plain else { return }
        chartKey = doc.chartPicture.flatMap { project.data($0).map { "\($0.count)" } }
        gridKey = project.data(HeightGrid.fileName).map { "\($0.count)" }
        if !chosen || !a.contains(kind) {
            kind = Self.remembered(project) ?? a.first ?? .plain
            if !a.contains(kind) { kind = a.first ?? .plain }
        }
        load(doc: doc, project: project)
    }

    func choose(_ k: UnderlayKind, doc: PlanDoc, project: MapProject) {
        chosen = true
        kind = k
        UserDefaults.standard.set(k.rawValue, forKey: "plan-underlay-\(project.planKey)")
        load(doc: doc, project: project)
    }

    private static func remembered(_ project: MapProject) -> UnderlayKind? {
        UserDefaults.standard.string(forKey: "plan-underlay-\(project.planKey)").flatMap(UnderlayKind.init(rawValue:))
    }

    private func load(doc: PlanDoc, project: MapProject) {
        loadTask?.cancel()
        detailTask?.cancel()
        tiles = []
        detail = []
        problem = nil
        let box = doc.box
        switch kind {
        case .plain:
            busy = false
        case .chart:
            guard let pic = doc.chartPicture, let data = project.data(pic) else { return }
            busy = true
            loadTask = Task { [weak self] in
                let image = await Task.detached(priority: .userInitiated) { Self.decode(data, maxSide: 4096) }.value
                guard !Task.isCancelled, let self else { return }
                self.busy = false
                if let image {
                    self.tiles = [UnderlayTile(image: image, rect: CGRect(x: box.origin.x, y: box.origin.y, width: box.size, height: box.size))]
                } else {
                    self.problem = "The drawn picture couldn't be read."
                }
            }
        case .terrain:
            guard let base = doc.heightGrid, let data = project.data(HeightGrid.fileName) else { return }
            busy = true
            let dark = self.dark
            loadTask = Task { [weak self] in
                let tile = await Task.detached(priority: .userInitiated) { Self.shade(base: base, png: data, dark: dark) }.value
                guard !Task.isCancelled, let self else { return }
                self.busy = false
                if let tile { self.tiles = [tile] } else { self.problem = "The ground's heights couldn't be read." }
            }
        case .appleMap, .satellite:
            guard let geo = doc.geo else { return }
            busy = true
            let pad = box.size * 0.25
            let rect = CGRect(x: box.origin.x - pad, y: box.origin.y - pad, width: box.size + 2 * pad, height: box.size + 2 * pad)
            let kind = self.kind, dark = self.dark
            loadTask = Task { [weak self] in
                let result = await Self.snapshot(geo: geo, rect: rect, pixels: 3072, kind: kind, dark: dark)
                guard !Task.isCancelled, let self else { return }
                self.busy = false
                switch result {
                case .success(let t):
                    // A made-up place at sea (Velora's) shows Apple's open ocean and nothing else: go on to the next.
                    if !t.isEmpty, Self.seaShare(t.map(\.image)) > 0.9 {
                        self.problem = "Apple's map shows only open sea here: this map's place on the Earth is made up."
                        if !self.chosen, let next = self.available.first(where: { $0 != .appleMap && $0 != .satellite }) {
                            self.kind = next
                            // Next time, start from it.
                            UserDefaults.standard.set(next.rawValue, forKey: "plan-underlay-\(project.planKey)")
                            self.load(doc: doc, project: project)
                            self.problem = "Apple's map shows only open sea here: this map's place on the Earth is made up."
                        } else {
                            self.tiles = t
                        }
                    } else {
                        self.tiles = t
                    }
                case .failure(let e): self.problem = e.message
                }
            }
        }
    }

    /// Asks for a sharper Apple map of what's in view (metres), once the view has settled.
    func refine(visible: CGRect, pixelsAcross: Double) {
        guard kind == .appleMap || kind == .satellite, let geo, !tiles.isEmpty else { return }
        let whole = box.size * 1.5
        // The whole-box picture is 3,072 pixels across 1.5 boxes: sharp enough until the view wants more than that.
        guard pixelsAcross / visible.width > 3072 / whole * 1.4 else {
            if !detail.isEmpty { detail = [] }
            return
        }
        if let d = detail.first?.rect, d.contains(visible), (detail.first.map { Double($0.image.width) / $0.rect.width } ?? 0) >= pixelsAcross / visible.width * 0.8 {
            return
        }
        detailTask?.cancel()
        let kind = self.kind, dark = self.dark
        let rect = visible.insetBy(dx: -visible.width * 0.25, dy: -visible.height * 0.25)
        let px = min(max(pixelsAcross * 1.5, 512), 3072)
        detailTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            let result = await Self.snapshot(geo: geo, rect: rect, pixels: px, kind: kind, dark: dark)
            guard !Task.isCancelled, let self, case .success(let t) = result else { return }
            self.detail = t
        }
    }

    // MARK: Making the pictures

    nonisolated static func decode(_ data: Data, maxSide: Int) -> CGImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxSide,
            kCGImageSourceCreateThumbnailWithTransform: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
    }

    /// The ground's heights as a shaded relief: the sea in blues by depth, the land from green through brown to snow,
    /// lit from the north-west.
    nonisolated static func shade(base: MapFile.TerrainBase, png: Data, dark: Bool) -> UnderlayTile? {
        guard let grid = try? HeightGrid(base, png: png) else { return nil }
        let step = max(1, max(grid.width, grid.height) / 2048)
        let w = grid.width / step, h = grid.height / step
        guard w > 1, h > 1 else { return nil }
        var px = [UInt8](repeating: 255, count: w * h * 4)
        let span = max(grid.high - grid.low, 1)
        func height(_ i: Int, _ j: Int) -> Double {
            let ii = min(max(i, 0), w - 1) * step, jj = min(max(j, 0), h - 1) * step
            return grid.low + span * Double(grid.samples[jj * grid.width + ii]) / 65535
        }
        let top = max(grid.high, 1)
        for j in 0..<h {
            for i in 0..<w {
                let z = height(i, j)
                let dx = (height(i + 1, j) - height(i - 1, j)) / (2 * grid.cell * Double(step))
                let dy = (height(i, j + 1) - height(i, j - 1)) / (2 * grid.cell * Double(step))
                // Light from the north-west, above.
                let n = simd_normalize(SIMD3(-dx * 2, -dy * 2, 1))
                let light = max(0.35, simd_dot(n, simd_normalize(SIMD3(-0.6, -0.6, 0.7))))
                var c: SIMD3<Double>
                if z < 0 {
                    let d = min(-z / 60, 1)
                    c = SIMD3(0.62, 0.82, 0.92) * (1 - d) + SIMD3(0.18, 0.40, 0.62) * d
                } else {
                    let t = min(z / top, 1)
                    let stops: [(Double, SIMD3<Double>)] = [(0, SIMD3(0.56, 0.72, 0.45)), (0.35, SIMD3(0.72, 0.70, 0.48)),
                                                             (0.7, SIMD3(0.62, 0.52, 0.42)), (1, SIMD3(0.96, 0.96, 0.97))]
                    var k = 0
                    while k < stops.count - 2 && t > stops[k + 1].0 { k += 1 }
                    let f = (t - stops[k].0) / max(stops[k + 1].0 - stops[k].0, 1e-6)
                    c = stops[k].1 * (1 - f) + stops[k + 1].1 * f
                    c *= light * 1.15
                }
                if dark { c *= 0.62 }
                let o = (j * w + i) * 4
                px[o] = UInt8(min(max(c.x, 0), 1) * 255)
                px[o + 1] = UInt8(min(max(c.y, 0), 1) * 255)
                px[o + 2] = UInt8(min(max(c.z, 0), 1) * 255)
            }
        }
        guard let provider = CGDataProvider(data: Data(px) as CFData),
              let image = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return nil }
        let cell = grid.cell * Double(step)
        return UnderlayTile(image: image, rect: CGRect(x: grid.origin.x - cell / 2, y: grid.origin.y - cell / 2,
                                                       width: Double(w) * cell, height: Double(h) * cell))
    }

    struct SnapshotError: Error { var message: String }

    /// How much of a set of pictures is the one colour most of it is (Apple's map of open sea is all one blue, but for
    /// an ocean's name and Apple's mark).
    nonisolated static func seaShare(_ images: [CGImage]) -> Double {
        let n = 16
        var all: [SIMD3<Int>] = []
        for image in images {
            var px = [UInt8](repeating: 0, count: n * n * 4)
            guard let ctx = CGContext(data: &px, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { continue }
            ctx.interpolationQuality = .none
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: n, height: n))
            for k in 0..<(n * n) { all.append(SIMD3(Int(px[k * 4]), Int(px[k * 4 + 1]), Int(px[k * 4 + 2]))) }
        }
        guard !all.isEmpty else { return 0 }
        var counts: [SIMD3<Int>: Int] = [:]
        for c in all { counts[c / 8, default: 0] += 1 }
        guard let top = counts.max(by: { $0.value < $1.value })?.key else { return 0 }
        let mid = top &* 8 &+ 4
        // Water is blue; a country of one colour (a forest, a desert) isn't the sea.
        guard mid.z > mid.x + 16, mid.z >= mid.y else { return 0 }
        let near = all.filter { abs($0.x - mid.x) <= 14 && abs($0.y - mid.y) <= 14 && abs($0.z - mid.z) <= 14 }.count
        return Double(near) / Double(all.count)
    }

    /// Whether a picture is all one colour.
    nonisolated static func isUniform(_ image: CGImage) -> Bool {
        let n = 12
        var px = [UInt8](repeating: 0, count: n * n * 4)
        guard let ctx = CGContext(data: &px, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
        ctx.interpolationQuality = .low
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: n, height: n))
        var lo = [255, 255, 255], hi = [0, 0, 0]
        for k in 0..<(n * n) {
            for c in 0..<3 {
                let v = Int(px[k * 4 + c])
                lo[c] = min(lo[c], v)
                hi[c] = max(hi[c], v)
            }
        }
        return (0..<3).allSatisfy { hi[$0] - lo[$0] < 10 }
    }

    /// An Apple map of `rect` (the map's metres round `geo`), cut into strips so its Mercator rows land on the map's
    /// flat metres (each strip's top and bottom placed exactly).
    static func snapshot(geo: SIMD2<Double>, rect: CGRect, pixels: Double, kind: UnderlayKind, dark: Bool) async -> Result<[UnderlayTile], SnapshotError> {
        let lat0 = geo.x, lon0 = geo.y
        let kLat = 110_574.0, kLon = 111_320.0 * cos(lat0 * .pi / 180)
        func lat(_ south: Double) -> Double { lat0 - south / kLat }
        func lon(_ east: Double) -> Double { lon0 + east / kLon }
        let north = lat(rect.minY), southLat = lat(rect.maxY), west = lon(rect.minX), east = lon(rect.maxX)
        guard abs(north) < 85, abs(southLat) < 85 else { return .failure(SnapshotError(message: "Apple's map doesn't reach this far north or south.")) }
        guard abs(west) <= 360, abs(east) <= 360 else { return .failure(SnapshotError(message: "This map's place on the Earth isn't one.")) }
        let opts = MKMapSnapshotter.Options()
        let mr = MKMapRect(coordinates: [CLLocationCoordinate2D(latitude: north, longitude: west), CLLocationCoordinate2D(latitude: southLat, longitude: east)])
        opts.mapRect = mr
        let aspect = mr.size.height / max(mr.size.width, 1)
        let side = pixels / 2
        opts.size = aspect > 1 ? CGSize(width: side / aspect, height: side) : CGSize(width: side, height: side * aspect)
        opts.scale = 2
        opts.mapType = kind == .satellite ? .satellite : .standard
        opts.pointOfInterestFilter = .excludingAll
        opts.traitCollection = UITraitCollection(userInterfaceStyle: dark ? .dark : .light)
        let snapshotter = MKMapSnapshotter(options: opts)
        let shot: MKMapSnapshotter.Snapshot
        do {
            shot = try await snapshotter.start()
        } catch {
            return .failure(SnapshotError(message: "Apple's map couldn't be loaded (\(error.localizedDescription)). Check the internet connection."))
        }
        guard let image = shot.image.cgImage else { return .failure(SnapshotError(message: "Apple's map came back empty.")) }
        let scale = Double(image.height) / Double(shot.image.size.height)
        func pixelY(_ south: Double) -> Double { Double(shot.point(for: CLLocationCoordinate2D(latitude: lat(south), longitude: lon0)).y) * scale }
        func pixelX(_ eastM: Double) -> Double { Double(shot.point(for: CLLocationCoordinate2D(latitude: lat0, longitude: lon(eastM))).x) * scale }
        let x0 = pixelX(rect.minX), x1 = pixelX(rect.maxX)
        var tiles: [UnderlayTile] = []
        let strips = 32
        for k in 0..<strips {
            let s0 = rect.minY + rect.height * Double(k) / Double(strips)
            let s1 = rect.minY + rect.height * Double(k + 1) / Double(strips)
            let y0 = pixelY(s0), y1 = pixelY(s1)
            let crop = CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0).integral
            guard let piece = image.cropping(to: crop) else { continue }
            // The crop is rounded to whole pixels: place the strip where those pixels really are.
            let m0 = s0 + (crop.minY - y0) / max(y1 - y0, 1e-6) * (s1 - s0)
            let m1 = s0 + (crop.maxY - y0) / max(y1 - y0, 1e-6) * (s1 - s0)
            let e0 = rect.minX + (crop.minX - x0) / max(x1 - x0, 1e-6) * rect.width
            let e1 = rect.minX + (crop.maxX - x0) / max(x1 - x0, 1e-6) * rect.width
            tiles.append(UnderlayTile(image: piece, rect: CGRect(x: e0, y: m0, width: e1 - e0, height: m1 - m0)))
        }
        return .success(tiles)
    }
}

extension MapProject {
    /// A key for remembering Plan's choices for this map (its folder, its pack, or its file).
    var planKey: String {
        switch source {
        case .folder(let u), .file(let u): u.lastPathComponent
        case .builtIn(let p): "builtin-" + p
        }
    }
}

private extension MKMapRect {
    init(coordinates: [CLLocationCoordinate2D]) {
        let pts = coordinates.map(MKMapPoint.init)
        let xs = pts.map(\.x), ys = pts.map(\.y)
        self.init(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
    }
}
