import SwiftUI
import Testing
@testable import BikarUI

/// The ride's panels choose their size as `ViewThatFits` would, but don't measure every size again for each new figure.
@MainActor @Suite(.serialized) struct SteadyFitTests {
    @Observable final class Figure {
        var text = "100"
        var room: CGFloat = 300
    }
    /// How often each candidate was made.
    final class Made { var counts = [0, 0, 0] }

    /// Three sizes of a figure, 10, 6 and 3 points a character; `fills` as a bar with a spacer in it, told how long its words are.
    private struct Panel: View {
        let figure: Figure, made: Made
        var fills = false
        let shown: (CGFloat) -> Void

        var body: some View {
            let text = figure.text
            SteadyFit(levels: 3, words: fills ? [text.count] : []) { level in
                let _ = made.counts[level] += 1
                HStack(spacing: 0) {
                    Color.red.frame(width: CGFloat(text.count) * [10, 6, 3][level], height: [30, 20, 10][level])
                    if fills { Spacer(minLength: 0) }
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { shown($0) }
            .frame(width: figure.room, alignment: .leading)
            .environment(\.hudWindow, CGSize(width: figure.room, height: 100))
        }
    }

    @Test(arguments: [false, true]) func itChoosesOnceAndAgainOnlyWhenItMust(fills: Bool) async throws {
        let figure = Figure(), made = Made()
        var height: CGFloat = 0
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 400, height: 200)
        window.rootViewController = UIHostingController(rootView: Panel(figure: figure, made: made, fills: fills) { height = $0 })
        window.isHidden = false
        defer { window.isHidden = true }
        func settles(at h: CGFloat, _ what: Comment) async throws {
            for _ in 0..<40 where height != h { try await Task.sleep(for: .milliseconds(50)) }
            #expect(height == h, what)
            try await Task.sleep(for: .milliseconds(150))
        }
        try await settles(at: 30, "the biggest fits")

        made.counts = [0, 0, 0]
        for n in 101...110 {
            figure.text = String(n)
            try await Task.sleep(for: .milliseconds(30))
        }
        #expect(made.counts[0] > 0 && made.counts[1] == 0 && made.counts[2] == 0, "a new figure as long: only the one on show, \(made.counts)")

        figure.text = String(repeating: "8", count: 40)
        try await settles(at: 20, "too long for the biggest")
        figure.text = String(repeating: "8", count: 60)
        try await settles(at: 10, "and for the next")
        figure.text = "100"
        try await settles(at: 10, "a shorter figure doesn't change its size back")
        figure.room = 299
        try await settles(at: 30, "a new window does")
    }
}
