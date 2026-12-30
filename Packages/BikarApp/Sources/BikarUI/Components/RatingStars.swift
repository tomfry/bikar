import SwiftUI
import BikarCore
import BikarApp

/// A map's stars and how many riders gave them: five stars filled to the mean (to the nearest half), the mean ("4.3")
/// and, if asked, the count. Read-only: the gallery's cards, a map's page and the map screen's cards show it
/// (`MapRatings.summary(for:)` gives the figures).
struct RatingStars: View {
    let mean: Double
    let count: Int
    var size: CGFloat = 12
    var showsCount = true

    var body: some View {
        let shown = (min(max(mean, 0), 5) * 2).rounded() / 2
        let text = Format.number(mean, decimals: 1)
        HStack(spacing: 4) {
            HStack(spacing: 1) {
                ForEach(0..<5, id: \.self) { i in
                    Image(systemName: Double(i) + 1 <= shown ? "star.fill" : Double(i) + 0.5 == shown ? "star.leadinghalf.filled" : "star")
                        .font(.system(size: size, weight: .bold))
                        .foregroundStyle(Theme.yellow)
                }
            }
            Text(text).font(Theme.mono(size, .heavy)).foregroundStyle(.white)
            if showsCount {
                Text("(\(count))", comment: "A map's rating: how many riders rated it, in brackets after the stars, e.g. (21).")
                    .font(Theme.mono(size, .semibold)).foregroundStyle(Theme.dim)
            }
        }
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Rated \(text) by \(count) riders",
                                 comment: "VoiceOver for a map's stars. %1$@ is the average out of 5 (4.3), %2$lld how many riders rated it."))
    }
}

/// Five stars to choose from (the "rate this map" card): tap one to give the map that many. Once given, it shows them.
struct StarPicker: View {
    var chosen: Int?
    var size: CGFloat = 34
    let pick: (Int) -> Void

    var body: some View {
        HStack(spacing: 10) {
            ForEach(1...5, id: \.self) { n in
                Button { pick(n) } label: {
                    Image(systemName: n <= (chosen ?? 0) ? "star.fill" : "star")
                        .font(.system(size: size, weight: .bold))
                        .foregroundStyle(n <= (chosen ?? 0) ? Theme.yellow : Theme.dim)
                        .shadow(color: n <= (chosen ?? 0) ? Theme.yellow.opacity(0.6) : .clear, radius: 8)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.plain)
                .disabled(chosen != nil)
                .accessibilityLabel(Text("\(n) stars", comment: "VoiceOver for one of the five stars on the rate-this-map card: %lld is 1 to 5."))
                .accessibilityIdentifier("rate-\(n)")
            }
        }
    }
}
