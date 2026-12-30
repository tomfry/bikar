import SwiftUI

/// `ViewThatFits` for panels of live figures. That measures every candidate again each time a figure in one of them
/// changes, several times a second on a ride; this chooses once, then draws only the chosen one, and looks again only when
/// something that can change the answer does: `same`, the window, the text's size, longer `words`, or the panel itself
/// growing (or, down a column, giving a card's room back). The candidate on show keeps its identity while it looks.
struct SteadyFit<Candidate: View>: View {
    var axis = Axis.horizontal
    /// How many candidates there are, at most four, the biggest first.
    let levels: Int
    /// What a new answer is needed for whenever it changes.
    var same: [CGFloat] = []
    /// How long the words are in a panel that fills its width, whose own size can't tell. Only longer ones look again, so
    /// the figures don't change size back and forth as a digit comes and goes.
    var words: [Int] = []
    @ViewBuilder let candidate: (Int) -> Candidate

    @Environment(\.hudWindow) private var window
    @State private var fit: Fit?
    @State private var moved = false
    @State private var seen = Seen()

    private struct Look: Hashable { let same: [CGFloat], words: [Int] }
    private struct Fit { let look: Look, level: Int }
    /// The chosen candidate's length, now and when it was chosen. Not observed: nothing's drawn from it.
    private final class Seen { var now: CGFloat?, chosen: CGFloat? }

    var body: some View {
        let look = Look(same: same + [window.width, window.height, Theme.textScale], words: words)
        if let fit {
            SteadyFitLayout {
                candidate(min(fit.level, levels - 1))
                    .onGeometryChange(for: CGFloat.self) { [axis] in axis == .horizontal ? $0.size.width : $0.size.height } action: { measured($0) }
                if moved || Self.stale(fit.look, look) {
                    choose(look).hidden().accessibilityHidden(true).allowsHitTesting(false)
                }
            }
        } else {
            choose(look)
        }
    }

    private static func stale(_ old: Look, _ new: Look) -> Bool {
        old.same != new.same || old.words.count != new.words.count || zip(old.words, new.words).contains { $0 < $1 }
    }

    private func choose(_ look: Look) -> some View {
        ViewThatFits(in: axis == .horizontal ? .horizontal : .vertical) {
            candidate(0).onAppear { chose(0, look) }
            if levels > 1 { candidate(1).onAppear { chose(1, look) } }
            if levels > 2 { candidate(2).onAppear { chose(2, look) } }
            if levels > 3 { candidate(3).onAppear { chose(3, look) } }
        }
        .id(look)
    }

    private func chose(_ level: Int, _ look: Look) {
        seen.chosen = level == fit?.level ? seen.now : nil
        fit = Fit(look: look, level: level)
        moved = false
    }

    private func measured(_ length: CGFloat) {
        seen.now = length
        guard let chosen = seen.chosen else { seen.chosen = length; return }
        // A card's height or so less, not a line of words that comes and goes.
        if length > chosen + 1 || (axis == .vertical && length < chosen - 24) { moved = true }
    }
}

/// The size of the first view, the one on show; the second, looking for a new fit, is offered the same room unseen.
private struct SteadyFitLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews.first?.sizeThatFits(proposal) ?? .zero
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for view in subviews { view.place(at: bounds.origin, proposal: proposal) }
    }
}

extension EnvironmentValues {
    /// The ride screen's size: its panels choose their sizes again when it changes (`SteadyFit`).
    @Entry var hudWindow = CGSize.zero
}
