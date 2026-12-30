import SwiftUI
import BikarCore
import BikarApp

/// A course's counts on its tile, as numbers: the rider's own rides on it (14×) and everyone's riders, once a trusted
/// tally says. Keeps its line when there's nothing to show, so the tiles in a row stay the same height.
struct CourseCountBadges: View {
    let count: CourseCount

    var body: some View {
        HStack(spacing: 8) {
            if count.rides > 0 {
                Label { Text(verbatim: "\(Format.integer(count.rides))×") } icon: { Image(systemName: "checkmark.circle.fill") }
                    .foregroundStyle(Theme.lime)
            }
            if let riders = count.riders {
                Label(Format.integer(riders), systemImage: "person.2.fill").foregroundStyle(Theme.cyan)
            }
        }
        .font(Theme.mono(10, .heavy))
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(height: 13 * Theme.textScale, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(count.sentence ?? "")
        .accessibilityHidden(count.isEmpty)
        .accessibilityIdentifier("courseCount")
    }
}

/// A course's counts in words, under the chosen course: "You've ridden it 14 times · Ridden by 312 riders". Nothing
/// when there's nothing to say.
struct CourseCountLine: View {
    let count: CourseCount

    var body: some View {
        if let s = count.sentence {
            Text(s)
                .font(Theme.body(11, .semibold))
                .foregroundStyle(Theme.lime)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("courseCountLine")
        }
    }
}
