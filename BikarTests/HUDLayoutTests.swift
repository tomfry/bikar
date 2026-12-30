import SwiftUI
import Testing
import UIKit
@testable import BikarApp
@testable import BikarCore
@testable import BikarTrainers
@testable import BikarUI

/// The ride's controls on a phone held upright, laid out in a window as wide as each iPhone's: none off the screen, none
/// over another. With `TEST_RUNNER_BIKAR_SHOTS=<folder>` each layout is written there as a picture too.
@MainActor @Suite(.serialized)
struct HUDLayoutTests {
    /// The narrowest iPhone to the widest.
    static let widths: [CGFloat] = [375, 390, 393, 402, 430, 440]

    private func engine(powerUps: Bool = true) async throws -> RideEngine {
        var plan = SoloPlan()
        plan.mode = .race
        plan.powerUps = powerUps
        var req = CourseRequest(mapID: "lakeside")
        req.solo = plan
        let profile = RiderProfile(), hub = TrainerHub()
        var settings = AppSettings()
        settings.music = .off
        hub.useDemo = true
        let course = CourseGenerator.make(req, ftp: profile.ftp, mass: profile.systemMass)
        let e = RideEngine(course: course, profile: profile, settings: settings, difficulty: .matched, opponents: Array(BotProfile.roster.prefix(8)), hub: hub)
        e.worldReady()
        for _ in 0..<50 where !e.canUseGears { try await Task.sleep(for: .milliseconds(100)) }
        try #require(e.canUseGears, "the demo bike has gears")
        return e
    }

    private final class Spots { var at: [String: CGRect] = [:] }

    /// Where each control lands in a window this wide.
    private func layout(_ view: some View, width: CGFloat, mirrored: Bool, picture: String) async throws -> [String: CGRect] {
        let spots = Spots()
        let host = UIHostingController(rootView: view.frame(width: width, height: 420).background(Theme.bg).ignoresSafeArea()
            .environment(\.hudSpots) { spots.at[$0] = $1 }
            .environment(\.layoutDirection, mirrored ? .rightToLeft : .leftToRight).environment(\.colorScheme, .dark))
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: width, height: 420)
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true }
        window.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(120))
        if let folder = ProcessInfo.processInfo.environment["BIKAR_SHOTS"] {
            let png = UIGraphicsImageRenderer(bounds: window.bounds).pngData { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
            try png.write(to: URL(fileURLWithPath: "\(folder)/\(picture).png"))
        }
        return spots.at
    }

    private func check(_ at: [String: CGRect], _ names: [String], width: CGFloat, _ what: String) {
        for (i, a) in names.enumerated() {
            guard let f = at[a] else { Issue.record("\(a) isn't there: \(what)"); continue }
            #expect(f.minX >= 0 && f.maxX <= width, "\(a) is off the screen, \(f): \(what)")
            for b in names[(i + 1)...] {
                guard let g = at[b] else { continue }
                #expect(!f.insetBy(dx: 0.5, dy: 0.5).intersects(g), "\(a) \(f) is over \(b) \(g): \(what)")
            }
        }
    }

    @Test(arguments: [UIContentSizeCategory.large, .accessibilityExtraExtraExtraLarge], [false, true])
    func thePowerUpAndTheControlsFitAcross(_ text: UIContentSizeCategory, mirrored: Bool) async throws {
        let language = Localizer.shared.language
        TextSize.shared.update(text)
        TextSize.shared.riding(true)
        Localizer.shared.language = mirrored ? AppLanguage.named("ar")! : .english
        defer { TextSize.shared.riding(false); TextSize.shared.update(.large); Localizer.shared.language = language }
        let e = try await engine()
        let gate = try #require(e.gatePositions.first)
        for held in ["none", "held", "active"] {
            if held == "held" { e.fastForward(to: gate + 5); try #require(e.heldPowerUp != nil) }
            if held == "active" { e.usePowerUp(); try #require(e.activePowerUp != nil) }
            for mode in [ResistanceMode.gears, .erg] {
                e.setResistance(mode)
                for width in Self.widths {
                    for fit in 0..<PortraitNumbers.fits {
                        let what = "\(Int(width)) \(mode) \(held) size \(fit) \(text == .large ? "standard" : "largest")\(mirrored ? " mirrored" : "")"
                        let at = try await layout(PortraitNumbers(engine: e, window: CGSize(width: width, height: 800), fit: fit), width: width, mirrored: mirrored,
                                                  picture: "controls " + what)
                        check(at, ["powerUp", "easier", "badge", "harder"], width: width, what)
                        if let easier = at["easier"], let harder = at["harder"] {
                            #expect(abs((easier.midX + harder.midX) / 2 - width / 2) < 1, "still in the middle: \(what)")
                            #expect(min(easier.width, at["powerUp"]?.width ?? 0) >= 44, "big enough to tap: \(what)")
                        }
                    }
                }
            }
        }
    }

    /// The longest line a map's cast may say (140 characters), over a phone's controls on its side: written smaller, not
    /// longer than its room. A short one keeps its size.
    @Test func aLongMessageIsWrittenSmaller() {
        func height(_ text: String, _ size: CGFloat? = nil, in room: CGFloat) -> CGFloat {
            let m = ChatMessage(botID: "a", name: "Mara Kessel", emoji: "🔥", colorHex: 0xFF2E88, text: text, ai: false)
            let bubble = size.map { AnyView(ChatBubble(message: m, size: $0, onClose: {})) } ?? AnyView(FittedChatBubble(message: m, onClose: {}))
            return UIHostingController(rootView: bubble.frame(width: 340)).sizeThatFits(in: CGSize(width: 340, height: room)).height
        }
        let long = String(String(repeating: "I will wait for you by the barn ", count: 5).prefix(140)), short = "See you at the top."
        #expect(height(long, 16, in: 110) > 110, "too long at its usual size")
        #expect(height(long, in: 110) <= 110)
        #expect(height(short, in: 110) == height(short, 16, in: 110))
    }

    @Test func aRaceWithoutPowerUpsKeepsItsBiggestButtons() async throws {
        let e = try await engine(powerUps: false)
        e.setResistance(.gears)
        let at = try await layout(PortraitNumbers(engine: e, window: CGSize(width: 375, height: 800)), width: 375, mirrored: false, picture: "controls 375 without power-ups")
        check(at, ["easier", "badge", "harder"], width: 375, "without power-ups")
        #expect(at["easier"]?.width == 70)
    }

    @Test(arguments: [UIContentSizeCategory.large, .accessibilityExtraExtraExtraLarge], [false, true])
    func theButtonsAreClearOfTheRivals(_ text: UIContentSizeCategory, mirrored: Bool) async throws {
        TextSize.shared.update(text)
        TextSize.shared.riding(true)
        defer { TextSize.shared.riding(false); TextSize.shared.update(.large) }
        let e = try await engine()
        e.fastForward(seconds: 60)
        for width in [Self.widths[0], Self.widths[5]] {
            let foot = VStack {
                Spacer()
                PortraitFoot(engine: e, level: .standard) {
                    Color.gray.frame(width: 102, height: 46)
                } cards: {
                    Color.blue.frame(height: 60).padding(.horizontal, 12).hudSpot("card")
                }
            }
            let what = "\(Int(width)) \(text == .large ? "standard" : "largest")\(mirrored ? " mirrored" : "")"
            let at = try await layout(foot, width: width, mirrored: mirrored, picture: "foot " + what)
            check(at, ["hide", "card", "rivals", "strip"], width: width, what)
        }
    }
}
