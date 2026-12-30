import AppKit
import BikarCore
import SwiftUI

/// The window: the list of models, the open one, and the material panel.
struct ContentView: View {
    @Bindable var library: Library
    @Bindable private var editor = MaterialEditor.shared
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        NavigationSplitView {
            List(selection: $library.selected) {
                ForEach(library.sections, id: \.category) { section in
                    Section(isExpanded: Binding(get: { !library.folded.contains(section.category) },
                                                set: { if $0 { library.folded.remove(section.category) } else { library.folded.insert(section.category) } })) {
                        ForEach(section.entries) { entry in
                            Text(entry.name).tag(entry.id)
                        }
                    } header: {
                        Text("\(section.category.capitalized) (\(section.entries.count))")
                    }
                }
            }
            .overlay {
                if library.sections.isEmpty {
                    if library.search.isEmpty { ContentUnavailableView("No models", systemImage: "cube", description: Text("None appear in this world.")) }
                    else { ContentUnavailableView.search(text: library.search) }
                }
            }
            .searchable(text: $library.search, placement: .sidebar, prompt: "Find a model")
            .safeAreaInset(edge: .top) {
                Picker("World", selection: $library.world) {
                    Text(World.all.map(\.name).joined(separator: " and ")).tag(World?.none)
                    Divider()
                    ForEach(World.all) { w in Text(w.name).tag(Optional(w)) }
                }
                .help("Only the models in this world")
                .padding(.horizontal, 12).padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                // Solid, so the list scrolls under it rather than showing through it.
                .background(.bar)
            }
            .modifier(HardTopEdge())
            .navigationSplitViewColumnWidth(min: 200, ideal: 240)
        } detail: {
            ModelView(library: library)
                .accessibilityElement()
                .accessibilityLabel(library.current.map { "\($0.name), in 3D" } ?? "No model open")
                .accessibilityHint("The View menu turns, zooms and moves it")
                .overlay(alignment: .bottomLeading) { notes }
                .toolbar { ModelToolbar(library: library) }
                .navigationTitle(library.current?.name ?? "Bikar Models")
                .navigationSubtitle(editor.changes.isEmpty ? "" : "Materials not saved")
                // The material panel (MaterialPanel.swift): projected textures on a model's materials.
                .modifier(MaterialInspector())
        }
        .onAppear { Background.reopen = { openWindow(id: "models") } }
    }

    /// What the open model is, and anything that didn't work.
    private var notes: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let problem = library.problem {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).accessibilityLabel("Problem")
                    Text(problem).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    Button("Dismiss", systemImage: "xmark") { library.problem = nil }.labelStyle(.iconOnly).buttonStyle(.borderless)
                }
                .frame(maxWidth: 520, alignment: .leading)
                .note()
            }
            if library.building {
                HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Rebuilding in Blender…") }.note()
            }
            Text(library.outfitName.isEmpty ? library.info : library.outfitName + " · " + library.info).monospacedDigit().note()
        }
        .padding(12)
    }
}

private extension View {
    func note() -> some View {
        font(.callout).padding(.horizontal, 10).padding(.vertical, 6).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
    }
}

/// The toolbar: how much detail, the view, what's shown, and what can be done with the model. The menus have all of it, with
/// its keys.
struct ModelToolbar: ToolbarContent {
    @Bindable var library: Library

    var body: some ToolbarContent {
        ToolbarItemGroup {
            if let entry = library.current, entry.lods.count > 1 {
                DetailPicker(library: library)
                    .pickerStyle(.segmented)
                    .help("Level of detail: Ultra's (the newest chips'), near, the pack's, the distance's")
            }
            ControlGroup {
                Button("Zoom Out", systemImage: "minus.magnifyingglass") { Camera.zoom(1.25) }.help("Zoom out (⌘−, or scroll)")
                Button("Reset View", systemImage: "scope") { Camera.reset() }.help("Back to how the model opened (⌘0)")
                Button("Zoom In", systemImage: "plus.magnifyingglass") { Camera.zoom(0.8) }.help("Zoom in (⌘+, or scroll)")
            }
            Menu("Show", systemImage: "eye") { ShowToggles(library: library) }
                .help("Night, the ground, a person for scale, turning, the OBJ file")
            if library.isRider { Menu("Rider", systemImage: "figure.outdoor.cycle") { RiderToggles(library: library) }.help("Pedalling, the jersey, the helmet") }
            if library.isPerson { Menu("Person", systemImage: "tshirt") { PersonButtons(library: library) }.help("Another outfit or complexion") }
        }
        ToolbarItemGroup(placement: .primaryAction) {
            if library.current?.isYours == true {
                Button("Show in Finder", systemImage: "folder") { library.revealInFinder() }
                    .help("Show its OBJ file in the Finder: change it in Blender (File › Export › Wavefront OBJ) and it reloads here as it's saved")
            } else {
                Button("Copy to Your Models", systemImage: "square.and.arrow.down.on.square") { library.copyToYours() }
                    .disabled(!library.canCopy)
                    .help(library.canCopy ? "Copy it to Your Models (~/Documents/Bikar Models) to change it: Bikar Maps puts it in a map from there"
                          : "Only a model with an OBJ file can be copied (the app's own, exported from its code, can't)")
            }
            // Only where it can ever work: a Mac with Bikar's source code.
            if ModelsSource.inCheckout {
                Button("Rebuild in Blender", systemImage: "hammer") { library.rebuild() }
                    .disabled(library.building || !library.canRebuild)
                    .help(library.canRebuild ? "Rebuild in Blender" : library.current?.isYours == true ? "Yours: change its OBJ file, and it reloads as it's saved"
                          : "Built by the app's code, not in Blender")
            }
        }
    }
}

struct DetailPicker: View {
    let library: Library

    var body: some View {
        Picker("Detail", selection: Binding(get: { library.lod }, set: { library.show($0) })) {
            ForEach(library.current?.lods ?? [], id: \.self) { Text(Entry.lodName($0)).tag($0) }
        }
    }
}

struct ShowToggles: View {
    @Bindable var library: Library

    var body: some View {
        Toggle("Night", isOn: $library.night).keyboardShortcut("n", modifiers: [.command, .shift])
        Toggle("Ground", isOn: $library.ground).keyboardShortcut("g", modifiers: [.command, .shift])
        Toggle("Person for Scale", isOn: $library.figure).keyboardShortcut("p", modifiers: [.command, .shift])
        Toggle("Turn", isOn: $library.spin).keyboardShortcut("t", modifiers: [.command, .shift])
        Divider()
        // Bikar reads the OBJ; the USDZ is Blender's.
        Toggle("The OBJ File, as the App Reads It", isOn: $library.obj).keyboardShortcut("o", modifiers: [.command, .shift])
    }
}

struct RiderToggles: View {
    @Bindable var library: Library

    var body: some View {
        Toggle("Pedal", isOn: $library.pedalling)
        Toggle("Stop, Foot Down", isOn: $library.stopped)
        Divider()
        Toggle("Jersey Pattern", isOn: $library.pattern)
        Toggle("Robot", isOn: $library.robot)
        Toggle("Mars Helmet", isOn: $library.mars)
    }
}

struct PersonButtons: View {
    let library: Library

    var body: some View {
        Button("Next Outfit") { library.outfit = (library.outfit + 1) % max(library.wardrobe.outfits.count, 1) }
        Button("Next Complexion") { library.person = (library.person + 1) % max(library.wardrobe.people.count, 1) }
    }
}

/// What the menus and the toolbar ask of the 3D view's camera.
@MainActor enum Camera {
    /// Multiplies its distance: under 1 is closer.
    static func zoom(_ factor: Double) { NotificationCenter.default.post(name: .zoomModel, object: factor) }
    static func reset() { NotificationCenter.default.post(name: .resetModel, object: nil) }
    /// Slides the model across the view.
    static func pan(_ x: Double, _ y: Double) { NotificationCenter.default.post(name: .panModel, object: NSValue(point: NSPoint(x: x, y: y))) }
}

/// On macOS 26 the list's top edge is drawn hard, so rows scrolled up stop under the search field instead of
/// showing through it.
struct HardTopEdge: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content.scrollEdgeEffectStyle(.hard, for: .top)
        } else {
            content
        }
    }
}
