import SwiftUI
import BikarCore

/// The map against Bikar's limits: a bar for each (the file, its files, models, triangles, textures, placements…),
/// green well inside, orange past four-fifths, red over.
struct CheckBudgets: View {
    let model: CheckModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Bikar refuses a map over any of these limits. Stay well inside them for a map that's smooth on a phone: Bikar draws less on smaller devices, but a lighter map loads faster everywhere.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                // Bikar's own maps come with the app: never submitted to the gallery.
                if let rows = model.analysis?.budgets.filter({ $0.hard || !model.isBuiltIn }) {
                    let over = rows.filter { $0.over && $0.hard }
                    if !over.isEmpty {
                        Label("Over the limit: " + over.map(\.title).joined(separator: ", "), systemImage: "xmark.octagon.fill")
                            .foregroundStyle(.red)
                            .font(.headline)
                    }
                    VStack(spacing: 0) {
                        ForEach(rows) { r in
                            BudgetBar(row: r)
                            if r.id != rows.last?.id { Divider() }
                        }
                    }
                    .padding(.horizontal, 14)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color(uiColor: .secondarySystemBackground)))
                } else {
                    HStack { ProgressView(); Text("Measuring the map…").foregroundStyle(.secondary) }
                }
            }
            .padding(16)
            .frame(maxWidth: 900, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
    }
}

struct BudgetBar: View {
    let row: BudgetRow

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(row.title).font(.headline)
                if !row.detail.isEmpty {
                    Text(row.detail).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            .frame(width: 260, alignment: .leading)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.15))
                    Capsule().fill(colour)
                        .frame(width: max(4, g.size.width * min(row.fraction, 1)))
                }
            }
            .frame(height: 10)
            Text(row.amount)
                .font(.callout.monospacedDigit())
                .foregroundStyle(row.over ? colour : .primary)
                .frame(width: 210, alignment: .trailing)
        }
        .padding(.vertical, 10)
        .help(row.over ? (row.hard ? "Over the limit: Bikar refuses the map" : "Over: see the note") : String(format: "%.0f%% of the limit", row.fraction * 100))
    }

    private var colour: Color {
        if row.over { return row.hard ? .red : .orange }
        if row.near { return .orange }
        return .green
    }
}
