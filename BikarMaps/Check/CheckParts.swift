import SwiftUI
import UIKit
import ImageIO
import Charts
import BikarCore

// Small pieces Check's tabs share: a card, a picture's thumbnail, a route's profile and sketch, a text view for big
// files, a copy button.

/// A rounded panel with a heading, as Check's tabs lay their parts out.
struct CheckCard<Content: View>: View {
    var title: String
    var symbol: String?
    var trailing: AnyView?
    @ViewBuilder var content: Content

    init(_ title: String, symbol: String? = nil, trailing: AnyView? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.symbol = symbol
        self.trailing = trailing
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                if let symbol { Label(title, systemImage: symbol).font(.headline) } else { Text(title).font(.headline) }
                Spacer()
                if let trailing { trailing }
            }
            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(uiColor: .secondarySystemBackground)))
    }
}

/// Bytes for people: "512 KB", "12.4 MB".
func bytesText(_ n: Int) -> String {
    ByteCountFormatter.string(fromByteCount: Int64(n), countStyle: .memory)
}

/// Copies a string, and says so for a moment.
struct CopyButton: View {
    var text: String
    var label = "Copy"
    @State private var copied = false

    var body: some View {
        Button {
            UIPasteboard.general.string = text
            copied = true
            Task { try? await Task.sleep(for: .seconds(1.5)); copied = false }
        } label: {
            Label(copied ? "Copied" : label, systemImage: copied ? "checkmark" : "doc.on.doc")
        }
        .help("Copy to the clipboard")
    }
}

// MARK: - Pictures

/// A picture's thumbnail, decoded off the main thread at no more than `maxPixel` a side. Small pictures (pixel art) are
/// drawn with hard pixels; transparent parts show a chequerboard.
struct PictureThumb: View {
    var data: Data
    var key: String
    var maxPixel: Int = 256
    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        ZStack {
            Checkerboard().opacity(0.5)
            if let image {
                let small = max(image.size.width, image.size.height) <= 256
                Image(uiImage: image)
                    .resizable()
                    .interpolation(small ? .none : .medium)
                    .aspectRatio(contentMode: .fit)
            } else if failed {
                Image(systemName: "photo.badge.exclamationmark").font(.title).foregroundStyle(.secondary)
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .task(id: key) {
            let d = data, m = maxPixel
            let decoded = await Task.detached(priority: .utility) { thumbnail(d, maxPixel: m).map(DecodedImage.init) }.value
            if let decoded { image = UIImage(cgImage: decoded.image) } else { failed = true }
        }
    }
}

/// A decoded picture, handed from the thread that decoded it (a CGImage is immutable).
struct DecodedImage: @unchecked Sendable {
    let image: CGImage
}

/// A picture decoded at most `maxPixel` a side (ImageIO, so a big texture isn't decoded in full).
func thumbnail(_ data: Data, maxPixel: Int) -> CGImage? {
    guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    let opts: [CFString: Any] = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceShouldCacheImmediately: true,
    ]
    return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
}

/// Grey squares behind a picture, so its transparent parts show.
struct Checkerboard: View {
    var size: CGFloat = 8
    var body: some View {
        Canvas { ctx, s in
            let cols = Int(s.width / size) + 1, rows = Int(s.height / size) + 1
            for r in 0..<rows {
                for c in 0..<cols where (r + c) % 2 == 0 {
                    ctx.fill(Path(CGRect(x: CGFloat(c) * size, y: CGFloat(r) * size, width: size, height: size)), with: .color(.gray.opacity(0.35)))
                }
            }
        }
    }
}

/// A picture as big as the window allows, with its facts.
struct PictureSheet: View {
    var picture: ReviewPicture
    var data: Data
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading) {
                    Text(picture.path).font(.headline)
                    Text("\(picture.kind.rawValue) · \(picture.width) × \(picture.height) px · \(bytesText(picture.bytes))")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            PictureThumb(data: data, key: picture.path + "-big", maxPixel: 2048)
                .frame(minWidth: 480, idealWidth: 720, maxWidth: .infinity, minHeight: 360, idealHeight: 560, maxHeight: .infinity)
            Text(picture.usedIn.isEmpty ? (picture.kind == .texture ? "Nothing in the map uses it." : "") : "Used by " + picture.usedIn.joined(separator: ", "))
                .font(.callout).foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(minWidth: 560, minHeight: 480)
    }
}

// MARK: - Routes

/// A lap's heights at evenly spaced places.
func profileSamples(_ lap: MapLap, count: Int = 240) -> [(km: Double, height: Double)] {
    let length = lap.length
    guard length > 0 else { return [] }
    let h0 = lap.course.elevation(at: 0)
    return (0...count).map { i in
        let d = Double(i) / Double(count) * length
        return (d / 1000, lap.design.startHeight + lap.course.elevation(at: d) - h0)
    }
}

/// A route's profile: its heights round the lap, its climbs and sprints marked.
struct ProfileChart: View {
    var lap: MapLap
    var body: some View {
        let samples = profileSamples(lap)
        let lo = samples.map(\.height).min() ?? 0, hi = samples.map(\.height).max() ?? 1
        let pad = max((hi - lo) * 0.15, 5)
        Chart {
            ForEach(lap.segments, id: \.id) { s in
                RectangleMark(xStart: .value("From", s.start / 1000), xEnd: .value("To", s.end / 1000))
                    .foregroundStyle((s.kind == .kom ? Color.red : Color.green).opacity(0.13))
            }
            ForEach(Array(samples.enumerated()), id: \.offset) { _, s in
                AreaMark(x: .value("km", s.km), yStart: .value("Base", lo - pad), yEnd: .value("Height", s.height))
                    .foregroundStyle(LinearGradient(colors: [Color.accentColor.opacity(0.45), Color.accentColor.opacity(0.08)], startPoint: .top, endPoint: .bottom))
                LineMark(x: .value("km", s.km), y: .value("Height", s.height))
                    .foregroundStyle(Color.accentColor)
                    .lineStyle(StrokeStyle(lineWidth: 1.5))
            }
        }
        .chartYScale(domain: (lo - pad)...(hi + pad))
        .chartXAxisLabel("km")
        .chartYAxisLabel("m")
    }
}

/// A route's road from above, fitted to its frame (north up).
struct RouteSketch: View {
    var lap: MapLap
    var body: some View {
        Canvas { ctx, size in
            let pts = lap.drawn.pts
            guard pts.count > 1 else { return }
            let xs = pts.map(\.x), ys = pts.map(\.y)
            let minX = xs.min()!, maxX = xs.max()!, minY = ys.min()!, maxY = ys.max()!
            let span = max(maxX - minX, maxY - minY, 1e-9)
            let scale = Double(min(size.width, size.height) - 12) / span
            let ox = (Double(size.width) - (maxX - minX) * scale) / 2, oy = (Double(size.height) - (maxY - minY) * scale) / 2
            func p(_ v: SIMD2<Double>) -> CGPoint { CGPoint(x: ox + (v.x - minX) * scale, y: oy + (v.y - minY) * scale) }
            var path = Path()
            path.move(to: p(pts[0]))
            for v in pts.dropFirst() { path.addLine(to: p(v)) }
            path.closeSubpath()
            ctx.stroke(path, with: .color(.accentColor), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            let start = p(RouteDesign.point(lap.drawn, at: 0))
            ctx.fill(Path(ellipseIn: CGRect(x: start.x - 4, y: start.y - 4, width: 8, height: 8)), with: .color(.primary))
        }
    }
}

// MARK: - Text

/// A read-only, selectable, scrolling text view that copes with big files (map.json can be megabytes).
struct FileTextView: UIViewRepresentable {
    var text: String

    func makeUIView(context: Context) -> UITextView {
        let v = UITextView()
        v.isEditable = false
        v.isSelectable = true
        v.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        v.backgroundColor = .clear
        v.textContainerInset = UIEdgeInsets(top: 10, left: 8, bottom: 10, right: 8)
        v.text = text
        return v
    }

    func updateUIView(_ v: UITextView, context: Context) {
        if v.text != text {
            v.text = text
            v.setContentOffset(.zero, animated: false)
        }
    }
}

/// A Mac-style tick box for a toggle.
struct TickBox: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: configuration.isOn ? "checkmark.square.fill" : "square")
                    .foregroundStyle(configuration.isOn ? Color.accentColor : Color.secondary)
                configuration.label
            }
        }
        .buttonStyle(.plain)
    }
}
