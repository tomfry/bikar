import SwiftUI
import BikarCore

/// What the server has seen and done, newest first; words typed in the field pick out the lines that hold them.
struct ActivityPane: View {
    @Environment(MonitorModel.self) private var model
    @State private var search = ""

    var body: some View {
        let words = search.split(separator: " ")
        let lines = words.isEmpty ? model.log : model.log.filter { l in words.allSatisfy { l.text.localizedStandardContains($0) } }
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                TextField("Find in the activity", text: $search).textFieldStyle(.roundedBorder).frame(maxWidth: 340)
                Spacer()
                Text("\(lines.count) line\(lines.count == 1 ? "" : "s")").foregroundStyle(.secondary).monospacedDigit()
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
            List(lines) { l in
                HStack {
                    Text(l.at.formatted(date: .omitted, time: .standard)).monospacedDigit().foregroundStyle(.secondary).frame(width: 80, alignment: .leading)
                    Image(systemName: l.symbol).frame(width: 20).foregroundStyle(l.symbol == "exclamationmark.triangle" ? Color.orange : .primary).accessibilityHidden(true)
                    Text(l.text).textSelection(.enabled)
                }
                .accessibilityElement(children: .combine)
            }
            .overlay {
                if lines.isEmpty {
                    ContentUnavailableView(model.log.isEmpty ? "Nothing yet" : "Nothing found", systemImage: "list.bullet.rectangle",
                                           description: Text(model.log.isEmpty ? "Riders coming and going, laps, races and the relay are noted here." : "No line holds those words."))
                }
            }
        }
    }
}
