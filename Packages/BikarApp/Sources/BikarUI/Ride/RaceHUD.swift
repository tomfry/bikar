import SwiftUI
import BikarCore
import BikarEngine
import BikarApp

// MARK: - Toasts

/// Notices stacked under the top bar: power-ups, records, jerseys.
struct ToastStack: View {
    let engine: RideEngine
    /// Smaller, for a narrow column beside the road on a phone.
    var compact = false
    /// The most shown at once, the newest first to stay.
    var most = 3

    var body: some View {
        VStack(spacing: 6) {
            ForEach(engine.toasts.suffix(most)) { t in
                HStack(spacing: 10) {
                    Image(systemName: t.symbol).font(.system(size: 16, weight: .bold)).foregroundStyle(Color(hex: t.colorHex))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(t.title).font(Theme.mono(compact ? 12 : 14, .black)).foregroundStyle(.white).lineLimit(compact ? 3 : 2).fixedSize(horizontal: false, vertical: true)
                        if let d = t.detail { Text(d).font(Theme.body(compact ? 12 : 13, .medium)).foregroundStyle(Theme.glassLabel).fixedSize(horizontal: false, vertical: true) }
                    }
                    Spacer(minLength: 0)
                    CloseX(label: tr("Close notice", comment: "VoiceOver: the button that closes a notice on the ride screen.")) { engine.dismissToast(t.id) }
                        .padding(.vertical, -10)
                        .padding(.trailing, -8)
                }
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: compact ? 16 : 24).fill(Theme.glass))
                .overlay(RoundedRectangle(cornerRadius: compact ? 16 : 24).strokeBorder(Color(hex: t.colorHex).opacity(0.8), lineWidth: 1.2))
                .shadow(color: Color(hex: t.colorHex).opacity(0.4), radius: 8)
                .transition(.calm(.move(edge: .top).combined(with: .opacity)))
            }
        }
        .hudPanel("toasts")
        .animation(.spring(duration: 0.4), value: engine.toasts.map(\.id))
    }
}

// MARK: - Segments

/// Live timer on a KOM or sprint, against your best and the fastest rival; then the result for a moment.
struct SegmentCard: View {
    let engine: RideEngine
    var compact = false

    var body: some View {
        if let a = engine.activeSegment, engine.phase == .racing || (engine.phase == .riding && engine.mode == .justRide) {
            let t = max(engine.segmentClock - a.startTime, 0)
            let kom = a.seg.kind == .kom
            let color = kom ? Theme.orange : Theme.lime
            let pb = engine.segmentBestTime(a.seg.id)
            HStack(spacing: 10) {
                Image(systemName: kom ? "mountain.2.fill" : "bolt.fill").font(.system(size: 18, weight: .black)).foregroundStyle(color)
                VStack(alignment: .leading, spacing: 1) {
                    Text(kom ? tr("KOM · \(a.seg.name.uppercased())", comment: "Segment card: a timed climb (King of the Mountains), then its name. Short.")
                             : tr("SPRINT · \(a.seg.name.uppercased())", comment: "Segment card: a timed sprint, then its name. Short.")).font(Theme.mono(compact ? 10 : 11, .heavy)).foregroundStyle(color).lineLimit(2)
                    Text(pb.map { tr("PB \(Format.clock($0))", comment: "Segment card: your personal best (PB) time on this climb or sprint. Short.") }
                         ?? tr("No time yet · set one", comment: "Segment card: you have no time on this climb or sprint yet."))
                        .font(Theme.body(11, .medium)).foregroundStyle(Theme.glassLabel).lineLimit(2)
                }
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 0) {
                    Text(Format.clock(t)).font(Theme.mono(compact ? 20 : 24, .black)).monospacedDigit().foregroundStyle(.white)
                    if let pb {
                        let diff = t - pb
                        Text(diff <= 0 ? "ON PACE" : "+\(Int(diff))s").font(Theme.mono(9, .heavy)).foregroundStyle(diff <= 0 ? Theme.lime : Theme.magenta)
                    }
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 14).fill(Theme.glass))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(color.opacity(0.7), lineWidth: 1.5))
            .transition(.calm(.move(edge: .bottom).combined(with: .opacity)))
        } else if let last = engine.lastSegmentResult, engine.elapsed - last.at < 7 {
            let r = last.result
            let color = r.isPB ? Theme.yellow : Theme.cyan
            HStack(spacing: 10) {
                Image(systemName: r.kind == .kom ? "mountain.2.fill" : "bolt.fill").foregroundStyle(color)
                Text(r.kind == .kom ? tr("KOM \(Format.clock(r.time))", comment: "Segment result: your time on a timed climb (King of the Mountains). Short.")
                     : tr("SPRINT \(Format.clock(r.time))", comment: "Segment result: your time on a timed sprint. Short.")).font(Theme.mono(14, .black)).foregroundStyle(.white)
                if r.isPB && r.previousBest != nil { Text("NEW PB").font(Theme.mono(10, .heavy)).foregroundStyle(Theme.yellow) }
                if let l = r.leaderName, let lt = r.leaderTime {
                    Text(r.wonOverall ? tr("FASTEST", comment: "Segment result: you were the fastest rider on it. Short.") : "\(l.uppercased()) \(Format.clock(lt))").font(Theme.mono(10, .heavy)).foregroundStyle(r.wonOverall ? Theme.lime : Theme.glassLabel)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(Capsule().fill(Theme.glass))
            .overlay(Capsule().strokeBorder(color.opacity(0.7)))
            .transition(.opacity)
        }
    }
}

// MARK: - Power-ups

/// The boost button: shows the power-up you're carrying, and a ring while one is active.
struct PowerUpButton: View {
    let engine: RideEngine
    var size: CGFloat = 60

    var body: some View {
        if let active = engine.activePowerUp {
            let color = Color(hex: active.kind.colorHex)
            let frac = (engine.powerUpRemaining ?? 0) / active.kind.duration
            ZStack {
                Circle().stroke(color.opacity(0.25), lineWidth: 4)
                Circle().trim(from: 0, to: frac).stroke(color, style: StrokeStyle(lineWidth: 4, lineCap: .round)).rotationEffect(.degrees(-90))
                VStack(spacing: 0) {
                    Image(systemName: active.kind.symbol).font(.system(size: size * 0.3, weight: .black))
                    Text("\(Int((engine.powerUpRemaining ?? 0).rounded()))s").font(Theme.mono(size * 0.15, .heavy))
                }
                .foregroundStyle(color)
            }
            .frame(width: size, height: size)
            .background(Circle().fill(Theme.glass))
            .accessibilityLabel("\(active.kind.title) active")
        } else if let held = engine.heldPowerUp {
            let color = Color(hex: held.colorHex)
            Button { engine.usePowerUp() } label: {
                VStack(spacing: 1) {
                    Image(systemName: held.symbol).font(.system(size: size * 0.32, weight: .black))
                    Text("BOOST").font(Theme.mono(size * 0.13, .heavy))
                }
                .foregroundStyle(.black)
                .frame(width: size, height: size)
                .background(Circle().fill(color))
                .shadow(color: color.opacity(0.9), radius: 12)
            }
            .buttonStyle(PressScale())
            .accessibilityIdentifier("usePowerUp")
            .accessibilityLabel("Use \(held.title)")
        } else {
            // No power-up held: nothing to show or tap, but the space is kept so Easier and Harder don't move when
            // one is collected.
            Color.clear
                .frame(width: size, height: size)
                .accessibilityHidden(true)
        }
    }
}

// MARK: - Small chips

/// Sheltering behind another rider (how much it saves you, in percent), or on the attack.
struct DraftChip: View {
    let saving: Int
    let attacking: Bool

    var body: some View {
        Label {
            if saving > 0 { Text("DRAFT −\(saving)%") } else { Text("ATTACKING") }
        } icon: {
            Image(systemName: saving > 0 ? "arrow.right.to.line" : "flame.fill")
        }
        .labelStyle(Close())
        .font(Theme.mono(9, .heavy)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7)
        .padding(.horizontal, 6).padding(.vertical, 2)
        .background(Capsule().fill(Color.white.opacity(0.22)))
    }

    private struct Close: LabelStyle {
        func makeBody(configuration: Configuration) -> some View { HStack(spacing: 3) { configuration.icon; configuration.title } }
    }
}

/// The leader's jersey you're wearing, if any.
struct JerseyBadge: View {
    let jersey: JerseyPattern?
    var size: CGFloat = 15
    var body: some View {
        if let jersey {
            let kom = jersey == .polka
            Image(systemName: "tshirt.fill")
                .font(.system(size: size, weight: .bold))
                .foregroundStyle(kom ? Color(hex: 0xE0203A) : Color(hex: 0x1DB954))
                .overlay(Image(systemName: kom ? "mountain.2.fill" : "bolt.fill").font(.system(size: size * 0.47, weight: .black)).foregroundStyle(.white).offset(y: 1))
                .accessibilityLabel(kom ? "KOM jersey" : "Sprint jersey")
        }
    }
}

/// Stars for an interval score.
struct Stars: View {
    let count: Int
    var size: CGFloat = 12
    var body: some View {
        HStack(spacing: 1) {
            ForEach(0..<3, id: \.self) { i in
                Image(systemName: i < count ? "star.fill" : "star").font(.system(size: size, weight: .bold))
                    .foregroundStyle(i < count ? Theme.yellow : Theme.dim.opacity(0.5))
            }
        }
    }
}

// MARK: - Road sign

/// The real street you're on, on maps that know their streets, shown under the top bar with the full stats: on the
/// plate the map's sign kit gives (`signs.json`'s `street`: London's is its nameplate, the name in black capitals and
/// the street's postcode district in red after it, from the kit's `areas`), or a plain white one.
struct RoadSign: View {
    let name: String?
    var area: String? = nil
    var plate: SignKit.Street? = nil
    /// On Mars: a habitat's sign rather than a street's (`martian`).
    var mars = false

    /// The sign for the street you're on, in the look of the map the design is on, and Martian on Mars (`mars`: where
    /// you are; left out, a course that's all Mars).
    init(name: String?, design: RouteDesign, mars: Bool? = nil) {
        let kit = MapKits.signs(design.dataFile)
        self.name = name
        self.area = name.flatMap { kit?.areas[$0] }
        self.plate = kit?.street
        self.mars = mars ?? (design.lockedTo == [.mars])
    }

    init(name: String?) { self.name = name }

    var body: some View {
        ZStack {
            if let name {
                Group {
                    if let plate { nameplate(name, plate) } else if mars { martian(name) } else { plain(name) }
                }
                .shadow(color: .black.opacity(0.4), radius: 6, y: 2)
                .id(name)
                .transition(.calm(.opacity.combined(with: .scale(scale: 0.92))))
                .accessibilityLabel(area.map { tr("On \(name), \($0)", comment: "VoiceOver: the street you're riding on, then its area (a postcode district).") }
                                    ?? tr("On \(name)", comment: "VoiceOver: the street you're riding on."))
            }
        }
        .animation(.easeInOut(duration: 0.35), value: name)
    }

    private func plain(_ name: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: "signpost.right.fill").font(.system(size: 11, weight: .bold)).foregroundStyle(Color(hex: 0xC8102E))
            Text(name.uppercased()).font(Theme.mono(12, .black)).foregroundStyle(Color(hex: 0x111114))
                .lineLimit(1).minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 5).fill(Color.white.opacity(0.94)))
        .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Color(hex: 0x111114), lineWidth: 1.5).padding(3))
    }

    /// On Mars, a habitat's sign: a dark plate glowing orange in notched corners, hazard stripes at its ends, the name
    /// spaced out in orange after the planet's mark.
    private func martian(_ name: String) -> some View {
        let plate = PlateShape(corners: "notched", cut: 6)
        return HStack(spacing: 7) {
            Image(systemName: "circle.hexagonpath.fill").font(.system(size: 11, weight: .bold))
            Text(name.uppercased()).font(Theme.mono(12, .black)).labelTracking(2).lineLimit(1).minimumScaleFactor(0.7)
        }
        .foregroundStyle(Theme.orange)
        .shadow(color: Theme.orange.opacity(0.7), radius: 4)
        .padding(.horizontal, 24).padding(.vertical, 6)
        .background {
            ZStack {
                plate.fill(Color.black.opacity(0.82))
                plate.fill(Theme.orange.opacity(0.1))
                HStack {
                    HazardStripes().fill(Theme.yellow.opacity(0.9)).frame(width: 11).clipped()
                    Spacer(minLength: 0)
                    HazardStripes().fill(Theme.yellow.opacity(0.9)).frame(width: 11).clipped()
                }
                .padding(.horizontal, 5).padding(.vertical, 4)
            }
        }
        .overlay(plate.stroke(Theme.orange, lineWidth: 1.5))
    }

    /// A street nameplate: a dark edge round a pale field, its corners as the kit says, the name in heavy capitals and
    /// the area after it in its own colour.
    private func nameplate(_ name: String, _ p: SignKit.Street) -> some View {
        func c(_ v: SIMD3<Float>) -> Color { Color(.sRGBLinear, red: Double(v.x), green: Double(v.y), blue: Double(v.z)) }
        return HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(name.uppercased()).foregroundStyle(c(p.ink))
            if let area { Text(area).foregroundStyle(c(p.area)) }
        }
        .font(.system(size: 15, weight: .heavy))
        .lineLimit(1).minimumScaleFactor(0.6)
        .padding(.horizontal, 16).padding(.vertical, 6)
        .background(PlateShape(corners: p.corners, cut: 5).fill(c(p.plate)).padding(3))
        .background(PlateShape(corners: p.corners, cut: 7).fill(c(p.edge)))
    }
}

/// A sign's outline: a rectangle with its corners `notched` (cut in as quarter circles, a nameplate's ends), `round`
/// or `square`.
struct PlateShape: Shape {
    var corners: String
    var cut: CGFloat

    func path(in r: CGRect) -> Path {
        let k = min(cut, r.height / 3, r.width / 6)
        switch corners {
        case "square": return Path(r)
        case "round": return Path(roundedRect: r, cornerRadius: k)
        default:
            var p = Path()
            p.move(to: CGPoint(x: r.minX + k, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX - k, y: r.minY))
            p.addArc(center: CGPoint(x: r.maxX, y: r.minY), radius: k, startAngle: .degrees(180), endAngle: .degrees(90), clockwise: true)
            p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - k))
            p.addArc(center: CGPoint(x: r.maxX, y: r.maxY), radius: k, startAngle: .degrees(270), endAngle: .degrees(180), clockwise: true)
            p.addLine(to: CGPoint(x: r.minX + k, y: r.maxY))
            p.addArc(center: CGPoint(x: r.minX, y: r.maxY), radius: k, startAngle: .degrees(0), endAngle: .degrees(270), clockwise: true)
            p.addLine(to: CGPoint(x: r.minX, y: r.minY + k))
            p.addArc(center: CGPoint(x: r.minX, y: r.minY), radius: k, startAngle: .degrees(90), endAngle: .degrees(0), clockwise: true)
            p.closeSubpath()
            return p
        }
    }
}

/// Diagonal stripes across their frame, a hazard marking (the ends of a Martian sign).
struct HazardStripes: Shape {
    var pitch: CGFloat = 6

    func path(in r: CGRect) -> Path {
        var p = Path()
        var x = r.minX - r.height
        while x < r.maxX {
            p.move(to: CGPoint(x: x, y: r.maxY))
            p.addLine(to: CGPoint(x: x + r.height, y: r.minY))
            p.addLine(to: CGPoint(x: x + r.height + pitch / 2, y: r.minY))
            p.addLine(to: CGPoint(x: x + pitch / 2, y: r.maxY))
            p.closeSubpath()
            x += pitch
        }
        return p
    }
}

extension RideEngine {
    /// The real street under you, on maps that have street names (London rides whole laps at true scale).
    var roadName: String? {
        let design = course.request.design
        return design.roadName(atFraction: distance / max(MapLap.of(design).length, 1))
    }
}

