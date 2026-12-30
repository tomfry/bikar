import SwiftUI
import BikarCore
import BikarApp

extension View {
    /// The title of a page with the system's bar (a sheet, or a page pushed on one) in Bikar's own type and colours, as
    /// `PageHeader` has it on the full-screen ones. The bar keeps its back button, and VoiceOver still reads the title.
    func neonTitle(_ title: String) -> some View {
        navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(title.uppercased(with: Localizer.shared.locale))
                        .font(Theme.display(19))
                        .foregroundStyle(Theme.sunset)
                        .lineLimit(1).minimumScaleFactor(0.6)
                        .accessibilityLabel(title)
                        .accessibilityAddTraits(.isHeader)
                }
            }
    }
}

/// Done in the system's bar, in the app's type.
struct BarDone: View {
    let action: () -> Void

    var body: some View {
        Button("Done", action: action).font(Theme.mono(14, .heavy)).tint(Theme.cyan)
    }
}

/// A list section's heading in the app's own look (the list would write it in grey system type).
struct ListHeading: View {
    let title: String
    /// Looking for devices: a spinner at the end.
    var busy = false

    init(_ title: String, busy: Bool = false) {
        self.title = title
        self.busy = busy
    }

    var body: some View {
        HStack(spacing: 8) {
            SectionHeader(title: title)
            if busy { ProgressView().controlSize(.small).tint(Theme.cyan) }
        }
        .textCase(nil)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}
