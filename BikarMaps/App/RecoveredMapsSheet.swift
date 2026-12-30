import SwiftUI

/// The maps that couldn't be saved when the app last quit (or when they were closed for good): each can be opened, shown
/// in the Finder or thrown away. What's left is offered again next time.
struct RecoveredMapsSheet: View {
    @Environment(Studio.self) private var studio
    /// The list's own height: the sheet's no taller than it needs, and a long list scrolls.
    @State private var listHeight: CGFloat = 0

    var body: some View {
        @Bindable var studio = studio
        VStack(alignment: .leading, spacing: 14) {
            Text(studio.recovered.count == 1 ? "A Map Was Kept for You" : "\(studio.recovered.count) Maps Were Kept for You").font(.title2.weight(.semibold))
            Text(studio.recovered.count == 1
                 ? "It couldn't be saved in its own folder, so Bikar Maps kept a whole copy, with your latest changes. Open puts it in My Maps."
                 : "These couldn't be saved in their own folders, so Bikar Maps kept a whole copy of each, with your latest changes. Open puts one in My Maps.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(studio.recovered) { item in
                        if item != studio.recovered.first { Divider() }
                        row(item)
                    }
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { listHeight = $0 }
            }
            .frame(height: min(listHeight, 380))
            if let why = studio.recoveredProblem {
                Label(why, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red).font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button("Not Now") { studio.showingRecovered = false }
                    .keyboardShortcut(.cancelAction)
                    .help("They stay where they are, and are offered again when Bikar Maps next opens")
            }
        }
        .padding(24)
        .frame(width: 600)
        .alert("Discard “\(studio.discarding?.name ?? "")”?", isPresented: Binding(get: { studio.discarding != nil }, set: { if !$0 { studio.discarding = nil } }), presenting: studio.discarding) { item in
            Button("Discard", role: .destructive) { studio.discardRecovered(item) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("This copy may be the only one with your latest changes. This can't be undone.")
        }
    }

    private func row(_ item: RecoveredMaps.Item) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(item.name).font(.headline)
            Text("Kept \(item.date.formatted(date: .long, time: .shortened))" + (item.from.map { ", from \(Library.displayPath($0))" } ?? ""))
                .font(.callout).foregroundStyle(.secondary)
            if let why = item.why { Text("It wasn't saved there: \(why).").font(.callout).foregroundStyle(.secondary) }
            HStack {
                // Return opens the map, if there's only one it could mean.
                Button("Open") { studio.openRecovered(item) }
                    .keyboardShortcut(studio.recovered.count == 1 ? .defaultAction : nil)
                Button("Show in Finder") { Finder.reveal(item.folder) }
                Spacer()
                Button("Discard…", role: .destructive) { studio.discarding = item }
            }
            .padding(.top, 4)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Says why the app hasn't quit: a map is saved nowhere. Quitting without it is the maker's choice, never the app's.
struct QuitStoppedAlert: ViewModifier {
    @Environment(Studio.self) private var studio

    func body(content: Content) -> some View {
        content.alert("Bikar Maps Hasn't Quit", isPresented: Binding(get: { studio.quitStopped != nil }, set: { if !$0 { studio.quitStopped = nil } }),
                      presenting: studio.quitStopped) { stopped in
            // Return saves it somewhere, rather than losing it.
            Button("Export .bikarwad…") { studio.export(stopped.project) }
                .keyboardShortcut(.defaultAction)
            Button("Quit Without Saving", role: .destructive) { studio.quitWithoutSaving() }
            Button("Cancel", role: .cancel) {}
        } message: { stopped in
            Text("\(stopped.why) Quitting now would lose your changes. Free some space or export the map somewhere else, then quit again.")
        }
    }
}
