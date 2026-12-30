import SwiftUI
import UIKit
import ImageIO
import BikarCore

/// What the window shows with no map open: the ways to start, and the maps you opened last.
struct WelcomeView: View {
    @Environment(Studio.self) private var studio
    @Environment(Library.self) private var library

    private let columns = [GridItem(.adaptive(minimum: 180, maximum: 240), spacing: 16)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                HStack(spacing: 18) {
                    Image("WelcomeIcon")
                        .resizable()
                        .frame(width: 84, height: 84)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Bikar Maps").font(.largeTitle.weight(.bold))
                        Text("Make maps for Bikar from a ride you've recorded, change any map, test riders' maps, and race your friends on them.")
                            .font(.title3).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                HStack(alignment: .top, spacing: 16) {
                    StartCard(title: "New Map from GPX…", symbol: "point.topleft.down.to.point.bottomright.curvepath",
                              detail: "Start from a ride you've recorded. The roads, heights, buildings, trees and water come from OpenStreetMap.",
                              shortcut: "⌘N", prominent: true) { studio.showingNewFromGPX = true }
                    StartCard(title: "New Blank Map…", symbol: "doc.badge.plus",
                              detail: "A loop through the countryside with a climb and a sprint, to shape as you like.",
                              shortcut: "⇧⌘N") { studio.showingNewMap = true }
                    StartCard(title: "Open a Map…", symbol: "folder",
                              detail: "A rider's .bikarwad to test, or a map's folder. You can also drop one anywhere in this window.",
                              shortcut: "⌘O") { studio.showingOpenPanel = true }
                }

                if !library.recent.isEmpty {
                    section("Recent Maps", Array(library.recent.prefix(8)))
                }
                let others = library.builtIn + library.examples
                if !others.isEmpty {
                    section(library.recent.isEmpty ? "Look Round Bikar's Maps" : "Bikar's Maps", others.filter { e in !library.recent.contains(e) })
                }
            }
            .padding(.horizontal, 40).padding(.vertical, 36)
            .frame(maxWidth: 1000, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Bikar Maps")
    }

    @ViewBuilder
    private func section(_ title: String, _ entries: [Library.Entry]) -> some View {
        if !entries.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text(title).font(.title2.weight(.semibold))
                LazyVGrid(columns: columns, alignment: .leading, spacing: 16) {
                    ForEach(entries) { e in LibraryMapCard(entry: e) }
                }
            }
        }
    }
}

/// One of the welcome screen's ways to start.
private struct StartCard: View {
    let title: String
    let symbol: String
    let detail: String
    let shortcut: String
    var prominent = false
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 26, weight: .medium))
                    .foregroundStyle(prominent ? Color.white : Color.accentColor)
                    .frame(width: 48, height: 48)
                    .background(prominent ? Color.accentColor : Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 11))
                HStack(alignment: .firstTextBaseline) {
                    Text(title).font(.headline)
                    Spacer()
                    Text(shortcut).font(.callout).foregroundStyle(.tertiary)
                }
                Text(detail).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 168, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 14).fill(Color(uiColor: .secondarySystemBackground)))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(prominent ? Color.accentColor.opacity(0.7) : Color.primary.opacity(hover ? 0.18 : 0.08),
                                                                       lineWidth: prominent ? 2 : 1))
            .contentShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

/// A map on the welcome screen: its picture (its card's, or its route drawn), its name and what it is.
struct LibraryMapCard: View {
    let entry: Library.Entry
    @Environment(Studio.self) private var studio
    @State private var hover = false

    var body: some View {
        Button { studio.open(entry) } label: {
            VStack(alignment: .leading, spacing: 8) {
                LibraryThumbnail(entry: entry)
                    .frame(height: 120)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(hover ? 0.3 : 0.1)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.name).font(.headline).lineLimit(1)
                    Label(kindText, systemImage: entry.symbol).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                .padding(.horizontal, 2)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .contextMenu { EntryMenu(entry: entry) }
        .help(entry.kind == .mine ? Library.displayPath(entry.location) : kindText)
    }

    private var kindText: String {
        switch entry.kind {
        case .mine: "My map"
        case .builtIn: "Bikar's own · read-only"
        case .example: "Example · read-only"
        case .opened: entry.isEditable ? "Opened folder" : "Opened file · read-only"
        }
    }
}

/// A map's picture: its card picture (preview.png) if it has one, otherwise its first route drawn over its country's
/// colour. Read off the main thread, once.
struct LibraryThumbnail: View {
    let entry: Library.Entry
    @State private var look: Thumbnails.Look?

    var body: some View {
        ZStack {
            switch look {
            case .picture(let image)?:
                Image(uiImage: image).resizable().aspectRatio(contentMode: .fill)
            case .route(let points, let colour)?:
                LinearGradient(colors: [Color(hex: colour).opacity(0.55), Color(hex: colour).opacity(0.25)], startPoint: .top, endPoint: .bottom)
                LibraryRouteShape(points: points)
                    .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                    .padding(16)
            case nil:
                Color(uiColor: .tertiarySystemFill)
                Image(systemName: entry.symbol).font(.largeTitle).foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity)
        .task(id: entry.id) { look = await Thumbnails.look(for: entry) }
    }
}

/// A route's points, fitted into the space it's given (north up), drawn smooth.
struct LibraryRouteShape: Shape {
    let points: [SIMD2<Double>]
    func path(in rect: CGRect) -> Path {
        guard points.count > 2 else { return Path() }
        let xs = points.map(\.x), ys = points.map(\.y)
        let minX = xs.min()!, maxX = xs.max()!, minY = ys.min()!, maxY = ys.max()!
        let span = max(maxX - minX, maxY - minY, 1)
        let s = min(rect.width, rect.height) / span
        let ox = rect.midX - (minX + maxX) / 2 * s, oy = rect.midY - (minY + maxY) / 2 * s
        let p = points.map { CGPoint(x: ox + $0.x * s, y: oy + $0.y * s) }
        var path = Path()
        let n = p.count
        func mid(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
        path.move(to: mid(p[n - 1], p[0]))
        for i in 0..<n { path.addQuadCurve(to: mid(p[i], p[(i + 1) % n]), control: p[i]) }
        path.closeSubpath()
        return path
    }
}

/// The library's pictures, read once and kept.
@MainActor enum Thumbnails {
    enum Look: Sendable {
        case picture(UIImage)
        case route([SIMD2<Double>], UInt32)
    }

    private static var cache: [String: Look] = [:]

    static func look(for entry: Library.Entry) async -> Look? {
        if let have = cache[entry.id] { return have }
        let source: URL?
        switch entry.kind {
        case .builtIn: source = BuiltInPacks.locate()?.appendingPathComponent(entry.location)
        default: source = URL(fileURLWithPath: entry.location)
        }
        guard let source else { return nil }
        let look = await Task.detached(priority: .utility) { () -> Look? in
            // Its card picture, or else its drawn map, as a small picture (read at thumbnail size, however big it is).
            let pictures = ["preview.png", "chart.png", "chart.jpg"]
            var files: [String: Data] = [:]
            if Library.isFolder(source) {
                for name in pictures + [MapWad.mapEntry] {
                    if let d = try? Data(contentsOf: source.appendingPathComponent(name)) { files[name] = d }
                }
            } else if let wad = try? MapWad.read(contentsOf: source) {
                files = wad.files
            }
            for name in pictures {
                if let d = files[name], let image = Thumbnails.small(d) { return .picture(image) }
            }
            var warnings: [MapIssue] = []
            guard let d = files[MapWad.mapEntry], let file = try? MapFile(data: d, warnings: &warnings),
                  let route = file.routes.first else { return nil }
            // The country most of the map is.
            var area: [String: Double] = [:]
            for r in file.world.regions { area[r.biome, default: 0] += r.radius * r.radius }
            let biome = area.max(by: { $0.value < $1.value })?.key ?? "village"
            return .route(route.points, Thumbnails.colour(biome))
        }.value
        if let look { cache[entry.id] = look }
        return look
    }

    /// A picture (PNG or JPEG) read at thumbnail size.
    nonisolated static func small(_ data: Data) -> UIImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                                                   kCGImageSourceThumbnailMaxPixelSize: 480,
                                                                   kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary)
        else { return nil }
        return UIImage(cgImage: cg)
    }

    /// A country's colour, for a map without a picture.
    nonisolated static func colour(_ biome: String) -> UInt32 {
        switch biome {
        case "coast": 0x3FA7C9
        case "forest": 0x3E7D3A
        case "desert": 0xD9A55B
        case "alpine": 0x6F8F5E
        case "snow": 0xBFD3E6
        case "city": 0x8A8F99
        case "grid": 0x6A2BD0
        case "mars": 0xC0562E
        default: 0x7BAF4F
        }
    }
}
