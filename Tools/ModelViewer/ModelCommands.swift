import SwiftUI

/// The menus: File (the materials' Save), View (the camera, what's shown) and Model (the open model, and the next).
struct ModelCommands: Commands {
    @Bindable var library: Library
    @Bindable private var editor = MaterialEditor.shared

    init(library: Library) { self.library = library }

    var body: some Commands {
        CommandGroup(after: .newItem) {
            Button("Save Materials") { editor.save() }
                .keyboardShortcut("s")
                .disabled(!editor.dirty || editor.readOnly)
            Button("Revert Materials") { editor.revert() }
                .disabled(!editor.dirty)
        }
        CommandGroup(before: .sidebar) {
            Button("Zoom In") { Camera.zoom(0.8) }.keyboardShortcut("=")
            Button("Zoom Out") { Camera.zoom(1.25) }.keyboardShortcut("-")
            Button("Reset View") { Camera.reset() }.keyboardShortcut("0")
            Menu("Move") {
                Button("Left") { Camera.pan(-1, 0) }
                Button("Right") { Camera.pan(1, 0) }
                Button("Up") { Camera.pan(0, 1) }
                Button("Down") { Camera.pan(0, -1) }
            }
            Divider()
            ShowToggles(library: library)
            Divider()
            Toggle("Materials", isOn: $editor.open).keyboardShortcut("i")
            Divider()
        }
        CommandMenu("Model") {
            Button("Previous Model") { library.step(-1) }.keyboardShortcut(.upArrow)
            Button("Next Model") { library.step(1) }.keyboardShortcut(.downArrow)
            Divider()
            DetailPicker(library: library).disabled((library.current?.lods.count ?? 0) < 2)
            if library.isRider { Menu("Rider") { RiderToggles(library: library) } }
            if library.isPerson { Menu("Person") { PersonButtons(library: library) } }
            Divider()
            Button("Copy to Your Models") { library.copyToYours() }
                .keyboardShortcut("d")
                .disabled(!library.canCopy)
            Button("Show in Finder") { library.revealInFinder() }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(library.current?.isYours != true)
            Button("Rebuild in Blender") { library.rebuild() }
                .keyboardShortcut("b")
                .disabled(library.building || !library.canRebuild)
        }
    }
}
