import SceneKit
import UIKit
import simd
import BikarCore
import BikarModelKit

/// A video board: a landmark's screen (its model's `screen` faces) showing the map's pictures in turn, as its book's
/// `board` says (`LandmarkBook.Board`: the textures, the order, how long each), with live panels from your ride between
/// them: your name and your watts (`go`), your place in a race or the ride clock (`standing`), and "you are here" with
/// the board's own words as you pass (`here`).
///
/// It stays cheap. Each texture is a material of its own, made once, and a picture is a window on its texture (a
/// texture holds `frames` pictures, one above another). A live panel is a 768 × 384 picture redrawn no more than twice
/// a second, and only when what it says has changed. None of this runs unless the board is within its range and ahead
/// of the camera.
@MainActor final class VideoBoards {
    nonisolated static let liveSize = CGSize(width: 768, height: 384)

    let node: SCNNode
    private let board: LandmarkBook.Board
    private let centre: SIMD3<Float>
    private let pictures: [SCNMaterial]
    /// The map's billboard pictures (`billboards/`), for the `billboard` slides, in turn.
    private let boards: [SCNMaterial]
    /// Where each `billboard` slide is in the program, counting only those.
    private let boardSlot: [Int: Int]
    private let live: SCNMaterial
    private var shown: LandmarkBook.Board.Slide?
    private var shownPicture = -1
    private var liveKey = ""
    private var lastDraw = -10.0
    /// For `-bikar-perf`: how many times the live panel was drawn.
    private(set) var draws = 0

    init?(_ spot: Landmarks.ScreenSpot, mats: WorldMaterials) {
        guard let box = spot.geometry else { return nil }
        let images = spot.board.textures.compactMap { MapTextures.image(spot.library, $0) }
        guard images.count == spot.board.textures.count else { return nil }
        board = spot.board
        centre = spot.centre
        pictures = images.map { mats.screen($0) }
        let wantsBoards = spot.board.program.contains(.billboard)
        boards = wantsBoards ? MapTextures.pictures(spot.library).compactMap { MapTextures.image(spot.library, MapTextures.billboardPrefix + $0) }.map { mats.screen($0) } : []
        var slots: [Int: Int] = [:]
        for (i, s) in spot.board.program.enumerated() where s == .billboard { slots[i] = slots.count }
        boardSlot = slots
        live = mats.screen(nil, mipmapped: false)
        guard let first = pictures.first ?? boards.first else { return nil }
        box.geometry.materials = [first]
        node = SCNNode(geometry: box.geometry)
        node.name = "#screens"
        node.castsShadow = false
        if pictures.isEmpty { showBoard(0) } else { show(picture: 0) }
    }

    /// Each frame: what the board shows now, if it's near and in view. "You are here" while `rider` passes within 70 m
    /// of it. `live` is asked only for a live panel, at most twice a second.
    func update(camera: SIMD3<Float>, forward: SIMD3<Float>, rider: SIMD3<Float>, now: Double, live feed: () -> ScreenLive?) {
        let to = centre - camera
        let dist = simd_length(to)
        guard dist < Float(board.range) else { return }
        if dist > 60, simd_dot(to / dist, simd_normalize(forward)) < 0.3 { return }
        let slot = Int(now / board.dwell) % board.program.count
        let passing = simd_distance(SIMD2(rider.x, rider.z), SIMD2(centre.x, centre.z)) < 70
        let slide: LandmarkBook.Board.Slide = passing ? .here : board.program[slot]
        if case .picture(let i) = slide {
            show(picture: i)
            return
        }
        // The map's billboard pictures, one after another: each pass through the program shows the next ones.
        if slide == .billboard {
            let pass = Int(now / board.dwell) / board.program.count
            showBoard(pass * max(boardSlot.count, 1) + (boardSlot[slot] ?? 0))
            return
        }
        guard slide != shown || now - lastDraw >= 0.5 else { return }
        let l = feed()
        // Without a ride to show (a street view), the live slots show the pictures.
        if l == nil, slide != .here {
            if board.pictures > 0 { show(picture: (slot * 5) % board.pictures) } else { showBoard(slot * 5) }
            return
        }
        let key = Self.liveText(slide, l, here: board.here).joined(separator: "|")
        if slide != shown || key != liveKey {
            live.diffuse.contents = Self.renderLive(slide, l, here: board.here)
            liveKey = key
            draws += 1
        }
        lastDraw = now
        if shown.map(isLive) != true { node.geometry?.materials = [live] }
        shown = slide
        shownPicture = -1
    }

    private func isLive(_ s: LandmarkBook.Board.Slide) -> Bool {
        switch s {
        case .picture, .billboard: return false
        default: return true
        }
    }

    /// The `n`th of the map's billboard pictures (round and round), whole on the screen.
    private func showBoard(_ n: Int) {
        guard !boards.isEmpty else { return }
        let i = n % boards.count
        guard shown != .billboard || shownPicture != -2 - i else { return }
        let m = boards[i]
        m.diffuse.contentsTransform = SCNMatrix4Identity
        node.geometry?.materials = [m]
        shown = .billboard
        shownPicture = -2 - i
    }

    /// Picture `i`: its texture's material, with the window on the frame it is.
    private func show(picture i: Int) {
        guard i != shownPicture, !pictures.isEmpty else { return }
        let t = min(i / board.frames, pictures.count - 1), f = Float(i % board.frames), n = Float(board.frames)
        let m = pictures[t]
        m.diffuse.contentsTransform = SCNMatrix4Mult(SCNMatrix4MakeScale(1, 1 / n, 1), SCNMatrix4MakeTranslation(0, f / n, 0))
        node.geometry?.materials = [m]
        shown = .picture(i)
        shownPicture = i
    }

    // MARK: The live panels

    nonisolated private static func render(_ size: CGSize, _ draw: (CGContext) -> Void) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { draw($0.cgContext) }
    }

    nonisolated private static func ui(_ hex: UInt32, _ a: CGFloat = 1) -> UIColor { UIColor(hex: hex, alpha: a) }
    nonisolated private static let magenta: UInt32 = 0xFF2E88, cyan: UInt32 = 0x22E4FF, yellow: UInt32 = 0xFFE45E,
                                    orange: UInt32 = 0xFF8A3D, violet: UInt32 = 0x8B5CFF, lime: UInt32 = 0xC6FF3D
    nonisolated private static let sunset = [yellow, orange, magenta], neon = [magenta, violet, cyan]

    /// The app's display face: black, expanded and leaning, like the wordmark.
    nonisolated private static func display(_ size: CGFloat) -> UIFont {
        let f = UIFont.systemFont(ofSize: size, weight: .black, width: .expanded)
        return f.fontDescriptor.withSymbolicTraits(.traitItalic).map { UIFont(descriptor: $0, size: size) } ?? f
    }

    nonisolated private static func mono(_ size: CGFloat) -> UIFont { .monospacedSystemFont(ofSize: size, weight: .heavy) }

    /// The night-sky backdrop: deep purple, a perspective grid on the floor, and optionally a striped sun.
    nonisolated private static func backdrop(_ c: CGContext, _ r: CGRect, sun: Bool = false, grid: UInt32 = magenta) {
        let space = CGColorSpaceCreateDeviceRGB()
        let sky = CGGradient(colorsSpace: space, colors: [ui(0x0A0618).cgColor, ui(0x1C0B40).cgColor] as CFArray, locations: [0, 1])!
        c.saveGState()
        c.clip(to: r)
        c.drawLinearGradient(sky, start: CGPoint(x: r.midX, y: r.minY), end: CGPoint(x: r.midX, y: r.maxY), options: [])
        let horizon = r.minY + r.height * 0.7
        if sun {
            let rad = r.height * 0.36
            let disc = CGRect(x: r.midX - rad, y: horizon - rad, width: rad * 2, height: rad * 2)
            c.saveGState()
            c.addEllipse(in: disc)
            c.clip()
            let g = CGGradient(colorsSpace: space, colors: [ui(yellow).cgColor, ui(orange).cgColor, ui(magenta).cgColor] as CFArray, locations: [0, 0.5, 1])!
            c.drawLinearGradient(g, start: CGPoint(x: r.midX, y: disc.minY), end: CGPoint(x: r.midX, y: horizon), options: [])
            ui(0x0A0618).setFill()
            for k in 0..<6 {
                let y = horizon - rad * (0.12 + CGFloat(k) * 0.13)
                c.fill(CGRect(x: disc.minX, y: y, width: disc.width, height: 3 + CGFloat(5 - k) * 1.6))
            }
            c.restoreGState()
        }
        // The floor: a grid running to the horizon.
        ui(0x0A0618).setFill()
        c.fill(CGRect(x: r.minX, y: horizon, width: r.width, height: r.maxY - horizon))
        c.setStrokeColor(ui(grid, 0.75).cgColor)
        c.setLineWidth(2)
        c.move(to: CGPoint(x: r.minX, y: horizon)); c.addLine(to: CGPoint(x: r.maxX, y: horizon))
        for k in -10...10 {
            c.move(to: CGPoint(x: r.midX + CGFloat(k) * r.width * 0.03, y: horizon))
            c.addLine(to: CGPoint(x: r.midX + CGFloat(k) * r.width * 0.22, y: r.maxY))
        }
        var y = horizon
        var step: CGFloat = 4
        while y < r.maxY {
            y += step
            step *= 1.45
            c.move(to: CGPoint(x: r.minX, y: y)); c.addLine(to: CGPoint(x: r.maxX, y: y))
        }
        c.strokePath()
        c.restoreGState()
    }

    /// The screen's dark edge and a thin neon frame.
    nonisolated private static func border(_ c: CGContext, _ r: CGRect, _ hex: UInt32) {
        c.saveGState()
        c.setStrokeColor(ui(0x05030C).cgColor)
        c.setLineWidth(16)
        c.stroke(r.insetBy(dx: 8, dy: 8))
        c.setStrokeColor(ui(hex, 0.9).cgColor)
        c.setLineWidth(3)
        c.stroke(r.insetBy(dx: 18, dy: 18))
        c.restoreGState()
    }

    /// Text centred on `at`, shrunk to fit `maxWidth`, filled with a top-to-bottom gradient and glowing in `glow`.
    @discardableResult
    nonisolated private static func text(_ c: CGContext, _ s: String, _ font: UIFont, at: CGPoint, maxWidth: CGFloat,
                                         colors: [UInt32], glow: UInt32? = nil) -> CGRect {
        var f = font
        var size = (s as NSString).size(withAttributes: [.font: f])
        if size.width > maxWidth {
            f = f.withSize(f.pointSize * maxWidth / size.width)
            size = (s as NSString).size(withAttributes: [.font: f])
        }
        let rect = CGRect(x: at.x - size.width / 2, y: at.y - size.height / 2, width: size.width, height: size.height)
        if let glow {
            c.saveGState()
            c.setShadow(offset: .zero, blur: f.pointSize * 0.28, color: ui(glow).cgColor)
            (s as NSString).draw(in: rect, withAttributes: [.font: f, .foregroundColor: ui(glow, 0.9)])
            c.restoreGState()
        }
        c.saveGState()
        c.beginTransparencyLayer(auxiliaryInfo: nil)
        (s as NSString).draw(in: rect, withAttributes: [.font: f, .foregroundColor: UIColor.white])
        c.setBlendMode(.sourceIn)
        if colors.count == 1 {
            ui(colors[0]).setFill()
            c.fill(rect)
        } else {
            let locs = (0..<colors.count).map { CGFloat($0) / CGFloat(colors.count - 1) }
            let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors.map { ui($0).cgColor } as CFArray, locations: locs)!
            let top = rect.midY - f.capHeight * 0.55, bottom = rect.midY + f.capHeight * 0.6
            c.drawLinearGradient(g, start: CGPoint(x: rect.midX, y: top), end: CGPoint(x: rect.midX, y: bottom),
                                 options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        c.endTransparencyLayer()
        c.restoreGState()
        return rect
    }

    /// The words on a live panel (also what says whether it needs drawing again).
    nonisolated static func liveText(_ slide: LandmarkBook.Board.Slide, _ l: ScreenLive?, here: String) -> [String] {
        let name = String((l?.name ?? "").trimmingCharacters(in: .whitespaces).uppercased().prefix(12))
        switch slide {
        case .go:
            return [name.isEmpty ? "GO GO GO!" : "GO \(name)!", "\(l?.watts ?? 0)", "W"]
        case .standing:
            if let l, let p = l.place {
                return [name.isEmpty ? "IN THE RACE" : name, "P\(p)", "OF \(l.field)"]
            }
            let t = Int(l?.elapsed ?? 0)
            return ["RIDE TIME", String(format: "%d:%02d:%02d", t / 3600, t / 60 % 60, t % 60), name]
        case .here:
            return ["YOU ARE HERE", name.isEmpty ? here : "\(name) · \(here)"]
        case .picture, .billboard:
            return []
        }
    }

    nonisolated static func renderLive(_ slide: LandmarkBook.Board.Slide, _ l: ScreenLive?, here: String) -> UIImage {
        let words = liveText(slide, l, here: here)
        return render(liveSize) { c in
            let r = CGRect(origin: .zero, size: liveSize)
            func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.width * x, y: r.height * y) }
            let w = r.width - 70
            switch slide {
            case .go:
                backdrop(c, r, grid: magenta)
                text(c, words[0], display(70), at: at(0.5, 0.2), maxWidth: w, colors: [0xFFFFFF], glow: magenta)
                let num = text(c, words[1], mono(170), at: at(0.44, 0.55), maxWidth: w * 0.75, colors: sunset, glow: orange)
                text(c, words[2], display(84), at: CGPoint(x: num.maxX + 52, y: num.midY + 14), maxWidth: 120, colors: [cyan], glow: cyan)
                // A power bar under the number, cool to hot, filled to your watts (600 W is the end).
                let frac = CGFloat(min(max(Double(l?.watts ?? 0) / 600, 0), 1))
                let bar = CGRect(x: 60, y: r.height * 0.83, width: r.width - 120, height: 26)
                let n = 24
                for k in 0..<n where CGFloat(k) / CGFloat(n) < frac {
                    let t = CGFloat(k) / CGFloat(n)
                    ui(t > 0.75 ? magenta : t > 0.5 ? orange : t > 0.3 ? yellow : lime).setFill()
                    c.fill(CGRect(x: bar.minX + bar.width * t + 2, y: bar.minY, width: bar.width / CGFloat(n) - 4, height: bar.height))
                }
                c.setStrokeColor(ui(0xFFFFFF, 0.5).cgColor)
                c.setLineWidth(2)
                c.stroke(bar.insetBy(dx: -4, dy: -4))
                border(c, r, magenta)
            case .standing:
                backdrop(c, r, sun: l?.place != nil, grid: cyan)
                text(c, words[0], display(56), at: at(0.5, 0.17), maxWidth: w, colors: [cyan], glow: cyan)
                text(c, words[1], l?.place != nil ? display(190) : mono(130), at: at(0.5, 0.53), maxWidth: w, colors: sunset, glow: magenta)
                if !words[2].isEmpty { text(c, words[2], mono(48), at: at(0.5, 0.86), maxWidth: w, colors: [0xFFFFFF], glow: violet) }
                border(c, r, cyan)
            default:
                backdrop(c, r, grid: lime)
                text(c, words[0], display(96), at: at(0.5, 0.24), maxWidth: w, colors: neon, glow: cyan)
                // A big arrow down at the road.
                let p = UIBezierPath()
                let cx = r.midX, top = r.height * 0.42, tip = r.height * 0.74
                p.move(to: CGPoint(x: cx - 34, y: top)); p.addLine(to: CGPoint(x: cx + 34, y: top))
                p.addLine(to: CGPoint(x: cx + 34, y: top + 40)); p.addLine(to: CGPoint(x: cx + 80, y: top + 40))
                p.addLine(to: CGPoint(x: cx, y: tip)); p.addLine(to: CGPoint(x: cx - 80, y: top + 40))
                p.addLine(to: CGPoint(x: cx - 34, y: top + 40)); p.close()
                c.saveGState()
                c.setShadow(offset: .zero, blur: 22, color: ui(yellow).cgColor)
                ui(yellow).setFill()
                p.fill()
                c.restoreGState()
                text(c, words[1], mono(34), at: at(0.5, 0.87), maxWidth: w, colors: [0xFFFFFF], glow: magenta)
                border(c, r, lime)
            }
        }
    }
}
